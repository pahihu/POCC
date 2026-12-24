MODULE BootUpdate;
  IMPORT TCPNet, O := COberon, Timers, SHA := SSHCrypto, BootSlots;

  CONST Port* = 1503; Timeout = 15000; Magic = 31554241H;
    HeaderSize = 80; Protected = 48; Chunk = 256; CloseWait = 1000;

  VAR ring: ARRAY 1024 OF BYTE; sector: BootSlots.Sector;

  PROCEDURE Read(c: TCPNet.Connection; VAR data: ARRAY OF BYTE; count: INTEGER): BOOLEAN;
    VAR temp: ARRAY Chunk OF BYTE; i, at, n, max, wait, deadline, status: INTEGER;
  BEGIN
    at := 0; deadline := Timers.Time() + Timeout; status := TCPNet.OK;
    WHILE (at < count) & (status = TCPNet.OK) DO
      max := count-at; IF max > LEN(temp) THEN max := LEN(temp) END;
      wait := deadline-Timers.Time();
      IF wait <= 0 THEN status := TCPNet.Timeout
      ELSE
        status := TCPNet.Receive(c,temp,max,wait,n);
        IF status = TCPNet.OK THEN
          FOR i := 0 TO n-1 DO data[at+i] := temp[i] END;
          INC(at,n)
        END
      END
    END
    RETURN at = count
  END Read;

  PROCEDURE Append(VAR out: ARRAY OF BYTE; VAR n: INTEGER; text: ARRAY OF CHAR);
    VAR i: INTEGER;
  BEGIN
    i := 0;
    WHILE (i < LEN(text)) & (n < LEN(out)-2) & (text[i] # 0X) DO
      out[n] := ORD(text[i]); INC(n); INC(i)
    END
  END Append;

  PROCEDURE Decimal(VAR out: ARRAY OF BYTE; VAR n: INTEGER; value: INTEGER);
    VAR buf: ARRAY 10 OF BYTE; i: INTEGER;
  BEGIN
    i := 0;
    REPEAT buf[i] := 48 + value MOD 10; INC(i); value := value DIV 10 UNTIL value = 0;
    WHILE (i > 0) & (n < LEN(out)-2) DO DEC(i); out[n] := buf[i]; INC(n) END
  END Decimal;

  PROCEDURE EndLine(c: TCPNet.Connection; VAR out: ARRAY OF BYTE; n: INTEGER): BOOLEAN;
    VAR sent: INTEGER;
  BEGIN
    out[n] := 13; out[n+1] := 10
    RETURN TCPNet.Send(c,out,n+2,Timeout,sent) = TCPNet.OK
  END EndLine;

  PROCEDURE Line(c: TCPNet.Connection; text: ARRAY OF CHAR): BOOLEAN;
    VAR out: ARRAY 64 OF BYTE; n: INTEGER;
  BEGIN n := 0; Append(out,n,text)
    RETURN EndLine(c,out,n)
  END Line;

  PROCEDURE Banner(c: TCPNet.Connection; app: ARRAY OF CHAR): BOOLEAN;
    VAR out: ARRAY 128 OF BYTE; n: INTEGER;
  BEGIN
    n := 0; Append(out,n,"AB1 "); Decimal(out,n,BootSlots.state.generation);
    Append(out,n," "); Decimal(out,n,BootSlots.state.permanent);
    Append(out,n," "); Decimal(out,n,BootSlots.state.phase);
    Append(out,n," "); Decimal(out,n,BootSlots.state.staged);
    Append(out,n," "); Append(out,n,app)
    RETURN EndLine(c,out,n)
  END Banner;

  PROCEDURE Stage(c: TCPNet.Connection; kind, length: INTEGER; digest: BootSlots.Digest): BOOLEAN;
    VAR temp: ARRAY Chunk OF BYTE;
      i, left, count, offset, block: INTEGER; ok: BOOLEAN;
  BEGIN
    ok := (length >= 32) & (length <= BootSlots.Limit) & (length MOD 4 = 0);
    IF ok THEN ok := BootSlots.BeginStage(kind) END;
    IF ok THEN ok := Line(c,"READY") END;
    left := length; offset := 0; block := 0;
    WHILE (left > 0) & ok DO
      count := left; IF count > Chunk THEN count := Chunk END;
      ok := Read(c,temp,count);
      IF ok THEN
        FOR i := 0 TO count-1 DO sector[offset+i] := temp[i] END;
        IF left = length THEN ok := BootSlots.ValidHeader(sector,length) END;
        INC(offset,count); DEC(left,count);
        IF ok & ((offset = BootSlots.SectorSize) OR (left = 0)) THEN
          FOR i := offset TO BootSlots.SectorSize-1 DO sector[i] := 0 END;
          BootSlots.Write(kind,block,sector); INC(block); offset := 0
        END;
        IF ok & (left > 0) THEN ok := Line(c,"NEXT") END
      END
    END
    RETURN ok & BootSlots.EndStage(kind,length,digest)
  END Stage;

  PROCEDURE Serve*(c: TCPNet.Connection; app: ARRAY OF CHAR): BOOLEAN;
    (*One command per connection. TRUE requests reboot after closing it.*)
    VAR key, expected, tag, digest: BootSlots.Digest; hash: SHA.Hash;
      header: ARRAY HeaderSize OF BYTE;
      seq, op, size, i: INTEGER; ok, sent, reboot: BOOLEAN;
  BEGIN
    reboot := FALSE;
    IF BootSlots.Read() & BootSlots.GetKey(key) THEN
      IF Banner(c,app) & Read(c,header,HeaderSize) THEN
        seq := BootSlots.Word(header,8);
        op := BootSlots.Word(header,4); size := BootSlots.Word(header,12);
        SHA.BeginMAC(hash,key,seq,Protected);
        SHA.Bytes(hash,header,Protected);
        SHA.FinishMAC(hash,key,expected);
        FOR i := 0 TO 31 DO digest[i] := header[16+i]; tag[i] := header[Protected+i] END;
        ok := SHA.EqualTag(expected,tag) & (BootSlots.Word(header,0) = Magic) &
              (seq = BootSlots.state.generation);
        IF ok THEN
          IF (op = 1) OR (op = 2) THEN ok := Stage(c,op-1,size,digest)
          ELSIF (op = 3) & (size = 0) THEN ok := BootSlots.Arm(); reboot := ok
          ELSIF (op = 4) & (size = 0) THEN ok := BootSlots.Swap()
          ELSIF (op = 5) & (size = 0) THEN ok := BootSlots.Advance(); reboot := ok
          ELSE ok := FALSE
          END
        END;
        IF ok THEN sent := Line(c,"OK") ELSE sent := Line(c,"ERR") END
      END
    END;
    FOR i := 0 TO 31 DO key[i] := 0 END
    RETURN reboot
  END Serve;

  PROCEDURE Window*(port, idle: INTEGER; app: ARRAY OF CHAR);
    (*idle=0 waits indefinitely. Otherwise boot after idle milliseconds without a client.*)
    VAR c: TCPNet.Connection; status, n: INTEGER; reboot: BOOLEAN; last: ARRAY 1 OF BYTE;
  BEGIN
    BootSlots.SetCheckpoint(O.Pause);
    status := TCPNet.ListenBuffered(port,Timeout,ring);
    WHILE status = TCPNet.OK DO
      status := TCPNet.Accept(idle,c);
      IF status = TCPNet.OK THEN
        reboot := Serve(c,app);
        (*The host closes after reading the reply. Give the modem time to
          report that close before issuing CIPCLOSE on a reusable link ID.*)
        status := TCPNet.Receive(c,last,1,CloseWait,n);
        status := TCPNet.Close(c,Timeout);
        IF reboot THEN
          IF TCPNet.Status() = TCPNet.OK THEN status := TCPNet.Listen(0,Timeout) END;
          BootSlots.Reboot
        END;
        IF status = TCPNet.Invalid THEN status := TCPNet.Status() END
      END
    END;
    IF TCPNet.Status() = TCPNet.OK THEN status := TCPNet.Listen(0,Timeout) END
  END Window;

END BootUpdate.
