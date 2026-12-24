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
    Out.String("MQTTInterop PASS"); Out.Ln; Main.Abort
  END Run;

BEGIN
  SYSTEM.GET(-60, port);
  O.InstallLo(O.NewTask(descriptor, Run, 0, 0), stack); O.Loop
END MQTTInterop.
