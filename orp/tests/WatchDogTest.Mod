MODULE WatchDogTest;
  IMPORT Main, MainDebug, Out, WatchDog, Timers, UART;
  VAR fired, i: INTEGER;
  PROCEDURE Fired;
  BEGIN INC(fired) END Fired;
BEGIN Out.Init(UART.PutCh);
  fired := 0; WatchDog.SetHandler(Fired);
  WatchDog.Disable; WatchDog.StartSlice;
  ASSERT(WatchDog.SliceLeft = WatchDog.TimeSlice);
  Timers.MSecDelay(3); ASSERT(WatchDog.SliceLeft = 0);
  Timers.MSecDelay(3); ASSERT((WatchDog.SliceLeft = 0) & (fired = 0));
  WatchDog.Reset; Timers.MSecDelay(120); ASSERT(fired = 1);
  WatchDog.Reset;
  FOR i := 1 TO 4 DO Timers.MSecDelay(50); WatchDog.Reset END;
  ASSERT(fired = 1);
  WatchDog.Disable; Timers.MSecDelay(120); ASSERT(fired = 1);
  WatchDog.Reset; Timers.MSecDelay(120); ASSERT(fired = 2);
  Out.String("WatchDogTest PASS"); Out.Ln; Main.Abort
END WatchDogTest.
