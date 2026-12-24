MODULE AltReceiveTest;
  IMPORT Main, MainDebug, Out, O := COberon, Channels;
  VAR a, b, c, r, chosen: Channels.Channel;
    candidates: ARRAY 5 OF Channels.Channel;
    delayed: ARRAY 2 OF Channels.Channel;
    senderA, senderB, receiver: O.Task;
    progress, completed: INTEGER;

  PROCEDURE SendA;
  BEGIN
    Channels.SendInt(a, 11); O.Stop;
    Channels.SendInt(a, 44); O.Stop
  END SendA;

  PROCEDURE SendB;
  BEGIN Channels.SendInt(b, 22); O.Stop END SendB;

  PROCEDURE ReceiveR;
    VAR value: INTEGER;
  BEGIN
    value := Channels.ReceiveInt(r); ASSERT(value = 55);
    INC(completed); O.Stop
  END ReceiveR;

  PROCEDURE Probe;
  BEGIN REPEAT INC(progress); O.Pause UNTIL FALSE END Probe;

  PROCEDURE DelayedSend;
  BEGIN O.Delay(5); Channels.SendInt(c, 33); O.Stop END DelayedSend;

  PROCEDURE Check;
    VAR value, before: INTEGER;
  BEGIN
    (*Both senders are pending; array order gives b priority over a.
      NIL entries are disabled, and b occurs twice through copied handles.*)
    before := progress;
    chosen := Channels.AltReceive(candidates); ASSERT(chosen = b);
    value := Channels.ReceiveInt(chosen); ASSERT(value = 22);
    ASSERT(progress = before); (*Neither ready ALT nor receive yielded.*)
    chosen := Channels.AltReceive(candidates); ASSERT(chosen = a);
    value := Channels.ReceiveInt(chosen); ASSERT(value = 11);
    ASSERT(progress = before); (*b's shared channel state was cleared.*)

    O.Pause;
    ASSERT((senderA.state = O.sleep) & (senderB.state = O.sleep));
    O.Wake(senderA); O.Pause;
    before := progress;
    chosen := Channels.AltReceive(candidates); ASSERT(chosen = a);
    value := Channels.ReceiveInt(chosen); ASSERT(value = 44);
    ASSERT(progress = before); (*Original handle is reusable after ALT.*)

    (*r contains a blocked receiver, not available data. ALT must ignore it,
      yield while c is empty, and select c when its delayed sender arrives.*)
    ASSERT(receiver.state = O.sleep);
    O.Install(O.NewTask(DelayedSend, 0, 0));
    before := progress;
    chosen := Channels.AltReceive(delayed); ASSERT(chosen = c);
    ASSERT(progress > before);
    before := progress;
    value := Channels.ReceiveInt(chosen); ASSERT(value = 33);
    ASSERT(progress = before); (*Receive after a waiting ALT cannot block.*)
    Channels.SendInt(r, 55); (*Existing receiver-first rendezvous still works.*)
    O.Pause; ASSERT(completed = 1);
    Out.String("AltReceiveTest PASS"); Out.Ln; Main.Abort
  END Check;
BEGIN
  progress := 0; completed := 0;
  Channels.Init(a); Channels.Init(b); Channels.Init(c); Channels.Init(r);
  candidates[0] := NIL; candidates[1] := b; candidates[2] := a;
  candidates[3] := b; candidates[4] := NIL;
  delayed[0] := r; delayed[1] := c;
  senderA := O.NewTask(SendA, 0, 0); O.Install(senderA);
  senderB := O.NewTask(SendB, 0, 0); O.Install(senderB);
  receiver := O.NewTask(ReceiveR, 0, 0); O.Install(receiver);
  O.Install(O.NewTask(Probe, 0, 0)); O.Install(O.NewTask(Check, 0, 0));
  O.Loop
END AltReceiveTest.
