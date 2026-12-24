MODULE TimeSliceTest;
  IMPORT Main, MainDebug, Out, O := COberon, WatchDog, Channels, UART;
  VAR a, b, c, high, blocker, timed: O.Task;
    channel: Channels.Channel;
    bRuns, cRuns, highRuns: INTEGER;
    sawDelay, sawChannel, timerFired: BOOLEAN;

  PROCEDURE B;
  BEGIN INC(bRuns); O.Stop END B;

  PROCEDURE C;
  BEGIN INC(cRuns); O.Stop END C;

  PROCEDURE High;
  BEGIN INC(highRuns) END High;

  PROCEDURE Timed;
  BEGIN
    O.Delay(1);
    ASSERT(WatchDog.SliceLeft > 0); timerFired := TRUE
  END Timed;

  PROCEDURE Blocker;
  BEGIN
    ASSERT(a.state = O.waiting); sawDelay := TRUE; O.Stop;
    ASSERT(a.state = O.sleep);
    Channels.SendInt(channel, 42); sawChannel := TRUE; O.Stop
  END Blocker;

  PROCEDURE A;
    VAR i, value: INTEGER;
  BEGIN
    ASSERT(WatchDog.SliceLeft > 0);
    FOR i := 1 TO 10 DO
      O.Pause; ASSERT((bRuns = 0) & (cRuns = 0))
    END;
    (*The interrupt expires the slice, but never transfers coroutines.*)
    WHILE WatchDog.SliceLeft # 0 DO END;
    ASSERT((bRuns = 0) & (cRuns = 0));
    O.Pause;
    ASSERT((bRuns = 1) & (cRuns = 1));
    ASSERT((O.CurTask = a) & (WatchDog.SliceLeft > 0));

    (*Runnable HiPri work wins even with budget left.*)
    O.InstallHi(high); O.Pause; ASSERT(highRuns = 1);
    ASSERT(WatchDog.SliceLeft > 0);
    O.Wake(high); O.Pause; ASSERT(highRuns = 2);

    (*Timer and channel blocking ignore the remaining budget.*)
    O.InstallLo(blocker); ASSERT(WatchDog.SliceLeft > 0);
    O.Delay(3); ASSERT(sawDelay);
    O.Wake(blocker); ASSERT(WatchDog.SliceLeft > 0);
    value := Channels.ReceiveInt(channel);
    ASSERT((value = 42) & sawChannel & (channel = NIL));

    (*A high timer is serviced at Pause without waiting for LoPri expiry.*)
    O.InstallHi(timed); O.Pause;
    REPEAT O.Pause UNTIL timerFired;
    ASSERT(O.CurTask = a);
    Out.String("TimeSliceTest PASS"); Out.Ln; Main.Abort
  END A;
BEGIN Out.Init(UART.PutCh);
  bRuns := 0; cRuns := 0; highRuns := 0;
  sawDelay := FALSE; sawChannel := FALSE; timerFired := FALSE;
  Channels.Init(channel);
  a := O.NewTask(A, 0, 0); b := O.NewTask(B, 0, 0); c := O.NewTask(C, 0, 0);
  high := O.NewTask(High, 0, 0); blocker := O.NewTask(Blocker, 0, 0);
  timed := O.NewTask(Timed, 0, 0);
  O.InstallLo(a); O.InstallLo(b); O.InstallLo(c); O.Loop
END TimeSliceTest.
