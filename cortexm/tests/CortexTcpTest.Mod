MODULE CortexTcpTest;
  IMPORT Main, MainDebug, O := COberon, TCPNet, Out;

  CONST PeerPort = 49160; ListenerPort = 49161; Timeout = 60000;
  VAR desc: O.TaskDesc; stack: ARRAY 1536 * O.StackScale OF BYTE;

  PROCEDURE Check(c: TCPNet.Connection);
    VAR n, sent: INTEGER; payload: ARRAY 6 OF BYTE;
  BEGIN
    ASSERT(TCPNet.Receive(c, payload, LEN(payload), Timeout, n) = TCPNet.OK);
    ASSERT((n = 6) & (payload[0] = ORD("h")) & (payload[5] = 0));
    ASSERT(TCPNet.Send(c, payload, n, Timeout, sent) = TCPNet.OK);
    ASSERT(sent = 6);
    ASSERT(TCPNet.Close(c, Timeout) = TCPNet.OK)
  END Check;

  PROCEDURE Run;
    VAR c: TCPNet.Connection;
  BEGIN
    ASSERT(TCPNet.Init(Timeout) = TCPNet.OK);
    ASSERT(TCPNet.Open("127.0.0.1", PeerPort, Timeout, c) = TCPNet.OK);
    Check(c);
    ASSERT(TCPNet.Listen(ListenerPort, Timeout) = TCPNet.OK);
    ASSERT(TCPNet.Accept(Timeout, c) = TCPNet.OK);
    Check(c);
    Out.String("CortexTcpTest PASS"); Out.Ln; Main.Abort
  END Run;

BEGIN O.InstallLo(O.NewTask(desc, Run, 0, 0), stack); O.Loop
END CortexTcpTest.
