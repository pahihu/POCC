MODULE TFTPServerDevice;
  IMPORT Main, MainDebug, O := COberon, UART, Out, UDPNet, TFTPServer,
    D := FlatDrive, F := FlatDir;

  CONST Port = TFTPServer.Port; Timeout = TFTPServer.DefaultTimeout;
    SSID = ""; WiFiPassword = ""; AllowUploads = TRUE; Prefix = "tftp.";

  VAR task: O.TaskDesc; stack: ARRAY 3072 * O.StackScale OF BYTE;
    file: F.File; localName: F.Name;
    handler: TFTPServer.Handler;

  PROCEDURE PublicName(name: ARRAY OF CHAR): BOOLEAN;
    VAR i, at: INTEGER; ch: CHAR; ok: BOOLEAN;
  BEGIN
    localName := Prefix; at := 0; i := 0;
    WHILE localName[at] # 0X DO INC(at) END;
    ok := (LEN(name) > 0) & (name[0] # 0X) & (name # ".") & (name # "..");
    WHILE ok & (i < LEN(name)) & (name[i] # 0X) DO
      ch := name[i];
      ok := (at < LEN(localName)-1) &
           ((("a" <= ch) & (ch <= "z")) OR (("A" <= ch) & (ch <= "Z")) OR
            (("0" <= ch) & (ch <= "9")) OR (ch = ".") OR (ch = "_") OR (ch = "-"));
      IF ok THEN localName[at] := ch; INC(at); INC(i) END
    END;
    localName[at] := 0X
    RETURN ok & (i < LEN(name))
  END PublicName;

  PROCEDURE OpenFile(name: ARRAY OF CHAR; upload: BOOLEAN): INTEGER;
    VAR result: INTEGER;
  BEGIN
    result := TFTPServer.Access;
    IF ~file.open & PublicName(name) & (~upload OR AllowUploads) THEN
      IF upload THEN F.Create(file, localName)
      ELSE F.OpenExact(file, localName)
      END;
      IF D.res = D.OK THEN result := TFTPServer.OK
      ELSIF D.res = D.NotFound THEN result := TFTPServer.NotFound
      ELSIF D.res = D.Exists THEN result := TFTPServer.Exists
      ELSIF D.res = D.NoSpace THEN result := TFTPServer.DiskFull
      END
    END
    RETURN result
  END OpenFile;

  PROCEDURE Load(VAR data: ARRAY OF BYTE): INTEGER;
    VAR length: INTEGER;
  BEGIN
    length := F.Read(file, data, LEN(data));
    IF (D.res # D.OK) & (D.res # D.EndOfFile) THEN length := -1 END
    RETURN length
  END Load;

  PROCEDURE Store(data: ARRAY OF BYTE; length: INTEGER): BOOLEAN;
    VAR written: INTEGER;
  BEGIN
    written := F.Write(file, data, length);
    IF (written = length) & (D.res = D.OK) & (length < TFTPServer.BlockSize) THEN
      (*Make the finished upload durable before acknowledging its final block.*)
      F.Close(file)
    END
    RETURN (written = length) & (D.res = D.OK)
  END Store;

  PROCEDURE FinishFile(upload: BOOLEAN; result: INTEGER);
    VAR status: INTEGER;
  BEGIN
    status := D.OK;
    IF file.open THEN F.Close(file); status := D.res END;
    IF upload & (result # TFTPServer.OK) & ~file.open THEN
      O.Pause; F.DeleteExact(localName, O.Pause);
      IF D.res = D.OK THEN D.Sync END;
      status := D.res
    END;
    IF status # D.OK THEN Out.String("TFTP file error "); Out.Int(status, 0); Out.Ln END
  END FinishFile;

  PROCEDURE Run;
    VAR status: INTEGER;
  BEGIN
    D.Mount;
    IF D.res = D.OK THEN
      status := UDPNet.Init(Timeout);
      IF (status = UDPNet.OK) & (SSID # "") THEN
        status := UDPNet.Join(SSID, WiFiPassword, 20000)
      END;
      IF status = UDPNet.OK THEN
        Out.String("TFTP server starting"); Out.Ln;
        status := TFTPServer.Run(Port, Timeout, handler)
      END;
      Out.String("TFTP server UDP error "); Out.Int(status, 0); Out.Ln
    ELSE Out.String("TFTP mount error "); Out.Int(D.res, 0); Out.Ln
    END;
    REPEAT O.Stop UNTIL FALSE
  END Run;

BEGIN
  Out.Init(UART.PutCh); F.Init(file);
  handler.open := OpenFile; handler.finish := FinishFile; handler.source := Load;
  IF AllowUploads THEN handler.sink := Store ELSE handler.sink := NIL END;
  O.InstallLo(O.NewTask(task, Run, 0, 0), stack); O.Loop
END TFTPServerDevice.
