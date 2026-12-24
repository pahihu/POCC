MODULE SSHInterop;
  IMPORT Main, MainDebug, O := COberon, Out, UART, FlatDrive, FlatDir, TCPNet, SYSTEM, SDDrive, WatchDog,
         C := SSHCrypto, SSHServer, SSHUART, SSHPasswd;
  VAR
    runDesc: O.TaskDesc;
    stack: ARRAY 2048 OF BYTE;
    public: C.Bytes32;
    credentials: ARRAY 32 OF BYTE;
    port: INTEGER;

  PROCEDURE Provision(text: ARRAY OF CHAR);
    VAR f: FlatDir.File; i, n: INTEGER;
  BEGIN
    FlatDrive.Format(64); ASSERT(FlatDrive.mounted); ASSERT(FlatDrive.res = FlatDrive.OK);
    FlatDir.Init(f); FlatDir.Create(f, "ssh.users"); ASSERT(f.open); ASSERT(FlatDrive.res = FlatDrive.OK);
    i := 0; WHILE text[i] # 0X DO credentials[i] := ORD(text[i]); INC(i) END;
    n := FlatDir.Write(f, credentials, i); ASSERT(n = i);
    FlatDir.Close(f); FlatDrive.Sync;
    ASSERT(SSHPasswd.Match("alice", "secret:pass"));
    ASSERT(~SSHPasswd.Match("Alice", "secret:pass"));
    ASSERT(~SSHPasswd.Match("alice", "secret"))
  END Provision;

  PROCEDURE Run;
    VAR c: TCPNet.Connection; status: INTEGER;
  BEGIN
    WatchDog.Disable; SDDrive.Init; FlatDrive.Mount;
    IF ~FlatDrive.mounted THEN Provision($626F623A6F746865720D0A616C6963653A7365637265743A7061737300$) END;
    ASSERT(SSHUART.HostKey(public)); ASSERT(TCPNet.Init(5000) = TCPNet.OK);
    ASSERT(TCPNet.Open("localhost", port, 10000, c) = TCPNet.OK);
    SSHServer.Serve(c, public, SSHUART.Random, SSHUART.Sign, SSHPasswd.Match);
    Out.Init(UART.PutCh);
    Out.String("SSH result "); Out.Int(SSHServer.result, 0); Out.Ln;
    status := TCPNet.Close(c, 5000); ASSERT(status = TCPNet.OK);
    Main.Abort
  END Run;
BEGIN
  SYSTEM.GET(-60, port);
  O.InstallLo(O.NewTask(runDesc, Run, 0, 0), stack); O.Loop
END SSHInterop.
