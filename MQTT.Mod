MODULE MQTT;
  IMPORT O := COberon, TCPNet, Timers;

  CONST
    OK* = 0; Invalid* = 1; Busy* = 2; Closed* = 3; Timeout* = 4;
    Transport* = 5; Protocol* = 6; TooLarge* = 7; Refused* = 8; Rejected* = 9;
    MaxTopic* = 127; MaxPayload* = 1024;
    MaxBody = MaxTopic + MaxPayload + 4; MaxCredential = 127;
    CloseTimeout = 1000; PingTimeout = 5000;
    ConnAck = 20H; PubAck = 40H; PubRec = 50H; PubRel = 62H; PubComp = 70H;
    SubAck = 90H; UnsubAck = 0B0H; PingResp = 0D0H;
    MaxIncomingQoS2* = 4;

  TYPE
    Handler* = PROCEDURE(topic: ARRAY OF CHAR; payload: ARRAY OF BYTE; length: INTEGER; retained: BOOLEAN);

  VAR
    connected*: BOOLEAN;
    brokerCode*, netResult*: INTEGER;
    active, ping: BOOLEAN;
    c: TCPNet.Connection;
    callback: Handler;
    incoming: ARRAY MaxIncomingQoS2 OF INTEGER;
    interval, lastSend, pingDeadline, id: INTEGER;
    input: ARRAY 128 OF BYTE;
    ring: ARRAY 2048 OF BYTE;
    rx: ARRAY MaxBody OF BYTE;
    tx: ARRAY MaxBody+3 OF BYTE;
    topic: ARRAY MaxTopic+1 OF CHAR;
    pos, count, header, factor, remaining, used, out: INTEGER;

  PROCEDURE Length(s: ARRAY OF CHAR; limit: INTEGER): INTEGER;
    VAR n: INTEGER;
  BEGIN
    n := 0;
    WHILE (n < LEN(s)) & (n <= limit) & (s[n] # 0X) DO INC(n) END;
    IF (n = LEN(s)) OR (n > limit) THEN n := -1 END
    RETURN n
  END Length;

  PROCEDURE UTF8(s: ARRAY OF CHAR; n: INTEGER): BOOLEAN;
    VAR i, b, left, low, high: INTEGER; ok: BOOLEAN;
  BEGIN
    i := 0; left := 0; low := 128; high := 191; ok := TRUE;
    WHILE (i < n) & ok DO
      b := ORD(s[i]); INC(i);
      IF left > 0 THEN
        ok := (b >= low) & (b <= high); DEC(left); low := 128; high := 191
      ELSIF b = 0 THEN ok := FALSE
      ELSIF b >= 128 THEN
        IF (b >= 194) & (b <= 223) THEN left := 1
        ELSIF (b >= 224) & (b <= 239) THEN
          left := 2;
          IF b = 224 THEN low := 160 ELSIF b = 237 THEN high := 159 END
        ELSIF (b >= 240) & (b <= 244) THEN
          left := 3;
          IF b = 240 THEN low := 144 ELSIF b = 244 THEN high := 143 END
        ELSE ok := FALSE
        END
      END
    END
    RETURN ok & (left = 0)
  END UTF8;

  PROCEDURE TopicOK(s: ARRAY OF CHAR; n: INTEGER; filter: BOOLEAN): BOOLEAN;
    VAR i: INTEGER; ch: CHAR; ok: BOOLEAN;
  BEGIN
    ok := (n > 0) & UTF8(s, n); i := 0;
    WHILE (i < n) & ok DO
      ch := s[i];
      IF (ch = "#") OR (ch = "+") THEN
        ok := filter & ((i = 0) OR (s[i-1] = "/")) &
          ((i = n-1) OR ((ch = "+") & (s[i+1] = "/")))
      END;
      INC(i)
    END
    RETURN ok
  END TopicOK;

  PROCEDURE Start(flags, size: INTEGER);
  BEGIN
    tx[0] := flags; out := 2;
    IF size < 128 THEN tx[1] := size
    ELSE tx[1] := size MOD 128 + 128; tx[2] := size DIV 128; out := 3
    END
  END Start;

  PROCEDURE Word(n: INTEGER);
  BEGIN
    tx[out] := n DIV 256; tx[out+1] := n MOD 256; INC(out,2)
  END Word;

  PROCEDURE String(s: ARRAY OF CHAR; n: INTEGER);
    VAR i: INTEGER;
  BEGIN
    Word(n);
    FOR i := 0 TO n-1 DO tx[out] := ORD(s[i]); INC(out) END
  END String;

  PROCEDURE Result(code: INTEGER): INTEGER;
    VAR status: INTEGER;
  BEGIN
    status := Transport;
    IF code = TCPNet.OK THEN status := OK
    ELSIF code = TCPNet.Closed THEN status := Closed
    ELSIF code = TCPNet.Timeout THEN status := Timeout
    END
    RETURN status
  END Result;

  PROCEDURE Send(timeout: INTEGER): INTEGER;
    VAR sent: INTEGER;
  BEGIN
    netResult := TCPNet.Send(c, tx, out, timeout, sent);
    IF netResult = TCPNet.OK THEN lastSend := Timers.Time() END
    RETURN Result(netResult)
  END Send;

  PROCEDURE Drop(timeout: INTEGER): INTEGER;
    VAR code: INTEGER;
  BEGIN
    connected := FALSE; ping := FALSE; code := TCPNet.OK;
    IF c # 0 THEN
      code := TCPNet.Close(c, timeout);
      IF (code = TCPNet.OK) OR (code = TCPNet.Invalid) THEN c := 0; code := TCPNet.OK END
    END
    RETURN code
  END Drop;

  PROCEDURE Fail(status: INTEGER): INTEGER;
    VAR ignored: INTEGER;
  BEGIN
    ignored := Drop(CloseTimeout)
    RETURN status
  END Fail;

  PROCEDURE ByteIn(deadline: INTEGER): INTEGER;
    VAR b, wait: INTEGER;
  BEGIN
    b := -1;
    IF pos = count THEN
      wait := deadline - Timers.Time();
      IF wait <= 0 THEN
        IF TCPNet.HasInput(c) THEN wait := 1 ELSE netResult := TCPNet.Timeout END
      END;
      IF wait > 0 THEN
        pos := 0;
        netResult := TCPNet.Receive(c, input, LEN(input), wait, count)
      END
    END;
    IF pos < count THEN b := input[pos]; INC(pos) END
    RETURN b
  END ByteIn;

  PROCEDURE Packet(deadline: INTEGER; VAR flags, size: INTEGER): INTEGER;
    (*Retain partially received frames across caller and keepalive deadlines.*)
    VAR b, status: INTEGER; done: BOOLEAN;
  BEGIN
    status := OK; done := FALSE;
    WHILE (status = OK) & ~done DO
      IF (header >= 0) & (factor = 0) & (used = remaining) THEN
        flags := header; size := remaining; header := -1; done := TRUE
      ELSE
        b := ByteIn(deadline);
        IF b < 0 THEN status := Result(netResult)
        ELSIF header < 0 THEN
          header := b; factor := 1; remaining := 0; used := 0
        ELSIF factor # 0 THEN
          remaining := remaining + (b MOD 128)*factor;
          IF remaining > MaxBody THEN status := TooLarge
          ELSIF b < 128 THEN
            IF (factor > 1) & (b = 0) THEN status := Protocol ELSE factor := 0 END
          ELSIF factor >= 2097152 THEN status := Protocol
          ELSE factor := factor*128
          END
        ELSE rx[used] := b; INC(used)
        END
      END
    END
    RETURN status
  END Packet;

  PROCEDURE Earlier(a, b: INTEGER): INTEGER;
  BEGIN
    IF a-b > 0 THEN a := b END
    RETURN a
  END Earlier;

  PROCEDURE Wait(deadline: INTEGER; VAR flags, size: INTEGER): INTEGER;
    VAR now, wake, status, wait: INTEGER; done: BOOLEAN;
  BEGIN
    status := OK; done := FALSE;
    WHILE ~done DO
      now := Timers.Time(); wake := deadline; status := OK;
      IF ping THEN
        wake := Earlier(wake, pingDeadline);
        IF now-pingDeadline >= 0 THEN status := Timeout END
      ELSIF interval > 0 THEN
        wake := Earlier(wake, lastSend + interval);
        IF now - (lastSend + interval) >= 0 THEN
          (*A zero-wait poll can still send a due heartbeat.*)
          wait := deadline-now; IF wait <= 0 THEN wait := CloseTimeout END;
          IF wait > PingTimeout THEN wait := PingTimeout END;
          Start(0C0H, 0); status := Send(wait);
          IF status = OK THEN
            ping := TRUE; wait := interval*2;
            IF wait > PingTimeout THEN wait := PingTimeout END;
            pingDeadline := lastSend+wait; wake := Earlier(deadline, pingDeadline)
          END
        END
      END;
      IF status # OK THEN status := Fail(status); done := TRUE
      ELSE
        status := Packet(wake, flags, size);
        IF status = Timeout THEN
          now := Timers.Time();
          IF ping & (now-pingDeadline >= 0) THEN status := Fail(Timeout); done := TRUE
          ELSIF now-deadline >= 0 THEN done := TRUE
          END
        ELSE done := TRUE
        END
      END
    END
    RETURN status
  END Wait;

  PROCEDURE SendBy(deadline: INTEGER): INTEGER;
    VAR wait, status: INTEGER;
  BEGIN
    wait := deadline - Timers.Time(); status := Timeout;
    IF wait > 0 THEN status := Send(wait) END
    RETURN status
  END SendBy;

  PROCEDURE SendId(flags, packetId, deadline: INTEGER): INTEGER;
  BEGIN
    Start(flags, 2); Word(packetId)
    RETURN SendBy(deadline)
  END SendId;

  PROCEDURE FindIncoming(packetId: INTEGER): INTEGER;
    VAR i: INTEGER;
  BEGIN
    i := 0;
    WHILE (i < LEN(incoming)) & (incoming[i] # packetId) DO INC(i) END
    RETURN i
  END FindIncoming;

  PROCEDURE Deliver(flags, size, deadline: INTEGER): INTEGER;
    VAR n, i, length, status, qos, offset, packetId, slot: INTEGER; fresh: BOOLEAN;
  BEGIN
    status := Protocol; qos := flags DIV 2 MOD 4;
    IF (flags DIV 16 = 3) & (qos <= 2) & ((qos > 0) OR (flags MOD 16 < 2)) & (size >= 3) THEN
      n := rx[0]*256 + rx[1]; offset := n + 2;
      IF qos > 0 THEN INC(offset, 2) END;
      length := size - offset;
      IF (n > MaxTopic) OR (length > MaxPayload) THEN status := TooLarge
      ELSIF (n > 0) & (length >= 0) THEN
        FOR i := 0 TO n-1 DO topic[i] := CHR(rx[2+i]) END;
        topic[n] := 0X;
        packetId := 0;
        IF qos > 0 THEN packetId := rx[offset-2]*256 + rx[offset-1] END;
        IF TopicOK(topic, n, FALSE) & ((qos = 0) OR (packetId # 0)) THEN
          status := OK; fresh := TRUE;
          IF qos = 2 THEN
            (*Deliver on first PUBLISH and keep only the ID until PUBREL.*)
            fresh := FindIncoming(packetId) = LEN(incoming);
            IF fresh THEN
              slot := FindIncoming(0);
              IF slot < LEN(incoming) THEN incoming[slot] := packetId
              ELSE status := TooLarge
              END
            END
          END;
          IF (status = OK) & fresh & (callback # NIL) THEN
            (*Move the payload to the front so it can be passed as an open array.*)
            FOR i := 0 TO length-1 DO rx[i] := rx[offset+i] END;
            callback(topic, rx, length, ODD(flags))
          END;
          IF qos = 1 THEN status := SendId(PubAck, packetId, deadline)
          ELSIF (qos = 2) & (status = OK) THEN status := SendId(PubRec, packetId, deadline)
          END
        END
      END
    ELSIF (flags = PubRel) & (size = 2) THEN
      packetId := rx[0]*256 + rx[1];
      IF packetId # 0 THEN
        slot := FindIncoming(packetId);
        status := SendId(PubComp, packetId, deadline);
        IF (status = OK) & (slot < LEN(incoming)) THEN incoming[slot] := 0 END
      END
    ELSIF (flags = PingResp) & (size = 0) & ping THEN
      ping := FALSE; status := OK
    END
    RETURN status
  END Deliver;

  PROCEDURE SetHandler*(handler: Handler): INTEGER;
    VAR status: INTEGER;
  BEGIN
    status := Busy;
    IF ~active THEN callback := handler; status := OK END
    RETURN status
  END SetHandler;

  PROCEDURE Connect*(host: ARRAY OF CHAR; port: INTEGER;
      clientId, user, password: ARRAY OF CHAR; keepAlive, timeout: INTEGER): INTEGER;
    VAR n, u, p, size, flags, status, deadline, wait, i: INTEGER;
  BEGIN
    status := Busy;
    IF ~active & ~connected THEN
      n := Length(clientId, MaxCredential); u := Length(user, MaxCredential);
      p := Length(password, MaxCredential); status := Invalid;
      IF (timeout > 0) & (port > 0) & (port <= 65535) &
         (keepAlive >= 0) & (keepAlive <= 65535) & (Length(host, 127) > 0) &
         (n > 0) & (u >= 0) & (p >= 0) & ((p = 0) OR (u > 0)) &
         UTF8(clientId, n) & UTF8(user, u) THEN
        active := TRUE; brokerCode := -1; id := 0; pos := 0; count := 0; header := -1;
        FOR i := 0 TO LEN(incoming)-1 DO incoming[i] := 0 END;
        netResult := Drop(CloseTimeout);
        IF netResult = TCPNet.OK THEN
          deadline := Timers.Time()+timeout;
          netResult := TCPNet.Open(host, port, timeout, c);
          IF netResult = TCPNet.OK THEN
            netResult := TCPNet.AttachReceiveBuffer(c, ring)
          END;
          IF netResult = TCPNet.OK THEN
            size := 12+n; flags := 2;
            IF u > 0 THEN INC(size,u+2); INC(flags,128) END;
            IF p > 0 THEN INC(size,p+2); INC(flags,64) END;
            Start(10H,size); String("MQTT",4);
            tx[out] := 4; tx[out+1] := flags; INC(out,2); Word(keepAlive);
            String(clientId,n);
            IF u > 0 THEN String(user,u) END;
            IF p > 0 THEN String(password,p) END;
            wait := deadline - Timers.Time();
            IF wait <= 0 THEN status := Timeout ELSE status := Send(wait) END;
            IF status = OK THEN
              status := Packet(deadline,flags,size);
              IF status = OK THEN
                IF (flags # ConnAck) OR (size # 2) OR (rx[0] # 0) OR (rx[1] > 5) THEN
                  status := Protocol
                ELSE
                  brokerCode := rx[1];
                  IF brokerCode # 0 THEN status := Refused
                  ELSE connected := TRUE; interval := keepAlive*500
                  END
                END
              END
            END
          ELSE status := Result(netResult)
          END
        ELSE status := Result(netResult)
        END;
        IF status # OK THEN status := Fail(status) END;
        active := FALSE
      END
    END
    RETURN status
  END Connect;

  PROCEDURE Ack(deadline, expected, ackSize, qos: INTEGER): INTEGER;
    VAR status, flags, size: INTEGER; done: BOOLEAN;
  BEGIN
    status := OK; done := FALSE;
    WHILE (status = OK) & ~done DO
      status := Timeout;
      IF deadline - Timers.Time() > 0 THEN status := Wait(deadline, flags, size) END;
      IF status = OK THEN
        IF flags = expected THEN
          done := TRUE;
          IF (size # ackSize) OR (rx[0]*256 + rx[1] # id) THEN status := Protocol
          ELSIF expected = SubAck THEN
            IF rx[2] = 80H THEN status := Rejected
            ELSIF rx[2] > qos THEN status := Protocol
            END
          END
        ELSIF (expected = PubComp) & (flags = PubRec) THEN
          IF (size = 2) & (rx[0]*256 + rx[1] = id) THEN
            status := SendId(PubRel, id, deadline)
          ELSE status := Protocol
          END
        ELSE status := Deliver(flags, size, deadline)
        END
      END
    END
    RETURN status
  END Ack;

  PROCEDURE PublishQoS*(topicName: ARRAY OF CHAR; payload: ARRAY OF BYTE; length: INTEGER;
      retain: BOOLEAN; qos, timeout: INTEGER): INTEGER;
    VAR n, i, flags, size, status, deadline: INTEGER;
  BEGIN
    status := Busy;
    IF ~active THEN
      IF ~connected THEN status := Closed
      ELSE
        status := Invalid; n := Length(topicName, MaxTopic);
        IF (timeout > 0) & (qos >= 0) & (qos <= 2) & TopicOK(topicName,n,FALSE) & (length >= 0) &
           (length <= MaxPayload) & (length <= LEN(payload)) THEN
          active := TRUE; deadline := Timers.Time() + timeout;
          flags := 30H + qos*2; size := 2 + n + length;
          IF retain THEN INC(flags) END;
          IF qos > 0 THEN INC(size, 2) END;
          Start(flags, size); String(topicName, n);
          IF qos > 0 THEN id := id MOD 65535 + 1; Word(id) END;
          FOR i := 0 TO length-1 DO tx[out] := payload[i]; INC(out) END;
          status := SendBy(deadline);
          IF status = OK THEN
            IF qos = 1 THEN status := Ack(deadline, PubAck, 2, 0)
            ELSIF qos = 2 THEN
              status := Ack(deadline, PubRec, 2, 0);
              IF status = OK THEN status := SendId(PubRel, id, deadline) END;
              IF status = OK THEN status := Ack(deadline, PubComp, 2, 0) END
            END
          END;
          IF status # OK THEN status := Fail(status) END;
          active := FALSE
        END
      END
    END
    RETURN status
  END PublishQoS;

  PROCEDURE Publish*(topicName: ARRAY OF CHAR; payload: ARRAY OF BYTE; length: INTEGER;
      retain: BOOLEAN; timeout: INTEGER): INTEGER;
  BEGIN RETURN PublishQoS(topicName, payload, length, retain, 0, timeout)
  END Publish;

  PROCEDURE Subscription(filter: ARRAY OF CHAR; add: BOOLEAN; qos, timeout: INTEGER): INTEGER;
    VAR n, ack, ackSize, status, deadline: INTEGER;
  BEGIN
    status := Busy;
    IF ~active THEN
      IF ~connected THEN status := Closed
      ELSE
        status := Invalid; n := Length(filter, MaxTopic);
        IF (timeout > 0) & (qos >= 0) & (qos <= 2) & TopicOK(filter,n,TRUE) THEN
          active := TRUE; deadline := Timers.Time()+timeout;
          id := id MOD 65535 + 1;
          IF add THEN Start(82H,5+n); ack := SubAck; ackSize := 3
          ELSE Start(0A2H,4+n); ack := UnsubAck; ackSize := 2
          END;
          Word(id); String(filter,n);
          IF add THEN tx[out] := qos; INC(out) END;
          status := SendBy(deadline);
          IF status = OK THEN status := Ack(deadline, ack, ackSize, qos) END;
          IF (status # OK) & (status # Rejected) THEN status := Fail(status) END;
          active := FALSE
        END
      END
    END
    RETURN status
  END Subscription;

  PROCEDURE SubscribeQoS*(filter: ARRAY OF CHAR; qos, timeout: INTEGER): INTEGER;
  BEGIN RETURN Subscription(filter, TRUE, qos, timeout)
  END SubscribeQoS;

  PROCEDURE Subscribe*(filter: ARRAY OF CHAR; timeout: INTEGER): INTEGER;
  BEGIN RETURN Subscription(filter, TRUE, 0, timeout)
  END Subscribe;

  PROCEDURE Unsubscribe*(filter: ARRAY OF CHAR; timeout: INTEGER): INTEGER;
  BEGIN RETURN Subscription(filter, FALSE, 0, timeout)
  END Unsubscribe;

  PROCEDURE Poll*(timeout: INTEGER): INTEGER;
    VAR flags, size, status, deadline: INTEGER;
  BEGIN
    status := Busy;
    IF ~active THEN
      IF ~connected THEN status := Closed
      ELSIF timeout < 0 THEN status := Invalid
      ELSE
        active := TRUE; deadline := Timers.Time() + timeout;
        status := Wait(deadline, flags, size);
        IF status = OK THEN
          (*A zero-wait poll can still send the required acknowledgment.*)
          IF timeout = 0 THEN deadline := Timers.Time() + CloseTimeout END;
          status := Deliver(flags, size, deadline);
          IF status # OK THEN status := Fail(status) END
        ELSIF status # Timeout THEN status := Fail(status)
        END;
        active := FALSE
      END
    END
    RETURN status
  END Poll;

  PROCEDURE Disconnect*(timeout: INTEGER): INTEGER;
    VAR status, closeCode: INTEGER;
  BEGIN
    status := Busy;
    IF ~active THEN
      status := Invalid;
      IF timeout > 0 THEN
        active := TRUE; status := OK;
        IF connected THEN Start(0E0H,0); status := Send(timeout) END;
        closeCode := Drop(timeout);
        IF status = OK THEN netResult := closeCode; status := Result(closeCode) END;
        active := FALSE
      END
    END
    RETURN status
  END Disconnect;

BEGIN
  c := 0; connected := FALSE; active := FALSE; ping := FALSE; callback := NIL;
  brokerCode := -1; netResult := TCPNet.OK
END MQTT.
