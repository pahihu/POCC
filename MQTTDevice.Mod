MODULE MQTTDevice;
  IMPORT Main, MainDebug, O := COberon, UART, Out, TCPNet, MQTT;

  CONST Host = "192.168.1.10"; Port = 1883; ClientID = "risc5demo";
    SSID = ""; WiFiPassword = ""; User = ""; Password = "";
    Topic = "risc5/demo"; QoS = 0;

  VAR descriptor: O.TaskDesc; stack: ARRAY 2048 * O.StackScale OF BYTE;
    message: ARRAY 5 OF BYTE;

  PROCEDURE Incoming(topic: ARRAY OF CHAR; payload: ARRAY OF BYTE;
      length: INTEGER; retained: BOOLEAN);
    VAR i: INTEGER;
  BEGIN
    Out.String(topic); Out.String(" ");
    FOR i := 0 TO length-1 DO
      Out.Char(CHR(payload[i]));
      IF i MOD 32 = 31 THEN O.Pause END
    END;
    Out.Ln
  END Incoming;

  PROCEDURE Run;
    VAR status, ignored: INTEGER;
  BEGIN
    Out.Init(UART.PutCh);
    status := TCPNet.Init(5000);
    IF (status = TCPNet.OK) & (SSID # "") THEN status := TCPNet.Join(SSID, WiFiPassword, 15000) END;
    IF status = TCPNet.OK THEN
      ignored := MQTT.SetHandler(Incoming);
      status := MQTT.Connect(Host, Port, ClientID, User, Password, 30, 5000);
      IF status = MQTT.OK THEN status := MQTT.SubscribeQoS(Topic, QoS, 5000) END;
      IF status = MQTT.OK THEN
        message[0] := 104; message[1] := 101; message[2] := 108;
        message[3] := 108; message[4] := 111;
        status := MQTT.PublishQoS(Topic, message, LEN(message), FALSE, QoS, 5000)
      END;
      WHILE MQTT.connected & ((status = MQTT.OK) OR (status = MQTT.Timeout)) DO
        status := MQTT.Poll(1000)
      END;
      ignored := MQTT.Disconnect(1000)
    END;
    Out.String("MQTT stopped, status "); Out.Int(status,0); Out.Ln; Main.Abort
  END Run;

BEGIN
  O.InstallLo(O.NewTask(descriptor, Run, 0, 0), stack); O.Loop
END MQTTDevice.
