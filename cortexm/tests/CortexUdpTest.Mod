MODULE CortexUdpTest;
  IMPORT Main, MainDebug, O := COberon, UDPNet, Out, Timers;

  CONST PeerPort = 49160; LocalPort = 49161; Timeout = 60000;
  VAR desc: O.TaskDesc; stack: ARRAY 1536 * O.StackScale OF BYTE;

  PROCEDURE Run;
    VAR payload: ARRAY 4 OF BYTE; sender: UDPNet.Host; rawHost: ARRAY 9 OF CHAR;
      port, length, status, start, i: INTEGER;
  BEGIN
    ASSERT(UDPNet.Init(Timeout) = UDPNet.OK);
    ASSERT(UDPNet.Bind(LocalPort, Timeout) = UDPNet.OK);
    payload[0] := 17; payload[1] := 0; payload[2] := 255; payload[3] := 42;
    sender := "127.0.0.1";
    FOR i := 0 TO LEN(rawHost)-1 DO rawHost[i] := sender[i] END;
    ASSERT(UDPNet.SendTo(rawHost, PeerPort, payload, LEN(payload), Timeout) = UDPNet.Invalid);
    ASSERT(UDPNet.SendTo("127.0.0.1", PeerPort, payload, LEN(payload), Timeout) = UDPNet.OK);
    start := Timers.Time();
    REPEAT
      status := UDPNet.ReceiveFrom(payload, sender, port, length);
      IF status = UDPNet.WouldBlock THEN O.Delay(1) END
    UNTIL (status # UDPNet.WouldBlock) OR (Timers.Time() - start >= Timeout);
    ASSERT(status = UDPNet.OK);
    ASSERT((sender = "127.0.0.1") & (port = PeerPort) & (length = 4));
    ASSERT((payload[0] = 42) & (payload[1] = 255) & (payload[2] = 0) & (payload[3] = 17));
    ASSERT(UDPNet.Close(Timeout) = UDPNet.OK);
    Out.String("CortexUdpTest PASS"); Out.Ln; Main.Abort
  END Run;

BEGIN O.InstallLo(O.NewTask(desc, Run, 0, 0), stack); O.Loop
END CortexUdpTest.
