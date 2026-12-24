MODULE WatchDog;
  IMPORT Main, Timers;
  CONST Timeout* = 100; TimeSlice* = 2;
  TYPE Handler* = PROCEDURE;
  VAR SliceLeft*, Milliseconds*, Seconds*: INTEGER;
      last, remaining, interval: INTEGER; armed: BOOLEAN; reset: Handler;

  PROCEDURE Poll*;
    VAR now, elapsed, total: INTEGER;
  BEGIN now := Timers.Time(); elapsed := now - last;
    IF elapsed > 0 THEN
      last := now; total := Milliseconds + elapsed;
      INC(Seconds, total DIV 1000); Milliseconds := total MOD 1000;
      IF elapsed >= SliceLeft THEN SliceLeft := 0 ELSE DEC(SliceLeft, elapsed) END;
      IF armed & (Main.memoryBusy = 0) THEN
        DEC(remaining, elapsed);
        IF remaining <= 0 THEN armed := FALSE; IF reset # NIL THEN reset END END
      END
    END
  END Poll;
  PROCEDURE SetTimeout*(milliseconds: INTEGER);
  BEGIN ASSERT(milliseconds > 0); interval := milliseconds
  END SetTimeout;
  PROCEDURE Reset*;
  BEGIN Poll; remaining := interval; armed := TRUE
  END Reset;
  PROCEDURE Disable*;
  BEGIN armed := FALSE
  END Disable;
  PROCEDURE StartSlice*;
  BEGIN Poll; SliceLeft := TimeSlice
  END StartSlice;
  PROCEDURE SetSeconds*(value: INTEGER);
  BEGIN Poll; Seconds := value
  END SetSeconds;
  PROCEDURE SetHandler*(handler: Handler);
  BEGIN reset := handler
  END SetHandler;
BEGIN last := Timers.Time(); interval := Timeout
END WatchDog.
