MODULE WatchDog;
	IMPORT Main, SYSTEM;

  CONST Timeout* = 100; (*100ms*)
    TimeSlice* = 2; (*LoPri dispatch budget in millisecond ticks*)

  TYPE Handler* = PROCEDURE;

  VAR WDT: INTEGER;
      SliceLeft*: INTEGER;
  		SystemReset: Handler;

  PROCEDURE Disable*;
  BEGIN WDT := 0
  END Disable;

  PROCEDURE* Reset*;
  BEGIN WDT := Timeout
  END Reset;

  PROCEDURE* StartSlice*;
  BEGIN SliceLeft := TimeSlice
  END StartSlice;

  PROCEDURE Fire;
  BEGIN
    LED(192 + 21); SystemReset
  END Fire;

  PROCEDURE INTHandler[0];
    VAR lnk: INTEGER;
  BEGIN
    lnk := SYSTEM.REG(15);
    IF SliceLeft # 0 THEN DEC(SliceLeft) END;
  	IF WDT # 0 THEN
  		DEC(WDT); IF WDT = 0 THEN Fire END
  	END;
    SYSTEM.LDREG(15, lnk)
  END INTHandler;

  PROCEDURE SetHandler*(R: Handler);
  BEGIN ASSERT(R # NIL);
  	SystemReset := R
  END SetHandler;

BEGIN WDT := 0; SliceLeft := 0;
	Main.Assign(INTHandler, 04H);
	Main.EnableINT
END WatchDog.
(* vim:set ts=2 sw=2 et: *)
