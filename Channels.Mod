MODULE Channels; (*CSP Phu 10.11.26*)
	IMPORT Oberon := COberon, SYSTEM, Timers;

  CONST
    AltWait = -1; AltReady = -2;

	TYPE
		Channel* = Oberon.Task;

  PROCEDURE SendInt*(VAR C: Channel; data: INTEGER);
  BEGIN
    IF C = NIL THEN
      C := Oberon.CurTask;
      Oberon.Suspend(SYSTEM.ADR(data))
    ELSIF (C.adr = AltWait) OR (C.adr = AltReady) THEN
      C.adr := AltReady;
      IF (C.state = Oberon.sleep) OR (C.state = Oberon.waiting) THEN
        Oberon.Wake(C)
      END ;
      C := Oberon.CurTask;
      Oberon.Suspend(SYSTEM.ADR(data))
    ELSE
      SYSTEM.PUT(C.adr, data);
      Oberon.Wake(C);
      C := NIL
    END
  END SendInt;

  PROCEDURE ReceiveInt*(VAR C: Channel): INTEGER;
    VAR data: INTEGER;
  BEGIN
    IF C = NIL THEN
      C := Oberon.CurTask;
      Oberon.Suspend(SYSTEM.ADR(data));
    ELSE
      SYSTEM.GET(C.adr, data);
      Oberon.Wake(C);
      C := NIL
    END
    RETURN data
  END ReceiveInt;

  PROCEDURE AltReceive*(VAR c: ARRAY OF Channel; timeout: INTEGER): Channel;
    VAR me: Oberon.Task;
      rdy: Channel;
      i, n: INTEGER;
      timedOut: BOOLEAN;
  BEGIN ASSERT(timeout >= 0);
    me := Oberon.CurTask; rdy := NIL; timedOut := FALSE;
    i := 0; n := LEN(c);
    (*enable channels*)
    WHILE (rdy = NIL) & (i < n) DO
      IF c[i] = NIL THEN
        c[i] := me
      ELSE
        rdy := c[i] (*ready*)
      END ;
      INC(i)
    END ;
    IF rdy = NIL THEN
      IF timeout = 0 THEN
        Oberon.Suspend(AltWait)
      ELSE
        me.adr := AltWait;
        Oberon.After(Timers.Time() + timeout)
      END;
      timedOut := me.adr = AltWait
    ELSE
      n := i;
      rdy := NIL
    END ;
    (*select 1st ready channel*)
    FOR i := 0 TO n - 1 DO
      IF c[i] = me THEN
        c[i] := NIL
      ELSIF (rdy = NIL) & ~timedOut THEN
        rdy := c[i];
        c[i] := NIL
      END
    END
    RETURN rdy
  END AltReceive;

  PROCEDURE Init*(VAR C: Channel);
    (**initializes the channel*)
  BEGIN C := NIL
  END Init;

END Channels.
(* vim:set ts=2 sw=2 et: *)
