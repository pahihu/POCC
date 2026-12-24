MODULE SSHDevice;
  (*Standalone entry point. Provision ssh.users on a mounted FlatDrive first.*)
  IMPORT Main, MainDebug, O := COberon, FlatDrive, TCPNet, C := SSHCrypto,
         SSHServer, SSHUART, SSHPasswd;
  CONST Port = 2222;
    (*Empty SSID uses the modem's existing Wi-Fi association.*)
    SSID = ""; WiFiPassword = "";
  VAR
    runDesc: O.TaskDesc;
    stack: ARRAY 2048 * O.StackScale OF BYTE;
    public: C.Bytes32;

  PROCEDURE Run;
    VAR connection: TCPNet.Connection; status: INTEGER; hasKey: BOOLEAN;
  BEGIN
    FlatDrive.Mount; IF ~FlatDrive.mounted THEN Main.Abort END;
    hasKey := SSHUART.HostKey(public); IF ~hasKey THEN Main.Abort END;
    status := TCPNet.Init(5000); IF status # TCPNet.OK THEN Main.Abort END;
    IF SSID # "" THEN
      status := TCPNet.Join(SSID, WiFiPassword, 15000);
      IF status # TCPNet.OK THEN Main.Abort END
    END;
    status := TCPNet.Listen(Port, 5000); IF status # TCPNet.OK THEN Main.Abort END;
    REPEAT
      status := TCPNet.Accept(0, connection);
      IF status = TCPNet.OK THEN
        SSHServer.Serve(connection, public, SSHUART.Random, SSHUART.Sign, SSHPasswd.Match);
        status := TCPNet.Close(connection, 5000);
        IF status = TCPNet.Invalid THEN status := TCPNet.Status() END
      END
    UNTIL status # TCPNet.OK;
    Main.Abort
  END Run;
BEGIN
  O.InstallLo(O.NewTask(runDesc, Run, 0, 0), stack); O.Loop
END SSHDevice.
