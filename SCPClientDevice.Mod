MODULE SCPClientDevice;
  IMPORT Main, MainDebug, O := COberon, TCPNet, C := SSHCrypto, SSHClient,
         Provider := SSHClientUART, WatchDog, D := FlatDrive, FlatDir, SCP := SSHClientSCP;
  CONST
    (*Empty SSID uses the modem's existing Wi-Fi association.*)
    SSID = ""; WiFiPassword = "";
  VAR
    task: O.TaskDesc;
    stack: ARRAY 3072 * O.StackScale OF BYTE;
    login: SSHClient.Login;
    local: FlatDir.Name;
    remote: ARRAY SCP.RemotePathMax+1 OF CHAR;

  PROCEDURE Setup(): BOOLEAN;
    VAR host: ARRAY 201 OF CHAR; user: ARRAY 65 OF CHAR; password: ARRAY 129 OF CHAR;
      public: C.Bytes32; port: INTEGER; valid: BOOLEAN;
  BEGIN
    valid := Provider.Config(host, user, password, port, public) &
             SSHClient.SetLogin(login, host, port, user, password, public);
    CLEAR(password)
    RETURN valid
  END Setup;

  PROCEDURE Run;
    VAR status: INTEGER; upload: BOOLEAN;
  BEGIN
    status := SSHClient.Invalid;
    IF Setup() & Provider.CopyConfig(upload, local, remote) THEN
      D.Mount;
      IF D.res # D.OK THEN status := SCP.FileError
      ELSE
        status := TCPNet.Init(5000);
        IF (status = TCPNet.OK) & (SSID # "") THEN
          status := TCPNet.Join(SSID, WiFiPassword, 15000)
        END;
        IF status = TCPNet.OK THEN
          status := SCP.Copy(login, Provider.Random, Provider.Verify, upload, local, remote)
        ELSE status := SSHClient.NetworkError
        END
      END
    END;
    SSHClient.ClearLogin(login);
    Provider.Finish(status);
    REPEAT O.Delay(1000) UNTIL FALSE
  END Run;
BEGIN
  WatchDog.SetTimeout(1000);
  O.InstallLo(O.NewTask(task, Run, 0, 0), stack); O.Loop
END SCPClientDevice.
