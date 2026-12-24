MODULE TFTPServer;
  IMPORT O := COberon, UDPNet, T := TFTPTransfer;

  CONST Port* = T.ServerPort; DefaultTimeout* = T.DefaultTimeout; BlockSize* = T.BlockSize;
    OK* = T.OK; TimedOut* = T.TimedOut; RemoteError* = T.RemoteError;
    NotFound* = 1; Access* = 2; DiskFull* = 3; Illegal* = 4; Exists* = 6;
    RequestLimit = 512;

  TYPE Name* = ARRAY 128 OF CHAR;
    Open* = PROCEDURE (filename: ARRAY OF CHAR; upload: BOOLEAN): INTEGER;
    Finish* = PROCEDURE (upload: BOOLEAN; result: INTEGER);
    Source* = T.Source; Sink* = T.Sink;
    Handler* = RECORD
      open*: Open; finish*: Finish;
      source*: Source; sink*: Sink
    END;

  PROCEDURE Parse(data: ARRAY OF BYTE; length: INTEGER; VAR name: Name): BOOLEAN;
    VAR i, start, n: INTEGER; ch: CHAR; mode: ARRAY 6 OF CHAR; ok: BOOLEAN;
  BEGIN
    i := 2; n := 0;
    WHILE (i < length) & (data[i] # 0) & (n < LEN(name)-1) DO
      name[n] := CHR(data[i]); INC(i); INC(n)
    END;
    name[n] := 0X; start := i+1;
    ok := (n > 0) & (length-start >= LEN(mode)) & (data[i] = 0);
    IF ok THEN
      FOR i := 0 TO LEN(mode)-1 DO
        ch := CHR(data[start+i]);
        IF ("A" <= ch) & (ch <= "Z") THEN ch := CHR(ORD(ch)+32) END;
        mode[i] := ch
      END;
      ok := (mode[5] = 0X) & (mode = "octet")
      (*Suffix options are ignored. DATA/ACK accepts the base wire format.*)
    END
    RETURN ok
  END Parse;

  PROCEDURE Reject(host: ARRAY OF CHAR; peer, code, timeout: INTEGER);
  BEGIN
    IF code = NotFound THEN T.SendError(host, peer, code, timeout, "File not found")
    ELSIF code = Exists THEN T.SendError(host, peer, code, timeout, "File already exists")
    ELSIF code = DiskFull THEN T.SendError(host, peer, code, timeout, "Disk full")
    ELSIF code = Illegal THEN T.SendError(host, peer, code, timeout, "Expected octet request")
    ELSE T.SendError(host, peer, Access, timeout, "Access denied")
    END
  END Reject;

  PROCEDURE Serve(host: ARRAY OF CHAR; peer, listenPort, timeout: INTEGER;
                  upload: BOOLEAN; handler: Handler): INTEGER;
    VAR status, result: INTEGER;
  BEGIN
    (*UDPNet has one endpoint. Pause listening while the transfer TID is bound.*)
    status := UDPNet.Close(timeout); result := T.Network;
    IF status = UDPNet.OK THEN
      T.Reset; result := T.Bind(listenPort, timeout);
      IF result = OK THEN
        IF upload THEN result := T.AcceptUpload(host, peer, timeout, handler.sink)
        ELSE result := T.SendFile(host, peer, timeout, handler.source)
        END;
        status := UDPNet.Close(timeout);
        IF status = UDPNet.Closed THEN status := UDPNet.OK END
      ELSE status := T.networkResult
      END;
      IF status = UDPNet.OK THEN status := UDPNet.Bind(listenPort, timeout) END
    END;
    handler.finish(upload, result)
    RETURN status
  END Serve;

  PROCEDURE Run*(listenPort, timeout: INTEGER; handler: Handler): INTEGER;
    (*Runs until the listener cannot be used. Returns the UDPNet status.*)
    VAR data: ARRAY RequestLimit OF BYTE;
      host: UDPNet.Host; name: Name;
      status, peer, length, code, opcode: INTEGER; upload: BOOLEAN;
  BEGIN
    status := UDPNet.Invalid;
    IF (O.CurTask # NIL) & (listenPort > 0) & (listenPort <= 65535) &
       (timeout > 0) & (timeout <= 30000) & (handler.open # NIL) &
       (handler.finish # NIL) & ((handler.source # NIL) OR (handler.sink # NIL)) THEN
      IF T.Claim() THEN
        status := UDPNet.Init(timeout);
        IF status = UDPNet.OK THEN status := UDPNet.Bind(listenPort, timeout) END;
        WHILE status = UDPNet.OK DO
          status := UDPNet.ReceiveFrom(data, host, peer, length);
          IF (status = UDPNet.OK) OR (status = UDPNet.Truncated) THEN
            IF (length >= 2) & (data[0] = 0) THEN
              opcode := data[1]; upload := opcode = T.WRQ;
              IF (opcode = T.RRQ) OR upload THEN
                IF (status # UDPNet.OK) OR ~Parse(data, length, name) THEN code := Illegal
                ELSIF (upload & (handler.sink = NIL)) OR (~upload & (handler.source = NIL)) THEN code := Access
                ELSE code := handler.open(name, upload)
                END;
                IF code = OK THEN status := Serve(host, peer, listenPort, timeout, upload, handler)
                ELSE Reject(host, peer, code, timeout); status := UDPNet.OK
                END
              ELSE status := UDPNet.OK
              END
            ELSE status := UDPNet.OK
            END;
            O.Pause
          ELSIF status = UDPNet.WouldBlock THEN status := UDPNet.OK; O.Delay(1)
          END
        END;
        T.Release
      ELSE status := UDPNet.Busy
      END
    END
    RETURN status
  END Run;
END TFTPServer.
