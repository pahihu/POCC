MODULE ArrayChannelTest;
  IMPORT Main, MainDebug, O := COberon, C := Channels, Out, UART;

  TYPE Payload = ARRAY 3 OF INTEGER;
  VAR
    input: ARRAY 1 OF C.Channel;
    reply: C.Channel;
    producerDesc, consumerDesc: O.TaskDesc;
    producerStack, consumerStack: ARRAY 512 OF BYTE;

  PROCEDURE Check(data: Payload; first: INTEGER);
  BEGIN
    ASSERT((data[0] = first) & (data[1] = -first) & (data[2] = first+1))
  END Check;

  PROCEDURE Produce;
    VAR data: Payload;
  BEGIN
    data[0] := 7; data[1] := -7; data[2] := 8; C.Send(input[0], data);
    data[0] := 13; data[1] := -13; data[2] := 14; C.Send(input[0], data);
    C.Receive(reply, data); Check(data, 11);
    data[0] := 19; data[1] := -19; data[2] := 20; C.Send(input[0], data);
    O.Stop
  END Produce;

  PROCEDURE Consume;
    VAR data: Payload; selected: C.Channel;
  BEGIN
    ASSERT(input[0] # NIL); C.Receive(input[0], data); Check(data, 7);
    ASSERT(input[0] = NIL); C.Receive(input[0], data); Check(data, 13);
    data[0] := 11; data[1] := -11; data[2] := 12; C.Send(reply, data);
    selected := C.AltReceive(input, 0); ASSERT(selected # NIL);
    C.Receive(selected, data); Check(data, 19);
    ASSERT((input[0] = NIL) & (reply = NIL));
    Out.String("ArrayChannelTest PASS"); Out.Ln; Main.Abort
  END Consume;

BEGIN
  Out.Init(UART.PutCh); C.Init(input[0]); C.Init(reply);
  O.InstallLo(O.NewTask(producerDesc, Produce, 0, 0), producerStack);
  O.InstallLo(O.NewTask(consumerDesc, Consume, 0, 0), consumerStack);
  O.Loop
END ArrayChannelTest.
