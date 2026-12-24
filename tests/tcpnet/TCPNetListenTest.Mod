MODULE TCPNetListenTest;
  IMPORT Main, MainDebug, Out, O := COberon, TCPNet, TCPUART, UART;
  VAR
    injectDesc, secondInjectDesc, bufferedInjectDesc, collisionDesc, checkDesc: O.TaskDesc;
    injectStack, secondInjectStack, bufferedInjectStack, collisionStack: ARRAY 256 OF BYTE; checkStack: ARRAY 576 OF BYTE;
    c, next: TCPNet.Connection;
    buffer: ARRAY 8 OF BYTE;
    ring: ARRAY 2048 OF BYTE;
    burst: ARRAY 700 OF BYTE;
    mode, beforeCollision: INTEGER; done: BOOLEAN;

  PROCEDURE Inject;
    VAR other: TCPNet.Connection; i: INTEGER;
  BEGIN
    IF mode < 2 THEN ASSERT(TCPNet.Accept(1, other) = TCPNet.Busy) END;
    IF mode = 0 THEN
      TCPUART.Text($312C434F4E4E4543540D0A00$); (* 1,CONNECT *)
      TCPUART.Text("+IPD,1,3:"); TCPUART.Feed(0); TCPUART.Feed(255); TCPUART.Feed(10)
    ELSIF mode = 1 THEN TCPUART.Text($72656164790D0A00$) (* ready *)
    ELSE
      TCPUART.Text($312C434F4E4E4543540D0A312C434C4F5345440D0A00$);
      TCPUART.Text($322C434F4E4E4543540D0A00$);
      TCPUART.Text("+IPD,2,700:");
      FOR i := 0 TO 699 DO TCPUART.Feed(i MOD 256) END;
      O.Delay(30)
    END;
    done := TRUE; O.Stop
  END Inject;

  PROCEDURE Collide;
  BEGIN
    WHILE TCPUART.Commands = beforeCollision DO O.Delay(1) END;
    TCPUART.Text($302C434F4E4E4543540D0A4552524F520D0A00$); (*0,CONNECT then ERROR*)
    TCPUART.Text("+IPD,0,1:X");
    TCPUART.Configure(FALSE, FALSE, FALSE);
    O.Stop
  END Collide;

  PROCEDURE Check;
    VAR n, before, i: INTEGER;
  BEGIN
    ASSERT(TCPNet.Accept(2, c) = TCPNet.NotReady);
    ASSERT(TCPNet.Init(200) = TCPNet.OK);
    ASSERT(TCPNet.Listen(-1, 200) = TCPNet.Invalid);
    TCPUART.Configure(FALSE, FALSE, TRUE);
    ASSERT(TCPNet.Listen(2222, 200) = TCPNet.ATError);
    before := TCPUART.Commands;
    ASSERT(TCPNet.Listen(2222, 200) = TCPNet.OK);
    ASSERT((TCPUART.LastCommand = "AT+CIPSERVER=1,2222") & (TCPUART.Commands = before + 2));
    ASSERT(TCPNet.Open("localhost", 80, 200, c) = TCPNet.Busy);
    ASSERT(TCPNet.Accept(4, c) = TCPNet.Timeout);
    O.InstallLo(O.NewTask(injectDesc, Inject, 0, 0), injectStack);
    ASSERT(TCPNet.Accept(0, c) = TCPNet.OK);
    ASSERT(done);
    ASSERT(TCPNet.AttachReceiveBuffer(c, ring) = TCPNet.OK);
    ASSERT(TCPNet.Receive(c, buffer, 8, 100, n) = TCPNet.OK);
    ASSERT((n = 3) & (buffer[0] = 0) & (buffer[1] = 255) & (buffer[2] = 10));
    TCPUART.Text("+IPD,1,700:");
    FOR i := 0 TO 699 DO TCPUART.Feed(i MOD 256) END;
    O.Delay(30);
    ASSERT(TCPNet.Receive(c, burst, 700, 100, n) = TCPNet.OK); ASSERT(n = 700);
    FOR i := 0 TO 699 DO ASSERT(burst[i] = i MOD 256) END;
    ASSERT(TCPNet.Listen(0, 200) = TCPNet.Busy);
    ASSERT(TCPNet.Send(c, buffer, 3, 200, n) = TCPNet.OK); ASSERT(n = 3);
    TCPUART.Text($312C434C4F5345440D0A312C434F4E4E4543540D0A00$);
    ASSERT(TCPNet.Accept(100, next) = TCPNet.OK); ASSERT(next # c);
    ASSERT(TCPNet.Close(c, 200) = TCPNet.Invalid);
    ASSERT(TCPNet.AttachReceiveBuffer(next, ring) = TCPNet.OK);
    ASSERT(TCPNet.Close(next, 200) = TCPNet.OK);
    ASSERT(TCPNet.Listen(0, 200) = TCPNet.OK);
    ASSERT(TCPUART.LastCommand = "AT+CIPSERVER=0,1");
    ASSERT(TCPNet.Open("localhost", 80, 200, c) = TCPNet.OK);
    ASSERT(TCPNet.Listen(2222, 200) = TCPNet.Busy);
    ASSERT(TCPNet.Close(c, 200) = TCPNet.OK);
    ASSERT(TCPNet.Listen(2222, 200) = TCPNet.OK);
    mode := 1; done := FALSE; O.InstallLo(O.NewTask(secondInjectDesc, Inject, 0, 0), secondInjectStack);
    ASSERT(TCPNet.Accept(0, c) = TCPNet.Disconnected);
    ASSERT(done & (c = 0));
    TCPUART.Reset;
    ASSERT(TCPNet.Recover(200) = TCPNet.OK);
    ASSERT(TCPNet.Accept(2, c) = TCPNet.NotReady);
    ASSERT(TCPNet.ListenBuffered(8080, 200, ring) = TCPNet.OK);
    mode := 2; done := FALSE;
    O.InstallLo(O.NewTask(bufferedInjectDesc, Inject, 0, 0), bufferedInjectStack);
    O.Delay(60); ASSERT(done);
    ASSERT(TCPNet.Accept(100, c) = TCPNet.OK);
    ASSERT(TCPNet.AttachReceiveBuffer(c, ring) = TCPNet.OK);
    ASSERT(TCPNet.Receive(c, burst, 700, 100, n) = TCPNet.OK); ASSERT(n = 700);
    FOR i := 0 TO 699 DO ASSERT(burst[i] = i MOD 256) END;
    ASSERT(TCPNet.Close(c, 200) = TCPNet.OK);
    ASSERT(TCPNet.Listen(0, 200) = TCPNet.OK);
    ASSERT(TCPNet.ListenBuffered(8080, 200, ring) = TCPNet.OK);
    TCPUART.Configure(FALSE, TRUE, FALSE);
    beforeCollision := TCPUART.Commands;
    O.InstallLo(O.NewTask(collisionDesc, Collide, 0, 0), collisionStack);
    ASSERT(TCPNet.OpenRelay("localhost", 80, 200, c) = TCPNet.Busy);
    ASSERT(c = 0);
    ASSERT(TCPNet.Accept(200, c) = TCPNet.OK);
    ASSERT(TCPNet.Receive(c, buffer, LEN(buffer), 200, n) = TCPNet.OK);
    ASSERT((n = 1) & (buffer[0] = ORD("X")));
    ASSERT(TCPNet.Close(c, 200) = TCPNet.OK);
    ASSERT(TCPNet.Listen(0, 200) = TCPNet.OK);
    Out.String("TCPNetListenTest PASS"); Out.Ln; Main.Abort
  END Check;
BEGIN
  Out.Init(UART.PutCh); mode := 0; done := FALSE;
  O.InstallLo(O.NewTask(checkDesc, Check, 0, 0), checkStack); O.Loop
END TCPNetListenTest.
