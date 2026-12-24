MODULE AltReceiveTest;
  IMPORT TestSupport, Main, MainDebug, Out, O := COberon, Channels, UART;
  VAR
    probeDesc, senderADesc, senderBDesc, senderCDesc: O.TaskDesc;
    probeStack, senderAStack, senderBStack, senderCStack: ARRAY 256 OF BYTE;
    checkerDesc: O.TaskDesc;
    checkerStack: ARRAY 256 OF BYTE;
    inputs: ARRAY 3 OF Channels.Channel;
    selected: Channels.Channel;
    senderA, senderB, senderC, checker: O.Task;
    progress: INTEGER;
    observe, sawSuspended: BOOLEAN;

  PROCEDURE SendA;
  BEGIN
    O.Stop; Channels.SendInt(inputs[0], 11);
    O.Stop; Channels.SendInt(inputs[0], 44); O.Stop
  END SendA;

  PROCEDURE SendB;
  BEGIN O.Stop; Channels.SendInt(inputs[1], 22); O.Stop END SendB;

  PROCEDURE SendC;
  BEGIN
    Channels.SendInt(inputs[2], 33); O.Stop;
    O.Delay(5); Channels.SendInt(inputs[2], 66); O.Stop
  END SendC;

  PROCEDURE Probe;
  BEGIN
    REPEAT
      INC(progress);
      IF observe & (checker.state = O.sleep) & (checker.adr = -1) THEN
        sawSuspended := TRUE
      END;
      O.Pause
    UNTIL FALSE
  END Probe;

  PROCEDURE Check;
    VAR value, before: INTEGER;
  BEGIN
    (*Immediate readiness in the final array entry, with empty slots before it.*)
    before := progress;
    selected := Channels.AltReceive(inputs, 0); ASSERT(selected = senderC);
    ASSERT((inputs[0] = NIL) & (inputs[1] = NIL) & (inputs[2] = NIL));
    value := Channels.ReceiveInt(selected); ASSERT(value = 33);
    ASSERT((selected = NIL) & (progress = before));
    TestSupport.Yield;
    ASSERT((senderA.state = O.sleep) & (senderB.state = O.sleep) & (senderC.state = O.sleep));

    (*Both senders run before the ALT task resumes. The second must not Wake
      the already-runnable receiver again. Array order chooses A before B.*)
    O.Wake(senderA); O.Wake(senderB);
    observe := TRUE;
    selected := Channels.AltReceive(inputs, 0);
    observe := FALSE;
    ASSERT(sawSuspended); ASSERT(selected = senderA);
    ASSERT((senderA.state = O.sleep) & (senderB.state = O.sleep));
    ASSERT((inputs[0] = NIL) & (inputs[1] = senderB) & (inputs[2] = NIL));
    before := progress;
    value := Channels.ReceiveInt(selected); ASSERT(value = 11);
    ASSERT(progress = before);
    selected := Channels.AltReceive(inputs, 0); ASSERT(selected = senderB);
    value := Channels.ReceiveInt(selected); ASSERT(value = 22);
    ASSERT(progress = before);
    ASSERT((inputs[0] = NIL) & (inputs[1] = NIL) & (inputs[2] = NIL));
    TestSupport.Yield;

    (*Reuse the actual array entries, then wait for a timer-delayed sender.*)
    O.Wake(senderA); O.Wake(senderC);
    selected := Channels.AltReceive(inputs, 0); ASSERT(selected = senderA);
    before := progress;
    value := Channels.ReceiveInt(selected); ASSERT(value = 44);
    ASSERT(progress = before);
    selected := Channels.AltReceive(inputs, 0); ASSERT(selected = senderC);
    TestSupport.Yield; ASSERT(senderC.state = O.sleep); (*Detached sender stays reserved.*)
    before := progress;
    value := Channels.ReceiveInt(selected); ASSERT(value = 66);
    ASSERT(progress = before);
    ASSERT((inputs[0] = NIL) & (inputs[1] = NIL) & (inputs[2] = NIL));
    Out.String("AltReceiveTest PASS"); Out.Ln; Main.Abort
  END Check;
BEGIN Out.Init(UART.PutCh);
  Channels.Init(inputs[0]); Channels.Init(inputs[1]); Channels.Init(inputs[2]);
  progress := 0; observe := FALSE; sawSuspended := FALSE;
  senderA := O.NewTask(senderADesc, SendA, 0, 0); O.Install(senderA, senderAStack);
  senderB := O.NewTask(senderBDesc, SendB, 0, 0); O.Install(senderB, senderBStack);
  senderC := O.NewTask(senderCDesc, SendC, 0, 0); O.Install(senderC, senderCStack);
  O.Install(O.NewTask(probeDesc, Probe, 0, 0), probeStack);
  checker := O.NewTask(checkerDesc, Check, 0, 0); O.Install(checker, checkerStack); O.Loop
END AltReceiveTest.
