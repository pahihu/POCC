MODULE ModbusMaster;
  IMPORT ModbusWire, MB := Modbus, ModbusTCP, O := COberon, TCPNet, Timers;

  CONST
    RTU* = MB.RTU; ASCII* = MB.ASCII; TCP* = 2;
    OK* = 0; Invalid* = 1; Unavailable* = 2; Busy* = 4;
    Timeout* = 5; Transport* = 6; Protocol* = 9;
    MaxPDU* = 253; BroadcastPause* = 100;

  TYPE
    PDU* = ARRAY MaxPDU OF BYTE;
    Reader* = PROCEDURE (VAR b: BYTE): BOOLEAN;
    Sender* = PROCEDURE (data: ARRAY OF BYTE; length, timeout: INTEGER): BOOLEAN;
    Master* = RECORD
      read: Reader; send: Sender;
      charTime, interChar, interFrame, transaction: INTEGER;
      busy: BOOLEAN;
      frame: ARRAY 513 OF BYTE
    END;

  PROCEDURE Init*(VAR m: Master);
  BEGIN
    m.read := NIL; m.send := NIL; m.busy := FALSE; m.transaction := 0
  END Init;

  PROCEDURE SetSerial*(VAR m: Master; read: Reader; send: Sender;
                       baud, bitsPerChar: INTEGER): BOOLEAN;
    VAR valid: BOOLEAN;
  BEGIN
    valid := ~m.busy & (read # NIL) & (send # NIL) & (baud > 0) &
             (bitsPerChar >= 9) & (bitsPerChar <= 12);
    IF valid THEN
      m.read := read; m.send := send;
      m.charTime := 1 + (bitsPerChar * 1000000 - 1) DIV baud;
      IF baud > 19200 THEN m.interChar := 750; m.interFrame := 1750
      ELSE
        m.interChar := (bitsPerChar * 1500000) DIV baud;
        m.interFrame := 1 + (bitsPerChar * 3500000 - 1) DIV baud
      END
    END
    RETURN valid
  END SetSerial;

  PROCEDURE Pause;
  BEGIN IF O.CurTask # NIL THEN O.Pause END
  END Pause;

  PROCEDURE Quiet(VAR m: Master; deadline: INTEGER): BOOLEAN;
    VAR b: BYTE; last, now: INTEGER; quiet: BOOLEAN;
  BEGIN
    last := Timers.UTime(); quiet := FALSE;
    REPEAT
      now := Timers.UTime();
      IF m.read(b) THEN last := now
      ELSE quiet := now - last >= m.interFrame + m.charTime; IF ~quiet THEN Pause END
      END
    UNTIL quiet OR (Timers.Time() - deadline >= 0)
    RETURN quiet
  END Quiet;

  PROCEDURE ReadRTU(VAR m: Master; deadline: INTEGER; VAR length: INTEGER): INTEGER;
    VAR b: BYTE; last, now, gap, status: INTEGER; done, broken: BOOLEAN;
  BEGIN
    length := 0; last := 0; done := FALSE; broken := FALSE;
    REPEAT
      now := Timers.UTime();
      IF m.read(b) THEN
        IF length > 0 THEN
          gap := now - last - m.charTime;
          IF gap > m.interChar THEN broken := TRUE END
        END;
        IF length < 256 THEN m.frame[length] := b; INC(length)
        ELSE broken := TRUE
        END;
        last := now
      ELSE
        done := (length > 0) & (now - last >= m.interFrame + m.charTime);
        IF ~done THEN Pause END
      END
    UNTIL done OR (Timers.Time() - deadline >= 0);
    status := Timeout;
    IF done THEN
      IF ~broken & (length >= 4) & (ModbusWire.CRC(m.frame, length) = 0) THEN
        DEC(length, 2); status := OK
      ELSE status := Protocol
      END
    END
    RETURN status
  END ReadRTU;

  PROCEDURE ReadASCII(VAR m: Master; deadline: INTEGER; VAR length: INTEGER): INTEGER;
    VAR b: BYTE; high, digit, status, last: INTEGER; begun, cr, done: BOOLEAN;
  BEGIN
    length := 0; high := -1; last := 0;
    begun := FALSE; cr := FALSE; done := FALSE; status := Timeout;
    REPEAT
      IF begun & (Timers.Time() - last > 1000) THEN status := Protocol; done := TRUE
      ELSIF m.read(b) THEN
        last := Timers.Time();
        IF b = 3AH THEN begun := TRUE; cr := FALSE; length := 0; high := -1
        ELSIF begun THEN
          IF cr THEN
            done := TRUE; status := Protocol;
            IF (b = 0AH) & (length >= 3) & (ModbusWire.LRC(m.frame, length) = 0) THEN
              DEC(length); status := OK
            END
          ELSIF (b = 0DH) & (high < 0) THEN cr := TRUE
          ELSE
            digit := ModbusWire.Unhex(CHR(b));
            IF (digit < 0) OR (length = 255) THEN status := Protocol; done := TRUE
            ELSIF high < 0 THEN high := digit
            ELSE m.frame[length] := LSL(high, 4) + digit; INC(length); high := -1
            END
          END
        END
      ELSE Pause
      END
    UNTIL done OR (Timers.Time() - deadline >= 0)
    RETURN status
  END ReadASCII;

  PROCEDURE Serial(VAR m: Master; mode, unit: INTEGER; data: PDU;
                   length, deadline: INTEGER; VAR received: INTEGER): INTEGER;
    VAR i, status, wire, wait, start: INTEGER;
  BEGIN
    status := Unavailable; received := 0;
    IF m.read # NIL THEN
      status := Timeout;
      IF Quiet(m, deadline) THEN
        m.frame[0] := unit;
        FOR i := 0 TO length - 1 DO m.frame[i + 1] := data[i] END;
        wire := ModbusWire.Encode(m.frame, length + 1, mode = RTU);
        wait := deadline - Timers.Time();
        IF wait > 0 THEN
          IF m.send(m.frame, wire, wait) THEN
            IF unit = 0 THEN
              start := Timers.Time();
              REPEAT Pause UNTIL Timers.Time() - start >= BroadcastPause;
              status := OK
            ELSIF mode = RTU THEN status := ReadRTU(m, deadline, received)
            ELSE status := ReadASCII(m, deadline, received)
            END
          ELSE status := Transport
          END
        END
      END
    END
    RETURN status
  END Serial;

  PROCEDURE NetResult(status: INTEGER): INTEGER;
    VAR result: INTEGER;
  BEGIN
    result := Transport;
    IF status = TCPNet.OK THEN result := OK
    ELSIF status = TCPNet.Invalid THEN result := Invalid
    ELSIF status = TCPNet.Timeout THEN result := Timeout
    ELSIF (status = TCPNet.Busy) OR (status = TCPNet.NoSlot) THEN result := Busy
    ELSIF status = TCPNet.NotReady THEN result := Unavailable
    ELSIF status = TCPNet.Protocol THEN result := Protocol
    END
    RETURN result
  END NetResult;

  PROCEDURE Network(VAR m: Master; host: ARRAY OF CHAR; port, unit: INTEGER;
                    data: PDU; length, deadline: INTEGER; VAR received: INTEGER): INTEGER;
    VAR c: TCPNet.Connection; wait, status, i, count, closed: INTEGER;
  BEGIN
    received := 0; wait := deadline - Timers.Time(); status := TCPNet.Timeout;
    IF wait > 0 THEN
      status := TCPNet.Open(host, port, wait, c);
      IF status = TCPNet.OK THEN
        m.transaction := (m.transaction + 1) MOD 65536;
        MB.PutRegister(m.frame, 0, m.transaction); MB.PutRegister(m.frame, 1, 0);
        MB.PutRegister(m.frame, 2, length + 1); m.frame[6] := unit;
        FOR i := 0 TO length - 1 DO m.frame[7 + i] := data[i] END;
        wait := deadline - Timers.Time();
        IF wait > 0 THEN status := TCPNet.Send(c, m.frame, length + 7, wait, count)
        ELSE status := TCPNet.Timeout
        END;
        IF status = TCPNet.OK THEN status := ModbusTCP.ReadExact(c, m.frame, 0, 6, deadline) END;
        IF status = TCPNet.OK THEN
          count := MB.GetRegister(m.frame, 2);
          IF (MB.GetRegister(m.frame, 0) = m.transaction) & (MB.GetRegister(m.frame, 1) = 0) &
             (count >= 2) & (count <= MaxPDU + 1) THEN
            status := ModbusTCP.ReadExact(c, m.frame, 0, count, deadline);
            IF status = TCPNet.OK THEN received := count END
          ELSE status := TCPNet.Protocol
          END
        END;
        closed := TCPNet.Close(c, 1000);
        IF (status = TCPNet.OK) & (closed # TCPNet.OK) THEN status := closed END
      END
    END
    RETURN NetResult(status)
  END Network;

  PROCEDURE Exchange*(VAR m: Master; mode: INTEGER; host: ARRAY OF CHAR;
                      port, unit, timeout: INTEGER; VAR data: PDU;
                      length: INTEGER; VAR response: INTEGER): INTEGER;
    VAR status, fn, received, deadline, i: INTEGER; valid: BOOLEAN;
  BEGIN
    response := 0; status := Invalid;
    IF m.busy THEN status := Busy
    ELSIF (timeout > 0) & (length >= 1) & (length <= MaxPDU) THEN
      fn := data[0]; valid := (fn >= 1) & (fn <= 127) & (unit >= 0);
      IF mode = TCP THEN
        valid := valid & (unit <= 255) & (port > 0) & (port <= 65535) &
                 (LEN(host) > 0) & (host[0] # 0X) & (O.CurTask # NIL)
      ELSE
        valid := valid & ((mode = ASCII) OR (mode = RTU)) & (unit <= 247) &
          ((unit # 0) OR (fn = 5) OR (fn = 6) OR (fn = 15) OR (fn = 16))
      END;
      IF valid THEN
        m.busy := TRUE; deadline := Timers.Time() + timeout;
        IF mode = TCP THEN status := Network(m, host, port, unit, data, length, deadline, received)
        ELSE status := Serial(m, mode, unit, data, length, deadline, received)
        END;
        IF (status = OK) & ((mode = TCP) OR (unit # 0)) THEN
          IF (received >= 2) & (m.frame[0] = unit) &
             ((m.frame[1] = fn) OR ((m.frame[1] = fn + 128) & (received = 3))) THEN
            response := received - 1;
            FOR i := 0 TO response - 1 DO data[i] := m.frame[i + 1] END
          ELSE status := Protocol
          END
        END;
        m.busy := FALSE
      END
    END
    RETURN status
  END Exchange;

END ModbusMaster.
