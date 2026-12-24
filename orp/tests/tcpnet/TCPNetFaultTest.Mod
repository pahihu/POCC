MODULE TCPNetFaultTest;
  IMPORT Main, MainDebug, Out, O := COberon, TCPNet, TCPUART, UART;
  VAR
    checkDesc, receiverDesc: O.TaskDesc;
    checkStack: ARRAY 576 OF BYTE; receiverStack: ARRAY 256 OF BYTE;
    c: TCPNet.Connection;
    buffer: ARRAY 8 OF BYTE;
    receiver: O.Task;
    done: BOOLEAN;

  PROCEDURE Read;
    VAR n: INTEGER;
  BEGIN ASSERT(TCPNet.Receive(c, buffer, 8, 0, n) = TCPNet.Timeout);
    ASSERT(n = 0); done := TRUE; O.Stop
  END Read;

  PROCEDURE Check;
    VAR n, before: INTEGER;
  BEGIN
    ASSERT(TCPNet.Init(200) = TCPNet.OK);
    ASSERT(TCPNet.Open("localhost", 80, 200, c) = TCPNet.OK);
    O.InstallLo(receiver, receiverStack); O.Delay(0);
    TCPUART.Configure(FALSE, TRUE, FALSE); buffer[0] := 0;
    ASSERT(TCPNet.Send(c, buffer, 1, 10, n) = TCPNet.Timeout);
    ASSERT((n = 0) & (TCPNet.Status() = TCPNet.Timeout));
    O.Delay(0); ASSERT(done);
    before := TCPUART.Commands;
    ASSERT(TCPNet.Send(c, buffer, 1, 100, n) = TCPNet.Timeout);
    ASSERT(TCPUART.Commands = before);
    TCPUART.Reset; (*models an EXTERNAL hardware reset, not AT+RST*)
    ASSERT(TCPNet.Recover(200) = TCPNet.OK);
    ASSERT(TCPNet.Send(c, buffer, 1, 10, n) = TCPNet.Invalid);
    ASSERT(TCPNet.Open("localhost", 80, 200, c) = TCPNet.OK);
    TCPUART.Configure(TRUE, FALSE, FALSE);
    ASSERT(TCPNet.Close(c, 5) = TCPNet.Timeout);
    TCPUART.Reset; ASSERT(TCPNet.Recover(200) = TCPNet.OK);
    TCPUART.Text("+IPD,9,2:"); O.Delay(3);
    ASSERT(TCPNet.Status() = TCPNet.Protocol);
    TCPUART.Reset; ASSERT(TCPNet.Recover(200) = TCPNet.OK);
    TCPUART.Text("WIFI DISCONNECT"); TCPUART.Feed(13); TCPUART.Feed(10); O.Delay(3);
    ASSERT(TCPNet.Status() = TCPNet.Disconnected);
    Out.String("TCPNetFaultTest PASS"); Out.Ln; Main.Abort
  END Check;
BEGIN Out.Init(UART.PutCh); done := FALSE; receiver := O.NewTask(receiverDesc, Read, 0, 0);
  O.InstallLo(O.NewTask(checkDesc, Check, 0, 0), checkStack); O.Loop
END TCPNetFaultTest.
