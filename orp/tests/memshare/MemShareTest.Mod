MODULE MemShareTest;
  IMPORT Main, Machine, O := COberon, Out, UART, M := MemShareChannel;

  CONST Role = 0; Receiver = 31; Sender = 0; Count = M.MaxChannels;
  VAR root: O.TaskDesc; rootStack: ARRAY 256 * O.StackScale OF BYTE;
    tasks: ARRAY Count OF O.TaskDesc;
    stacks: ARRAY Count OF ARRAY 256 * O.StackScale OF BYTE;
    channels: ARRAY Count OF M.Channel;
    done: INTEGER;

  PROCEDURE Report(text: ARRAY OF CHAR);
  BEGIN Out.String(text); Out.Ln
  END Report;

  PROCEDURE Worker;
    VAR id, value: INTEGER; selected: M.Channel; choices: ARRAY 1 OF M.Channel;
  BEGIN
    id := O.CurTask.arg;
    IF Role = 1 THEN
      M.SendInt(channels[id], Machine.MostNeg + id);
      ASSERT(channels[id].res = M.OK)
    ELSE
      IF id MOD 2 = 0 THEN value := M.ReceiveInt(channels[id])
      ELSE
        choices[0] := channels[id]; selected := M.AltReceive(choices, 2000);
        ASSERT((selected = channels[id]) & (choices[0] = NIL));
        value := M.ReceiveInt(selected)
      END;
      ASSERT((channels[id].res = M.OK) & (value = Machine.MostNeg + id))
    END;
    INC(done); O.Stop
  END Worker;

  PROCEDURE Transfer;
    VAR i: INTEGER; choice: ARRAY Count OF M.Channel; c: M.Channel;
      ints: ARRAY M.MaxIntegers OF INTEGER; short: ARRAY 1 OF INTEGER; msg: M.Message;
  BEGIN
    done := 0;
    FOR i := 0 TO Count-1 DO choice[i] := channels[i] END;
    IF Role = 1 THEN
      M.Init(c, 1, 0); M.SendInt(c, 0); ASSERT(c.res = M.Disconnected);
      FOR i := 0 TO Count-1 DO O.InstallLo(O.NewTask(tasks[i], Worker, 0, i), stacks[i]) END
    ELSE
      ASSERT(M.AltSkip(choice) = NIL);
      c := M.AltReceive(choice, 5); ASSERT(c = NIL);
      FOR i := 1 TO Count-1 DO O.InstallLo(O.NewTask(tasks[i], Worker, 0, i), stacks[i]) END;
      Report("ready");
      WHILE done < Count-1 DO O.Delay(1) END;
      c := M.AltSkip(choice); ASSERT((c = channels[0]) & (choice[0] = NIL));
      ASSERT(M.ReceiveInt(c) = Machine.MostNeg); ASSERT(c.res = M.OK);
      INC(done)
    END;
    WHILE done < Count DO O.Delay(1) END;
    IF Role = 1 THEN
      FOR i := 0 TO LEN(ints)-1 DO ints[i] := -257 * i END;
      M.Send(channels[3], ints); ASSERT(channels[3].res = M.OK);
      short[0] := 100; M.Send(channels[3], short); ASSERT(channels[3].res = M.Protocol);
      msg.length := 2; msg.data[0] := 0; msg.data[1] := 237;
      M.SendMessage(channels[3], msg); ASSERT(channels[3].res = M.OK)
    ELSE
      M.Receive(channels[3], ints); ASSERT(channels[3].res = M.OK);
      FOR i := 0 TO LEN(ints)-1 DO ASSERT(ints[i] = -257 * i) END;
      M.Receive(channels[3], ints); ASSERT(channels[3].res = M.Protocol);
      FOR i := 0 TO LEN(ints)-1 DO ASSERT(ints[i] = -257 * i) END;
      M.ReceiveMessage(channels[3], msg); ASSERT((channels[3].res = M.OK) & (msg.length = 2));
      ASSERT((msg.data[0] = 0) & (msg.data[1] = 237))
    END
  END Transfer;

  PROCEDURE Recover;
    VAR choices: ARRAY 1 OF M.Channel; selected: M.Channel;
  BEGIN
    CASE Role OF
    2:
      M.SendInt(channels[0], -99); ASSERT(channels[0].res = M.Disconnected)
    | 3:
      Report("ready");
      choices[0] := channels[0]; selected := M.AltReceive(choices, 2000);
      ASSERT(selected = channels[0]); Report("pending");
      ASSERT(M.ReceiveInt(channels[2]) = 10);
      ASSERT(M.ReceiveInt(channels[0]) = 42)
    | 4:
      M.SendInt(channels[2], 10); ASSERT(channels[2].res = M.OK);
      M.SendInt(channels[0], 42); ASSERT(channels[0].res = M.OK)
    END
  END Recover;

  PROCEDURE Run;
    VAR i, id, status: INTEGER;
  BEGIN
    ASSERT(M.Start(-1) = M.Invalid); ASSERT(M.Start(M.MaxNodes) = M.Invalid);
    IF (Role = 0) OR (Role = 3) THEN id := Receiver ELSE id := Sender END;
    status := M.Start(id);
    IF status = M.Busy THEN Report("busy")
    ELSE
      ASSERT((status = M.OK) & (M.nodeId = id));
      FOR i := 0 TO Count-1 DO
        M.Init(channels[i], Receiver, i); ASSERT(channels[i].res = M.OK)
      END;
      IF Role <= 1 THEN Transfer ELSE Recover END;
      Report("MemShareChannel PASS")
    END;
    Main.Abort
  END Run;

BEGIN
  Out.Init(UART.PutCh); O.InstallLo(O.NewTask(root, Run, 0, 0), rootStack); O.Loop
END MemShareTest.
