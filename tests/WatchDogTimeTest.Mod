MODULE WatchDogTimeTest;
  IMPORT Main, MainDebug, Out, WatchDog, Timers, UART;
  VAR seconds, millis, start, elapsed, ticks: INTEGER;
BEGIN Out.Init(UART.PutCh);
  (*Timekeeping remains enabled when watchdog resets are disabled.*)
  WatchDog.Disable;
  Main.DisableINT;
  WatchDog.SetSeconds(100);
  ASSERT(WatchDog.Seconds = 100);
  millis := WatchDog.Milliseconds;
  ASSERT((millis >= 0) & (millis < 1000));
  start := Timers.Time();
  Main.EnableINT;

  REPEAT UNTIL WatchDog.Seconds # 100;
  Main.DisableINT;
  elapsed := Timers.Time() - start;
  ASSERT(WatchDog.Seconds = 101);
  ASSERT(WatchDog.Milliseconds = 0);
  ASSERT((elapsed >= 998 - millis) & (elapsed <= 1002 - millis));

  (*SetSeconds changes only the seconds field, including mid-second.*)
  WatchDog.SetSeconds(500);
  ASSERT((WatchDog.Seconds = 500) & (WatchDog.Milliseconds = 0));
  Main.EnableINT;
  Timers.MSecDelay(10);
  Main.DisableINT;
  millis := WatchDog.Milliseconds;
  ASSERT((millis >= 9) & (millis <= 11));
  WatchDog.SetSeconds(2000);
  ASSERT((WatchDog.Seconds = 2000) & (WatchDog.Milliseconds = millis));
  seconds := WatchDog.Seconds; start := Timers.Time();
  Main.EnableINT;

  (*Check a complete second plus a fractional interval against hardware time.*)
  Timers.MSecDelay(1025);
  Main.DisableINT;
  elapsed := Timers.Time() - start;
  ticks := (WatchDog.Seconds - seconds) * 1000 + WatchDog.Milliseconds - millis;
  ASSERT((ticks >= elapsed - 2) & (ticks <= elapsed + 2));
  ASSERT(WatchDog.Seconds = seconds + 1);
  ASSERT((WatchDog.Milliseconds >= 0) & (WatchDog.Milliseconds < 1000));

  (*Setting backwards is supported. Watchdog/slice control does not set time.*)
  millis := WatchDog.Milliseconds;
  WatchDog.SetSeconds(7); WatchDog.Reset; WatchDog.Disable; WatchDog.StartSlice;
  ASSERT((WatchDog.Seconds = 7) & (WatchDog.Milliseconds = millis));
  Main.EnableINT;
  Out.String("WatchDogTimeTest PASS"); Out.Ln; Main.Abort
END WatchDogTimeTest.
