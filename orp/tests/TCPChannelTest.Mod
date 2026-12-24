MODULE TCPChannelTest;
  IMPORT Main, MainDebug, O := COberon, Out, UART, TCPNet, C := TCPChannel;

  CONST Sender = FALSE; Count = C.MaxChannels;
  VAR task: O.TaskDesc; stack: ARRAY 1536 * O.StackScale OF BYTE;
    peers: ARRAY Count OF O.TaskDesc;
    stacks: ARRAY Count OF ARRAY 1536 * O.StackScale OF BYTE;
    channels: ARRAY Count OF C.Channel;
    done: INTEGER;

  PROCEDURE Send;
    VAR id: INTEGER;
  BEGIN
    id := O.CurTask.arg;
    C.SendInt(channels[id], -7FFFFFFFH-1+id);
    ASSERT(channels[id].res = TCPNet.OK);
    INC(done); O.Stop
  END Send;

  PROCEDURE Receive;
    VAR id, n: INTEGER; choices: ARRAY 2 OF C.Channel; selected: C.Channel;
  BEGIN
    id := O.CurTask.arg;
    IF id MOD 2 = 0 THEN n := C.ReceiveInt(channels[id])
    ELSE
      choices[0] := NIL; choices[1] := channels[id];
      selected := C.AltReceive(choices, 12000);
      ASSERT((selected = channels[id]) & (choices[1] = NIL));
      n := C.ReceiveInt(selected)
    END;
    ASSERT((n = -7FFFFFFFH-1+id) & (channels[id].res = TCPNet.OK));
    INC(done); O.Stop
  END Receive;

  PROCEDURE Run;
    VAR choices: ARRAY Count OF C.Channel; selected: C.Channel;
      data: ARRAY C.MaxIntegers OF INTEGER; wrong: ARRAY 1 OF INTEGER;
      msg: C.Message; i: INTEGER;
  BEGIN
    ASSERT(TCPNet.Init(5000) = TCPNet.OK);
    done := 0;
    FOR i := 0 TO Count-1 DO
      IF Sender THEN C.Init(channels[i], "127.0.0.1", i)
      ELSE C.Init(channels[i], "", i)
      END;
      choices[i] := channels[i]
    END;
    IF Sender THEN
      FOR i := 0 TO Count-1 DO O.InstallLo(O.NewTask(peers[i], Send, 0, i), stacks[i]) END
    ELSE
      ASSERT(C.AltSkip(choices) = NIL);
      selected := C.AltReceive(choices, 5); ASSERT(selected = NIL);
      FOR i := 0 TO Count-1 DO ASSERT(choices[i] = channels[i]) END;
      FOR i := 1 TO Count-1 DO O.InstallLo(O.NewTask(peers[i], Receive, 0, i), stacks[i]) END;
      Out.String("TCPChannel ready"); Out.Ln;
      (* Keep channel zero unread while the other three rendezvous. *)
      WHILE done < Count-1 DO O.Delay(1) END;
      O.Delay(120);
      choices[Count-1] := channels[0];
      FOR i := 0 TO Count-2 DO choices[i] := NIL END;
      REPEAT
        selected := C.AltSkip(choices); IF selected = NIL THEN O.Delay(1) END
      UNTIL selected # NIL;
      ASSERT((selected = channels[0]) & (choices[Count-1] = NIL));
      ASSERT(C.ReceiveInt(selected) = -7FFFFFFFH-1);
      choices[Count-1] := channels[0];
      selected := C.AltReceive(choices, 110); ASSERT(selected = NIL);
      INC(done)
    END;
    WHILE done < Count DO O.Delay(1) END;
    IF Sender THEN
      FOR i := 0 TO LEN(data)-1 DO data[i] := -i * 257 END;
      C.Send(channels[Count-1], data); ASSERT(channels[Count-1].res = TCPNet.OK);
      wrong[0] := 100; C.Send(channels[Count-1], wrong); ASSERT(channels[Count-1].res = TCPNet.Protocol);
      msg.length := 2; msg.data[0] := 0; msg.data[1] := 237;
      C.SendMessage(channels[Count-1], msg); ASSERT(channels[Count-1].res = TCPNet.OK)
    ELSE
      C.Receive(channels[Count-1], data); ASSERT(channels[Count-1].res = TCPNet.OK);
      FOR i := 0 TO LEN(data)-1 DO ASSERT(data[i] = -i * 257) END;
      C.Receive(channels[Count-1], data); ASSERT(channels[Count-1].res = TCPNet.Protocol);
      FOR i := 0 TO LEN(data)-1 DO ASSERT(data[i] = -i * 257) END;
      C.ReceiveMessage(channels[Count-1], msg); ASSERT((channels[Count-1].res = TCPNet.OK) & (msg.length = 2));
      ASSERT((msg.data[0] = 0) & (msg.data[1] = 237));
      O.Delay(300)
    END;
    Out.String("TCPChannelTest PASS"); Out.Ln; Main.Abort
  END Run;

BEGIN
  Out.Init(UART.PutCh);
  O.InstallLo(O.NewTask(task, Run, 0, 0), stack); O.Loop
END TCPChannelTest.
