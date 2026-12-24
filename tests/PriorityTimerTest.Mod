MODULE PriorityTimerTest;
  IMPORT TestSupport, Main, MainDebug, Out, O := COberon, Timers, UART;
  VAR
    checkDesc, lowDesc, periodicDesc, sleepingDesc: O.TaskDesc;
    checkStack, lowStack, periodicStack, sleepingStack: ARRAY 256 OF BYTE;
    cancelledDesc: O.TaskDesc;
    cancelledStack: ARRAY 256 OF BYTE;
    highDesc: ARRAY 3 OF O.TaskDesc;
    highStack: ARRAY 3, 256 OF BYTE;
    high: ARRAY 3 OF O.Task;
    calls: ARRAY 3 OF INTEGER;
    low, periodic, sleeping, cancelled: O.Task;
    deadline, order, lowRuns, ticks, lastTick, stoppedRuns, cancelledRuns: INTEGER;

  PROCEDURE High;
    VAR i: INTEGER;
  BEGIN i := O.CurTask.arg;
    ASSERT(O.CurTask.pri = O.HiPri); INC(calls[i]);
    O.After(deadline + (i + 1) * 20);
    ASSERT(calls[i] = 1); (*Resumes here, not at the procedure entry.*)
    INC(calls[i]); order := order * 10 + i + 1
  END High;

  PROCEDURE Low;
  BEGIN
    REPEAT
      O.After(deadline + 10); INC(lowRuns); O.Stop
    UNTIL FALSE
  END Low;

  PROCEDURE Periodic;
  BEGIN
    ASSERT(O.CurTask = periodic);
    IF ticks > 0 THEN ASSERT(Timers.Time() - lastTick >= 5) END;
    lastTick := Timers.Time(); INC(ticks);
    IF ticks = 3 THEN O.Remove(O.CurTask) END
  END Periodic;

  PROCEDURE Sleeping;
  BEGIN
    INC(stoppedRuns);
    O.Delay(50); O.Stop (*Stop cancels a timer scheduled by this handler.*)
  END Sleeping;

  PROCEDURE Cancelled;
  BEGIN INC(cancelledRuns); O.After(Timers.Time() + 50); O.Remove(O.CurTask) END Cancelled;

  PROCEDURE Check;
    VAR i, j, saved: INTEGER;
  BEGIN
    deadline := Timers.Time();
    O.InstallHi(high[2], highStack[2]); O.InstallHi(high[0], highStack[0]); O.InstallHi(high[1], highStack[1]);
    O.InstallLo(low, lowStack); O.Delay(70);
    ASSERT((order = 123) & (lowRuns = 1));
    FOR i := 0 TO 2 DO ASSERT((calls[i] = 2) & (high[i].state = O.sleep)) END;

    (*Wake the head, middle and tail of the high timer queue in separate
      rounds, while a low timer independently expires. No stale wake later.*)
    FOR j := 0 TO 2 DO
      order := 0; deadline := Timers.Time();
      FOR i := 0 TO 2 DO calls[i] := 0; O.Wake(high[i]) END;
      O.Wake(low); TestSupport.Yield;
      FOR i := 0 TO 2 DO ASSERT(high[i].state = O.waiting) END;
      O.Wake(high[j]); TestSupport.Yield;
      ASSERT((calls[j] = 2) & (order = j + 1));
      O.Delay(70);
      FOR i := 0 TO 2 DO ASSERT((calls[i] = 2) & (high[i].state = O.sleep)) END;
      ASSERT(lowRuns = j + 2)
    END;

    (*Remove/sleep high timer waiters without disturbing other queues.*)
    deadline := Timers.Time();
    FOR i := 0 TO 2 DO calls[i] := 0; O.Wake(high[i]) END;
    TestSupport.Yield;
    O.Remove(high[1]); O.Sleep(high[0]); O.Remove(high[2]); O.Delay(70);
    FOR i := 0 TO 2 DO ASSERT(calls[i] = 1) END;
    ASSERT((high[0].state = O.sleep) & (high[1].state = O.off) & (high[2].state = O.off));

    O.InstallHi(periodic, periodicStack); O.InstallHi(sleeping, sleepingStack); O.InstallHi(cancelled, cancelledStack);
    O.Delay(80); ASSERT((ticks = 3) & (periodic.state = O.off));
    ASSERT((stoppedRuns = 1) & (sleeping.state = O.sleep));
    ASSERT((cancelledRuns = 1) & (cancelled.state = O.off));
    saved := ticks; O.Delay(20); ASSERT(ticks = saved);
    Out.String("PriorityTimerTest PASS"); Out.Ln; Main.Abort
  END Check;
BEGIN Out.Init(UART.PutCh);
  order := 0; lowRuns := 0; ticks := 0; stoppedRuns := 0; cancelledRuns := 0;
  calls[0] := 0; calls[1] := 0; calls[2] := 0;
  high[0] := O.NewTask(highDesc[0], High, 0, 0); high[1] := O.NewTask(highDesc[1], High, 0, 1);
  high[2] := O.NewTask(highDesc[2], High, 0, 2);
  low := O.NewTask(lowDesc, Low, 0, 0); periodic := O.NewTask(periodicDesc, Periodic, 5, 0);
  sleeping := O.NewTask(sleepingDesc, Sleeping, 0, 0); cancelled := O.NewTask(cancelledDesc, Cancelled, 0, 0);
  O.InstallLo(O.NewTask(checkDesc, Check, 0, 0), checkStack); O.Loop
END PriorityTimerTest.
