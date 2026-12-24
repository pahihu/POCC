MODULE SchedulerTest;
  IMPORT TestSupport, Main, MainDebug, Out, O := COberon, Timers, UART;
  VAR
    checkDesc, removedDesc, aDesc, bDesc: O.TaskDesc;
    checkStack, removedStack, aStack, bStack: ARRAY 256 OF BYTE;
    cDesc, timerADesc, timerBDesc, timerCDesc: O.TaskDesc;
    cStack, timerAStack, timerBStack, timerCStack: ARRAY 256 OF BYTE;
    a, b, c, timerA, timerB, timerC: O.Task;
    trace, order, deadline: INTEGER;

  PROCEDURE A;
  BEGIN
    trace := trace * 10 + 1; TestSupport.Yield;
    trace := trace * 10 + 4; O.Stop;
    trace := trace * 10 + 7; O.Stop;
    Main.Abort
  END A;

  PROCEDURE B;
  BEGIN
    trace := trace * 10 + 2; TestSupport.Yield;
    trace := trace * 10 + 5; O.Stop;
    trace := trace * 10 + 8; O.Stop;
    Main.Abort
  END B;

  PROCEDURE C;
  BEGIN
    trace := trace * 10 + 3; TestSupport.Yield;
    trace := trace * 10 + 6; O.Stop;
    trace := trace * 10 + 9; O.Stop;
    Main.Abort
  END C;

  PROCEDURE TA;
  BEGIN O.After(deadline + 30); order := order * 10 + 3; O.Stop END TA;
  PROCEDURE TB;
  BEGIN O.After(deadline + 10); order := order * 10 + 1; O.Stop END TB;
  PROCEDURE TC;
  BEGIN O.After(deadline + 20); order := order * 10 + 2; O.Stop END TC;

  PROCEDURE Check;
    VAR t: INTEGER; removed: O.Task;
  BEGIN
    ASSERT(trace = 123); TestSupport.Yield;
    ASSERT(trace = 123456);
    ASSERT((a.state = O.sleep) & (b.state = O.sleep) & (c.state = O.sleep));
    O.Wake(b); O.Wake(a); O.Wake(c); TestSupport.Yield;
    ASSERT(trace = 123456879);
    t := Timers.Time(); O.Delay(5); ASSERT(Timers.Time() - t >= 5);
    O.Delay(0); O.After(Timers.Time() - 1);
    deadline := Timers.Time();
    O.Install(timerA, timerAStack); O.Install(timerB, timerBStack); O.Install(timerC, timerCStack);
    O.Delay(40); ASSERT(order = 123);
    (*Remove a ready task and reinstall it at the tail.*)
    O.Wake(a); O.Wake(b); O.Remove(a); ASSERT(a.state = O.off);
    O.Sleep(b); ASSERT(b.state = O.sleep);
    (*Remove a timer waiter from the sorted waiting list.*)
    deadline := Timers.Time();
    removed := O.NewTask(removedDesc, TA, 0, 0); O.Install(removed, removedStack); TestSupport.Yield;
    ASSERT(removed.state = O.waiting); O.Remove(removed);
    ASSERT(removed.state = O.off); O.Delay(40); ASSERT(order = 123);
    (*The original sleepers stay out of the timer queue.*)
    ASSERT((b.state = O.sleep) & (c.state = O.sleep));
    Out.String("SchedulerTest PASS"); Out.Ln;
    Main.Abort
  END Check;
BEGIN Out.Init(UART.PutCh);
  trace := 0; order := 0;
  a := O.NewTask(aDesc, A, 0, 0); b := O.NewTask(bDesc, B, 0, 0); c := O.NewTask(cDesc, C, 0, 0);
  timerA := O.NewTask(timerADesc, TA, 0, 0); timerB := O.NewTask(timerBDesc, TB, 0, 0); timerC := O.NewTask(timerCDesc, TC, 0, 0);
  O.Install(a, aStack); O.Install(b, bStack); O.Install(c, cStack); O.Install(O.NewTask(checkDesc, Check, 0, 0), checkStack);
  O.Loop
END SchedulerTest.
