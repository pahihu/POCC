MODULE WatchDog;
	IMPORT Main;

  CONST Timeout* = 100; (*100ms*)

  TYPE Handler* = PROCEDURE;

  VAR WDT: INTEGER;
  		SystemReset: Handler;

  PROCEDURE Disable*;
  BEGIN WDT := 0
  END Disable;

  PROCEDURE* Reset*;
  BEGIN WDT := Timeout
  END Reset;

  PROCEDURE Fire;
  BEGIN
    LED(192 + 21); SystemReset
  END Fire;

  PROCEDURE INTHandler[0];
  BEGIN
  	IF WDT # 0 THEN
  		DEC(WDT); IF WDT = 0 THEN Fire END
  	END
  END INTHandler;

  PROCEDURE SetHandler*(R: Handler);
  BEGIN ASSERT(R # NIL);
  	SystemReset := R
  END SetHandler;

BEGIN WDT := 0;
	Main.Assign(INTHandler, 04H);
	Main.EnableINT
END WatchDog.
(* vim:set ts=2 sw=2 et: *)
