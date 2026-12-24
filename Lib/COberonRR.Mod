MODULE COberonRR;
(*Cooperative round-robin variant of COberon.
  JG 6.9.90 / 23.9.93 / 13.8.94; NW 14.4.2013 / 22.12.2013;
  CFB Software 2019-2021*)
  IMPORT SYSTEM, Timers, WatchDog, Coroutines, FilePrefix;

  CONST
    off* = 0; idle* = 1; active* = 2; sleep* = 3; waiting* = 4;
    HiPri* = 0; LoPri* = 1; (*Compatibility values; every task reports LoPri.*)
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
      prefix*: ARRAY 4 OF CHAR
    END;

  VAR
    tail: Task; (*tail.next is Idle.*)
    IdleTask: Task;
    idleDesc: TaskDesc;
    idleStack: ARRAY StackSize OF BYTE;
    waitIdle: IdleWait;
    NofTasks*: INTEGER;
    CurTask*: Task;
    Tasker: Coroutines.Coroutine;

  PROCEDURE Wake*(T: Task);
  BEGIN
    IF T.state # sleep THEN ASSERT(T.state = waiting) END;
    (*The state check has validated the descriptor.*)
    (*$P-*)
    T.state := idle
    (*$P+*)
  END Wake;

  PROCEDURE WakeWithAdr*(T: Task; adr: INTEGER);
  BEGIN
    ASSERT((T.state # off) & (T.state # active));
    T.adr := adr; T.state := idle
  END WakeWithAdr;

  PROCEDURE* NextTask(to: Task): Task;
    VAR state: INTEGER;
  BEGIN
    (*Idle is always installed and runnable. Timed waiters run their checks.*)
    REPEAT to := to.next; state := to.state UNTIL state # sleep;
    CurTask := to;
    IF state = idle THEN to.state := active END
    RETURN to
  END NextTask;

  PROCEDURE Pause*;
    VAR from, to: Task;
  BEGIN
    from := CurTask; ASSERT(from # NIL); WatchDog.Poll;
    IF from.state = active THEN from.state := idle END;
    to := NextTask(from);
    (*$P-*)
    IF to # from THEN Coroutines.FastTransfer(from.handle, to.handle) END
    (*$P+*)
  END Pause;

  PROCEDURE Loop*;
    VAR to: Task;
  BEGIN
    (*Start with Idle, which arms the watchdog before application code runs.*)
    to := CurTask;
    IF to = NIL THEN to := tail END;
    to := NextTask(to);
    Coroutines.FastTransfer(Tasker, to.handle)
  END Loop;

  PROCEDURE WaitUntil(t: INTEGER);
    VAR T: Task;
  BEGIN
    T := CurTask; ASSERT(T.state = active);
    T.nextTime := t; T.state := waiting;
    REPEAT Pause UNTIL (T.state # waiting) OR (Timers.Time() >= T.nextTime);
    T.state := active
  END WaitUntil;

  PROCEDURE After*(t: INTEGER);
  BEGIN
    ASSERT(t >= Timers.Time());
    WaitUntil(t)
  END After;

  PROCEDURE Delay*(delay: INTEGER);
  BEGIN
    ASSERT(delay >= 0);
    WaitUntil(Timers.Time() + delay)
  END Delay;

  PROCEDURE Sleep*(T: Task);
  BEGIN
    ASSERT((T # IdleTask) & (T.state # sleep) & (T.state # off));
    T.state := sleep; Pause
  END Sleep;

  PROCEDURE Get*(VAR R: Resource);
  BEGIN
    IF R # CurTask THEN
      WHILE R # NIL DO Pause END;
      R := CurTask
    END
  END Get;

  PROCEDURE Release*(VAR R: Resource);
  BEGIN ASSERT(R = CurTask); R := NIL
  END Release;

  PROCEDURE Stop*;
  BEGIN Sleep(CurTask)
  END Stop;

  PROCEDURE Suspend*(adr: INTEGER);
    VAR from, to: Task;
  BEGIN
    from := CurTask; ASSERT((from # NIL) & (from # IdleTask));
    (*Idle guarantees a runnable successor after the current task parks.*)
    (*$P-*)
    from.adr := adr; from.state := sleep;
    WatchDog.Poll;
    to := NextTask(from);
    Coroutines.FastTransfer(from.handle, to.handle)
    (*$P+*)
  END Suspend;

  PROCEDURE Submit*(adr: INTEGER);
  BEGIN CurTask.adr := adr
  END Submit;

  PROCEDURE SetIdleWait*(wait: IdleWait);
    (*The optional callback must return without switching coroutines.*)
  BEGIN waitIdle := wait
  END SetIdleWait;

  PROCEDURE IdleDelay(): INTEGER;
    VAR T: Task; delay, left, now: INTEGER;
  BEGIN
    delay := 10; now := Timers.Time(); T := IdleTask.next;
    WHILE (T # IdleTask) & (delay > 0) DO
      IF T.state = waiting THEN
        left := T.nextTime - now;
        IF left < delay THEN delay := left END
      ELSIF T.state = idle THEN delay := 0
      END;
      T := T.next
    END
    RETURN delay
  END IdleDelay;

  PROCEDURE Idle*;
    VAR delay: INTEGER;
  BEGIN
    REPEAT
      WatchDog.Reset;
      IF (waitIdle # NIL) & (CurTask = IdleTask) THEN
        delay := IdleDelay();
        IF delay > 0 THEN waitIdle(delay) END
      END;
      Pause
    UNTIL FALSE
  END Idle;

  PROCEDURE NewTask*(VAR desc: TaskDesc; h: Procedure; period, arg: INTEGER): Task;
    VAR T: Task;
  BEGIN
    T := SYSTEM.VAL(Task, SYSTEM.ADR(desc)); T.state := off; T.pri := LoPri;
    T.proc := h; T.handle := 0; T.next := NIL; T.nextTime := 0;
    T.period := period; T.arg := arg; T.adr := 0; T.prefix[0] := 0X
  RETURN T
  END NewTask;

  PROCEDURE SetPrefix*(prefix: ARRAY OF CHAR);
    VAR T: Task; i: INTEGER;
  BEGIN
    T := CurTask; ASSERT(T # NIL);
    IF LEN(prefix) <= LEN(T.prefix) THEN
      T.prefix := prefix
    ELSE
      (*Array assignment checks the source capacity, even for a short string.*)
      i := 0;
      WHILE prefix[i] # 0X DO
        ASSERT(i < LEN(T.prefix) - 1);
        T.prefix[i] := prefix[i]; INC(i)
      END;
      T.prefix[i] := 0X
    END
  END SetPrefix;

  PROCEDURE ReadPrefix(VAR prefix: FilePrefix.Name);
  BEGIN
    IF CurTask = NIL THEN prefix[0] := 0X ELSE prefix := CurTask.prefix END
  END ReadPrefix;

  PROCEDURE RunTask;
  BEGIN
    REPEAT
      CurTask.proc;
      IF CurTask.state = active THEN
        IF CurTask.period > 0 THEN Delay(CurTask.period) ELSE Stop END
      ELSE Pause
      END
    UNTIL FALSE
  END RunTask;

  PROCEDURE Install*(T: Task; VAR stack: ARRAY OF BYTE);
    (*Keep the descriptor and its stack alive across Remove and reinstall.*)
  BEGIN
    IF T.state = off THEN
      IF T.handle = 0 THEN
        ASSERT(LEN(stack) >= StackSize);
        Coroutines.New(RunTask, stack, T.handle)
      END;
      T.state := idle; T.nextTime := 0;
      T.next := tail.next; tail.next := T; tail := T;
      INC(NofTasks)
    END
  END Install;

  PROCEDURE InstallHi*(T: Task; VAR stack: ARRAY OF BYTE);
  BEGIN Install(T, stack)
  END InstallHi;

  PROCEDURE InstallLo*(T: Task; VAR stack: ARRAY OF BYTE);
  BEGIN Install(T, stack)
  END InstallLo;

  PROCEDURE Remove*(T: Task);
    (*Self-removal yields immediately and resumes here after reinstallation.*)
    VAR previous, to: Task;
  BEGIN
    ASSERT(T # IdleTask);
    IF T.state # off THEN
      previous := IdleTask;
      WHILE (previous.next # T) & (previous.next # IdleTask) DO previous := previous.next END;
      ASSERT(previous.next = T);
      previous.next := T.next;
      IF tail = T THEN tail := previous END;
      T.next := NIL; T.state := off; DEC(NofTasks);
      IF T = CurTask THEN
        WatchDog.Poll;
        to := NextTask(previous);
        Coroutines.FastTransfer(T.handle, to.handle)
      END
    END
  END Remove;

  PROCEDURE RestartLoop;
    VAR interrupted: Task;
  BEGIN
    (*The interrupted coroutine has no continuation to save.*)
    interrupted := CurTask; CurTask := NIL;
    IF interrupted = IdleTask THEN
      Coroutines.New(Idle, idleStack, IdleTask.handle); IdleTask.state := idle
    ELSIF interrupted # NIL THEN
      Remove(interrupted); interrupted.handle := 0
    END;
    Loop
  END RestartLoop;

  PROCEDURE Reset*;
  BEGIN Coroutines.Restart(RestartLoop)
  END Reset;

BEGIN
  Tasker := Coroutines.Current(); waitIdle := NIL; CurTask := NIL;
  IdleTask := NewTask(idleDesc, Idle, 1000, 999);
  Coroutines.New(Idle, idleStack, IdleTask.handle);
  IdleTask.state := idle; IdleTask.next := IdleTask;
  tail := IdleTask; NofTasks := 1;
  FilePrefix.SetSource(ReadPrefix);
  WatchDog.SetHandler(Reset)
END COberonRR.
