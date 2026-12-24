MODULE TCPNetQueueTest;
  IMPORT Main, MainDebug, Out, O := COberon, TCPNet, TCPUART;
  VAR done: INTEGER;

  PROCEDURE Join;
  BEGIN
    ASSERT(TCPNet.Join("test", "pass", 200) = TCPNet.Timeout);
    INC(done); O.Stop
  END Join;

  PROCEDURE Check;
    VAR i: INTEGER;
  BEGIN
    ASSERT(TCPNet.Init(100) = TCPNet.OK);
    TCPUART.Configure(FALSE, TRUE, FALSE);
    FOR i := 0 TO TCPNet.MaxRequests - 1 DO
      O.InstallLo(O.NewTask(Join, 0, i))
    END;
    O.Delay(0);
    ASSERT(TCPNet.Join("test", "pass", 100) = TCPNet.Busy);
    O.Delay(220); ASSERT(done = TCPNet.MaxRequests);
    TCPUART.Reset; ASSERT(TCPNet.Recover(100) = TCPNet.OK);
    Out.String("TCPNetQueueTest PASS"); Out.Ln; Main.Abort
  END Check;
BEGIN done := 0; O.InstallLo(O.NewTask(Check, 0, 0)); O.Loop
END TCPNetQueueTest.
