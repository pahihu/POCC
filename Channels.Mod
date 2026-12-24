MODULE Channels; (*CSP Phu 10.11.26*)
	IMPORT Oberon := COberon, SYSTEM, Timers;

  CONST
    AltWait = -1; AltReady = -2;
    RecordOverhead = 8; WordSize = 4;

	TYPE
		Channel* = Oberon.Task;

    Message* = RECORD END;

    Pending = RECORD
      address, count, tag: INTEGER;
      sending: BOOLEAN
    END;
    PendingPtr = POINTER TO Pending;

  PROCEDURE Transfer(VAR C: Channel; address, count, tag: INTEGER; sending: BOOLEAN);
    VAR pending: Pending; peer: PendingPtr;
  BEGIN
    IF C = NIL THEN
      pending.address := address; pending.count := count;
      pending.tag := tag; pending.sending := sending;
      C := Oberon.CurTask;
      Oberon.Suspend(SYSTEM.ADR(pending))
    ELSIF (C.adr = AltWait) OR (C.adr = AltReady) THEN
      ASSERT(sending);
      pending.address := address; pending.count := count;
      pending.tag := tag; pending.sending := TRUE;
      Oberon.WakeWithAdr(C, AltReady);
      C := Oberon.CurTask;
      Oberon.Suspend(SYSTEM.ADR(pending))
    ELSE
      peer := SYSTEM.VAL(PendingPtr, C.adr);
      ASSERT((peer.sending # sending) & (peer.count = count) & (peer.tag = tag));
      IF count > 0 THEN
        IF sending THEN SYSTEM.COPY(address, peer.address, count)
        ELSE SYSTEM.COPY(peer.address, address, count)
        END
      END;
      Oberon.Wake(C);
      C := NIL
    END
  END Transfer;

  PROCEDURE Send*(VAR C: Channel; data: ARRAY OF INTEGER);
  BEGIN Transfer(C, SYSTEM.ADR(data), LEN(data), 0, TRUE)
  END Send;

  PROCEDURE Receive*(VAR C: Channel; VAR data: ARRAY OF INTEGER);
  BEGIN Transfer(C, SYSTEM.ADR(data), LEN(data), 0, FALSE)
  END Receive;

  (* ORP passes C's address in R0, M's address in R1, and M's type tag in R2.
     Compile the concrete record's defining module with /h so the descriptor's
     first word is the record size plus RecordOverhead. *)
  PROCEDURE SendMessage*(VAR C: Channel; M: Message);
    VAR tag, size: INTEGER;
  BEGIN
    tag := SYSTEM.REG(2); (*capture the incoming register before other code*)
    SYSTEM.GET(tag, size);
    Transfer(C, SYSTEM.ADR(M), (size - RecordOverhead) DIV WordSize, tag, TRUE)
  END SendMessage;

  PROCEDURE ReceiveMessage*(VAR C: Channel; VAR M: Message);
    VAR tag, size: INTEGER;
  BEGIN
    tag := SYSTEM.REG(2); (*capture the incoming register before other code*)
    SYSTEM.GET(tag, size);
    Transfer(C, SYSTEM.ADR(M), (size - RecordOverhead) DIV WordSize, tag, FALSE)
  END ReceiveMessage;

  PROCEDURE SendInt*(VAR C: Channel; data: INTEGER);
  BEGIN
    IF C = NIL THEN
      C := Oberon.CurTask;
      Oberon.Suspend(SYSTEM.ADR(data))
    ELSIF (C.adr = AltWait) OR (C.adr = AltReady) THEN
      Oberon.WakeWithAdr(C, AltReady);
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

  PROCEDURE AltSkip*(VAR c: ARRAY OF Channel): Channel;
    VAR rdy: Channel;
      i: INTEGER;
  BEGIN
    rdy := NIL; i := 0;
    WHILE (rdy = NIL) & (i < LEN(c)) DO
      rdy := c[i];
      IF rdy # NIL THEN c[i] := NIL END;
      INC(i)
    END
    RETURN rdy
  END AltSkip;

  PROCEDURE AltReceive*(VAR c: ARRAY OF Channel; timeout: INTEGER): Channel;
    VAR me: Oberon.Task;
      rdy: Channel;
      i, n: INTEGER;
      timedOut: BOOLEAN;
  BEGIN ASSERT(timeout >= 0);
    me := Oberon.CurTask;
    ASSERT((me.pri = Oberon.LoPri) OR (timeout > 0));
    rdy := NIL; timedOut := FALSE;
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
        Oberon.Submit(AltWait);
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
      ELSIF ~timedOut & (rdy = NIL) THEN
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
