MODULE UDPChannel;
  IMPORT SYSTEM, O := COberon, UDPNet, Timers, Machine;

  CONST
    Port* = 1978; SenderPort* = 1979; MaxChannels* = 4; MaxPayload* = 256; MaxIntegers* = MaxPayload DIV 8;
    HeaderSize = 11; TokenOffset = 7; Timeout = 5000; Retry = 50;
    AckFrame = 0; IntFrame = 1; ArrayFrame = 2; MessageFrame = 3;
    Magic1 = 55H; Magic2 = 43H; Version = 1;

  TYPE
    Payload* = ARRAY MaxPayload OF BYTE;
    Message* = RECORD
      length*: INTEGER;
      data*: Payload
    END;

    Channel* = POINTER TO ChannelDesc;
    ChannelDesc* = RECORD
      res*: INTEGER; (*UDPNet result of the most recent local operation*)
      id, slot: INTEGER;
      receiving: BOOLEAN;
      host: UDPNet.Host
    END;

    Inbox = RECORD
      channel: Channel;
      waiter: O.Task;
      token, kind, length, result: INTEGER;
      pending, ackDue: BOOLEAN;
      peer: UDPNet.Host;
      peerPort: INTEGER;
      data: Payload
    END;

    Outbox = RECORD
      token, result: INTEGER;
      active, acked: BOOLEAN;
      frame: ARRAY HeaderSize + MaxPayload OF BYTE
    END;

  VAR
    outgoing, incoming: ARRAY MaxChannels OF ChannelDesc;
    inboxes: ARRAY MaxChannels OF Inbox;
    outboxes: ARRAY MaxChannels OF Outbox;
    used, serverResult, localPort, i: INTEGER;
    serverDesc: O.TaskDesc;
    serverStack: ARRAY 1024 * O.StackScale OF BYTE;
    server: O.Task;
    io: O.Resource;
    listening, bound: BOOLEAN;

  PROCEDURE WakeWaiter(id: INTEGER);
    VAR waiter: O.Task;
  BEGIN
    waiter := inboxes[id].waiter;
    IF (waiter # NIL) & ((waiter.state = O.sleep) OR (waiter.state = O.waiting)) THEN O.Wake(waiter) END
  END WakeWaiter;

  PROCEDURE Header(VAR data: ARRAY OF BYTE; id, kind, length, token: INTEGER);
    VAR i: INTEGER;
  BEGIN
    data[0] := Magic1; data[1] := Magic2; data[2] := Version;
    data[3] := kind; data[4] := id; data[5] := length MOD 256; data[6] := length DIV 256;
    FOR i := TokenOffset TO HeaderSize-1 DO data[i] := token MOD 256; token := token DIV 256 END
  END Header;

  PROCEDURE GetToken(data: ARRAY OF BYTE): INTEGER;
    VAR token, i: INTEGER;
  BEGIN
    token := 0;
    IF data[HeaderSize-1] < 128 THEN
      FOR i := HeaderSize-1 TO TokenOffset BY -1 DO token := token * 256 + data[i] END
    END
    RETURN token
  END GetToken;

  PROCEDURE SendPacket(host: UDPNet.Host; port: INTEGER; frame: ARRAY OF BYTE; size: INTEGER): INTEGER;
    VAR status: INTEGER;
  BEGIN
    O.Get(io); status := UDPNet.SendTo(host, port, frame, size, Timeout); O.Release(io)
    RETURN status
  END SendPacket;

  PROCEDURE Reply(id, token, result: INTEGER; host: UDPNet.Host; port: INTEGER);
    VAR packet: ARRAY HeaderSize + 1 OF BYTE; status: INTEGER;
  BEGIN
    Header(packet, id, AckFrame, 1, token); packet[HeaderSize] := result;
    status := SendPacket(host, port, packet, LEN(packet))
  END Reply;

  PROCEDURE DispatchAck(data: ARRAY OF BYTE; host: UDPNet.Host; port, id, token: INTEGER);
    VAR i, status: INTEGER;
  BEGIN
    status := data[HeaderSize];
    IF (port = Port) & ((status = UDPNet.OK) OR (status = UDPNet.Invalid) OR
        (status = UDPNet.Busy) OR (status = UDPNet.Protocol)) THEN
      FOR i := 0 TO used-1 DO
        IF outboxes[i].active & (outboxes[i].token = token) & (outgoing[i].id = id) &
            (outgoing[i].host = host) THEN
          outboxes[i].result := status; outboxes[i].acked := TRUE
        END
      END
    END
  END DispatchAck;

  PROCEDURE Queue(VAR box: Inbox; data: ARRAY OF BYTE; host: UDPNet.Host;
                  port, id, kind, length, token: INTEGER);
    VAR i: INTEGER;
  BEGIN
    IF box.channel = NIL THEN Reply(id, token, UDPNet.Invalid, host, port)
    ELSIF (box.token # 0) & ((box.peer # host) OR (box.peerPort # port)) THEN
      Reply(id, token, UDPNet.Busy, host, port)
    ELSIF token = box.token THEN
      i := 0;
      IF (kind = box.kind) & (length = box.length) THEN
        WHILE (i < length) & (box.data[i] = data[HeaderSize+i]) DO INC(i) END;
        IF i # length THEN Reply(id, token, UDPNet.Protocol, host, port)
        ELSIF ~box.pending THEN box.ackDue := TRUE
        END
      ELSE Reply(id, token, UDPNet.Protocol, host, port)
      END
    ELSIF token < box.token THEN Reply(id, token, UDPNet.Protocol, host, port)
    ELSIF box.pending THEN Reply(id, token, UDPNet.Busy, host, port)
    ELSE
      FOR i := 0 TO length-1 DO box.data[i] := data[HeaderSize+i] END;
      box.peer := host; box.peerPort := port; box.token := token;
      box.kind := kind; box.length := length; box.pending := TRUE; box.ackDue := FALSE;
      WakeWaiter(id)
    END
  END Queue;

  PROCEDURE Dispatch(data: ARRAY OF BYTE; host: UDPNet.Host; port, size: INTEGER);
    VAR id, kind, length, token: INTEGER;
  BEGIN
    IF (size >= HeaderSize) & (data[0] = Magic1) & (data[1] = Magic2) & (data[2] = Version) THEN
      kind := data[3]; id := data[4]; length := data[5] + 256 * data[6]; token := GetToken(data);
      IF (id < MaxChannels) & (token # 0) & (length <= MaxPayload) & (size = HeaderSize + length) THEN
        IF (kind = AckFrame) & (length = 1) THEN DispatchAck(data, host, port, id, token)
        ELSIF listening & (((kind = IntFrame) & (length = 8)) OR
              ((kind = ArrayFrame) & (length MOD 8 = 0)) OR (kind = MessageFrame)) THEN
          Queue(inboxes[id], data, host, port, id, kind, length, token)
        END
      END
    END
  END Dispatch;

  PROCEDURE UDPChannelServer;
    VAR frame: ARRAY HeaderSize + MaxPayload OF BYTE;
      host: UDPNet.Host; port, size, status, id: INTEGER;
  BEGIN
    REPEAT
      IF listening THEN localPort := Port ELSE localPort := SenderPort END;
      status := UDPNet.Bind(localPort, Timeout);
      IF status = UDPNet.NotReady THEN O.Delay(10) END
    UNTIL status # UDPNet.NotReady;
    serverResult := status;
    bound := serverResult = UDPNet.OK;
    WHILE serverResult = UDPNet.OK DO
      status := UDPNet.ReceiveFrom(frame, host, port, size);
      IF status = UDPNet.OK THEN Dispatch(frame, host, port, size)
      ELSIF (status # UDPNet.WouldBlock) & (status # UDPNet.Truncated) THEN serverResult := status
      END;
      FOR id := 0 TO MaxChannels-1 DO
        IF inboxes[id].ackDue THEN
          inboxes[id].ackDue := FALSE;
          Reply(id, inboxes[id].token, inboxes[id].result, inboxes[id].peer, inboxes[id].peerPort)
        END
      END;
      IF status = UDPNet.WouldBlock THEN O.Delay(1) END
    END;
    FOR id := 0 TO MaxChannels-1 DO WakeWaiter(id) END;
    O.Stop
  END UDPChannelServer;

  PROCEDURE Init*(VAR C: Channel; host: ARRAY OF CHAR; chanId: INTEGER);
    VAR n, i: INTEGER;
  BEGIN
    ASSERT((chanId >= 0) & (chanId < MaxChannels));
    n := 0; WHILE (n < LEN(host)) & (host[n] # 0X) DO INC(n) END;
    IF n = 0 THEN
      ASSERT((inboxes[chanId].channel = NIL) & ((localPort = 0) OR (localPort = Port)));
      listening := TRUE;
      C := SYSTEM.VAL(Channel, SYSTEM.ADR(incoming[chanId]));
      inboxes[chanId].channel := C; C.receiving := TRUE
    ELSE
      ASSERT(used < MaxChannels);
      ASSERT(n < LEN(outgoing[used].host));
      FOR i := 0 TO used-1 DO
        IF outgoing[i].id = chanId THEN ASSERT(outgoing[i].host # host) END
      END;
      C := SYSTEM.VAL(Channel, SYSTEM.ADR(outgoing[used]));
      C.slot := used; INC(used);
      FOR i := 0 TO n-1 DO C.host[i] := host[i] END;
      C.host[n] := 0X; C.receiving := FALSE
    END;
    C.id := chanId; C.res := UDPNet.OK;
    IF server = NIL THEN
      server := O.NewTask(serverDesc, UDPChannelServer, 0, 0);
      O.InstallLo(server, serverStack)
    END
  END Init;

  PROCEDURE PutInteger(VAR output: ARRAY OF BYTE; offset, value: INTEGER);
    VAR i: INTEGER;
  BEGIN
    FOR i := 0 TO 7 DO
      output[HeaderSize + offset + i] := value MOD 256; value := value DIV 256
    END
  END PutInteger;

  PROCEDURE FitsInteger(input: ARRAY OF BYTE; offset: INTEGER): BOOLEAN;
    VAR i, extension: INTEGER;
  BEGIN
    extension := 0; IF input[offset + Machine.WordSize - 1] >= 128 THEN extension := 255 END;
    i := Machine.WordSize;
    WHILE (i < 8) & (input[offset + i] = extension) DO INC(i) END
    RETURN i = 8
  END FitsInteger;

  PROCEDURE GetInteger(input: ARRAY OF BYTE; offset: INTEGER): INTEGER;
    VAR i, value: INTEGER;
  BEGIN
    value := input[offset + Machine.WordSize - 1]; IF value >= 128 THEN DEC(value, 256) END;
    FOR i := Machine.WordSize - 2 TO 0 BY -1 DO value := 256 * value + input[offset+i] END
    RETURN value
  END GetInteger;

  PROCEDURE Transmit(C: Channel; VAR box: Outbox; kind, length: INTEGER);
    VAR deadline, retryAt, status: INTEGER;
  BEGIN
    ASSERT(~box.active);
    box.active := TRUE; box.acked := FALSE;
    deadline := Timers.Time() + Timeout;
    WHILE ~bound & (serverResult = UDPNet.OK) & (Timers.Time()-deadline < 0) DO O.Delay(1) END;
    C.res := serverResult;
    IF bound & (C.res = UDPNet.OK) THEN
      ASSERT(box.token < 7FFFFFFFH); INC(box.token);
      Header(box.frame, C.id, kind, length, box.token);
      REPEAT
        status := SendPacket(C.host, Port, box.frame, HeaderSize + length);
        retryAt := Timers.Time() + Retry;
        WHILE ~box.acked & (status = UDPNet.OK) & (serverResult = UDPNet.OK) &
            (Timers.Time()-retryAt < 0) & (Timers.Time()-deadline < 0) DO O.Delay(1) END
      UNTIL box.acked OR (status # UDPNet.OK) OR (serverResult # UDPNet.OK) OR (Timers.Time()-deadline >= 0);
      IF box.acked THEN C.res := box.result
      ELSIF status # UDPNet.OK THEN C.res := status
      ELSIF serverResult # UDPNet.OK THEN C.res := serverResult
      ELSE C.res := UDPNet.Timeout
      END
    ELSIF C.res = UDPNet.OK THEN C.res := UDPNet.Timeout
    END;
    box.active := FALSE
  END Transmit;

  PROCEDURE SendInt*(VAR C: Channel; data: INTEGER);
  BEGIN
    ASSERT((C # NIL) & ~C.receiving);
    ASSERT(~outboxes[C.slot].active);
    PutInteger(outboxes[C.slot].frame, 0, data); Transmit(C, outboxes[C.slot], IntFrame, 8)
  END SendInt;

  PROCEDURE Send*(VAR C: Channel; data: ARRAY OF INTEGER);
    VAR i: INTEGER;
  BEGIN
    ASSERT((C # NIL) & ~C.receiving);
    IF LEN(data) > MaxIntegers THEN C.res := UDPNet.Invalid
    ELSE
      ASSERT(~outboxes[C.slot].active);
      FOR i := 0 TO LEN(data)-1 DO PutInteger(outboxes[C.slot].frame, 8 * i, data[i]) END;
      Transmit(C, outboxes[C.slot], ArrayFrame, 8 * LEN(data))
    END
  END Send;

  PROCEDURE SendMessage*(VAR C: Channel; value: Message);
    VAR i: INTEGER;
  BEGIN
    ASSERT((C # NIL) & ~C.receiving);
    IF (value.length < 0) OR (value.length > MaxPayload) THEN C.res := UDPNet.Invalid
    ELSE
      ASSERT(~outboxes[C.slot].active);
      FOR i := 0 TO value.length-1 DO outboxes[C.slot].frame[HeaderSize+i] := value.data[i] END;
      Transmit(C, outboxes[C.slot], MessageFrame, value.length)
    END
  END SendMessage;

  PROCEDURE WaitForFrame(C: Channel);
    VAR id: INTEGER;
  BEGIN
    ASSERT((C # NIL) & C.receiving);
    id := C.id; ASSERT(inboxes[id].waiter = NIL);
    inboxes[id].waiter := O.CurTask;
    WHILE ~inboxes[id].pending & (serverResult = UDPNet.OK) DO O.Suspend(0) END;
    inboxes[id].waiter := NIL; C.res := serverResult
  END WaitForFrame;

  PROCEDURE ConsumeFrame(C: Channel; status: INTEGER);
  BEGIN
    C.res := status; inboxes[C.id].result := status; inboxes[C.id].pending := FALSE;
    inboxes[C.id].ackDue := TRUE
  END ConsumeFrame;

  PROCEDURE ReceiveInt*(VAR C: Channel): INTEGER;
    VAR value, status, id: INTEGER;
  BEGIN
    WaitForFrame(C); id := C.id; value := 0;
    IF inboxes[id].pending THEN
      status := UDPNet.Protocol;
      IF (inboxes[id].kind = IntFrame) & FitsInteger(inboxes[id].data, 0) THEN value := GetInteger(inboxes[id].data, 0); status := UDPNet.OK END;
      ConsumeFrame(C, status)
    END
    RETURN value
  END ReceiveInt;

  PROCEDURE Receive*(VAR C: Channel; VAR data: ARRAY OF INTEGER);
    VAR i, status, id: INTEGER;
  BEGIN
    WaitForFrame(C); id := C.id;
    IF inboxes[id].pending THEN
      status := UDPNet.Protocol;
      IF (inboxes[id].kind = ArrayFrame) & (LEN(data) = inboxes[id].length DIV 8) THEN
        i := 0; WHILE (i < LEN(data)) & FitsInteger(inboxes[id].data, 8 * i) DO INC(i) END;
        IF i = LEN(data) THEN
          FOR i := 0 TO LEN(data)-1 DO data[i] := GetInteger(inboxes[id].data, 8 * i) END;
          status := UDPNet.OK
        END
      END;
      ConsumeFrame(C, status)
    END
  END Receive;

  PROCEDURE ReceiveMessage*(VAR C: Channel; VAR value: Message);
    VAR i, status, id: INTEGER;
  BEGIN
    WaitForFrame(C); id := C.id;
    IF inboxes[id].pending THEN
      status := UDPNet.Protocol;
      IF inboxes[id].kind = MessageFrame THEN
        FOR i := 0 TO inboxes[id].length-1 DO value.data[i] := inboxes[id].data[i] END;
        value.length := inboxes[id].length; status := UDPNet.OK
      END;
      ConsumeFrame(C, status)
    END
  END ReceiveMessage;

  PROCEDURE Ready(C: Channel): BOOLEAN;
  BEGIN RETURN (C # NIL) & C.receiving & (inboxes[C.id].pending OR (serverResult # UDPNet.OK))
  END Ready;

  PROCEDURE AltSkip*(VAR channels: ARRAY OF Channel): Channel;
    VAR i: INTEGER; selected: Channel;
  BEGIN
    i := 0; selected := NIL;
    WHILE (i < LEN(channels)) & ~Ready(channels[i]) DO INC(i) END;
    IF i < LEN(channels) THEN selected := channels[i]; channels[i] := NIL END
    RETURN selected
  END AltSkip;

  PROCEDURE AltReceive*(VAR channels: ARRAY OF Channel; timeout: INTEGER): Channel;
    VAR i, id, deadline: INTEGER; selected, C: Channel;
  BEGIN
    ASSERT(timeout >= 0);
    ASSERT((O.CurTask.pri = O.LoPri) OR (timeout > 0));
    selected := AltSkip(channels);
    IF selected = NIL THEN
      FOR i := 0 TO LEN(channels)-1 DO
        C := channels[i];
        IF (C # NIL) & C.receiving THEN
          id := C.id; ASSERT((inboxes[id].waiter = NIL) OR (inboxes[id].waiter = O.CurTask));
          inboxes[id].waiter := O.CurTask
        END
      END;
      deadline := Timers.Time() + timeout;
      REPEAT
        IF timeout = 0 THEN O.Suspend(0) ELSE O.After(deadline) END;
        selected := AltSkip(channels)
      UNTIL (selected # NIL) OR ((timeout > 0) & (Timers.Time()-deadline >= 0));
      FOR id := 0 TO MaxChannels-1 DO
        IF inboxes[id].waiter = O.CurTask THEN inboxes[id].waiter := NIL END
      END
    END
    RETURN selected
  END AltReceive;

BEGIN
  used := 0; server := NIL; io := NIL; localPort := 0;
  listening := FALSE; bound := FALSE; serverResult := UDPNet.OK;
  FOR i := 0 TO MaxChannels-1 DO
    inboxes[i].channel := NIL; inboxes[i].waiter := NIL;
    inboxes[i].token := 0; inboxes[i].pending := FALSE; inboxes[i].ackDue := FALSE;
    outboxes[i].token := 0; outboxes[i].active := FALSE
  END
END UDPChannel.
