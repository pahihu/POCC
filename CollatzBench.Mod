MODULE CollatzBench;
  IMPORT Main, MainDebug, O := COberon, C := Channels, Timers, UART, Out, WatchDog,
    D := FlatDrive, DBF;

  CONST
    Workers = 4; Maximum = 100; SliceSize = 8; IndexSlots = 1021;
    Lookup = 1; Save = 2; Finish = 3;
    Missing = -1;

  TYPE
    WorkRequest = RECORD (C.Message) worker, completed, steps: INTEGER END;
    Range = RECORD (C.Message) first, last: INTEGER END; (*first = 0 stops*)
    StoreRequest = RECORD (C.Message) operation, worker, number, steps: INTEGER END;
    Answer = RECORD (C.Message) value: INTEGER END;
    IndexEntry = RECORD number, row: INTEGER END;

  VAR
    ready, work, answers: ARRAY Workers OF C.Channel;
    requests: ARRAY Workers+1 OF C.Channel;
    finished: C.Channel;
    workerDesc: ARRAY Workers OF O.TaskDesc;
    storeDesc, masterDesc: O.TaskDesc;
    workerStack: ARRAY Workers, 512 * O.StackScale OF BYTE;
    storeStack: ARRAY 4096 * O.StackScale OF BYTE;
    masterStack: ARRAY 1024 * O.StackScale OF BYTE;
    table: DBF.Table;
    index: ARRAY IndexSlots OF IndexEntry;

  PROCEDURE ReceiveAny(VAR inputs: ARRAY OF C.Channel; VAR message: C.Message);
    VAR selected: C.Channel;
  BEGIN
    selected := C.AltReceive(inputs, 0);
    ASSERT(selected # NIL); C.ReceiveMessage(selected, message)
  END ReceiveAny;

  PROCEDURE Slot(number: INTEGER): INTEGER;
    VAR first, slot: INTEGER;
  BEGIN
    first := number MOD LEN(index); slot := first;
    WHILE (index[slot].number # 0) & (index[slot].number # number) DO
      INC(slot); IF slot = LEN(index) THEN slot := 0 END;
      ASSERT(slot # first)
    END
    RETURN slot
  END Slot;

  PROCEDURE Find(slot: INTEGER): INTEGER;
    VAR result: INTEGER;
  BEGIN
    result := Missing;
    IF index[slot].number # 0 THEN
      DBF.ReadRecord(table, index[slot].row); ASSERT(DBF.res = DBF.OK);
      DBF.ReadInteger(table, 1, result); ASSERT(DBF.res = DBF.OK)
    END
    RETURN result
  END Find;

  PROCEDURE Insert(slot, number, steps: INTEGER);
  BEGIN
    DBF.Blank(table); ASSERT(DBF.res = DBF.OK);
    DBF.WriteInteger(table, 0, number); ASSERT(DBF.res = DBF.OK);
    DBF.WriteInteger(table, 1, steps); ASSERT(DBF.res = DBF.OK);
    DBF.WriteRecord(table); ASSERT(DBF.res = DBF.OK);
    index[slot].number := number; index[slot].row := table.recordNo
  END Insert;

  PROCEDURE Store;
    VAR def: ARRAY 2 OF DBF.Field; message: StoreRequest; answer: Answer;
      known, slot, i: INTEGER;
  BEGIN
    (*Disk operations can exceed the scheduler's watchdog budget.*)
    WatchDog.Disable;
    def[0].name := "number"; def[0].type := "N"; def[0].length := 10; def[0].precision := 0;
    def[1].name := "steps"; def[1].type := "N"; def[1].length := 10; def[1].precision := 0;
    DBF.Init(table); DBF.Create(table, "collatz", def); ASSERT(DBF.res = DBF.OK);
    FOR i := 0 TO LEN(index)-1 DO index[i].number := 0 END;
    Insert(Slot(1), 1, 0);
    REPEAT
      ReceiveAny(requests, message); WatchDog.Disable;
      IF message.operation = Lookup THEN
        answer.value := Find(Slot(message.number)); C.SendMessage(answers[message.worker], answer)
      ELSIF message.operation = Save THEN
        slot := Slot(message.number); known := Find(slot);
        IF known = Missing THEN Insert(slot, message.number, message.steps)
        ELSE ASSERT(known = message.steps)
        END
      ELSE ASSERT(message.operation = Finish)
      END
    UNTIL message.operation = Finish;
    answer.value := table.recordCount;
    DBF.Close(table); ASSERT(DBF.res = DBF.OK);
    D.Unmount(); ASSERT(D.res = D.OK);
    C.SendMessage(finished, answer);
    O.Stop
  END Store;

  PROCEDURE Next(number: INTEGER): INTEGER;
    VAR result: INTEGER;
  BEGIN
    IF ODD(number) THEN
      ASSERT(number <= (7FFFFFFFH-1) DIV 3);
      result := 3*number+1
    ELSE result := number DIV 2
    END
    RETURN result
  END Next;

  PROCEDURE Solve(worker, number: INTEGER): INTEGER;
    VAR message: StoreRequest; answer: Answer; current, count, total: INTEGER;
  BEGIN
    current := number; count := 0;
    message.operation := Lookup; message.worker := worker; message.steps := 0;
    REPEAT
      message.number := current;
      C.SendMessage(requests[worker], message); C.ReceiveMessage(answers[worker], answer);
      IF answer.value = Missing THEN current := Next(current); INC(count) END
    UNTIL answer.value # Missing;
    total := count+answer.value;
    (*Replay only the uncached prefix, with constant worker stack space.*)
    current := number; message.operation := Save; message.steps := total;
    WHILE count > 0 DO
      message.number := current;
      C.SendMessage(requests[worker], message);
      current := Next(current); DEC(count); DEC(message.steps)
    END
    RETURN total
  END Solve;

  PROCEDURE Work;
    VAR request: WorkRequest; range: Range; worker, i: INTEGER;
  BEGIN
    worker := O.CurTask.arg; request.worker := worker; request.completed := 0; request.steps := 0;
    REPEAT
      C.SendMessage(ready[worker], request); C.ReceiveMessage(work[worker], range);
      IF range.first # 0 THEN
        request.completed := range.last-range.first+1; request.steps := 0;
        FOR i := range.first TO range.last DO INC(request.steps, Solve(worker, i)) END
      END
    UNTIL range.first = 0;
    O.Stop
  END Work;

  PROCEDURE Master;
    VAR request: WorkRequest; range: Range; command: StoreRequest; answer: Answer;
      start, elapsed, first, width, stopped, completed, sum: INTEGER;
  BEGIN
    first := 1; stopped := 0; completed := 0; sum := 0; start := Timers.Time();
    WHILE stopped < Workers DO
      ReceiveAny(ready, request);
      INC(completed, request.completed); INC(sum, request.steps);
      IF first <= Maximum THEN
        width := Maximum-first+1; IF width > SliceSize THEN width := SliceSize END;
        range.first := first; range.last := first+width-1; INC(first, width)
      ELSE range.first := 0; range.last := 0; INC(stopped)
      END;
      C.SendMessage(work[request.worker], range)
    END;
    ASSERT(completed = Maximum);
    command.operation := Finish; command.worker := 0; command.number := 0; command.steps := 0;
    C.SendMessage(requests[Workers], command); C.ReceiveMessage(finished, answer);
    elapsed := Timers.Time()-start;

    Out.String("workers "); Out.Int(Workers, 0); Out.Ln;
    Out.String("starts "); Out.Int(completed, 0); Out.Ln;
    Out.String("slice size "); Out.Int(SliceSize, 0); Out.Ln;
    Out.String("steps sum "); Out.Int(sum, 0); Out.Ln;
    Out.String("cached records "); Out.Int(answer.value, 0); Out.Ln;
    Out.String("elapsed ms "); Out.Int(elapsed, 0); Out.Ln;
    Out.String("CollatzBench PASS"); Out.Ln;
    Main.Abort
  END Master;

  PROCEDURE Start;
    VAR i: INTEGER;
  BEGIN
    ASSERT((Workers > 0) & (Maximum > 0) & (Maximum < 7FFFFFFFH) & (SliceSize > 0));
    C.Init(finished); C.Init(requests[Workers]);
    FOR i := 0 TO Workers-1 DO
      C.Init(ready[i]); C.Init(work[i]); C.Init(requests[i]); C.Init(answers[i])
    END;
    O.InstallLo(O.NewTask(masterDesc, Master, 0, 0), masterStack);
    O.InstallLo(O.NewTask(storeDesc, Store, 0, 0), storeStack);
    FOR i := 0 TO Workers-1 DO
      O.InstallLo(O.NewTask(workerDesc[i], Work, 0, i), workerStack[i])
    END
  END Start;

BEGIN
  Out.Init(UART.PutCh); D.Mount(); ASSERT(D.res = D.OK);
  Start; O.Loop
END CollatzBench.
