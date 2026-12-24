MODULE AltSkipTest;
  IMPORT TestSupport, Main, MainDebug, Out, O := COberon, Channels, UART;
  VAR
    probeDesc, checkDesc, senderADesc, senderBDesc: O.TaskDesc;
    probeStack, checkStack, senderAStack, senderBStack: ARRAY 256 OF BYTE;
    senderCDesc, senderDDesc: O.TaskDesc;
    senderCStack, senderDStack: ARRAY 256 OF BYTE;
    inputs: ARRAY 3 OF Channels.Channel;
    single: ARRAY 1 OF Channels.Channel;
    selected: Channels.Channel;
    senderA, senderB, senderC, senderD: O.Task;
    progress, completed: INTEGER;

  PROCEDURE SendA;
  BEGIN
    O.Stop; Channels.SendInt(inputs[0], 11); INC(completed); O.Stop
  END SendA;

  PROCEDURE SendB;
  BEGIN
    O.Stop; Channels.SendInt(inputs[1], 22); INC(completed); O.Stop
  END SendB;

  PROCEDURE SendC;
  BEGIN
    O.Stop; Channels.SendInt(inputs[2], 33); INC(completed);
    O.Stop; Channels.SendInt(inputs[2], 66); INC(completed); O.Stop
  END SendC;

  PROCEDURE SendD;
  BEGIN
    O.Stop; Channels.SendInt(single[0], 44); INC(completed); O.Stop
  END SendD;

  PROCEDURE Probe;
  BEGIN
    REPEAT INC(progress); O.Pause UNTIL FALSE
  END Probe;

  PROCEDURE Check;
    VAR before, adr, state, value, i: INTEGER;
      me: O.Task;
  BEGIN
    me := O.CurTask;
    before := progress; adr := me.adr; state := me.state;
    (*No sender: repeated calls must neither register nor yield.*)
    FOR i := 0 TO 2 DO
      selected := Channels.AltSkip(inputs); ASSERT(selected = NIL);
      ASSERT((inputs[0] = NIL) & (inputs[1] = NIL) & (inputs[2] = NIL));
      ASSERT((O.CurTask = me) & (me.adr = adr) & (me.state = state));
      ASSERT(progress = before)
    END;
    selected := Channels.AltSkip(single); ASSERT(selected = NIL);
    ASSERT((single[0] = NIL) & (progress = before));

    (*Only the final slot is ready. Detaching does not wake its sender.*)
    O.Wake(senderC); TestSupport.Yield;
    ASSERT(inputs[2] = senderC);
    before := progress;
    selected := Channels.AltSkip(inputs); ASSERT(selected = senderC);
    ASSERT((inputs[0] = NIL) & (inputs[1] = NIL) & (inputs[2] = NIL));
    ASSERT((progress = before) & (senderC.state = O.sleep));
    TestSupport.Yield; ASSERT((completed = 0) & (senderC.state = O.sleep));
    before := progress;
    value := Channels.ReceiveInt(selected); ASSERT(value = 33);
    ASSERT((selected = NIL) & (progress = before));
    TestSupport.Yield; ASSERT((completed = 1) & (senderC.state = O.sleep));

    (*Arrive in reverse order; selection must use array order, not arrival.*)
    O.Wake(senderC); O.Wake(senderB); O.Wake(senderA); TestSupport.Yield;
    ASSERT((inputs[0] = senderA) & (inputs[1] = senderB) & (inputs[2] = senderC));
    before := progress;
    selected := Channels.AltSkip(inputs); ASSERT(selected = senderA);
    ASSERT((inputs[0] = NIL) & (inputs[1] = senderB) & (inputs[2] = senderC));
    ASSERT((senderA.state = O.sleep) & (senderB.state = O.sleep) & (senderC.state = O.sleep));
    value := Channels.ReceiveInt(selected); ASSERT(value = 11); ASSERT(selected = NIL);
    selected := Channels.AltSkip(inputs); ASSERT(selected = senderB);
    ASSERT((inputs[0] = NIL) & (inputs[1] = NIL) & (inputs[2] = senderC));
    value := Channels.ReceiveInt(selected); ASSERT(value = 22); ASSERT(selected = NIL);
    selected := Channels.AltSkip(inputs); ASSERT(selected = senderC);
    ASSERT((inputs[0] = NIL) & (inputs[1] = NIL) & (inputs[2] = NIL));
    value := Channels.ReceiveInt(selected); ASSERT(value = 66); ASSERT(selected = NIL);
    selected := Channels.AltSkip(inputs); ASSERT(selected = NIL);
    ASSERT(progress = before);
    TestSupport.Yield; ASSERT(completed = 4);

    (*Single-element array: select index zero, consume, then poll empty.*)
    O.Wake(senderD); TestSupport.Yield;
    before := progress;
    selected := Channels.AltSkip(single); ASSERT(selected = senderD);
    ASSERT((single[0] = NIL) & (senderD.state = O.sleep));
    value := Channels.ReceiveInt(selected); ASSERT(value = 44);
    ASSERT(selected = NIL);
    selected := Channels.AltSkip(single); ASSERT(selected = NIL);
    ASSERT((single[0] = NIL) & (progress = before));
    TestSupport.Yield; ASSERT(completed = 5);
    Out.String("AltSkipTest PASS"); Out.Ln; Main.Abort
  END Check;
BEGIN Out.Init(UART.PutCh);
  Channels.Init(inputs[0]); Channels.Init(inputs[1]); Channels.Init(inputs[2]);
  Channels.Init(single[0]); progress := 0; completed := 0;
  senderA := O.NewTask(senderADesc, SendA, 0, 0); O.Install(senderA, senderAStack);
  senderB := O.NewTask(senderBDesc, SendB, 0, 0); O.Install(senderB, senderBStack);
  senderC := O.NewTask(senderCDesc, SendC, 0, 0); O.Install(senderC, senderCStack);
  senderD := O.NewTask(senderDDesc, SendD, 0, 0); O.Install(senderD, senderDStack);
  O.Install(O.NewTask(probeDesc, Probe, 0, 0), probeStack);
  O.Install(O.NewTask(checkDesc, Check, 0, 0), checkStack); O.Loop
END AltSkipTest.
