MODULE TCPChannel;
  IMPORT SYSTEM, O := COberon, TCPNet, Timers, Machine;

  CONST
    MaxChannels* = 5; MaxPayload* = 256; MaxIntegers* = MaxPayload DIV 8;
    HeaderSize = 6; Timeout = 5000;
    IntFrame = 1; ArrayFrame = 2; MessageFrame = 3;
    Magic1 = 54H; Magic2 = 43H; Version = 1;

  TYPE
    Payload* = ARRAY MaxPayload OF BYTE;
    Message* = RECORD
      length*: INTEGER;
      data*: Payload
    END;

    Channel* = POINTER TO ChannelDesc;
    ChannelDesc* = RECORD
      res*: INTEGER; (*TCPNet result of the most recent local operation*)
      port: INTEGER;
      host: ARRAY 128 OF CHAR
    END;

  VAR
    slots: ARRAY MaxChannels OF ChannelDesc;
    used: INTEGER;
    inbound: Channel;
    serverDesc: O.TaskDesc;
    serverStack: ARRAY 1024 * O.StackScale OF BYTE;
    server, waiter: O.Task;
    serverResult, frameKind, frameLength, frameResult: INTEGER;
    pending: BOOLEAN;
    input: Payload;
    txOwner: O.Resource;
    output: ARRAY HeaderSize + MaxPayload OF BYTE;

  PROCEDURE WakeWaiter;
  BEGIN
    IF (waiter # NIL) & ((waiter.state = O.sleep) OR (waiter.state = O.waiting)) THEN O.Wake(waiter) END
  END WakeWaiter;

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

  PROCEDURE TCPChannelServer;
    VAR c: TCPNet.Connection;
      header: ARRAY HeaderSize OF BYTE;
      ack: ARRAY 1 OF BYTE;
      status, count: INTEGER;
  BEGIN
    WHILE TCPNet.Status() = TCPNet.NotReady DO O.Delay(10) END;
    serverResult := TCPNet.Listen(inbound.port, Timeout);
    WHILE serverResult = TCPNet.OK DO
      serverResult := TCPNet.Accept(0, c);
      IF serverResult = TCPNet.OK THEN
        status := ReadExact(c, header, LEN(header));
        IF status = TCPNet.OK THEN
          frameKind := header[3]; frameLength := header[4] + 256 * header[5];
          IF (header[0] = Magic1) & (header[1] = Magic2) & (header[2] = Version) &
              (frameLength <= MaxPayload) &
              (((frameKind = IntFrame) & (frameLength = 8)) OR
               ((frameKind = ArrayFrame) & (frameLength MOD 8 = 0)) OR (frameKind = MessageFrame)) THEN
            status := ReadExact(c, input, frameLength);
            IF status = TCPNet.OK THEN
              pending := TRUE; WakeWaiter;
              O.Suspend(0);
              ack[0] := frameResult;
              status := TCPNet.Send(c, ack, LEN(ack), Timeout, count)
            END
          END
        END;
        status := TCPNet.Close(c, Timeout)
      END
    END;
    WakeWaiter; O.Stop
  END TCPChannelServer;

  PROCEDURE Init*(VAR C: Channel; host: ARRAY OF CHAR; port: INTEGER);
    VAR n, i: INTEGER;
  BEGIN
    ASSERT(used < MaxChannels);
    ASSERT((port > 0) & (port <= 65535));
    n := 0; WHILE (n < LEN(host)) & (host[n] # 0X) DO INC(n) END;
    ASSERT(n < LEN(slots[used].host));
    IF n = 0 THEN ASSERT(inbound = NIL) END;
    C := SYSTEM.VAL(Channel, SYSTEM.ADR(slots[used])); INC(used);
    FOR i := 0 TO n-1 DO C.host[i] := host[i] END;
    C.host[n] := 0X; C.port := port; C.res := TCPNet.OK;
    IF n = 0 THEN
      inbound := C; server := O.NewTask(serverDesc, TCPChannelServer, 0, 0);
      O.InstallLo(server, serverStack)
    END
  END Init;

  PROCEDURE PutInteger(offset, value: INTEGER);
    VAR i: INTEGER;
  BEGIN
    FOR i := 0 TO 7 DO
      output[HeaderSize + offset + i] := value MOD 256; value := value DIV 256
    END
  END PutInteger;

  PROCEDURE FitsInteger(offset: INTEGER): BOOLEAN;
    VAR i, extension: INTEGER;
  BEGIN
    extension := 0; IF input[offset + Machine.WordSize - 1] >= 128 THEN extension := 255 END;
    i := Machine.WordSize;
    WHILE (i < 8) & (input[offset + i] = extension) DO INC(i) END
    RETURN i = 8
  END FitsInteger;

  PROCEDURE GetInteger(offset: INTEGER): INTEGER;
    VAR i, value: INTEGER;
  BEGIN
    value := input[offset + Machine.WordSize - 1]; IF value >= 128 THEN DEC(value, 256) END;
    FOR i := Machine.WordSize - 2 TO 0 BY -1 DO value := 256 * value + input[offset+i] END
    RETURN value
  END GetInteger;

  PROCEDURE Transmit(C: Channel; kind, length: INTEGER);
    VAR c: TCPNet.Connection;
      ack: ARRAY 1 OF BYTE;
      count, status: INTEGER;
  BEGIN
    output[0] := Magic1; output[1] := Magic2; output[2] := Version;
    output[3] := kind; output[4] := length MOD 256; output[5] := length DIV 256;
    C.res := TCPNet.Open(C.host, C.port, Timeout, c);
    IF C.res = TCPNet.OK THEN
      C.res := TCPNet.Send(c, output, HeaderSize + length, Timeout, count);
      IF C.res = TCPNet.OK THEN
        C.res := TCPNet.Receive(c, ack, LEN(ack), 0, count);
        IF (C.res = TCPNet.OK) & (ack[0] # TCPNet.OK) THEN C.res := TCPNet.Protocol END
      END;
      status := TCPNet.Close(c, Timeout)
    END
  END Transmit;

  PROCEDURE SendInt*(VAR C: Channel; data: INTEGER);
  BEGIN
    ASSERT((C # NIL) & (C # inbound));
    O.Get(txOwner); PutInteger(0, data); Transmit(C, IntFrame, 8); O.Release(txOwner)
  END SendInt;

  PROCEDURE Send*(VAR C: Channel; data: ARRAY OF INTEGER);
    VAR i: INTEGER;
  BEGIN
    ASSERT((C # NIL) & (C # inbound));
    IF LEN(data) > MaxIntegers THEN C.res := TCPNet.Invalid
    ELSE
      O.Get(txOwner);
      FOR i := 0 TO LEN(data)-1 DO PutInteger(8 * i, data[i]) END;
      Transmit(C, ArrayFrame, 8 * LEN(data)); O.Release(txOwner)
    END
  END Send;

  PROCEDURE SendMessage*(VAR C: Channel; value: Message);
    VAR i: INTEGER;
  BEGIN
    ASSERT((C # NIL) & (C # inbound));
    IF (value.length < 0) OR (value.length > MaxPayload) THEN C.res := TCPNet.Invalid
    ELSE
      O.Get(txOwner);
      FOR i := 0 TO value.length-1 DO output[HeaderSize+i] := value.data[i] END;
      Transmit(C, MessageFrame, value.length); O.Release(txOwner)
    END
  END SendMessage;

  PROCEDURE WaitForFrame(C: Channel);
  BEGIN
    ASSERT((C # NIL) & (C = inbound) & (waiter = NIL));
    waiter := O.CurTask;
    WHILE ~pending & (serverResult = TCPNet.OK) DO O.Suspend(0) END;
    waiter := NIL; C.res := serverResult
  END WaitForFrame;

  PROCEDURE ConsumeFrame(C: Channel; status: INTEGER);
  BEGIN
    C.res := status; frameResult := status; pending := FALSE; O.Wake(server)
  END ConsumeFrame;

  PROCEDURE ReceiveInt*(VAR C: Channel): INTEGER;
    VAR value, status: INTEGER;
  BEGIN
    WaitForFrame(C); value := 0;
    IF pending THEN
      status := TCPNet.Protocol;
      IF (frameKind = IntFrame) & FitsInteger(0) THEN value := GetInteger(0); status := TCPNet.OK END;
      ConsumeFrame(C, status)
    END
    RETURN value
  END ReceiveInt;

  PROCEDURE Receive*(VAR C: Channel; VAR data: ARRAY OF INTEGER);
    VAR i, status: INTEGER;
  BEGIN
    WaitForFrame(C);
    IF pending THEN
      status := TCPNet.Protocol;
      IF (frameKind = ArrayFrame) & (LEN(data) = frameLength DIV 8) THEN
        i := 0; WHILE (i < LEN(data)) & FitsInteger(8 * i) DO INC(i) END;
        IF i = LEN(data) THEN
          FOR i := 0 TO LEN(data)-1 DO data[i] := GetInteger(8 * i) END;
          status := TCPNet.OK
        END
      END;
      ConsumeFrame(C, status)
    END
  END Receive;

  PROCEDURE ReceiveMessage*(VAR C: Channel; VAR value: Message);
    VAR i, status: INTEGER;
  BEGIN
    WaitForFrame(C);
    IF pending THEN
      status := TCPNet.Protocol;
      IF frameKind = MessageFrame THEN
        FOR i := 0 TO frameLength-1 DO value.data[i] := input[i] END;
        value.length := frameLength; status := TCPNet.OK
      END;
      ConsumeFrame(C, status)
    END
  END ReceiveMessage;

  PROCEDURE AltSkip*(VAR channels: ARRAY OF Channel): Channel;
    VAR i: INTEGER; selected: Channel;
  BEGIN
    i := 0; selected := NIL;
    IF (inbound # NIL) & (pending OR (serverResult # TCPNet.OK)) THEN
      WHILE (i < LEN(channels)) & (channels[i] # inbound) DO INC(i) END;
      IF i < LEN(channels) THEN selected := channels[i]; channels[i] := NIL END
    END
    RETURN selected
  END AltSkip;

  PROCEDURE AltReceive*(VAR channels: ARRAY OF Channel; timeout: INTEGER): Channel;
    VAR i, deadline: INTEGER; selected: Channel;
  BEGIN
    ASSERT((timeout >= 0) & (waiter = NIL));
    ASSERT((O.CurTask.pri = O.LoPri) OR (timeout > 0));
    selected := AltSkip(channels);
    IF selected = NIL THEN
      i := 0;
      WHILE (i < LEN(channels)) & ((channels[i] = NIL) OR (channels[i] # inbound)) DO INC(i) END;
      IF i < LEN(channels) THEN
        waiter := O.CurTask; deadline := Timers.Time() + timeout;
        WHILE ~pending & (serverResult = TCPNet.OK) & ((timeout = 0) OR (Timers.Time()-deadline < 0)) DO
          IF timeout = 0 THEN O.Suspend(0) ELSE O.After(deadline) END
        END;
        waiter := NIL; selected := AltSkip(channels)
      ELSIF timeout = 0 THEN O.Suspend(0)
      ELSE O.Delay(timeout)
      END
    END
    RETURN selected
  END AltReceive;

BEGIN
  used := 0; inbound := NIL; waiter := NIL; txOwner := NIL;
  serverResult := TCPNet.OK; pending := FALSE
END TCPChannel.
