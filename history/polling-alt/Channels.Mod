MODULE Channels; (*Synchronous integer channels and receive alternation*)
  IMPORT Oberon := COberon, SYSTEM;

  TYPE
    Channel* = POINTER TO ChannelDesc;
    ChannelDesc = RECORD
      task: Oberon.Task;
      sending: BOOLEAN
    END;

  PROCEDURE SendInt*(VAR C: Channel; data: INTEGER);
    VAR peer: Oberon.Task;
  BEGIN
    ASSERT(C # NIL); (*Initialize the shared handle before use.*)
    (*$P-*)
    peer := C.task;
    IF peer = NIL THEN
      C.task := Oberon.CurTask; C.sending := TRUE;
      Oberon.Suspend(SYSTEM.ADR(data))
    ELSE
      ASSERT(~C.sending); (*At most one pending endpoint per channel.*)
      SYSTEM.PUT(peer.adr, data);
      Oberon.Wake(peer);
      C.task := NIL
    END
    (*$P+*)
  END SendInt;

  PROCEDURE ReceiveInt*(VAR C: Channel): INTEGER;
    VAR data: INTEGER;
      peer: Oberon.Task;
  BEGIN
    ASSERT(C # NIL);
    (*$P-*)
    peer := C.task;
    IF peer = NIL THEN
      C.task := Oberon.CurTask; C.sending := FALSE;
      Oberon.Suspend(SYSTEM.ADR(data))
    ELSE
      ASSERT(C.sending);
      SYSTEM.GET(peer.adr, data);
      Oberon.Wake(peer);
      C.task := NIL
    END
    (*$P+*)
    RETURN data
  END ReceiveInt;

  PROCEDURE AltReceive*(channels: ARRAY OF Channel): Channel;
    (*Priority ALT: scan in array order; NIL entries are disabled.
      At least one initialized channel is required. This selects without
      consuming. Call ReceiveInt on the result before yielding, with a
      single receiver for each channel. No task can intervene in between.*)
    VAR i: INTEGER;
      selected, c: Channel;
  BEGIN
    i := 0;
    WHILE (i < LEN(channels)) & (channels[i] = NIL) DO INC(i) END;
    ASSERT(i < LEN(channels));
    selected := NIL;
    REPEAT
      i := 0;
      WHILE (i < LEN(channels)) & (selected = NIL) DO
        c := channels[i];
        IF (c # NIL) & (c.task # NIL) & c.sending THEN selected := c END;
        INC(i)
      END;
      IF selected = NIL THEN Oberon.Pause END
    UNTIL selected # NIL
    RETURN selected
  END AltReceive;

  PROCEDURE Init*(VAR C: Channel);
    (*Allocate once, then copy the handle into any ALT channel arrays.*)
  BEGIN NEW(C); C.task := NIL; C.sending := FALSE
  END Init;

END Channels.
