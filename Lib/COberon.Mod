MODULE COberon;
(*JG 6.9.90 / 23.9.93 / 13.8.94 *)
(*NW 14.4.2013 / 22.12.2013 *)
(*CFB Software 2019-2021*)
  IMPORT SYSTEM, Timers, WatchDog, Coroutines, FilePrefix;

  CONST
    off* = 0; idle* = 1; active* = 2; sleep* = 3; waiting* = 4; (*task states*)
    HiPri* = 0; LoPri* = 1;
    StackSize = Coroutines.MinStkSize;
    StackScale* = Coroutines.StackScale;

  TYPE
    Task* = POINTER TO TaskDesc;

    Resource* = Task;

    Procedure* = PROCEDURE;
    IdleWait* = PROCEDURE(milliseconds: INTEGER);

    Handler* = Coroutines.Coroutine;

    TaskDesc* = RECORD
      state*, nextTime*, period*, arg*, pri*: INTEGER;
      proc: Procedure;
      adr*: INTEGER;
      handle: Handler;
      next: Task;
      prefix*: ARRAY 4 OF CHAR  (*up to three characters followed by 0X*)
    END;

  VAR
    FPtr, BPtr: ARRAY 2 OF Task; (*one runnable FIFO per priority*)
    WPtr: ARRAY 2 OF Task;       (*one sorted timer queue per priority*)
    IdleTask: Task;
    idleDesc: TaskDesc;
    idleStack: ARRAY StackSize OF BYTE;
    waitIdle: IdleWait;
    NofTasks*: INTEGER;
    CurTask*: Task;
    Tasker: Coroutines.Coroutine;

  PROCEDURE* EnQ(T: Task);
    VAR pri: INTEGER;
  BEGIN pri := T.pri; T.state := idle; T.next := NIL;
    IF FPtr[pri] = NIL THEN FPtr[pri] := T ELSE BPtr[pri].next := T END;
    BPtr[pri] := T
  END EnQ;

  PROCEDURE TimerCheck(pri: INTEGER);
    VAR T: Task;
      now: INTEGER;
  BEGIN
    now := Timers.Time();
    WHILE (WPtr[pri] # NIL) & (WPtr[pri].nextTime <= now) DO
      T := WPtr[pri]; WPtr[pri] := T.next;
      EnQ(T)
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
  BEGIN
    IF T.state # sleep THEN
      ASSERT(T.state = waiting);
      Unlink(T)
    END;
    EnQ(T)
  END Wake;

  PROCEDURE WakeWithAdr*(T: Task; adr: INTEGER);
    (*Publish a notification even when expiry has already made T runnable.*)
  BEGIN ASSERT((T.state # off) & (T.state # active));
    T.adr := adr;
    IF (T.state = sleep) OR (T.state = waiting) THEN Wake(T) END
  END WakeWithAdr;

  PROCEDURE* TakeReady(from: Task): Task;
    (*Pause supplies its current task for possible requeueing. Callers check the result.*)
    VAR to, next: Task;
      pri: INTEGER;
  BEGIN
    IF (from # NIL) & (from.state = active) THEN
      pri := from.pri;
      from.state := idle; from.next := NIL;
      IF FPtr[pri] = NIL THEN FPtr[pri] := from ELSE BPtr[pri].next := from END;
      BPtr[pri] := from
    END;
    pri := HiPri; to := FPtr[HiPri];
    IF to = NIL THEN pri := LoPri; to := FPtr[LoPri] END;
    IF to # NIL THEN
      next := to.next; FPtr[pri] := next;
      IF next = NIL THEN BPtr[pri] := NIL END;
      to.next := NIL; to.state := active; CurTask := to
    END
    RETURN to
  END TakeReady;

  PROCEDURE Pause*;
    VAR from, to: Task;
  BEGIN
    from := CurTask; ASSERT(from # NIL); WatchDog.Poll;
    IF WPtr[HiPri] # NIL THEN TimerCheck(HiPri) END;
    IF (from = IdleTask) OR (from.state # active) OR (from.pri = HiPri) OR
        (FPtr[HiPri] # NIL) OR (WatchDog.SliceLeft = 0) THEN
      to := TakeReady(from); ASSERT(to # NIL);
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
    T := TakeReady(NIL); ASSERT(T # NIL);
    IF T.pri = LoPri THEN WatchDog.StartSlice END;
    Coroutines.FastTransfer(Tasker, T.handle)
  END Loop;

  PROCEDURE After*(t: INTEGER);
  BEGIN
    IF CurTask.state = waiting THEN Unlink(CurTask) END;
    CurTask.nextTime := t; WaitQ(CurTask); Pause
  END After;

  PROCEDURE Delay*(delay: INTEGER);
  BEGIN
    ASSERT(0 <= delay);
    After(Timers.Time() + delay)
  END Delay;

  PROCEDURE Sleep*(T: Task);
  BEGIN
    ASSERT((T # IdleTask) & (T.state # sleep) & (T.state # off));
    Unlink(T);
    T.state := sleep; Pause
  END Sleep;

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
    from := CurTask; ASSERT((from # NIL) & (from # IdleTask) & (from.state = active));
    (*The guard has validated the current task.*)
    (*$P-*)
    from.adr := adr; from.state := sleep;
    (*$P+*)
    IF WPtr[HiPri] # NIL THEN TimerCheck(HiPri) END;
    to := TakeReady(NIL); ASSERT(to # NIL);
    IF to.pri = LoPri THEN WatchDog.StartSlice END;
    (*Both task descriptors have been checked. Coroutines initializes FastTransfer.*)
    (*$P-*)
    Coroutines.FastTransfer(from.handle, to.handle)
    (*$P+*)
  END Suspend;

  PROCEDURE Submit*(adr: INTEGER);
  BEGIN CurTask.adr := adr
  END Submit;

  PROCEDURE SetIdleWait*(wait: IdleWait);
    (*Optional platform wait, called by Idle with no runnable work.
      The callback must return without switching coroutines.*)
  BEGIN waitIdle := wait
  END SetIdleWait;

  PROCEDURE IdleDelay(): INTEGER;
    VAR delay, left, now, pri: INTEGER;
  BEGIN
    delay := 10; now := Timers.Time();
    FOR pri := HiPri TO LoPri DO
      IF WPtr[pri] # NIL THEN
        left := WPtr[pri].nextTime - now;
        IF left < delay THEN delay := left END
      END
    END
    RETURN delay
  END IdleDelay;

  PROCEDURE Idle*;
    VAR delay: INTEGER;
  BEGIN
    REPEAT
      WatchDog.Reset;
      IF (waitIdle # NIL) & (CurTask = IdleTask) &
          (FPtr[HiPri] = NIL) & (FPtr[LoPri] = NIL) THEN
        delay := IdleDelay();
        IF delay > 0 THEN waitIdle(delay) END
      END;
      IF WPtr[LoPri] # NIL THEN TimerCheck(LoPri) END;
      Pause
    UNTIL FALSE
  END Idle;

  PROCEDURE NewTask*(VAR desc: TaskDesc; h: Procedure; period, arg: INTEGER): Task;
    (*Initialize caller-owned storage before publishing the task pointer.*)
    VAR t: Task;
  BEGIN t := SYSTEM.VAL(Task, SYSTEM.ADR(desc)); t.state := off; t.pri := LoPri;
    t.proc := h; t.handle := 0; t.next := NIL; t.nextTime := 0;
    t.period := period; t.arg := arg; t.adr := 0; t.prefix[0] := 0X
    RETURN t
  END NewTask;

  PROCEDURE SetPrefix*(prefix: ARRAY OF CHAR);
    VAR t: Task; i: INTEGER;
  BEGIN
    t := CurTask; ASSERT(t # NIL); i := 0;
    WHILE (i < LEN(prefix)) & (prefix[i] # 0X) DO
      ASSERT(i < LEN(t.prefix) - 1);
      t.prefix[i] := prefix[i]; INC(i)
    END;
    t.prefix[i] := 0X
  END SetPrefix;

  PROCEDURE ReadPrefix(VAR prefix: FilePrefix.Name);
  BEGIN
    IF CurTask = NIL THEN prefix[0] := 0X ELSE prefix := CurTask.prefix END
  END ReadPrefix;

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

  PROCEDURE InstallAt(T: Task; pri: INTEGER; VAR stack: ARRAY OF BYTE);
    (*Keep the same stack live across Remove and reinstall.*)
  BEGIN
    IF T.state = off THEN
      ASSERT((T # CurTask) OR (T.pri = pri));
      IF T.pri # pri THEN T.handle := 0 END;
      T.pri := pri;
      IF T.handle = 0 THEN
        ASSERT(LEN(stack) >= StackSize);
        IF pri = HiPri THEN Coroutines.New(HighTask, stack, T.handle)
        ELSE Coroutines.New(T.proc, stack, T.handle)
        END
      END;
      T.nextTime := 0; INC(NofTasks); EnQ(T)
    END
  END InstallAt;

  PROCEDURE InstallHi*(T: Task; VAR stack: ARRAY OF BYTE);
  BEGIN InstallAt(T, HiPri, stack)
  END InstallHi;

  PROCEDURE InstallLo*(T: Task; VAR stack: ARRAY OF BYTE);
  BEGIN InstallAt(T, LoPri, stack)
  END InstallLo;

  PROCEDURE Install*(T: Task; VAR stack: ARRAY OF BYTE);
    VAR pri: INTEGER;
  BEGIN
    pri := LoPri;
    IF CurTask # NIL THEN pri := CurTask.pri END;
    InstallAt(T, pri, stack)
  END Install;

  PROCEDURE Remove* (T: Task);
  BEGIN ASSERT(T # IdleTask);
    IF T.state # off THEN
      Unlink(T); T.state := off; DEC(NofTasks)
    END
  END Remove;

  PROCEDURE Reset*;
  BEGIN
    Coroutines.Restart(Loop)
  END Reset;

BEGIN Tasker := Coroutines.Current(); NofTasks := 0; waitIdle := NIL;
  FPtr[HiPri] := NIL; BPtr[HiPri] := NIL; WPtr[HiPri] := NIL;
  FPtr[LoPri] := NIL; BPtr[LoPri] := NIL; WPtr[LoPri] := NIL; CurTask := NIL;
  IdleTask := NewTask(idleDesc, Idle, 1000, 999); InstallLo(IdleTask, idleStack);
  FilePrefix.SetSource(ReadPrefix);
  WatchDog.SetHandler(Reset);
END COberon.
(* vim:set ts=2 sw=2 et: *)
