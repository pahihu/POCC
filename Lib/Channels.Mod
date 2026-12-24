MODULE Channels; (*CSP Phu 10.11.26*)
	IMPORT Oberon := COberon, RecordInfo, SYSTEM, Timers;

  CONST
    (*Both ALT markers shift arithmetically to AltWait. No other value does.*)
    AltWait = -1; AltReady = -2;

	TYPE
		Channel* = Oberon.Task;

    Message* = RecordInfo.Base;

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
    ELSIF ASR(C.adr, 1) = AltWait THEN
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

  PROCEDURE SendMessage*(VAR C: Channel; M: Message);
    VAR tag, words: INTEGER;
  BEGIN
    RecordInfo.Describe(M, tag, words);
    Transfer(C, SYSTEM.ADR(M), words, tag, TRUE)
  END SendMessage;

  PROCEDURE ReceiveMessage*(VAR C: Channel; VAR M: Message);
    VAR tag, words: INTEGER;
  BEGIN
    RecordInfo.Describe(M, tag, words);
    Transfer(C, SYSTEM.ADR(M), words, tag, FALSE)
  END ReceiveMessage;

  PROCEDURE SendInt*(VAR C: Channel; data: INTEGER);
    VAR peer: Oberon.Task;
  BEGIN
    peer := C;
    IF peer = NIL THEN
      C := Oberon.CurTask;
      Oberon.Suspend(SYSTEM.ADR(data))
    ELSE
      (*$P-*)
      IF ASR(peer.adr, 1) = AltWait THEN
        (*$P+*)
        Oberon.WakeWithAdr(peer, AltReady);
        C := Oberon.CurTask;
        Oberon.Suspend(SYSTEM.ADR(data))
      ELSE
        (*$P-*)
        SYSTEM.PUT(peer.adr, data);
        (*$P+*)
        Oberon.Wake(peer);
        C := NIL
      END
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
