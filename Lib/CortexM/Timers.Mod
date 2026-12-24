MODULE Timers;
  IMPORT SYSTEM;

  CONST Calib = 0E000E01CH; Reload = 0E000E014H;
    Current = 0E000E018H; Control = 0E000E010H;

  TYPE TickHandler* = PROCEDURE;
  VAR tick, tickAddress, period: INTEGER; onTick: TickHandler;

  PROCEDURE SetTickHandler*(handler: TickHandler);
  BEGIN onTick := handler
  END SetTickHandler;

  PROCEDURE SysTickINT[-1];
  BEGIN INC(tick); IF onTick # NIL THEN onTick END
  END SysTickINT;

  PROCEDURE Time*(): INTEGER;
    VAR t: INTEGER;
  BEGIN SYSTEM.GET(tickAddress, t)
    RETURN t
  END Time;

  PROCEDURE UTime*(): INTEGER;
    VAR before, after, left: INTEGER;
  BEGIN
    REPEAT before := Time(); SYSTEM.GET(Current, left); after := Time() UNTIL before = after
    RETURN 1000 * before + (period - 1 - left) * 1000 DIV period
  END UTime;

  PROCEDURE MSecDelay*(ms: INTEGER);
    VAR start: INTEGER;
  BEGIN start := Time(); REPEAT UNTIL Time() - start >= ms
  END MSecDelay;

  PROCEDURE USecDelay*(us: INTEGER);
    VAR start: INTEGER;
  BEGIN start := UTime(); REPEAT UNTIL UTime() - start >= us
  END USecDelay;

  PROCEDURE Init;
    VAR value: INTEGER;
  BEGIN
    SYSTEM.GET(Calib, value);
    period := (value MOD 1000000H) DIV 10;
    ASSERT((period > 0) & (period <= 1000000H));
    tickAddress := SYSTEM.ADR(tick);
    SYSTEM.PUT(Reload, period - 1); SYSTEM.PUT(Control, 7)
  END Init;

BEGIN Init
END Timers.
