MODULE HiChannelTest;
  IMPORT Main, MainDebug, Out, O := COberon, Channels, Timers, UART;
  VAR
    probeDesc, aDesc, bDesc, receiverDesc: O.TaskDesc;
    probeStack, aStack, bStack, receiverStack: ARRAY 256 OF BYTE;
    lowSenderDesc, highSenderDesc, lowReceiverDesc: O.TaskDesc;
    lowSenderStack, highSenderStack, lowReceiverStack: ARRAY 256 OF BYTE;
    direct, crossIn, crossOut: Channels.Channel;
    inputs: ARRAY 2 OF Channels.Channel;
    a, b, receiver, lowSender, highSender, lowReceiver: O.Task;
    progress, waits, aDone, bDone: INTEGER;
    lowSent, highSent, lowReceived: BOOLEAN;

  PROCEDURE A;
  BEGIN
    Channels.SendInt(direct, 11); INC(aDone);
    Channels.SendInt(inputs[0], 22); INC(aDone); O.Stop;
    Channels.SendInt(inputs[0], 44); INC(aDone); O.Stop
  END A;

  PROCEDURE B;
  BEGIN O.Stop; Channels.SendInt(inputs[1], 55); INC(bDone); O.Stop END B;

  PROCEDURE LowSend;
  BEGIN
    ASSERT(receiver.state = O.sleep);
    Channels.SendInt(crossIn, 77); lowSent := TRUE; O.Stop
  END LowSend;

  PROCEDURE HighSend;
  BEGIN Channels.SendInt(crossOut, 88); highSent := TRUE END HighSend;

  PROCEDURE LowReceive;
    VAR value: INTEGER;
  BEGIN
    ASSERT((highSender.state = O.sleep) & ~highSent);
    value := Channels.ReceiveInt(crossOut); ASSERT(value = 88);
    lowReceived := TRUE; O.Stop
  END LowReceive;

  PROCEDURE Probe;
  BEGIN
    REPEAT
      INC(progress);
      IF receiver.state = O.waiting THEN INC(waits) END;
      O.Pause
    UNTIL FALSE
  END Probe;

  PROCEDURE Receive;
    VAR selected: Channels.Channel;
      value, before, start, i: INTEGER;
  BEGIN
    ASSERT(O.CurTask.pri = O.HiPri);
    (*Sender A has suspended, preserving its local data argument.*)
    ASSERT((direct = a) & (a.state = O.sleep) & (aDone = 0));
    value := Channels.ReceiveInt(direct); ASSERT(value = 11);
    selected := Channels.AltReceive(inputs, 50); ASSERT(selected = a);
    ASSERT((aDone = 1) & (a.state = O.sleep));
    value := Channels.ReceiveInt(selected); ASSERT(value = 22);
    O.Pause; ASSERT((aDone = 2) & (a.state = O.sleep));

    (*Both high senders arrive before the high ALT receiver resumes.*)
    O.Wake(a); O.Wake(b);
    selected := Channels.AltReceive(inputs, 50); ASSERT(selected = a);
    ASSERT((inputs[0] = NIL) & (inputs[1] = b));
    value := Channels.ReceiveInt(selected); ASSERT(value = 44);
    selected := Channels.AltReceive(inputs, 50); ASSERT(selected = b);
    value := Channels.ReceiveInt(selected); ASSERT(value = 55);
    O.Pause; ASSERT((aDone = 3) & (bDone = 1));

    (*Timed high ALT allows low work to run, and resumes this same stack.*)
    FOR i := 1 TO 2 DO
      before := progress; start := Timers.Time();
      selected := Channels.AltReceive(inputs, 5); ASSERT(selected = NIL);
      ASSERT((inputs[0] = NIL) & (inputs[1] = NIL));
      ASSERT((progress > before) & (waits > 0));
      ASSERT((Timers.Time() - start >= 5) & (O.CurTask = receiver))
    END;

    (*Cross-priority channels are allowed in both directions, including
      communication that blocks a high task until a low task runs.*)
    O.InstallLo(lowSender, lowSenderStack);
    value := Channels.ReceiveInt(crossIn); ASSERT((value = 77) & lowSent);
    O.InstallHi(highSender, highSenderStack); O.InstallLo(lowReceiver, lowReceiverStack);
    selected := Channels.AltReceive(inputs, 5); ASSERT(selected = NIL);
    ASSERT(highSent & lowReceived);
    ASSERT((crossIn = NIL) & (crossOut = NIL));
    Out.String("HiChannelTest PASS"); Out.Ln; Main.Abort
  END Receive;
BEGIN Out.Init(UART.PutCh);
  Channels.Init(direct); Channels.Init(crossIn); Channels.Init(crossOut);
  Channels.Init(inputs[0]); Channels.Init(inputs[1]);
  progress := 0; waits := 0; aDone := 0; bDone := 0;
  lowSent := FALSE; highSent := FALSE; lowReceived := FALSE;
  a := O.NewTask(aDesc, A, 0, 0); b := O.NewTask(bDesc, B, 0, 0);
  receiver := O.NewTask(receiverDesc, Receive, 0, 0);
  lowSender := O.NewTask(lowSenderDesc, LowSend, 0, 0); highSender := O.NewTask(highSenderDesc, HighSend, 0, 0);
  lowReceiver := O.NewTask(lowReceiverDesc, LowReceive, 0, 0);
  O.InstallHi(a, aStack); O.InstallHi(b, bStack); O.InstallHi(receiver, receiverStack);
  O.InstallLo(O.NewTask(probeDesc, Probe, 0, 0), probeStack); O.Loop
END HiChannelTest.
