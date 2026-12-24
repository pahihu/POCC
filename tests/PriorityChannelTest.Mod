MODULE PriorityChannelTest;
  IMPORT TestSupport, Main, MainDebug, Out, O := COberon, Channels, UART;
  VAR input: Channels.Channel;
    inputs: ARRAY 1 OF Channels.Channel;
    notifier, sender, consumer: O.Task;
    value: INTEGER;
    sent: BOOLEAN;

  PROCEDURE Notify;
  BEGIN
    ASSERT((O.CurTask = notifier) & (O.CurTask.pri = O.HiPri));
    Channels.SendInt(input, 987)
  END Notify;

  PROCEDURE Send;
  BEGIN Channels.SendInt(inputs[0], 123); sent := TRUE; O.Stop END Send;

  PROCEDURE Consume;
    VAR selected: Channels.Channel;
  BEGIN
    ASSERT(O.CurTask.pri = O.HiPri);
    selected := Channels.AltSkip(inputs); ASSERT(selected = sender);
    value := Channels.ReceiveInt(selected);
    ASSERT((selected = NIL) & ~sent) (*Receive wakes LoPri but does not yield.*)
  END Consume;

  PROCEDURE Check;
    VAR data: INTEGER;
      me: O.Task;
  BEGIN me := O.CurTask;
    (*Suspend must service runnable HiPri callbacks. The callback wakes the
      blocked LoPri caller before Suspend selects the next LoPri task.*)
    O.InstallHi(notifier);
    data := Channels.ReceiveInt(input);
    ASSERT((data = 987) & (input = NIL));
    ASSERT((O.CurTask = me) & (notifier.state = O.sleep));
    O.Install(sender); TestSupport.Yield;
    ASSERT((inputs[0] = sender) & (sender.state = O.sleep));
    O.InstallHi(consumer); TestSupport.Yield;
    ASSERT((value = 123) & (inputs[0] = NIL));
    ASSERT(consumer.state = O.sleep);
    TestSupport.Yield; ASSERT(sent);
    Out.String("PriorityChannelTest PASS"); Out.Ln; Main.Abort
  END Check;
BEGIN Out.Init(UART.PutCh);
  Channels.Init(input); Channels.Init(inputs[0]); sent := FALSE; value := 0;
  notifier := O.NewTask(Notify, 0, 0); sender := O.NewTask(Send, 0, 0);
  consumer := O.NewTask(Consume, 0, 0);
  O.InstallLo(O.NewTask(Check, 0, 0)); O.Loop
END PriorityChannelTest.
