MODULE PriorityTest;
  IMPORT TestSupport, Main, MainDebug, Out, O := COberon, Storage, UART;
  VAR
    checkDesc, h1Desc, h2Desc, childDesc: O.TaskDesc;
    checkStack, h1Stack, h2Stack, childStack: ARRAY 256 OF BYTE;
    explicitLoDesc, inheritedLoDesc, responderDesc, burstDesc: O.TaskDesc;
    explicitLoStack, inheritedLoStack, responderStack, burstStack: ARRAY 256 OF BYTE;
    removedDesc: O.TaskDesc;
    removedStack: ARRAY 256 OF BYTE;
    h1, h2, child, explicitLo, inheritedLo, responder, burst, removed: O.Task;
    trace, step, runs: INTEGER;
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
    O.Install(child, childStack); ASSERT(child.pri = O.HiPri);
    O.InstallLo(explicitLo, explicitLoStack); ASSERT(explicitLo.pri = O.LoPri);
    O.Pause; ASSERT(trace = 134);
    trace := trace * 10 + 2
  END H1;

  PROCEDURE H2;
  BEGIN trace := trace * 10 + 3 END H2;

  PROCEDURE Responder;
  BEGIN
    IF armed THEN
      ASSERT(step = 1); step := 3
    END
  END Responder;

  PROCEDURE Burst;
  BEGIN
    step := 1;
    O.Wake(responder); O.Pause;
    ASSERT(step = 3); step := 2
  END Burst;

  PROCEDURE Removed;
  BEGIN INC(runs) END Removed;

  PROCEDURE Check;
    VAR me: O.Task;
      allocated, count: INTEGER;
  BEGIN me := O.CurTask;
    ASSERT((me.pri = O.LoPri) & (trace = 1342));
    ASSERT((h1.state = O.sleep) & (h2.state = O.sleep) & (child.state = O.sleep));
    O.Install(inheritedLo, inheritedLoStack); ASSERT(inheritedLo.pri = O.LoPri);
    TestSupport.Yield; ASSERT(trace = 134256); ASSERT(O.CurTask = me);

    (*High tasks now have private coroutine stacks and can yield to peers.*)
    allocated := Storage.allocated; count := O.NofTasks;
    O.InstallHi(burst, burstStack); ASSERT(Storage.allocated = allocated);
    ASSERT(O.NofTasks = count + 1);
    O.InstallLo(burst, burstStack); ASSERT(burst.pri = O.HiPri);
    ASSERT(O.NofTasks = count + 1); (*Already installed: no priority change.*)
    armed := TRUE;
    TestSupport.Yield; ASSERT((step = 2) & (O.CurTask = me));
    ASSERT((burst.state = O.sleep) & (responder.state = O.sleep));

    (*Remove and reinsert high FIFO entries, including its tail.*)
    O.InstallHi(removed, removedStack); O.Remove(removed); ASSERT(removed.state = O.off);
    TestSupport.Yield; ASSERT(runs = 0);
    O.InstallHi(removed, removedStack); O.Sleep(removed); ASSERT(removed.state = O.sleep);
    ASSERT(runs = 0); O.Wake(removed); TestSupport.Yield; ASSERT(runs = 1);
    O.Wake(removed); TestSupport.Yield; ASSERT(runs = 2);
    count := O.NofTasks; O.Remove(removed); ASSERT(O.NofTasks = count - 1);
    Out.String("PriorityTest PASS"); Out.Ln; Main.Abort
  END Check;
BEGIN Out.Init(UART.PutCh);
  trace := 0; step := 0; runs := 0; armed := FALSE;
  h1 := O.NewTask(h1Desc, H1, 0, 0); h2 := O.NewTask(h2Desc, H2, 0, 0);
  child := O.NewTask(childDesc, Child, 0, 0); explicitLo := O.NewTask(explicitLoDesc, ExplicitLo, 0, 0);
  inheritedLo := O.NewTask(inheritedLoDesc, InheritedLo, 0, 0);
  responder := O.NewTask(responderDesc, Responder, 0, 0); burst := O.NewTask(burstDesc, Burst, 0, 0);
  removed := O.NewTask(removedDesc, Removed, 0, 0);
  O.Install(O.NewTask(checkDesc, Check, 0, 0), checkStack); (*No current task defaults to LoPri.*)
  O.InstallHi(h1, h1Stack); O.InstallHi(h2, h2Stack); O.InstallHi(responder, responderStack); O.Loop
END PriorityTest.
