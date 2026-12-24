MODULE WatchDog;
	IMPORT Main, Timers;

  CONST Timeout* = 100; (*100ms*)
    TimeSlice* = 2; (*LoPri dispatch budget in millisecond ticks*)

  TYPE Handler* = PROCEDURE;

  VAR WDT, interval: INTEGER;
      SliceLeft*: INTEGER;
      Milliseconds*, Seconds*: INTEGER;
  		SystemReset: Handler;

  PROCEDURE Disable*;
  BEGIN WDT := 0
  END Disable;

  PROCEDURE SetTimeout*(milliseconds: INTEGER);
    (*Use this interval for subsequent watchdog resets.*)
  BEGIN ASSERT(milliseconds > 0); interval := milliseconds
  END SetTimeout;

  PROCEDURE* Reset*;
  BEGIN WDT := interval
  END Reset;

  PROCEDURE* StartSlice*;
  BEGIN SliceLeft := TimeSlice
  END StartSlice;

  PROCEDURE* SetSeconds*(value: INTEGER);
    (*One atomic store; preserve the current subsecond phase.*)
  BEGIN Seconds := value
  END SetSeconds;

  PROCEDURE Fire;
  BEGIN
    IF SystemReset # NIL THEN SystemReset END
  END Fire;

  PROCEDURE Tick;
  BEGIN
    INC(Milliseconds);
    IF Milliseconds = 1000 THEN
      Milliseconds := 0; INC(Seconds)
    END;
    IF SliceLeft # 0 THEN DEC(SliceLeft) END;
  	IF (WDT # 0) & (Main.memoryBusy = 0) THEN
  		DEC(WDT); IF WDT = 0 THEN Fire END
  	END
  END Tick;

  PROCEDURE SetHandler*(R: Handler);
  BEGIN ASSERT(R # NIL);
  	SystemReset := R
  END SetHandler;

  PROCEDURE* Poll*;
    (*The interrupt already updates the timers on this target.*)
  BEGIN
  END Poll;

BEGIN WDT := 0; interval := Timeout; SliceLeft := 0; Milliseconds := 0; Seconds := 0;
	Timers.SetTickHandler(Tick)
END WatchDog.
(* vim:set ts=2 sw=2 et: *)
