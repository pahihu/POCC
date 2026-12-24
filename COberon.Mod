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
    StackSize = Coroutines.MinStkSize; (*also carries direct HiPri calls*)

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
    IF WPtr[pri] # NIL THEN
      SYSTEM.GET(timer, now);
      WHILE (WPtr[pri] # NIL) & (WPtr[pri].nextTime <= now) DO
        T := WPtr[pri]; WPtr[pri] := T.next;
        T.state := idle; EnQ(T)
      END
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

  PROCEDURE RunHi;
    VAR from, T: Task;
  BEGIN from := CurTask;
    TimerCheck(HiPri);
    WHILE FPtr[HiPri] # NIL DO
      T := FPtr[HiPri]; FPtr[HiPri] := T.next;
      IF FPtr[HiPri] = NIL THEN BPtr[HiPri] := NIL END;
      T.next := NIL; T.state := active; CurTask := T;
      T.proc; (*run to completion on the caller's stack*)
      IF T.state = active THEN
        IF T.period > 0 THEN
          T.nextTime := Timers.Time() + T.period; WaitQ(T)
        ELSE
          T.state := sleep
        END
      END;
      CurTask := from;
      TimerCheck(HiPri)
    END
  END RunHi;

  PROCEDURE SelectTask(): Task;
    VAR ct: Task;
  BEGIN
    ct := FPtr[LoPri];
    ASSERT(ct # NIL); (*Idle remains runnable at LoPri*)
    FPtr[LoPri] := ct.next;
    IF FPtr[LoPri] = NIL THEN BPtr[LoPri] := NIL END;
    ct.next := NIL; ct.state := active; CurTask := ct
    RETURN ct
  END SelectTask;

  PROCEDURE* NextTask(): Task;
    VAR from, to: Task;
  BEGIN
    from := CurTask;
    IF from.state = active THEN
      from.state := idle; from.next := NIL;
      IF FPtr[LoPri] = NIL THEN FPtr[LoPri] := from ELSE BPtr[LoPri].next := from END;
      BPtr[LoPri] := from
    END;
    to := FPtr[LoPri]; FPtr[LoPri] := to.next;
    IF FPtr[LoPri] = NIL THEN BPtr[LoPri] := NIL END;
    to.next := NIL; to.state := active; CurTask := to
    RETURN to
  END NextTask;

  PROCEDURE Pause*;
    VAR from, to: Task;
  BEGIN
    from := CurTask; ASSERT(from # NIL);
    IF from.pri = LoPri THEN
      IF (FPtr[HiPri] # NIL) OR (WPtr[HiPri] # NIL) THEN RunHi END;
      ASSERT((FPtr[LoPri] # NIL) OR (from.state = active));
      to := NextTask();
      (*$P-*)
      IF to # from THEN Coroutines.FastTransfer(from.handle, to.handle) END
      (*$P+*)
    END (*HiPri never yields; it must return from its handler.*)
  END Pause;

  PROCEDURE Loop*;
    VAR T: Task;
  BEGIN RunHi; T := SelectTask();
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
    (*A HiPri handler may already have scheduled its next invocation.*)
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
    from := CurTask;
    ASSERT((from.state = active) & (from.pri = LoPri));
    from.adr := adr; from.state := sleep;
    IF (FPtr[HiPri] # NIL) OR (WPtr[HiPri] # NIL) THEN RunHi END;
    (*A HiPri handler can wake the blocked task before selection.*)
    to := SelectTask();
    IF to # from THEN Coroutines.FastTransfer(from.handle, to.handle) END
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

  PROCEDURE InstallAt(T: Task; pri: INTEGER);
    VAR s: Stack;
  BEGIN
    IF T.state = off THEN
      ASSERT((T # CurTask) OR (T.pri = pri));
      T.pri := pri;
      IF pri = LoPri THEN
        IF T.handle = 0 THEN
          NEW(s); Coroutines.New(T.proc, s.stk, T.handle)
        END
      ELSE
        T.handle := 0 (*HiPri needs no private stack or coroutine*)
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
