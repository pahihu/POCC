MODULE Channels; (*CSP Phu 10.11.26*)
	IMPORT Oberon := COberon, SYSTEM;

	TYPE
		Channel* = Oberon.Task;

  PROCEDURE SendInt*(VAR C: Channel; data: INTEGER);
  BEGIN
    IF C = NIL THEN
      C := Oberon.CurTask;
      Oberon.Submit(SYSTEM.ADR(data));
      Oberon.Wait
    ELSE
      SYSTEM.PUT(C.adr, data);
      Oberon.Signal(C);
      C := NIL
    END
  END SendInt;

  PROCEDURE ReceiveInt*(VAR C: Channel): INTEGER;
    VAR data: INTEGER;
  BEGIN
    IF C = NIL THEN
      C := Oberon.CurTask;
      Oberon.Submit(SYSTEM.ADR(data));
      Oberon.Wait;
    ELSE
      SYSTEM.GET(C.adr, data);
      Oberon.Signal(C);
      C := NIL
    END
    RETURN data
  END ReceiveInt;

  PROCEDURE Init*(VAR C: Channel);
    (**initializes the channel*)
  BEGIN C := NIL
  END Init;

END Channels.
(* vim:set ts=2 sw=2 et: *)
