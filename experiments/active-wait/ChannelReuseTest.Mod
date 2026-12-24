MODULE ChannelReuseTest;
  IMPORT Main, MainDebug, Out, O := COberon, Channels;
  VAR c: Channels.Channel; sender: O.Task; done: INTEGER;

  PROCEDURE Send;
    VAR value: INTEGER;
  BEGIN
    Channels.SendInt(c, 11);
    Channels.SendInt(c, 22);
    value := Channels.ReceiveInt(c); ASSERT(value = 33);
    INC(done); O.Stop
  END Send;

  PROCEDURE Receive;
    VAR value: INTEGER;
  BEGIN
    value := Channels.ReceiveInt(c); ASSERT(value = 11);
    (*The sender is waiting but remains on the runnable queue.*)
    ASSERT(sender.state = O.idle);
    (*Reuse the channel before the first sender resumes.*)
    value := Channels.ReceiveInt(c); ASSERT(value = 22);
    Channels.SendInt(c, 33);
    INC(done); O.Stop
  END Receive;

  PROCEDURE Check;
  BEGIN
    REPEAT O.Pause UNTIL done = 2;
    ASSERT(c = NIL);
    Out.String("ChannelReuseTest PASS"); Out.Ln; Main.Abort
  END Check;
BEGIN
  done := 0; Channels.Init(c);
  sender := O.NewTask(Send, 0, 0); O.Install(sender);
  O.Install(O.NewTask(Receive, 0, 0)); O.Install(O.NewTask(Check, 0, 0)); O.Loop
END ChannelReuseTest.
