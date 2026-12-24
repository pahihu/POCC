MODULE AltTimeoutTest;
  IMPORT TestSupport, Main, MainDebug, Out, Timers, O := COberon, Channels, UART;
  VAR
    probeDesc, senderDesc, senderBDesc, anchorADesc: O.TaskDesc;
    probeStack, senderStack, senderBStack, anchorAStack: ARRAY 256 OF BYTE;
    anchorBDesc, checkerDesc: O.TaskDesc;
    anchorBStack, checkerStack: ARRAY 256 OF BYTE;
    inputs: ARRAY 2 OF Channels.Channel;
    sender, senderB, checker, anchorA, anchorB: O.Task;
    selected: Channels.Channel;
    delay, data, mode, deadlineA, deadlineB, firedA, firedB: INTEGER;
    sawWaiting, sawExpiredReady: BOOLEAN;

  PROCEDURE Sender;
  BEGIN
    REPEAT
      O.Stop;
      IF mode = 1 THEN
        (*Keep Idle from processing expiry until this task yields. Its Pause
          queues it ahead of the receiver that Idle then makes runnable.*)
        REPEAT UNTIL Timers.Time() >= checker.nextTime;
        O.Pause;
        ASSERT((checker.state = O.idle) & (checker.adr = -1));
        sawExpiredReady := TRUE
      ELSIF delay > 0 THEN O.Delay(delay)
      END;
      Channels.SendInt(inputs[0], data)
    UNTIL FALSE
  END Sender;

  PROCEDURE SenderB;
  BEGIN REPEAT O.Stop; Channels.SendInt(inputs[1], 99) UNTIL FALSE END SenderB;

  PROCEDURE AnchorA;
  BEGIN
    REPEAT O.Stop; O.After(deadlineA); INC(firedA) UNTIL FALSE
  END AnchorA;

  PROCEDURE AnchorB;
  BEGIN
    REPEAT O.Stop; O.After(deadlineB); INC(firedB) UNTIL FALSE
  END AnchorB;

  PROCEDURE Probe;
  BEGIN
    REPEAT
      IF (checker.state = O.waiting) & (checker.adr = -1) THEN sawWaiting := TRUE END;
      O.Pause
    UNTIL FALSE
  END Probe;

  PROCEDURE Check;
    VAR t, value, i: INTEGER;
  BEGIN
    (*A positive timeout puts the task in WaitQ and cleans every registration.*)
    FOR i := 1 TO 3 DO
      t := Timers.Time(); selected := Channels.AltReceive(inputs, 5);
      ASSERT(selected = NIL); ASSERT(Timers.Time() - t >= 5);
      ASSERT(checker.adr = -1);
      ASSERT((inputs[0] = NIL) & (inputs[1] = NIL))
    END;
    ASSERT(sawWaiting);

    (*An immediately-ready sender after a timeout must not inherit timeout status.*)
    mode := 0; delay := 0; data := 11; O.Wake(sender); TestSupport.Yield;
    selected := Channels.AltReceive(inputs, 10); ASSERT(selected = sender);
    value := Channels.ReceiveInt(selected); ASSERT(value = 11); TestSupport.Yield;

    (*Wake removes a receiver at the head of WaitQ before its deadline.*)
    delay := 3; data := 22; O.Wake(sender);
    t := Timers.Time(); selected := Channels.AltReceive(inputs, 30);
    ASSERT(selected = sender); ASSERT(Timers.Time() - t < 30);
    value := Channels.ReceiveInt(selected); ASSERT(value = 22);
    t := Timers.Time(); O.Delay(35); ASSERT(Timers.Time() - t >= 35);

    (*Place the receiver between two timer waiters, then behind both of them.*)
    FOR i := 1 TO 2 DO
      t := Timers.Time(); deadlineA := t + 20;
      IF i = 1 THEN deadlineB := t + 60 ELSE deadlineB := t + 30 END;
      O.Wake(anchorA); O.Wake(anchorB); TestSupport.Yield;
      ASSERT((anchorA.state = O.waiting) & (anchorB.state = O.waiting));
      delay := 3; data := 100 + i; O.Wake(sender);
      selected := Channels.AltReceive(inputs, 40); ASSERT(selected = sender);
      ASSERT((anchorA.state = O.waiting) & (anchorB.state = O.waiting));
      value := Channels.ReceiveInt(selected); ASSERT(value = 100 + i);
      t := Timers.Time(); O.Delay(60); ASSERT(Timers.Time() - t >= 60);
      ASSERT((firedA = i) & (firedB = i))
    END;

    (*Timer expiry can queue the receiver before the sender runs. Arrival
      before receiver resumption changes AltWait and must still return data.*)
    mode := 1; delay := 0; data := 77; O.Wake(sender);
    selected := Channels.AltReceive(inputs, 5); ASSERT(selected = sender);
    ASSERT(sawExpiredReady);
    value := Channels.ReceiveInt(selected); ASSERT(value = 77);
    ASSERT((inputs[0] = NIL) & (inputs[1] = NIL));
    t := Timers.Time(); O.Delay(10); ASSERT(Timers.Time() - t >= 10);
    (*Two senders can arrive after a timed ALT is removed from WaitQ.*)
    mode := 0; delay := 0; data := 88; O.Wake(sender); O.Wake(senderB);
    selected := Channels.AltReceive(inputs, 20); ASSERT(selected = sender);
    ASSERT(inputs[1] = senderB);
    value := Channels.ReceiveInt(selected); ASSERT(value = 88);
    selected := Channels.AltReceive(inputs, 20); ASSERT(selected = senderB);
    value := Channels.ReceiveInt(selected); ASSERT(value = 99);
    ASSERT((inputs[0] = NIL) & (inputs[1] = NIL));
    t := Timers.Time(); O.Delay(25); ASSERT(Timers.Time() - t >= 25);
    Out.String("AltTimeoutTest PASS"); Out.Ln; Main.Abort
  END Check;
BEGIN Out.Init(UART.PutCh);
  Channels.Init(inputs[0]); Channels.Init(inputs[1]);
  mode := 0; delay := 0; data := 0; firedA := 0; firedB := 0;
  sawWaiting := FALSE; sawExpiredReady := FALSE;
  sender := O.NewTask(senderDesc, Sender, 0, 0); O.Install(sender, senderStack);
  senderB := O.NewTask(senderBDesc, SenderB, 0, 0); O.Install(senderB, senderBStack);
  anchorA := O.NewTask(anchorADesc, AnchorA, 0, 0); O.Install(anchorA, anchorAStack);
  anchorB := O.NewTask(anchorBDesc, AnchorB, 0, 0); O.Install(anchorB, anchorBStack);
  O.Install(O.NewTask(probeDesc, Probe, 0, 0), probeStack);
  checker := O.NewTask(checkerDesc, Check, 0, 0); O.Install(checker, checkerStack); O.Loop
END AltTimeoutTest.
