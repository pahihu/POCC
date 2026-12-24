MODULE MQTTInterop;
  IMPORT Main, MainDebug, O := COberon, UART, Out, TCPNet, MQTT, SYSTEM;

  VAR descriptor: O.TaskDesc; stack: ARRAY 2048 OF BYTE;
    port, messages: INTEGER;
    data: ARRAY MQTT.MaxPayload OF BYTE;

  PROCEDURE Callback(topic: ARRAY OF CHAR; payload: ARRAY OF BYTE;
      length: INTEGER; retained: BOOLEAN);
    VAR i: INTEGER;
  BEGIN
    ASSERT(MQTT.Poll(0) = MQTT.Busy);
    IF messages = 0 THEN
      ASSERT((topic = "sensors/boot") & retained & (length = 2));
      ASSERT((payload[0] = 0) & (payload[1] = 255))
    ELSE
      ASSERT(messages = 1);
      ASSERT((topic = "sensors/binary") & ~retained & (length = LEN(data)));
      FOR i := 0 TO length-1 DO ASSERT(payload[i] = i MOD 256) END
    END;
    INC(messages)
  END Callback;

  PROCEDURE QoSCallback(topic: ARRAY OF CHAR; payload: ARRAY OF BYTE;
      length: INTEGER; retained: BOOLEAN);
    VAR i: INTEGER;
  BEGIN
    ASSERT(MQTT.Poll(0) = MQTT.Busy);
    IF messages < 3 THEN
      ASSERT((topic = "sensors/qos") & (length = 1));
      ASSERT(payload[0] = 49 + messages)
    ELSE
      ASSERT((messages = 3) & (length = MQTT.MaxPayload));
      FOR i := 0 TO MQTT.MaxTopic-1 DO ASSERT(topic[i] = "x") END;
      ASSERT(topic[MQTT.MaxTopic] = 0X);
      FOR i := 0 TO length-1 DO ASSERT(payload[i] = i MOD 256) END
    END;
    IF messages = 0 THEN ASSERT(retained) ELSE ASSERT(~retained) END;
    INC(messages)
  END QoSCallback;

  PROCEDURE QoS;
    VAR i, status: INTEGER; longTopic: ARRAY MQTT.MaxTopic + 1 OF CHAR;
  BEGIN
    messages := 0;
    ASSERT(MQTT.SetHandler(QoSCallback) = MQTT.OK);
    ASSERT(MQTT.Connect("localhost", port, "risc5test", "", "", 0, 5000) = MQTT.OK);
    ASSERT(MQTT.SubscribeQoS("sensors/qos", -1, 5000) = MQTT.Invalid);
    ASSERT(MQTT.PublishQoS("sensors/qos", data, 1, FALSE, 3, 5000) = MQTT.Invalid);
    ASSERT(MQTT.SubscribeQoS("sensors/qos", 1, 5000) = MQTT.OK);
    ASSERT(messages = 1);
    ASSERT(MQTT.SubscribeQoS("sensors/#", 2, 5000) = MQTT.OK);
    ASSERT(MQTT.SubscribeQoS("downgraded", 2, 5000) = MQTT.OK);
    ASSERT(MQTT.PublishQoS("sensors/qos", data, 0, TRUE, 1, 5000) = MQTT.OK);
    ASSERT(messages = 2);

    FOR i := 0 TO MQTT.MaxTopic-1 DO longTopic[i] := "x" END;
    longTopic[MQTT.MaxTopic] := 0X;
    ASSERT(MQTT.PublishQoS(longTopic, data, LEN(data), FALSE, 2, 5000) = MQTT.OK);
    ASSERT(messages = 4);
    (*The fixture releases the last ID immediately after PUBCOMP.*)
    i := 0;
    REPEAT
      status := MQTT.Poll(0);
      INC(i);
      IF (status = MQTT.Timeout) & MQTT.connected THEN O.Delay(1) END
    UNTIL (status # MQTT.Timeout) OR ~MQTT.connected OR (i = 5000);
    ASSERT((status = MQTT.OK) & (messages = 4));
    ASSERT(MQTT.Disconnect(5000) = MQTT.OK);

    ASSERT(MQTT.Connect("localhost", port, "risc5test", "", "", 0, 5000) = MQTT.OK);
    ASSERT(MQTT.PublishQoS("sensors/qos", data, 0, FALSE, 1, 5000) = MQTT.Protocol);
    ASSERT(~MQTT.connected);

    ASSERT(MQTT.Connect("localhost", port, "risc5test", "", "", 0, 5000) = MQTT.OK);
    ASSERT(MQTT.PublishQoS("sensors/qos", data, 0, FALSE, 2, 1000) = MQTT.Timeout);
    ASSERT(~MQTT.connected);

    ASSERT(MQTT.SetHandler(NIL) = MQTT.OK);
    ASSERT(MQTT.Connect("localhost", port, "risc5test", "", "", 0, 5000) = MQTT.OK);
    FOR i := 1 TO MQTT.MaxIncomingQoS2 DO ASSERT(MQTT.Poll(5000) = MQTT.OK) END;
    ASSERT(MQTT.Poll(5000) = MQTT.TooLarge);
    ASSERT(~MQTT.connected)
  END QoS;

  PROCEDURE Run;
    VAR status, i: INTEGER;
  BEGIN
    Out.Init(UART.PutCh); messages := 0;
    ASSERT(TCPNet.Init(5000) = TCPNet.OK);
    ASSERT(MQTT.Poll(0) = MQTT.Closed);
    ASSERT(MQTT.Connect("localhost", port, "test", "", "secret", 2, 5000) = MQTT.Invalid);
    ASSERT(MQTT.SetHandler(Callback) = MQTT.OK);
    ASSERT(MQTT.Connect("localhost", port, "risc5test", "guest", "secret", 2, 5000) = MQTT.OK);
    ASSERT(MQTT.connected & (MQTT.brokerCode = 0));
    ASSERT(MQTT.Publish("sensors/+", data, 1, FALSE, 5000) = MQTT.Invalid);
    ASSERT(MQTT.Subscribe("sensors/#/extra", 5000) = MQTT.Invalid);
    ASSERT(MQTT.Subscribe("sensors/+", 5000) = MQTT.OK);
    ASSERT(messages = 1);
    FOR i := 0 TO LEN(data)-1 DO data[i] := 255-(i MOD 256) END;
    ASSERT(MQTT.Publish("sensors/test", data, LEN(data), TRUE, 5000) = MQTT.OK);
    ASSERT(MQTT.Poll(100) = MQTT.Timeout);
    ASSERT(MQTT.connected & (messages = 1));
    ASSERT(MQTT.Poll(3000) = MQTT.OK); ASSERT(messages = 2);
    ASSERT(MQTT.Poll(3000) = MQTT.OK); (* PINGRESP *)
    ASSERT(MQTT.Unsubscribe("sensors/+", 5000) = MQTT.OK);
    ASSERT(MQTT.Subscribe("blocked", 5000) = MQTT.Rejected);
    ASSERT(MQTT.connected);
    ASSERT(MQTT.Disconnect(5000) = MQTT.OK);
    ASSERT(~MQTT.connected);

    ASSERT(MQTT.Connect("localhost", port, "risc5test", "", "", 0, 5000) = MQTT.Refused);
    ASSERT((MQTT.brokerCode = 5) & ~MQTT.connected);
    ASSERT(MQTT.Connect("localhost", port, "risc5test", "", "", 0, 5000) = MQTT.OK);
    ASSERT(MQTT.Poll(5000) = MQTT.Protocol);
    ASSERT(~MQTT.connected);

    ASSERT(MQTT.Connect("localhost", port, "risc5test", "", "", 0, 5000) = MQTT.OK);
    ASSERT(MQTT.Subscribe("sensors/+", 5000) = MQTT.Protocol);
    ASSERT(~MQTT.connected);

    ASSERT(MQTT.Connect("localhost", port, "risc5test", "", "", 0, 5000) = MQTT.OK);
    ASSERT(MQTT.Poll(5000) = MQTT.TooLarge);
    ASSERT(~MQTT.connected);

    ASSERT(MQTT.Connect("localhost", port, "risc5test", "", "", 1, 5000) = MQTT.OK);
    status := MQTT.Poll(5000);
    ASSERT((status = MQTT.Timeout) & ~MQTT.connected);

    ASSERT(MQTT.Connect("localhost", port, "risc5test", "", "", 0, 5000) = MQTT.OK);
    ASSERT(MQTT.Poll(5000) = MQTT.Closed);
    ASSERT(~MQTT.connected);
    ASSERT(MQTT.Disconnect(5000) = MQTT.OK);
    QoS;
    Out.String("MQTTInterop PASS"); Out.Ln; Main.Abort
  END Run;

BEGIN
  SYSTEM.GET(-60, port);
  O.InstallLo(O.NewTask(descriptor, Run, 0, 0), stack); O.Loop
END MQTTInterop.
