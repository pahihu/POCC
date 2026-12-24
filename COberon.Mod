MODULE COberon;
(*JG 6.9.90 / 23.9.93 / 13.8.94 *)
(*NW 14.4.2013 / 22.12.2013 *)
(*CFB Software 2019-2021*)
  IMPORT SYSTEM, Main, Storage, Timers, WatchDog, Coroutines;

  CONST
    off* = 0; idle* = 1; active* = 2; sleep* = 3; waiting* = 4; (*task states*)
    BasicCycle = 20;
    SP = 14;
    StackSize = 128;

  TYPE
    Task* = POINTER TO TaskDesc;

    Resource* = Task;

    Procedure* = PROCEDURE;

    Handler* = Coroutines.Coroutine;

    TaskDesc* = RECORD
      state*, nextTime*, period*, arg*: INTEGER;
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
    FPtr, BPtr: Task;  (*runnable FIFO; CurTask is never linked here; BPtr valid when FPtr # NIL*)
    WPtr: Task;        (*timer waiters, increasing nextTime*)
    IdleTask: Task;
    NofTasks*: INTEGER;
    ActCnt: INTEGER;
    CurTask*: Task;
    NofLoops*, NofPauses*: INTEGER;
    Tasker: Coroutines.Coroutine;

  PROCEDURE* EnQ(T: Task);
  BEGIN T.next := NIL;
    IF FPtr = NIL THEN
      FPtr := T
    ELSE
      BPtr.next := T
    END ;
    BPtr := T
  END EnQ;

  PROCEDURE TimerCheck;
    CONST timer = -64;
    VAR T: Task;
      now: INTEGER;
  BEGIN
    IF WPtr # NIL THEN
      SYSTEM.GET(timer, now);
      WHILE (WPtr # NIL) & (WPtr.nextTime <= now) DO
        T := WPtr; WPtr := T.next;
        T.state := idle; EnQ(T)
      END
    END
  END TimerCheck;

  PROCEDURE WaitQ(T: Task);
    VAR p, q: Task;
  BEGIN T.next := NIL;
    p := NIL; q := WPtr;
    WHILE (q # NIL) & (q.nextTime <= T.nextTime) DO
      p := q; q := q.next
    END ;
    T.next := q;
    IF p = NIL THEN WPtr := T ELSE p.next := T END ;
    T.state := waiting
  END WaitQ;

  (*Unlink a non-running task before changing its state.*)
  PROCEDURE Unlink(T: Task);
    VAR p, q: Task;
  BEGIN
    IF T # CurTask THEN
      p := NIL;
      IF T.state = idle THEN
        q := FPtr;
        WHILE (q # NIL) & (q # T) DO p := q; q := q.next END ;
        ASSERT(q = T);
        IF p = NIL THEN FPtr := T.next ELSE p.next := T.next END ;
        IF BPtr = T THEN BPtr := p END
      ELSIF T.state = waiting THEN
        q := WPtr;
        WHILE (q # NIL) & (q # T) DO p := q; q := q.next END ;
        ASSERT(q = T);
        IF p = NIL THEN WPtr := T.next ELSE p.next := T.next END
      END
    END ;
    T.next := NIL
  END Unlink;

  PROCEDURE Wake*(T: Task);
  BEGIN ASSERT((T.state = sleep) OR (T.state = waiting));
    IF T.state = waiting THEN Unlink(T) END;
    (*$P-*)
    (*Log.Ln; Log.String("wake "); Log.Int(T.arg, 0);*)
    (*The checked task joins the runnable FIFO tail.*)
    T.state := idle; T.next := NIL;
    IF FPtr = NIL THEN FPtr := T ELSE BPtr.next := T END;
    BPtr := T
    (*$P+*)
  END Wake;

  PROCEDURE WakeWithAdr*(T: Task; adr: INTEGER);
    (*Publish a notification even when expiry has already made T runnable.*)
  BEGIN ASSERT((T.state = sleep) OR (T.state = waiting) OR (T.state = idle));
    T.adr := adr;
    IF (T.state = sleep) OR (T.state = waiting) THEN Wake(T) END
  END WakeWithAdr;

  PROCEDURE SelectTask(): Task;
    VAR ct: Task;
  BEGIN
    ct := FPtr;
    ASSERT(ct # NIL);  (*Idle remain runnable*)
    FPtr := ct.next;
    ct.next := NIL;
    ct.state := active;
    CurTask := ct
    RETURN ct
  END SelectTask;

  PROCEDURE* NextTask(): Task;
    VAR from, to: Task;
  BEGIN
    (*The caller validates CurTask and availability before entering this leaf.*)
    from := CurTask;
    IF from.state = active THEN
      from.state := idle; from.next := NIL;
      IF FPtr = NIL THEN FPtr := from ELSE BPtr.next := from END;
      BPtr := from
    END;
    to := FPtr; FPtr := to.next; to.next := NIL;
    to.state := active; CurTask := to
    RETURN to
  END NextTask;

  PROCEDURE Pause*;
    VAR from, to: Task;
  BEGIN
    from := CurTask; ASSERT(from # NIL);
    ASSERT((FPtr # NIL) OR (from.state = active));
    to := NextTask();
    (*$P-*)
    IF to # from THEN
      Coroutines.FastTransfer(from.handle, to.handle)
    END
    (*$P+*)
  END Pause;

  PROCEDURE Loop*;
    VAR T: Task;
  BEGIN T := SelectTask();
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
    WaitQ(CurTask); Pause
  END Delay;

  PROCEDURE After*(t: INTEGER);
  BEGIN CurTask.nextTime := t; WaitQ(CurTask); Pause
  END After;

  PROCEDURE Sleep*(T: Task);
  BEGIN
    ASSERT((T.state # sleep) & (T.state # off));
    (*Log.Ln; Log.String("sleep "); Log.Int(T.arg, 0);*)
    IF CurTask # T THEN Unlink(T) END ;
    T.state := sleep; Pause
  END Sleep;

  PROCEDURE Wait*;
    (**wait for a signal in active state*)
  BEGIN CurTask.signal := FALSE;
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
    ASSERT(from.state = active);
    (*$P-*)
    from.adr := adr; from.state := sleep;
    (*A blocked task cannot select itself; avoid the general Pause path.*)
    to := FPtr; ASSERT(to # NIL);
    FPtr := to.next;
    to.next := NIL;
    to.state := active; CurTask := to;
    Coroutines.FastTransfer(from.handle, to.handle)
    (*$P+*)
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
      IF WPtr # NIL THEN TimerCheck END;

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
        s: Stack;
  BEGIN NEW(t); t.state := off; t.next := NIL; t.nextTime := 0;
    NEW(s); Coroutines.New(h, s.stk, t.handle);
    t.period := period;
    t.delay := 0;
    t.arg := arg
    RETURN t
  END NewTask;

  PROCEDURE Install* (T: Task);
  BEGIN
    IF T.state = off THEN
      T.state := idle; T.nextTime := 0; INC(NofTasks);
      EnQ(T)
    END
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
  FPtr := NIL; BPtr := NIL; WPtr := NIL; CurTask := NIL;
  ActCnt := 0;
  IdleTask := NewTask(Idle, 1000, 999); Install(IdleTask);
  WatchDog.SetHandler(Reset);
END COberon.
(* vim:set ts=2 sw=2 et: *)
