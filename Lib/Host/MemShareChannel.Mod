MODULE MemShareChannel;
  IMPORT SYSTEM, O := COberon, Machine, Timers;

  CONST
    MaxNodes* = 32; MaxChannels* = 4; MaxPayload* = 256; MaxIntegers* = MaxPayload DIV 8;
    OK* = 0; Invalid* = 1; NotReady* = 2; Busy* = 4; IOError* = 6;
    Protocol* = 9; Disconnected* = 10; WouldBlock = 11;
    IntFrame = 1; ArrayFrame = 2; MessageFrame = 3;

  TYPE
    Payload* = ARRAY MaxPayload OF BYTE;
    Message* = RECORD
      length*: INTEGER;
      data*: Payload
    END;
    Channel* = POINTER TO ChannelDesc;
    ChannelDesc* = RECORD
      res*: INTEGER;
      dest, id: INTEGER;
      sending: BOOLEAN
    END;

  VAR
    nodeId*: INTEGER;
    channels: ARRAY MaxNodes OF ARRAY MaxChannels OF ChannelDesc;

  PROCEDURE NativeStart ["pocc_memshare_start"](id: INTEGER): INTEGER;
  PROCEDURE Register ["pocc_memshare_register"](channel: INTEGER): INTEGER;
  PROCEDURE Submit ["pocc_memshare_submit"](dest, channel, kind: INTEGER;
                                           data: ARRAY OF BYTE; length: INTEGER; VAR ticket: INTEGER): INTEGER;
  PROCEDURE Result ["pocc_memshare_result"](dest, channel, ticket: INTEGER): INTEGER;
  PROCEDURE Peek ["pocc_memshare_peek"](channel: INTEGER): INTEGER;
  PROCEDURE Fetch ["pocc_memshare_fetch"](channel: INTEGER; VAR data: ARRAY OF BYTE;
                                         VAR kind, length: INTEGER): INTEGER;
  PROCEDURE Finish ["pocc_memshare_finish"](channel, result: INTEGER): INTEGER;

  PROCEDURE Wait;
  BEGIN IF O.CurTask = NIL THEN Timers.MSecDelay(1) ELSE O.Delay(1) END
  END Wait;

  PROCEDURE Start*(id: INTEGER): INTEGER;
    VAR status: INTEGER;
  BEGIN
    REPEAT status := NativeStart(id); IF status = WouldBlock THEN Wait END UNTIL status # WouldBlock;
    IF status = OK THEN nodeId := id END
    RETURN status
  END Start;

  PROCEDURE Init*(VAR C: Channel; destNodeId, chanId: INTEGER);
  BEGIN
    ASSERT((nodeId >= 0) & (destNodeId >= 0) & (destNodeId < MaxNodes));
    ASSERT((chanId >= 0) & (chanId < MaxChannels));
    C := SYSTEM.VAL(Channel, SYSTEM.ADR(channels[destNodeId][chanId]));
    C.dest := destNodeId; C.id := chanId; C.res := OK;
    IF destNodeId = nodeId THEN
      REPEAT C.res := Register(chanId); IF C.res = WouldBlock THEN Wait END UNTIL C.res # WouldBlock
    END
  END Init;

  PROCEDURE PutInteger(VAR data: ARRAY OF BYTE; offset, value: INTEGER);
    VAR i: INTEGER;
  BEGIN
    FOR i := 0 TO 7 DO data[offset+i] := value MOD 256; value := value DIV 256 END
  END PutInteger;

  PROCEDURE FitsInteger(data: ARRAY OF BYTE; offset: INTEGER): BOOLEAN;
    VAR i, extension: INTEGER;
  BEGIN
    extension := 0; IF data[offset+Machine.WordSize-1] >= 128 THEN extension := 255 END;
    i := Machine.WordSize;
    WHILE (i < 8) & (data[offset+i] = extension) DO INC(i) END
    RETURN i = 8
  END FitsInteger;

  PROCEDURE GetInteger(data: ARRAY OF BYTE; offset: INTEGER): INTEGER;
    VAR i, value: INTEGER;
  BEGIN
    value := data[offset+Machine.WordSize-1]; IF value >= 128 THEN DEC(value, 256) END;
    FOR i := Machine.WordSize-2 TO 0 BY -1 DO value := 256 * value + data[offset+i] END
    RETURN value
  END GetInteger;

  PROCEDURE Transmit(C: Channel; kind: INTEGER; data: ARRAY OF BYTE; length: INTEGER);
    VAR ticket: INTEGER;
  BEGIN
    ASSERT(~C.sending); C.sending := TRUE;
    REPEAT
      C.res := Submit(C.dest, C.id, kind, data, length, ticket);
      IF C.res = WouldBlock THEN Wait END
    UNTIL C.res # WouldBlock;
    IF C.res = OK THEN
      REPEAT C.res := Result(C.dest, C.id, ticket); IF C.res = WouldBlock THEN Wait END UNTIL C.res # WouldBlock
    END;
    C.sending := FALSE
  END Transmit;

  PROCEDURE SendInt*(VAR C: Channel; data: INTEGER);
    VAR frame: ARRAY 8 OF BYTE;
  BEGIN
    ASSERT((C # NIL) & (C.dest # nodeId));
    PutInteger(frame, 0, data); Transmit(C, IntFrame, frame, LEN(frame))
  END SendInt;

  PROCEDURE Send*(VAR C: Channel; data: ARRAY OF INTEGER);
    VAR i: INTEGER; frame: Payload;
  BEGIN
    ASSERT((C # NIL) & (C.dest # nodeId));
    IF LEN(data) > MaxIntegers THEN C.res := Invalid
    ELSE
      FOR i := 0 TO LEN(data)-1 DO PutInteger(frame, 8 * i, data[i]) END;
      Transmit(C, ArrayFrame, frame, 8 * LEN(data))
    END
  END Send;

  PROCEDURE SendMessage*(VAR C: Channel; value: Message);
  BEGIN
    ASSERT((C # NIL) & (C.dest # nodeId));
    IF (value.length < 0) OR (value.length > MaxPayload) THEN C.res := Invalid
    ELSE Transmit(C, MessageFrame, value.data, value.length)
    END
  END SendMessage;

  PROCEDURE WaitForFrame(C: Channel; VAR frame: Payload; VAR kind, length: INTEGER);
  BEGIN
    ASSERT((C # NIL) & (C.dest = nodeId));
    REPEAT C.res := Fetch(C.id, frame, kind, length); IF C.res = WouldBlock THEN Wait END UNTIL C.res # WouldBlock
  END WaitForFrame;

  PROCEDURE Consume(C: Channel; result: INTEGER);
  BEGIN
    REPEAT C.res := Finish(C.id, result); IF C.res = WouldBlock THEN Wait END UNTIL C.res # WouldBlock;
    IF C.res = OK THEN C.res := result END
  END Consume;

  PROCEDURE ReceiveInt*(VAR C: Channel): INTEGER;
    VAR frame: Payload; kind, length, status, value: INTEGER;
  BEGIN
    WaitForFrame(C, frame, kind, length); value := 0;
    IF C.res = OK THEN
      status := Protocol;
      IF (kind = IntFrame) & (length = 8) & FitsInteger(frame, 0) THEN
        value := GetInteger(frame, 0); status := OK
      END;
      Consume(C, status)
    END
    RETURN value
  END ReceiveInt;

  PROCEDURE Receive*(VAR C: Channel; VAR data: ARRAY OF INTEGER);
    VAR frame: Payload; kind, length, status, i: INTEGER;
  BEGIN
    WaitForFrame(C, frame, kind, length);
    IF C.res = OK THEN
      status := Protocol;
      IF (kind = ArrayFrame) & (length = 8 * LEN(data)) THEN
        i := 0; WHILE (i < LEN(data)) & FitsInteger(frame, 8 * i) DO INC(i) END;
        IF i = LEN(data) THEN
          FOR i := 0 TO LEN(data)-1 DO data[i] := GetInteger(frame, 8 * i) END;
          status := OK
        END
      END;
      Consume(C, status)
    END
  END Receive;

  PROCEDURE ReceiveMessage*(VAR C: Channel; VAR value: Message);
    VAR frame: Payload; kind, length, status, i: INTEGER;
  BEGIN
    WaitForFrame(C, frame, kind, length);
    IF C.res = OK THEN
      status := Protocol;
      IF kind = MessageFrame THEN
        FOR i := 0 TO length-1 DO value.data[i] := frame[i] END;
        value.length := length; status := OK
      END;
      Consume(C, status)
    END
  END ReceiveMessage;

  PROCEDURE Ready(C: Channel): BOOLEAN;
  BEGIN RETURN (C # NIL) & (C.dest = nodeId) & (Peek(C.id) # WouldBlock)
  END Ready;

  PROCEDURE AltSkip*(VAR choices: ARRAY OF Channel): Channel;
    VAR i: INTEGER; selected: Channel;
  BEGIN
    i := 0; selected := NIL;
    WHILE (i < LEN(choices)) & ~Ready(choices[i]) DO INC(i) END;
    IF i < LEN(choices) THEN selected := choices[i]; choices[i] := NIL END
    RETURN selected
  END AltSkip;

  PROCEDURE AltReceive*(VAR choices: ARRAY OF Channel; timeout: INTEGER): Channel;
    VAR deadline: INTEGER; selected: Channel;
  BEGIN
    ASSERT(timeout >= 0);
    ASSERT((O.CurTask.pri = O.LoPri) OR (timeout > 0));
    deadline := Timers.Time() + timeout;
    selected := AltSkip(choices);
    WHILE (selected = NIL) & ((timeout = 0) OR (Timers.Time()-deadline < 0)) DO
      Wait; selected := AltSkip(choices)
    END
    RETURN selected
  END AltReceive;

BEGIN nodeId := -1
END MemShareChannel.
