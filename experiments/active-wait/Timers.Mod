MODULE Timers; (*Phu 11.9.26*)

  IMPORT SYSTEM;

  CONST timer = -64; utimer = -12;

  PROCEDURE* Time*(): INTEGER;
    VAR t: INTEGER;
  BEGIN
    SYSTEM.GET(timer, t);
    RETURN t
  END Time;

  PROCEDURE* UTime*(): INTEGER;
    VAR ut: INTEGER;
  BEGIN
    SYSTEM.GET(utimer, ut);
    RETURN ut
  END UTime;

  PROCEDURE MSecDelay*(ms: INTEGER);
    VAR start: INTEGER;
  BEGIN
    start := Time();
    REPEAT UNTIL Time() - start >= ms
  END MSecDelay;

  PROCEDURE* USecDelay*(us: INTEGER);
    VAR start, now: INTEGER;
  BEGIN
    SYSTEM.GET(utimer, start);
    REPEAT
      SYSTEM.GET(utimer, now)
    UNTIL now - start >= us
  END USecDelay;

BEGIN
END Timers.
(* vim:set ts=2 sw=2 et: *)
