MODULE TFTPDevice;
  IMPORT Main, MainDebug, O := COberon, UART, Out, UDPNet, TFTPClient,
    D := FlatDrive, F := FlatDir;

  CONST Host = "192.168.1.10"; Port = TFTPClient.ServerPort;
    RemoteName = "transfer.bin"; LocalName = "transfer.bin"; Upload = FALSE;
    SSID = ""; WiFiPassword = ""; Timeout = TFTPClient.DefaultTimeout;

  VAR task: O.TaskDesc; stack: ARRAY 3072 * O.StackScale OF BYTE;
    file: F.File; fileStatus: INTEGER;

  PROCEDURE Store(data: ARRAY OF BYTE; length: INTEGER): BOOLEAN;
    VAR written: INTEGER;
  BEGIN
    written := F.Write(file, data, length); fileStatus := D.res;
    IF (written = length) & (fileStatus = D.OK) & (length < TFTPClient.BlockSize) THEN
      (*Flush the completed file before accepting the server's final block.*)
      F.Close(file); fileStatus := D.res
    END
    RETURN (fileStatus = D.OK) & (written = length)
  END Store;

  PROCEDURE Load(VAR data: ARRAY OF BYTE): INTEGER;
    VAR length: INTEGER;
  BEGIN
    length := F.Read(file, data, LEN(data)); fileStatus := D.res;
    IF fileStatus = D.EndOfFile THEN fileStatus := D.OK END;
    IF fileStatus # D.OK THEN length := -1 END
    RETURN length
  END Load;

  PROCEDURE Transfer(): INTEGER;
    VAR result: INTEGER;
  BEGIN
    F.Init(file);
    IF Upload THEN F.OpenExact(file, LocalName)
    ELSE F.Create(file, LocalName)
    END;
    fileStatus := D.res; result := TFTPClient.LocalIO;
    IF fileStatus = D.OK THEN
      IF Upload THEN result := TFTPClient.Put(Host, Port, RemoteName, Timeout, Load)
      ELSE result := TFTPClient.Get(Host, Port, RemoteName, Timeout, Store)
      END;
      IF file.open THEN
        F.Close(file);
        IF (fileStatus = D.OK) & (D.res # D.OK) THEN fileStatus := D.res END;
        IF (result = TFTPClient.OK) & (fileStatus # D.OK) THEN result := TFTPClient.LocalIO END
      END;
      IF ~Upload & (result # TFTPClient.OK) & ~file.open THEN
        O.Pause; F.DeleteExact(LocalName, O.Pause);
        IF D.res = D.OK THEN D.Sync END;
        IF D.res # D.OK THEN Out.String("TFTP partial file cleanup failed"); Out.Ln END
      END
    END
    RETURN result
  END Transfer;

  PROCEDURE Run;
    VAR net, result: INTEGER;
  BEGIN
    D.Mount;
    IF D.res = D.OK THEN
      net := UDPNet.Init(Timeout);
      IF (net = UDPNet.OK) & (SSID # "") THEN
        net := UDPNet.Join(SSID, WiFiPassword, 20000)
      END;
      IF net = UDPNet.OK THEN
        result := Transfer();
        IF result = TFTPClient.OK THEN Out.String("TFTP PASS")
        ELSE
          Out.String("TFTP error "); Out.Int(result, 0);
          IF result = TFTPClient.RemoteError THEN
            Out.String(" server "); Out.Int(TFTPClient.remoteCode, 0);
            Out.Char(" "); Out.String(TFTPClient.remoteMessage)
          ELSIF result = TFTPClient.Network THEN
            Out.String(" UDP "); Out.Int(TFTPClient.networkResult, 0)
          ELSIF result = TFTPClient.LocalIO THEN
            Out.String(" file "); Out.Int(fileStatus, 0)
          END
        END
      ELSE Out.String("TFTP network setup error "); Out.Int(net, 0)
      END
    ELSE Out.String("TFTP mount error "); Out.Int(D.res, 0)
    END;
    Out.Ln;
    REPEAT O.Stop UNTIL FALSE
  END Run;

BEGIN
  Out.Init(UART.PutCh); O.InstallLo(O.NewTask(task, Run, 0, 0), stack); O.Loop
END TFTPDevice.
