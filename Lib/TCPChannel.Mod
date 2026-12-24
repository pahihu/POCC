MODULE TCPChannel;
  IMPORT SYSTEM, O := COberon, TCPNet, Timers, Machine;

  CONST
    Port* = 1978; MaxChannels* = 4; MaxPayload* = 256; MaxIntegers* = MaxPayload DIV 8;
    HeaderSize = 7; ReplySize = 5; TokenSize = 4; Timeout = 5000; PollDelay = 25;
    PollFrame = 0; IntFrame = 1; ArrayFrame = 2; MessageFrame = 3;
    Magic1 = 54H; Magic2 = 43H; Version = 2;

  TYPE
    Payload* = ARRAY MaxPayload OF BYTE;
    Message* = RECORD
      length*: INTEGER;
      data*: Payload
    END;

    Channel* = POINTER TO ChannelDesc;
    ChannelDesc* = RECORD
      res*: INTEGER; (*TCPNet result of the most recent local operation*)
      id: INTEGER;
      receiving: BOOLEAN;
      host: ARRAY 128 OF CHAR
    END;

    Inbox = RECORD
      channel: Channel;
      waiter: O.Task;
      token, kind, length, result: INTEGER;
      pending: BOOLEAN;
      data: Payload
    END;

  VAR
    outgoing, incoming: ARRAY MaxChannels OF ChannelDesc;
    inboxes: ARRAY MaxChannels OF Inbox;
    used, nextToken, serverResult, i: INTEGER;
    serverDesc: O.TaskDesc;
    serverStack: ARRAY 1024 * O.StackScale OF BYTE;
    server: O.Task;
    txOwner: O.Resource;
    output: ARRAY HeaderSize + MaxPayload OF BYTE;

  PROCEDURE WakeWaiter(id: INTEGER);
    VAR waiter: O.Task;
  BEGIN
    waiter := inboxes[id].waiter;
    IF (waiter # NIL) & ((waiter.state = O.sleep) OR (waiter.state = O.waiting)) THEN O.Wake(waiter) END
  END WakeWaiter;

  PROCEDURE PutToken(VAR data: ARRAY OF BYTE; offset, token: INTEGER);
    VAR i: INTEGER;
  BEGIN
    FOR i := 0 TO TokenSize-1 DO data[offset+i] := token MOD 256; token := token DIV 256 END
  END PutToken;

  PROCEDURE GetToken(data: ARRAY OF BYTE; offset: INTEGER): INTEGER;
    VAR token, i: INTEGER;
  BEGIN
    token := 0;
    IF data[offset+3] < 128 THEN
      FOR i := TokenSize-1 TO 0 BY -1 DO token := token * 256 + data[offset+i] END
    END
    RETURN token
  END GetToken;

  PROCEDURE ReadExact(c: TCPNet.Connection; VAR data: ARRAY OF BYTE; length: INTEGER): INTEGER;
    VAR chunk: ARRAY 32 OF BYTE;
      deadline, left, result, offset, want, n, i: INTEGER;
  BEGIN
    deadline := Timers.Time() + Timeout; offset := 0; result := TCPNet.OK;
    WHILE (offset < length) & (result = TCPNet.OK) DO
      left := deadline - Timers.Time();
      IF left <= 0 THEN result := TCPNet.Timeout
      ELSE
        want := length - offset; IF want > LEN(chunk) THEN want := LEN(chunk) END;
        result := TCPNet.Receive(c, chunk, want, left, n);
        IF result = TCPNet.OK THEN
          FOR i := 0 TO n-1 DO data[offset+i] := chunk[i] END;
          INC(offset, n)
        END
      END
    END
    RETURN result
  END ReadExact;

  PROCEDURE ReadRequest(c: TCPNet.Connection; VAR box: Inbox; kind, length: INTEGER;
                        VAR reply: ARRAY OF BYTE);
    VAR tokenBytes: ARRAY TokenSize OF BYTE;
      token, status: INTEGER;
  BEGIN
    status := TCPNet.Protocol; token := 0;
    IF (kind = PollFrame) & (length = TokenSize) THEN
      IF ReadExact(c, tokenBytes, TokenSize) = TCPNet.OK THEN
        token := GetToken(tokenBytes, 0);
        IF (token # 0) & (token = box.token) THEN
          IF box.pending THEN status := TCPNet.Busy ELSE status := box.result END
        END
      END
    ELSIF ((kind = IntFrame) & (length = 8)) OR
          ((kind = ArrayFrame) & (length MOD 8 = 0)) OR (kind = MessageFrame) THEN
      IF box.pending THEN status := TCPNet.Busy
      ELSE
        status := ReadExact(c, box.data, length);
        IF status = TCPNet.OK THEN
          IF nextToken = 7FFFFFFFH THEN nextToken := 0 END; INC(nextToken);
          token := nextToken; box.token := token;
          box.kind := kind; box.length := length; box.pending := TRUE;
          WakeWaiter(box.channel.id)
        END
      END
    END;
    reply[0] := status; PutToken(reply, 1, token)
  END ReadRequest;

  PROCEDURE TCPChannelServer;
    VAR c: TCPNet.Connection;
      header: ARRAY HeaderSize OF BYTE;
      reply: ARRAY ReplySize OF BYTE;
      status, count, id, length: INTEGER;
  BEGIN
    WHILE TCPNet.Status() = TCPNet.NotReady DO O.Delay(10) END;
    serverResult := TCPNet.Listen(Port, Timeout);
    WHILE serverResult = TCPNet.OK DO
      serverResult := TCPNet.Accept(0, c);
      IF serverResult = TCPNet.OK THEN
        status := ReadExact(c, header, LEN(header));
        IF status = TCPNet.OK THEN
          id := header[4]; length := header[5] + 256 * header[6];
          IF (header[0] = Magic1) & (header[1] = Magic2) & (header[2] = Version) &
              (id < MaxChannels) & (length <= MaxPayload) THEN
            IF inboxes[id].channel # NIL THEN
              ReadRequest(c, inboxes[id], header[3], length, reply)
            ELSE reply[0] := TCPNet.Invalid; PutToken(reply, 1, 0)
            END;
            status := TCPNet.Send(c, reply, LEN(reply), Timeout, count)
          END
        END;
        status := TCPNet.Close(c, Timeout)
      END
    END;
    FOR id := 0 TO MaxChannels-1 DO WakeWaiter(id) END;
    O.Stop
  END TCPChannelServer;

  PROCEDURE Init*(VAR C: Channel; host: ARRAY OF CHAR; chanId: INTEGER);
    VAR n, i: INTEGER;
  BEGIN
    ASSERT((chanId >= 0) & (chanId < MaxChannels));
    n := 0; WHILE (n < LEN(host)) & (host[n] # 0X) DO INC(n) END;
    IF n = 0 THEN
      ASSERT(inboxes[chanId].channel = NIL);
      C := SYSTEM.VAL(Channel, SYSTEM.ADR(incoming[chanId]));
      inboxes[chanId].channel := C; C.receiving := TRUE;
      IF server = NIL THEN
        server := O.NewTask(serverDesc, TCPChannelServer, 0, 0);
        O.InstallLo(server, serverStack)
      END
    ELSE
      ASSERT(used < MaxChannels);
      ASSERT(n < LEN(outgoing[used].host));
      C := SYSTEM.VAL(Channel, SYSTEM.ADR(outgoing[used])); INC(used);
      FOR i := 0 TO n-1 DO C.host[i] := host[i] END;
      C.host[n] := 0X; C.receiving := FALSE
    END;
    C.id := chanId; C.res := TCPNet.OK
  END Init;

  PROCEDURE PutInteger(offset, value: INTEGER);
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

  PROCEDURE Exchange(C: Channel; kind, length: INTEGER; VAR reply: ARRAY OF BYTE): INTEGER;
    VAR c: TCPNet.Connection;
      count, status, result, deadline: INTEGER;
  BEGIN
    output[0] := Magic1; output[1] := Magic2; output[2] := Version;
    output[3] := kind; output[4] := C.id;
    output[5] := length MOD 256; output[6] := length DIV 256;
    deadline := Timers.Time() + Timeout;
    REPEAT
      result := TCPNet.Open(C.host, Port, Timeout, c);
      IF (result # TCPNet.OK) & (Timers.Time()-deadline < 0) THEN O.Delay(PollDelay) END
    UNTIL (result = TCPNet.OK) OR (Timers.Time()-deadline >= 0);
    IF result = TCPNet.OK THEN
      result := TCPNet.Send(c, output, HeaderSize + length, Timeout, count);
      IF result = TCPNet.OK THEN result := ReadExact(c, reply, ReplySize) END;
      status := TCPNet.Close(c, Timeout)
    END
    RETURN result
  END Exchange;

  PROCEDURE Transmit(C: Channel; kind, length: INTEGER);
    VAR reply: ARRAY ReplySize OF BYTE;
      token, status: INTEGER;
  BEGIN
    (* Release the shared output buffer before waiting for consumption. *)
    C.res := Exchange(C, kind, length, reply); O.Release(txOwner);
    IF C.res = TCPNet.OK THEN
      C.res := reply[0];
      IF C.res = TCPNet.OK THEN
        token := GetToken(reply, 1); C.res := TCPNet.Protocol;
        IF token # 0 THEN
          REPEAT
            O.Delay(PollDelay); O.Get(txOwner);
            PutToken(output, HeaderSize, token);
            status := Exchange(C, PollFrame, TokenSize, reply);
            O.Release(txOwner);
            IF status = TCPNet.OK THEN
              IF GetToken(reply, 1) = token THEN C.res := reply[0]
              ELSE C.res := TCPNet.Protocol
              END
            ELSE C.res := status
            END
          UNTIL (status # TCPNet.OK) OR (C.res # TCPNet.Busy)
        END
      END
    END
  END Transmit;

  PROCEDURE SendInt*(VAR C: Channel; data: INTEGER);
  BEGIN
    ASSERT((C # NIL) & ~C.receiving);
    O.Get(txOwner); PutInteger(0, data); Transmit(C, IntFrame, 8)
  END SendInt;

  PROCEDURE Send*(VAR C: Channel; data: ARRAY OF INTEGER);
    VAR i: INTEGER;
  BEGIN
    ASSERT((C # NIL) & ~C.receiving);
    IF LEN(data) > MaxIntegers THEN C.res := TCPNet.Invalid
    ELSE
      O.Get(txOwner);
      FOR i := 0 TO LEN(data)-1 DO PutInteger(8 * i, data[i]) END;
      Transmit(C, ArrayFrame, 8 * LEN(data))
    END
  END Send;

  PROCEDURE SendMessage*(VAR C: Channel; value: Message);
    VAR i: INTEGER;
  BEGIN
    ASSERT((C # NIL) & ~C.receiving);
    IF (value.length < 0) OR (value.length > MaxPayload) THEN C.res := TCPNet.Invalid
    ELSE
      O.Get(txOwner);
      FOR i := 0 TO value.length-1 DO output[HeaderSize+i] := value.data[i] END;
      Transmit(C, MessageFrame, value.length)
    END
  END SendMessage;

  PROCEDURE WaitForFrame(C: Channel);
    VAR id: INTEGER;
  BEGIN
    ASSERT((C # NIL) & C.receiving);
    id := C.id; ASSERT(inboxes[id].waiter = NIL);
    inboxes[id].waiter := O.CurTask;
    WHILE ~inboxes[id].pending & (serverResult = TCPNet.OK) DO O.Suspend(0) END;
    inboxes[id].waiter := NIL; C.res := serverResult
  END WaitForFrame;

  PROCEDURE ConsumeFrame(C: Channel; status: INTEGER);
  BEGIN
    C.res := status; inboxes[C.id].result := status; inboxes[C.id].pending := FALSE
  END ConsumeFrame;

  PROCEDURE ReceiveInt*(VAR C: Channel): INTEGER;
    VAR value, status, id: INTEGER;
  BEGIN
    WaitForFrame(C); id := C.id; value := 0;
    IF inboxes[id].pending THEN
      status := TCPNet.Protocol;
      IF (inboxes[id].kind = IntFrame) & FitsInteger(inboxes[id].data, 0) THEN value := GetInteger(inboxes[id].data, 0); status := TCPNet.OK END;
      ConsumeFrame(C, status)
    END
    RETURN value
  END ReceiveInt;

  PROCEDURE Receive*(VAR C: Channel; VAR data: ARRAY OF INTEGER);
    VAR i, status, id: INTEGER;
  BEGIN
    WaitForFrame(C); id := C.id;
    IF inboxes[id].pending THEN
      status := TCPNet.Protocol;
      IF (inboxes[id].kind = ArrayFrame) & (LEN(data) = inboxes[id].length DIV 8) THEN
        i := 0; WHILE (i < LEN(data)) & FitsInteger(inboxes[id].data, 8 * i) DO INC(i) END;
        IF i = LEN(data) THEN
          FOR i := 0 TO LEN(data)-1 DO data[i] := GetInteger(inboxes[id].data, 8 * i) END;
          status := TCPNet.OK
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
      status := TCPNet.Protocol;
      IF inboxes[id].kind = MessageFrame THEN
        FOR i := 0 TO inboxes[id].length-1 DO value.data[i] := inboxes[id].data[i] END;
        value.length := inboxes[id].length; status := TCPNet.OK
      END;
      ConsumeFrame(C, status)
    END
  END ReceiveMessage;

  PROCEDURE Ready(C: Channel): BOOLEAN;
  BEGIN RETURN (C # NIL) & C.receiving & (inboxes[C.id].pending OR (serverResult # TCPNet.OK))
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
  used := 0; nextToken := 0; server := NIL; txOwner := NIL; serverResult := TCPNet.OK;
  FOR i := 0 TO MaxChannels-1 DO
    inboxes[i].channel := NIL; inboxes[i].waiter := NIL;
    inboxes[i].token := 0; inboxes[i].pending := FALSE
  END
END TCPChannel.
