MODULE TelemetryUDPTest;
  IMPORT O := COberon, Main, MainDebug, Out, UART, UDPNet, SysLogRemote;

  CONST PeerPort = 49160; LocalPort = 49161; Timeout = 10000;
  VAR desc: O.TaskDesc; stack: ARRAY 4096 OF BYTE;

  PROCEDURE Run;
  BEGIN
    ASSERT(UDPNet.Init(Timeout) = UDPNet.OK);
    ASSERT(UDPNet.Bind(LocalPort, Timeout) = UDPNet.OK);
    ASSERT(SysLogRemote.Send(SysLogRemote.UDP, "127.0.0.1", PeerPort, Timeout, 1, 4,
      "TelemetryTest", "datagram") = SysLogRemote.OK);
    ASSERT(UDPNet.Close(Timeout) = UDPNet.OK);
    Out.String("TelemetryUDPTest PASS"); Out.Ln; Main.Abort
  END Run;

BEGIN
  Out.Init(UART.PutCh);
  O.InstallLo(O.NewTask(desc, Run, 0, 0), stack); O.Loop
END TelemetryUDPTest.
