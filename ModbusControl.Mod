MODULE ModbusControl;
  IMPORT M := ModbusMaster, ModbusWire, TCPNet;

  TYPE
    Session = RECORD
      line: ARRAY 600 OF CHAR;
      response: ARRAY 511 OF BYTE;
      used: INTEGER;
      overflow: BOOLEAN
    END;
    ReadByte* = PROCEDURE (VAR b: BYTE): BOOLEAN;
    WriteBytes* = PROCEDURE (data: ARRAY OF BYTE; length: INTEGER);
    Extension* = PROCEDURE (VAR master: M.Master; line: ARRAY OF CHAR;
                            VAR response: ARRAY OF BYTE; timeout: INTEGER): INTEGER;

  VAR extension: Extension; ring: ARRAY 1024 OF BYTE;

  PROCEDURE SetExtension*(handler: Extension);
  BEGIN extension := handler
  END SetExtension;

  PROCEDURE Token(text: ARRAY OF CHAR; VAR at, first: INTEGER): INTEGER;
  BEGIN
    WHILE text[at] = " " DO INC(at) END;
    first := at;
    WHILE (text[at] # " ") & (text[at] # 0X) DO INC(at) END
    RETURN at - first
  END Token;

  PROCEDURE Number(text: ARRAY OF CHAR; first, length: INTEGER): INTEGER;
    VAR n, i: INTEGER;
  BEGIN
    n := -1;
    IF (length > 0) & (length <= 5) THEN
      n := 0; i := first;
      WHILE (i < first + length) & (n >= 0) DO
        IF (text[i] >= "0") & (text[i] <= "9") THEN n := n * 10 + ORD(text[i]) - 48
        ELSE n := -1
        END;
        INC(i)
      END
    END
    RETURN n
  END Number;

  PROCEDURE Execute(VAR master: M.Master; VAR s: Session; timeout: INTEGER): INTEGER;
    VAR host: ARRAY 64 OF CHAR; pdu: M.PDU;
      at, first, n, mode, port, unit, length, i, hi, lo, status, count: INTEGER;
  BEGIN
    status := M.Invalid; length := 0;
    IF ~s.overflow THEN
      at := 0; mode := -1; port := 0; host[0] := 0X;
      n := Token(s.line, at, first);
      IF (n = 3) & (s.line[first] = "R") & (s.line[first+1] = "T") & (s.line[first+2] = "U") THEN
        mode := M.RTU
      ELSIF (n = 5) & (s.line[first] = "A") & (s.line[first+1] = "S") &
            (s.line[first+2] = "C") & (s.line[first+3] = "I") & (s.line[first+4] = "I") THEN
        mode := M.ASCII
      ELSIF (n = 3) & (s.line[first] = "T") & (s.line[first+1] = "C") & (s.line[first+2] = "P") THEN
        mode := M.TCP;
        n := Token(s.line, at, first);
        IF (n > 0) & (n < LEN(host)) THEN
          FOR i := 0 TO n - 1 DO host[i] := s.line[first+i] END;
          host[n] := 0X
        END;
        n := Token(s.line, at, first); port := Number(s.line, first, n)
      END;
      IF mode >= 0 THEN
        n := Token(s.line, at, first); unit := Number(s.line, first, n);
        n := Token(s.line, at, first); length := n DIV 2; i := 0;
        IF ODD(n) OR (length > M.MaxPDU) THEN length := 0 END;
        WHILE i < length DO
          hi := ModbusWire.Unhex(s.line[first + 2*i]);
          lo := ModbusWire.Unhex(s.line[first + 2*i + 1]);
          IF (hi >= 0) & (lo >= 0) THEN pdu[i] := hi * 16 + lo; INC(i)
          ELSE length := 0
          END
        END;
        n := Token(s.line, at, first);
        IF (n = 0) & (length > 0) THEN
          status := M.Exchange(master, mode, host, port, unit, timeout, pdu, length, count)
        END
      END
    END;
    IF status = M.OK THEN
      s.response[0] := ORD("O"); s.response[1] := ORD("K"); n := 2;
      IF count > 0 THEN s.response[n] := 20H; INC(n) END;
      FOR i := 0 TO count - 1 DO
        s.response[n] := ModbusWire.Hex(ASR(pdu[i], 4));
        s.response[n+1] := ModbusWire.Hex(pdu[i] MOD 16); INC(n, 2)
      END
    ELSE
      s.response[0] := ORD("E"); s.response[1] := ORD("R"); s.response[2] := ORD("R");
      s.response[3] := 20H; s.response[4] := ORD("0") + status; n := 5
    END;
    s.response[n] := 0DH; s.response[n+1] := 0AH
    RETURN n + 2
  END Execute;

  PROCEDURE Feed(VAR master: M.Master; VAR s: Session; b: BYTE; timeout: INTEGER): INTEGER;
    VAR reply: INTEGER;
  BEGIN
    reply := 0;
    IF b = 0AH THEN
      IF (s.used > 0) & (s.line[s.used-1] = 0DX) THEN DEC(s.used) END;
      s.line[s.used] := 0X;
      IF ~s.overflow & (extension # NIL) THEN reply := extension(master, s.line, s.response, timeout) END;
      IF reply = 0 THEN reply := Execute(master, s, timeout) END;
      s.used := 0; s.overflow := FALSE
    ELSIF (s.used < LEN(s.line)-1) & ((b = 0DH) OR ((b >= 20H) & (b < 7FH))) THEN
      s.line[s.used] := CHR(b); INC(s.used)
    ELSE s.overflow := TRUE
    END
    RETURN reply
  END Feed;

  PROCEDURE ServeSerial*(VAR master: M.Master; read: ReadByte; write: WriteBytes; timeout: INTEGER;
                         idle: PROCEDURE);
    VAR s: Session; b: BYTE; length: INTEGER;
  BEGIN
    ASSERT((read # NIL) & (write # NIL) & (idle # NIL) & (timeout > 0));
    s.used := 0; s.overflow := FALSE;
    REPEAT
      IF read(b) THEN
        length := Feed(master, s, b, timeout);
        IF length > 0 THEN write(s.response, length) END
      ELSE idle
      END
    UNTIL FALSE
  END ServeSerial;

  PROCEDURE ServeTCP*(VAR master: M.Master; c: TCPNet.Connection; idleTimeout, timeout: INTEGER): INTEGER;
    VAR s: Session; buf: ARRAY 64 OF BYTE;
      status, count, i, length, sent: INTEGER;
  BEGIN
    s.used := 0; s.overflow := FALSE; status := TCPNet.OK;
    WHILE status = TCPNet.OK DO
      status := TCPNet.Receive(c, buf, LEN(buf), idleTimeout, count);
      i := 0;
      WHILE (i < count) & (status = TCPNet.OK) DO
        length := Feed(master, s, buf[i], timeout); INC(i);
        IF length > 0 THEN status := TCPNet.Send(c, s.response, length, timeout, sent) END
      END
    END
    RETURN status
  END ServeTCP;

  PROCEDURE Listen*(VAR master: M.Master; port, idleTimeout, timeout: INTEGER): INTEGER;
    VAR c: TCPNet.Connection; status, stop: INTEGER;
  BEGIN
    status := TCPNet.ListenBuffered(port, timeout, ring);
    WHILE status = TCPNet.OK DO
      status := TCPNet.Accept(0, c);
      IF status = TCPNet.OK THEN
        stop := ServeTCP(master, c, idleTimeout, timeout);
        status := TCPNet.Close(c, timeout);
        IF status = TCPNet.Invalid THEN status := TCPNet.Status() END;
        IF (status = TCPNet.OK) & ((stop = TCPNet.Invalid) OR (stop = TCPNet.Busy)) THEN status := stop END
      END
    END
    RETURN status
  END Listen;
BEGIN extension := NIL
END ModbusControl.
