MODULE COberon;
(*JG 6.9.90 / 23.9.93 / 13.8.94 *)
(*NW 14.4.2013 / 22.12.2013 *)
(*CFB Software 2019-2021*)
  IMPORT SYSTEM, Main, Storage, Timers, WatchDog, Coroutines;

  CONST
    off* = 0; idle* = 1; active* = 2; sleep* = 3; waiting* = 4; (*task states*)
    HiPri* = 0; LoPri* = 1;
    BasicCycle = 20;
    SP = 14;
    StackSize = Coroutines.MinStkSize;

  TYPE
    Task* = POINTER TO TaskDesc;

    Resource* = Task;

    Procedure* = PROCEDURE;

    Handler* = Coroutines.Coroutine;

    TaskDesc* = RECORD
      state*, nextTime*, period*, arg*, pri*: INTEGER;
      proc: Procedure;
      delay: INTEGER;
      adr*: INTEGER;
      signal: BOOLEAN; (*active wait*)
      handle: Handler;
      next: Task
    END;

    Stack = POINTER TO StackDesc;
    StackDesc = RECORD
      stk: ARRAY StackSize OF BYTE
    END ;

  VAR
    FPtr, BPtr: ARRAY 2 OF Task; (*one runnable FIFO per priority*)
    WPtr: ARRAY 2 OF Task;       (*one sorted timer queue per priority*)
    IdleTask: Task;
    NofTasks*: INTEGER;
    ActCnt: INTEGER;
    CurTask*: Task;
    NofLoops*, NofPauses*: INTEGER;
    Tasker: Coroutines.Coroutine;

  PROCEDURE* EnQ(T: Task);
    VAR pri: INTEGER;
  BEGIN pri := T.pri; T.next := NIL;
    IF FPtr[pri] = NIL THEN FPtr[pri] := T ELSE BPtr[pri].next := T END;
    BPtr[pri] := T
  END EnQ;

  PROCEDURE TimerCheck(pri: INTEGER);
    CONST timer = -64;
    VAR T: Task;
      now: INTEGER;
  BEGIN
    SYSTEM.GET(timer, now);
    WHILE (WPtr[pri] # NIL) & (WPtr[pri].nextTime <= now) DO
      T := WPtr[pri]; WPtr[pri] := T.next;
      T.state := idle; EnQ(T)
    END
  END TimerCheck;

  PROCEDURE WaitQ(T: Task);
    VAR p, q: Task;
      pri: INTEGER;
  BEGIN pri := T.pri; T.next := NIL;
    p := NIL; q := WPtr[pri];
    WHILE (q # NIL) & (q.nextTime <= T.nextTime) DO
      p := q; q := q.next
    END;
    T.next := q;
    IF p = NIL THEN WPtr[pri] := T ELSE p.next := T END;
    T.state := waiting
  END WaitQ;

  (*Unlink a non-running task before changing its state.*)
  PROCEDURE Unlink(T: Task);
    VAR p, q: Task;
      pri: INTEGER;
  BEGIN pri := T.pri;
    IF (T # CurTask) OR (T.state = waiting) OR (T.state = idle) THEN
      p := NIL;
      IF T.state = idle THEN
        q := FPtr[pri];
        WHILE (q # NIL) & (q # T) DO p := q; q := q.next END;
        ASSERT(q = T);
        IF p = NIL THEN FPtr[pri] := T.next ELSE p.next := T.next END;
        IF BPtr[pri] = T THEN BPtr[pri] := p END
      ELSIF T.state = waiting THEN
        q := WPtr[pri];
        WHILE (q # NIL) & (q # T) DO p := q; q := q.next END;
        ASSERT(q = T);
        IF p = NIL THEN WPtr[pri] := T.next ELSE p.next := T.next END
      END
    END;
    T.next := NIL
  END Unlink;

  PROCEDURE Wake*(T: Task);
  BEGIN ASSERT((T.state = sleep) OR (T.state = waiting));
    IF T.state = waiting THEN Unlink(T) END;
    T.state := idle; EnQ(T)
  END Wake;

  PROCEDURE WakeWithAdr*(T: Task; adr: INTEGER);
    (*Publish a notification even when expiry has already made T runnable.*)
  BEGIN ASSERT((T.state = sleep) OR (T.state = waiting) OR (T.state = idle));
    T.adr := adr;
    IF (T.state = sleep) OR (T.state = waiting) THEN Wake(T) END
  END WakeWithAdr;

  PROCEDURE SelectTask(): Task;
    VAR ct: Task;
      pri: INTEGER;
  BEGIN
    pri := HiPri;
    IF FPtr[HiPri] = NIL THEN pri := LoPri END;
    ct := FPtr[pri]; ASSERT(ct # NIL); (*Idle remains runnable at LoPri.*)
    FPtr[pri] := ct.next;
    IF FPtr[pri] = NIL THEN BPtr[pri] := NIL END;
    ct.next := NIL; ct.state := active; CurTask := ct;
    IF pri = LoPri THEN WatchDog.StartSlice END
    RETURN ct
  END SelectTask;

  PROCEDURE* NextTask(): Task;
    VAR from, to: Task;
      pri: INTEGER;
  BEGIN
    from := CurTask; pri := from.pri;
    IF from.state = active THEN
      from.state := idle; from.next := NIL;
      IF FPtr[pri] = NIL THEN FPtr[pri] := from ELSE BPtr[pri].next := from END;
      BPtr[pri] := from
    END;
    pri := HiPri;
    IF FPtr[HiPri] = NIL THEN pri := LoPri END;
    to := FPtr[pri]; FPtr[pri] := to.next;
    IF FPtr[pri] = NIL THEN BPtr[pri] := NIL END;
    to.next := NIL; to.state := active; CurTask := to
    RETURN to
  END NextTask;

  PROCEDURE Pause*;
    VAR from, to: Task;
  BEGIN
    from := CurTask; ASSERT(from # NIL);
    IF WPtr[HiPri] # NIL THEN TimerCheck(HiPri) END;
    IF (from.state # active) OR (from.pri = HiPri) OR
        (from = IdleTask) OR (FPtr[HiPri] # NIL) OR (WatchDog.SliceLeft = 0) THEN
      ASSERT((FPtr[HiPri] # NIL) OR (FPtr[LoPri] # NIL) OR (from.state = active));
      to := NextTask();
      IF to.pri = LoPri THEN WatchDog.StartSlice END;
      (*$P-*)
      IF to # from THEN Coroutines.FastTransfer(from.handle, to.handle) END
      (*$P+*)
    END
  END Pause;

  PROCEDURE Loop*;
    VAR T: Task;
  BEGIN
    IF WPtr[HiPri] # NIL THEN TimerCheck(HiPri) END;
    T := SelectTask();
    Coroutines.FastTransfer(Tasker, T.handle)
  END Loop;

  PROCEDURE Delay*(delay: INTEGER);
    VAR t, pt: INTEGER;
  BEGIN t := Timers.Time();
    ASSERT(0 <= delay);
    IF CurTask.period # 0 THEN
      pt := CurTask.nextTime - CurTask.period;
      (*Out.Ln; Out.String("Delay t="); Out.Int(t, 10); Out.String(" pt="); Out.Int(pt, 10);*)
      INC(CurTask.delay, delay + (t - pt))
    END ;
    CurTask.nextTime := t + delay;
    IF CurTask.state = waiting THEN Unlink(CurTask) END;
    WaitQ(CurTask); Pause
  END Delay;

  PROCEDURE After*(t: INTEGER);
  BEGIN
    IF CurTask.state = waiting THEN Unlink(CurTask) END;
    CurTask.nextTime := t; WaitQ(CurTask); Pause
  END After;

  PROCEDURE Sleep*(T: Task);
  BEGIN
    ASSERT((T.state # sleep) & (T.state # off));
    Unlink(T);
    T.state := sleep; Pause
  END Sleep;

  PROCEDURE Wait*;
    (**wait for a signal in active state*)
  BEGIN ASSERT(CurTask.pri = LoPri); CurTask.signal := FALSE;
    REPEAT Pause UNTIL CurTask.signal
  END Wait;

  PROCEDURE Signal*(T: Task);
    (**signal an active waiting task*)
  BEGIN T.signal := TRUE
  END Signal;

  PROCEDURE Get*(VAR R: Resource);
    (**get a resource, if not available do active wait*)
  BEGIN
    IF R = NIL THEN
      R := CurTask
    ELSIF R # CurTask THEN
      ASSERT(CurTask.pri = LoPri);
      REPEAT Pause UNTIL R = NIL;
      R := CurTask
    END
  END Get;

  PROCEDURE Release*(VAR R: Resource);
    (*release a resource*)
  BEGIN ASSERT(R = CurTask); R := NIL
  END Release;

  PROCEDURE Stop*;
  BEGIN Sleep(CurTask)
  END Stop;

  PROCEDURE Suspend*(adr: INTEGER);
    VAR from, to: Task;
  BEGIN
    from := CurTask; ASSERT(from.state = active);
    from.adr := adr; from.state := sleep;
    IF WPtr[HiPri] # NIL THEN TimerCheck(HiPri) END;
    to := SelectTask();
    Coroutines.FastTransfer(from.handle, to.handle)
  END Suspend;

  PROCEDURE Submit*(adr: INTEGER);
  BEGIN CurTask.adr := adr
  END Submit;

  PROCEDURE Idle*;
    VAR heapSize: INTEGER;
  BEGIN
    REPEAT
      (*Idle called in each Loop, so work scheduled 
        for each loop should be done here*)
      WatchDog.Reset;
      IF WPtr[LoPri] # NIL THEN TimerCheck(LoPri) END;

      (*idle loop functionality*)
      DEC(ActCnt);
      heapSize := Storage.heapLim - Storage.heapOrg;
      IF (ActCnt <= 0) OR (Storage.allocated >= heapSize - (heapSize DIV 8)) THEN
    	  (*now := Timers.Time();
        Out.Ln; Out.String("watch@"); Out.Int(now - WatchBefore, 0);
        WatchBefore := now*)
        ActCnt := BasicCycle
      END ;
      Pause
    UNTIL FALSE
  END Idle;

  PROCEDURE NewTask*(h: Procedure; period, arg: INTEGER): Task;
    VAR t: Task;
  BEGIN NEW(t); t.state := off; t.pri := LoPri;
    t.proc := h; t.handle := 0; t.next := NIL; t.nextTime := 0;
    t.period := period; t.delay := 0; t.arg := arg
    RETURN t
  END NewTask;

  PROCEDURE HighTask;
    (*Returning callbacks sleep or repeat periodically. Channel blocking and
      timer waits resume the same invocation on its own coroutine stack.*)
  BEGIN
    REPEAT
      CurTask.proc;
      IF CurTask.state = active THEN
        IF CurTask.period > 0 THEN
          CurTask.nextTime := Timers.Time() + CurTask.period; WaitQ(CurTask)
        ELSE
          CurTask.state := sleep
        END
      END;
      Pause
    UNTIL FALSE
  END HighTask;

  PROCEDURE InstallAt(T: Task; pri: INTEGER);
    VAR s: Stack;
  BEGIN
    IF T.state = off THEN
      ASSERT((T # CurTask) OR (T.pri = pri));
      IF T.pri # pri THEN T.handle := 0 END;
      T.pri := pri;
      IF T.handle = 0 THEN
        NEW(s);
        IF pri = HiPri THEN Coroutines.New(HighTask, s.stk, T.handle)
        ELSE Coroutines.New(T.proc, s.stk, T.handle)
        END
      END;
      T.state := idle; T.nextTime := 0; INC(NofTasks); EnQ(T)
    END
  END InstallAt;

  PROCEDURE InstallHi*(T: Task);
  BEGIN InstallAt(T, HiPri)
  END InstallHi;

  PROCEDURE InstallLo*(T: Task);
  BEGIN InstallAt(T, LoPri)
  END InstallLo;

  PROCEDURE InstallLoWithStack*(T: Task; VAR stack: ARRAY OF BYTE);
  BEGIN
    ASSERT((T.state = off) & (T # CurTask) & (T.handle = 0) & (T.pri = LoPri));
    ASSERT((LEN(stack) >= StackSize) & (LEN(stack) MOD 4 = 0) &
           (SYSTEM.ADR(stack) MOD 4 = 0));
    Coroutines.New(T.proc, stack, T.handle); InstallAt(T, LoPri)
  END InstallLoWithStack;

  PROCEDURE Install*(T: Task);
    VAR pri: INTEGER;
  BEGIN
    pri := LoPri;
    IF CurTask # NIL THEN pri := CurTask.pri END;
    InstallAt(T, pri)
  END Install;

  PROCEDURE Remove* (T: Task);
  BEGIN
    IF T.state # off THEN
      Unlink(T); T.state := off; DEC(NofTasks)
    END
  END Remove;

  PROCEDURE Reset*;
  BEGIN
    SYSTEM.LDREG(SP, Main.stackOrg); (*reset stack pointer*) Loop
  END Reset;

  PROCEDURE Collect*(count: INTEGER);
  BEGIN ActCnt := count
  END Collect;

BEGIN NofTasks := 0; NofLoops := 0; NofPauses := 0;
  FPtr[HiPri] := NIL; BPtr[HiPri] := NIL; WPtr[HiPri] := NIL;
  FPtr[LoPri] := NIL; BPtr[LoPri] := NIL; WPtr[LoPri] := NIL; CurTask := NIL;
  ActCnt := 0;
  IdleTask := NewTask(Idle, 1000, 999); InstallLo(IdleTask);
  WatchDog.SetHandler(Reset);
END COberon.
(* vim:set ts=2 sw=2 et: *)
