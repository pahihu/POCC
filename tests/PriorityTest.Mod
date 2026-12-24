MODULE PriorityTest;
  IMPORT Main, MainDebug, Out, O := COberon, Coroutines, Storage;
  VAR h1, h2, child, explicitLo, inheritedLo, responder, burst, removed: O.Task;
    trace, stack, step, runs: INTEGER;
    armed: BOOLEAN;

  PROCEDURE Child;
  BEGIN
    ASSERT((O.CurTask = child) & (child.pri = O.HiPri));
    trace := trace * 10 + 4
  END Child;

  PROCEDURE ExplicitLo;
  BEGIN
    ASSERT(O.CurTask.pri = O.LoPri); trace := trace * 10 + 5; O.Stop
  END ExplicitLo;

  PROCEDURE InheritedLo;
  BEGIN
    ASSERT(O.CurTask.pri = O.LoPri); trace := trace * 10 + 6; O.Stop
  END InheritedLo;

  PROCEDURE H1;
  BEGIN
    ASSERT((O.CurTask = h1) & (h1.pri = O.HiPri));
    trace := 1;
    O.Install(child); ASSERT(child.pri = O.HiPri);
    O.InstallLo(explicitLo); ASSERT(explicitLo.pri = O.LoPri);
    O.Pause; ASSERT((trace = 1));
    trace := trace * 10 + 2
  END H1;

  PROCEDURE H2;
  BEGIN trace := trace * 10 + 3 END H2;

  PROCEDURE Responder;
  BEGIN
    IF armed THEN
      ASSERT((step = 2)); step := 3
    END
  END Responder;

  PROCEDURE Burst;
  BEGIN
    ASSERT((Coroutines.Current() < stack) & (Coroutines.Current() > stack - 128));
    step := 1;
    O.Wake(responder); O.Pause;
    ASSERT((step = 1)); step := 2
  END Burst;

  PROCEDURE Removed;
  BEGIN INC(runs) END Removed;

  PROCEDURE Check;
    VAR me: O.Task;
      allocated, count: INTEGER;
  BEGIN me := O.CurTask;
    ASSERT((me.pri = O.LoPri) & (trace = 1234));
    ASSERT((h1.state = O.sleep) & (h2.state = O.sleep) & (child.state = O.sleep));
    O.Install(inheritedLo); ASSERT(inheritedLo.pri = O.LoPri);
    O.Pause; ASSERT(trace = 123456); ASSERT(O.CurTask = me);

    (*High-priority installations allocate no coroutine stack. All high
      callbacks complete before the low-priority transfer in Pause.*)
    allocated := Storage.allocated; count := O.NofTasks;
    O.InstallHi(burst); ASSERT(Storage.allocated = allocated);
    ASSERT(O.NofTasks = count + 1);
    O.InstallLo(burst); ASSERT(burst.pri = O.HiPri);
    ASSERT(O.NofTasks = count + 1); (*Already installed: no priority change.*)
    armed := TRUE; stack := Coroutines.Current();
    O.Pause; ASSERT((step = 3) & (O.CurTask = me));
    ASSERT((burst.state = O.sleep) & (responder.state = O.sleep));

    (*Remove and reinsert high FIFO entries, including its tail.*)
    O.InstallHi(removed); O.Remove(removed); ASSERT(removed.state = O.off);
    O.Pause; ASSERT(runs = 0);
    O.InstallHi(removed); O.Sleep(removed); ASSERT(removed.state = O.sleep);
    ASSERT(runs = 0); O.Wake(removed); O.Pause; ASSERT(runs = 1);
    O.Wake(removed); O.Pause; ASSERT(runs = 2);
    count := O.NofTasks; O.Remove(removed); ASSERT(O.NofTasks = count - 1);
    Out.String("PriorityTest PASS"); Out.Ln; Main.Abort
  END Check;
BEGIN
  trace := 0; step := 0; runs := 0; armed := FALSE;
  h1 := O.NewTask(H1, 0, 0); h2 := O.NewTask(H2, 0, 0);
  child := O.NewTask(Child, 0, 0); explicitLo := O.NewTask(ExplicitLo, 0, 0);
  inheritedLo := O.NewTask(InheritedLo, 0, 0);
  responder := O.NewTask(Responder, 0, 0); burst := O.NewTask(Burst, 0, 0);
  removed := O.NewTask(Removed, 0, 0);
  O.Install(O.NewTask(Check, 0, 0)); (*No current task defaults to LoPri.*)
  O.InstallHi(h1); O.InstallHi(h2); O.InstallHi(responder); O.Loop
END PriorityTest.
