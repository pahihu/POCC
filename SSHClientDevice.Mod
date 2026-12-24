MODULE SSHClientDevice;
  IMPORT Main, MainDebug, O := COberon, TCPNet, C := SSHCrypto, SSHClient,
         Provider := SSHClientUART, Input, Out;
  CONST
    (*Empty SSID uses the modem's existing Wi-Fi association.*)
    SSID = ""; WiFiPassword = "";
  VAR
    task: O.TaskDesc;
    stack: ARRAY 3072 * O.StackScale OF BYTE;
    host: ARRAY 201 OF CHAR;
    user: ARRAY 65 OF CHAR;
    password: ARRAY 129 OF CHAR;
    public: C.Bytes32;

  PROCEDURE Run;
    VAR port, status, i: INTEGER;
  BEGIN
    status := SSHClient.Invalid;
    IF Provider.Config(host, user, password, port, public) THEN
      Input.Init(Provider.GetCh, Provider.Available); Out.Init(Provider.PutCh);
      status := TCPNet.Init(5000);
      IF (status = TCPNet.OK) & (SSID # "") THEN
        status := TCPNet.Join(SSID, WiFiPassword, 15000)
      END;
      IF status = TCPNet.OK THEN
        status := SSHClient.Run(host, port, user, password, public, Provider.Random, Provider.Verify)
      ELSE status := SSHClient.NetworkError
      END
    END;
    FOR i := 0 TO LEN(password)-1 DO password[i] := 0X END;
    Provider.Finish(status);
    REPEAT O.Delay(1000) UNTIL FALSE
  END Run;
BEGIN
  O.InstallLo(O.NewTask(task, Run, 0, 0), stack); O.Loop
END SSHClientDevice.
