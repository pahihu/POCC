MODULE TFTPClient;
  IMPORT O := COberon, Timers, UDPNet, SYSTEM;

  CONST ServerPort* = 69; BlockSize* = 512; DefaultTimeout* = 3000;
    OK* = 0; Invalid* = 1; Busy* = 2; TimedOut* = 3; Network* = 4;
    RemoteError* = 5; LocalIO* = 6;
    RRQ = 1; WRQ = 2; DATA = 3; ACK = 4; ERROR = 5;
    HeaderSize = 4; Attempts = 4; Ignore = -1;
    FirstPort = 49152; PortRange = 16384;

  TYPE
    Sink* = PROCEDURE (data: ARRAY OF BYTE; length: INTEGER): BOOLEAN;
    Source* = PROCEDURE (VAR data: ARRAY OF BYTE): INTEGER;
    Message* = ARRAY 80 OF CHAR;
    Packet = ARRAY HeaderSize+BlockSize OF BYTE;
    Payload = RECORD data: ARRAY BlockSize OF BYTE END;
    PayloadPtr = POINTER TO Payload;

  VAR
    tx, rx: Packet;
    busy: BOOLEAN;
    localPort: INTEGER;
    networkResult*, remoteCode*: INTEGER;
    remoteMessage*: Message;

  PROCEDURE Word(data: ARRAY OF BYTE; off: INTEGER): INTEGER;
  BEGIN RETURN 256 * data[off] + data[off+1]
  END Word;

  PROCEDURE PutWord(VAR data: ARRAY OF BYTE; off, value: INTEGER);
  BEGIN data[off] := value DIV 256; data[off+1] := value MOD 256
  END PutWord;

  PROCEDURE Request(VAR packet: ARRAY OF BYTE; opcode: INTEGER;
                    filename: ARRAY OF CHAR): INTEGER;
    VAR n, i, length: INTEGER; mode: ARRAY 6 OF CHAR;
  BEGIN
    n := 0;
    WHILE (n < LEN(filename)) & (n <= LEN(packet)-9) & (filename[n] # 0X) DO INC(n) END;
    length := 0;
    IF (n > 0) & (n <= LEN(packet)-9) & (n < LEN(filename)) & (filename[n] = 0X) THEN
      PutWord(packet, 0, opcode);
      FOR i := 0 TO n-1 DO packet[i+2] := ORD(filename[i]) END;
      packet[n+2] := 0;
      mode := "octet";
      FOR i := 0 TO LEN(mode)-1 DO packet[n+3+i] := ORD(mode[i]) END;
      length := n+9
    END
    RETURN length
  END Request;

  PROCEDURE Net(status: INTEGER): INTEGER;
    VAR result: INTEGER;
  BEGIN
    result := OK;
    IF status # UDPNet.OK THEN networkResult := status; result := Network END
    RETURN result
  END Net;

  PROCEDURE SendError(host: ARRAY OF CHAR; port, code, timeout: INTEGER;
                      message: ARRAY OF CHAR);
    VAR packet: ARRAY 32 OF BYTE; i, ignored: INTEGER;
  BEGIN
    PutWord(packet, 0, ERROR); PutWord(packet, 2, code); i := 0;
    WHILE (i < LEN(packet)-5) & (i < LEN(message)) & (message[i] # 0X) DO
      packet[4+i] := ORD(message[i]); INC(i)
    END;
    packet[4+i] := 0;
    ignored := UDPNet.SendTo(host, port, packet, i+5, timeout)
  END SendError;

  PROCEDURE Receive(host: ARRAY OF CHAR; peer, timeout: INTEGER;
                    VAR from, length: INTEGER): INTEGER;
    VAR sender: UDPNet.Host; status, result: INTEGER;
  BEGIN
    result := Ignore; status := UDPNet.ReceiveFrom(rx, sender, from, length);
    IF (status = UDPNet.OK) OR (status = UDPNet.Truncated) THEN
      IF (sender = host) & (length >= 2) THEN
        IF (peer # 0) & (from # peer) THEN
          IF Word(rx, 0) # ERROR THEN
            SendError(host, from, 5, timeout, "Unknown transfer ID")
          END
        ELSIF (status = UDPNet.OK) & (length >= HeaderSize) THEN result := OK
        END
      END
    ELSIF status # UDPNet.WouldBlock THEN result := Net(status)
    END
    RETURN result
  END Receive;

  PROCEDURE ReadError(length: INTEGER): BOOLEAN;
    VAR i, size: INTEGER; valid: BOOLEAN;
  BEGIN
    size := length-HeaderSize;
    valid := (size > 0) & (rx[length-1] = 0);
    IF valid THEN
      remoteCode := Word(rx, 2); i := 0;
      WHILE (i < size-1) & (i < LEN(remoteMessage)-1) & (rx[HeaderSize+i] # 0) DO
        remoteMessage[i] := CHR(rx[HeaderSize+i]); INC(i)
      END;
      remoteMessage[i] := 0X
    END
    RETURN valid
  END ReadError;

  PROCEDURE Exchange(host: ARRAY OF CHAR; port, txLength, expected, block, timeout: INTEGER;
                     VAR peer, rxLength: INTEGER): INTEGER;
    VAR attempt, target, start, from, opcode, number, result: INTEGER;
  BEGIN
    target := peer; IF target = 0 THEN target := port END;
    attempt := 0; result := TimedOut;
    WHILE (attempt < Attempts) & (result = TimedOut) DO
      result := Net(UDPNet.SendTo(host, target, tx, txLength, timeout));
      IF result = OK THEN
        start := Timers.Time(); result := TimedOut;
        WHILE (result = TimedOut) & (Timers.Time()-start < timeout) DO
          result := Receive(host, peer, timeout, from, rxLength);
          IF result = OK THEN
            opcode := Word(rx, 0); number := Word(rx, 2);
            IF (opcode = ERROR) & ReadError(rxLength) THEN result := RemoteError
            ELSIF (opcode = expected) & (number = block) &
                  ((expected = DATA) OR (rxLength = HeaderSize)) THEN
              IF peer = 0 THEN peer := from END
            ELSE
              result := Ignore;
              (*A retransmitted DATA confirms the previous ACK was lost. *)
              IF (peer # 0) & (expected = DATA) & (opcode = DATA) &
                 (number = (block-1) MOD 65536) THEN
                result := Net(UDPNet.SendTo(host, peer, tx, txLength, timeout));
                IF result = OK THEN result := Ignore END
              END
            END
          END;
          IF result = Ignore THEN result := TimedOut; O.Delay(1) END
        END
      END;
      INC(attempt)
    END
    RETURN result
  END Exchange;

  PROCEDURE Dally(host: ARRAY OF CHAR; peer, block, timeout: INTEGER);
    VAR start, from, length, result: INTEGER;
  BEGIN
    start := Timers.Time(); result := OK;
    WHILE (result # Network) & (Timers.Time()-start < 2*timeout) DO
      result := Receive(host, peer, timeout, from, length);
      IF (result = OK) & (Word(rx, 0) = DATA) & (Word(rx, 2) = block) &
         (length < HeaderSize+BlockSize) THEN
        result := Net(UDPNet.SendTo(host, peer, tx, HeaderSize, timeout))
      END;
      O.Delay(1)
    END
  END Dally;

  PROCEDURE Begin(host: ARRAY OF CHAR; port: INTEGER; filename: ARRAY OF CHAR;
                  opcode, timeout: INTEGER; VAR length: INTEGER): INTEGER;
    VAR result, status, attempt: INTEGER;
  BEGIN
    result := Busy;
    IF ~busy THEN
      result := Invalid;
      IF (O.CurTask # NIL) & (port > 0) & (port <= 65535) &
         (LEN(host) > 0) & (host[0] # 0X) & (timeout > 0) & (timeout <= 30000) THEN
        length := Request(tx, opcode, filename);
        IF length > 0 THEN
          busy := TRUE; networkResult := UDPNet.OK; remoteCode := 0; remoteMessage[0] := 0X;
          status := UDPNet.Init(timeout);
          IF status = UDPNet.OK THEN
            IF localPort = 0 THEN localPort := FirstPort + Timers.Time() MOD PortRange END;
            attempt := 0;
            REPEAT
              localPort := FirstPort + (localPort-FirstPort+1) MOD PortRange;
              status := UDPNet.Bind(localPort, timeout); INC(attempt)
            UNTIL (status # UDPNet.ATError) OR (attempt = Attempts)
          END;
          result := Net(status);
          IF result # OK THEN busy := FALSE END
        END
      END
    END
    RETURN result
  END Begin;

  PROCEDURE Finish(timeout, result: INTEGER): INTEGER;
    VAR status: INTEGER;
  BEGIN
    status := UDPNet.Close(timeout);
    IF (result = OK) & (status # UDPNet.Closed) THEN result := Net(status) END;
    busy := FALSE
    RETURN result
  END Finish;

  PROCEDURE Get*(host: ARRAY OF CHAR; port: INTEGER; filename: ARRAY OF CHAR;
                 timeout: INTEGER; sink: Sink): INTEGER;
    VAR result, peer, length, received, block: INTEGER; last: BOOLEAN; payload: PayloadPtr;
  BEGIN
    result := Invalid;
    IF sink # NIL THEN result := Begin(host, port, filename, RRQ, timeout, length) END;
    IF result = OK THEN
      peer := 0; block := 1; last := FALSE;
      WHILE (result = OK) & ~last DO
        result := Exchange(host, port, length, DATA, block, timeout, peer, received);
        IF result = OK THEN
          DEC(received, HeaderSize);
          payload := SYSTEM.VAL(PayloadPtr, SYSTEM.ADR(rx[HeaderSize]));
          IF sink(payload.data, received) THEN
            PutWord(tx, 0, ACK); PutWord(tx, 2, block); length := HeaderSize;
            last := received < BlockSize;
            IF last THEN
              result := Net(UDPNet.SendTo(host, peer, tx, length, timeout));
              IF result = OK THEN Dally(host, peer, block, timeout) END
            ELSE block := (block+1) MOD 65536
            END
          ELSE
            SendError(host, peer, 0, timeout, "Local write failed"); result := LocalIO
          END
        END
      END;
      result := Finish(timeout, result)
    END
    RETURN result
  END Get;

  PROCEDURE Put*(host: ARRAY OF CHAR; port: INTEGER; filename: ARRAY OF CHAR;
                 timeout: INTEGER; source: Source): INTEGER;
    VAR result, peer, length, received, block: INTEGER;
      last, complete: BOOLEAN; payload: PayloadPtr;
  BEGIN
    result := Invalid;
    IF source # NIL THEN result := Begin(host, port, filename, WRQ, timeout, length) END;
    IF result = OK THEN
      peer := 0; block := 0; last := FALSE; complete := FALSE;
      REPEAT
        result := Exchange(host, port, length, ACK, block, timeout, peer, received);
        IF result = OK THEN
          complete := last;
          IF ~complete THEN
            payload := SYSTEM.VAL(PayloadPtr, SYSTEM.ADR(tx[HeaderSize]));
            length := source(payload.data);
            IF (length >= 0) & (length <= BlockSize) THEN
              block := (block+1) MOD 65536; last := length < BlockSize;
              PutWord(tx, 0, DATA); PutWord(tx, 2, block); INC(length, HeaderSize)
            ELSE
              SendError(host, peer, 0, timeout, "Local read failed"); result := LocalIO
            END
          END
        END
      UNTIL (result # OK) OR complete;
      result := Finish(timeout, result)
    END
    RETURN result
  END Put;

BEGIN
  ASSERT(SYSTEM.SIZE(Packet) = HeaderSize+BlockSize);
  ASSERT(SYSTEM.SIZE(Payload) = BlockSize);
  busy := FALSE; localPort := 0
END TFTPClient.
