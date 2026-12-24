MODULE RS232Test;
  IMPORT Main, MainDebug, O := COberon, Out, Input, RS232, WatchDog;
  VAR
    runDesc, tickerDesc, highDesc: O.TaskDesc;
    runStack, tickerStack, highStack: ARRAY 256 OF BYTE;
    high: O.Task; ticks: INTEGER; done: BOOLEAN;

  PROCEDURE Ticker;
  BEGIN REPEAT INC(ticks); O.Delay(0) UNTIL FALSE
  END Ticker;

  PROCEDURE High;
    VAR i: INTEGER; ch: CHAR;
  BEGIN
    (*No RX task is needed; all byte values and ring wrap are exercised.*)
    FOR i := 0 TO 255 DO Input.Read(ch); ASSERT(ORD(ch) = i) END;
    ASSERT(Input.Available() = 0);
    Out.String("RS232 HIGH:");
    FOR i := 1 TO 240 DO Out.Char("H") END;
    Out.Ln; RS232.Flush; done := TRUE
  END High;

  PROCEDURE Run;
    VAR i, before: INTEGER;
  BEGIN
    WatchDog.Disable;
    ASSERT(Input.Available() = 0);
    (*The initially empty transmitter has already stopped by this dispatch.*)
    FOR i := 1 TO 80 DO RS232.PutCh("#") END;
    ASSERT(RS232.Full()); RS232.ResetTx; ASSERT(~RS232.Full());
    Out.String("RS232 LOW:");
    before := ticks;
    FOR i := 1 TO 240 DO Out.Char("L") END;
    Out.Ln; RS232.Flush; ASSERT(ticks > before);
    (*Queue/wake/flush again after the worker has returned to sleep.*)
    O.Delay(3); Out.String("RS232 WAKE"); Out.Ln; RS232.Flush;
    RS232.ResetRx;
    high := O.NewTask(highDesc, High, 0, 0); O.InstallHi(high, highStack);
    Out.String("RS232 RX WAIT"); Out.Ln; RS232.Flush;
    before := ticks;
    REPEAT O.Delay(1) UNTIL done;
    ASSERT(ticks > before);
    Out.String("RS232Test PASS"); Out.Ln; RS232.Flush; Main.Abort
  END Run;
BEGIN
  ticks := 0; done := FALSE;
  Out.Init(RS232.PutCh); Input.Init(RS232.GetCh, RS232.Available);
  O.InstallLo(O.NewTask(runDesc, Run, 0, 0), runStack);
  O.InstallLo(O.NewTask(tickerDesc, Ticker, 0, 0), tickerStack); O.Loop
END RS232Test.
