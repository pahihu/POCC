MODULE SNTPDevice;
  IMPORT Main, MainDebug, O := COberon, UART, Out, UDPNet, SNTPClient, DateTime;

  CONST
    Host = "192.168.1.10"; Port = SNTPClient.ServerPort; LocalPort = 49123;
    SSID = ""; WiFiPassword = ""; Timeout = SNTPClient.DefaultTimeout;

  VAR task: O.TaskDesc; stack: ARRAY 1024 * O.StackScale OF BYTE;

  PROCEDURE Run;
    VAR net, result: INTEGER; stamp: ARRAY DateTime.ISOSize OF CHAR;
  BEGIN
    net := UDPNet.Init(Timeout);
    IF (net = UDPNet.OK) & (SSID # "") THEN
      net := UDPNet.Join(SSID, WiFiPassword, 20000)
    END;
    IF net = UDPNet.OK THEN net := UDPNet.Bind(LocalPort, Timeout) END;
    IF net = UDPNet.OK THEN
      result := SNTPClient.Sync(Host, Port, Timeout);
      IF result = SNTPClient.OK THEN
        DateTime.Now(stamp); Out.String(stamp)
      ELSE
        Out.String("SNTP error "); Out.Int(result, 0);
        IF result = SNTPClient.Network THEN
          Out.String(" UDP "); Out.Int(SNTPClient.networkResult, 0)
        END
      END;
      net := UDPNet.Close(Timeout)
    ELSE Out.String("SNTP network setup error "); Out.Int(net, 0)
    END;
    Out.Ln;
    REPEAT O.Stop UNTIL FALSE
  END Run;

BEGIN
  Out.Init(UART.PutCh); O.InstallLo(O.NewTask(task, Run, 0, 0), stack); O.Loop
END SNTPDevice.
