MODULE TCPChannelTest;
  IMPORT Main, MainDebug, O := COberon, Out, UART, TCPNet, C := TCPChannel;

  CONST Sender = FALSE; Port = 49160;
  VAR task: O.TaskDesc; stack: ARRAY 1536 * O.StackScale OF BYTE;
    chan: C.Channel;

  PROCEDURE Run;
    VAR choices: ARRAY 2 OF C.Channel; selected: C.Channel;
      data: ARRAY C.MaxIntegers OF INTEGER; wrong: ARRAY 1 OF INTEGER;
      msg: C.Message; i, n: INTEGER;
  BEGIN
    ASSERT(TCPNet.Init(5000) = TCPNet.OK);
    IF Sender THEN
      C.Init(chan, "127.0.0.1", Port);
      C.SendInt(chan, -7FFFFFFFH-1); ASSERT(chan.res = TCPNet.OK);
      FOR i := 0 TO LEN(data)-1 DO data[i] := -i * 257 END;
      C.Send(chan, data); ASSERT(chan.res = TCPNet.OK);
      wrong[0] := 100; C.Send(chan, wrong); ASSERT(chan.res = TCPNet.Protocol);
      msg.length := 2; msg.data[0] := 0; msg.data[1] := 237;
      C.SendMessage(chan, msg); ASSERT(chan.res = TCPNet.OK)
    ELSE
      C.Init(chan, "", Port);
      choices[0] := NIL; choices[1] := chan;
      ASSERT(C.AltSkip(choices) = NIL);
      selected := C.AltReceive(choices, 5); ASSERT((selected = NIL) & (choices[1] = chan));
      Out.String("TCPChannel ready"); Out.Ln;
      selected := C.AltReceive(choices, 0); ASSERT((selected = chan) & (choices[1] = NIL));
      n := C.ReceiveInt(selected); ASSERT((n = -7FFFFFFFH-1) & (chan.res = TCPNet.OK));
      choices[1] := chan;
      REPEAT selected := C.AltSkip(choices); IF selected = NIL THEN O.Delay(1) END UNTIL selected # NIL;
      ASSERT((selected = chan) & (choices[1] = NIL));
      C.Receive(selected, data); ASSERT(chan.res = TCPNet.OK);
      FOR i := 0 TO LEN(data)-1 DO ASSERT(data[i] = -i * 257) END;
      C.Receive(chan, data); ASSERT(chan.res = TCPNet.Protocol);
      FOR i := 0 TO LEN(data)-1 DO ASSERT(data[i] = -i * 257) END;
      C.ReceiveMessage(chan, msg); ASSERT((chan.res = TCPNet.OK) & (msg.length = 2));
      ASSERT((msg.data[0] = 0) & (msg.data[1] = 237));
      O.Delay(100)
    END;
    Out.String("TCPChannelTest PASS"); Out.Ln; Main.Abort
  END Run;

BEGIN
  Out.Init(UART.PutCh);
  O.InstallLo(O.NewTask(task, Run, 0, 0), stack); O.Loop
END TCPChannelTest.
