MODULE SNMPDevice;
  IMPORT Main, MainDebug, O := COberon, Timers, UDPNet, SNMP, UART, Out;

  CONST Port = 161; Community = "risc5-monitor"; SysName = "risc5";
    SSID = ""; WiFiPassword = ""; Timeout = 4000;

  VAR agent: SNMP.Agent; task: O.TaskDesc; stack: ARRAY 3072 OF BYTE;
    request, response: ARRAY SNMP.MaxMessage OF BYTE;
    ticks, lastTime, remainder: INTEGER;

  PROCEDURE Text(text: ARRAY OF CHAR; VAR value: SNMP.Value);
    VAR i: INTEGER;
  BEGIN
    i := 0;
    WHILE (i < LEN(text)) & (i < LEN(value.bytes)) & (text[i] # 0X) DO
      value.bytes[i] := ORD(text[i]); INC(i)
    END;
    value.tag := SNMP.Octets; value.length := i
  END Text;

  PROCEDURE Description(VAR value: SNMP.Value);
  BEGIN Text("RISC5 ComsTime", value)
  END Description;

  PROCEDURE Name(VAR value: SNMP.Value);
  BEGIN Text(SysName, value)
  END Name;

  PROCEDURE Uptime(VAR value: SNMP.Value);
  BEGIN value.tag := SNMP.TimeTicks; value.number := ticks
  END Uptime;

  PROCEDURE Register(oid: ARRAY OF CHAR; read: SNMP.Reader);
    VAR bytes: ARRAY 8 OF BYTE; i: INTEGER; ok: BOOLEAN;
  BEGIN
    FOR i := 0 TO LEN(bytes)-1 DO bytes[i] := ORD(oid[i]) END;
    ok := SNMP.AddScalar(agent, bytes, LEN(bytes), read); ASSERT(ok)
  END Register;

  PROCEDURE Clock;
    VAR now, elapsed: INTEGER;
  BEGIN
    now := Timers.Time(); elapsed := now - lastTime + remainder; lastTime := now;
    INC(ticks, elapsed DIV 10); remainder := elapsed MOD 10
  END Clock;

  PROCEDURE Serve;
    VAR status, port, length: INTEGER; host: UDPNet.Host;
  BEGIN
    status := UDPNet.Init(Timeout);
    IF (status = UDPNet.OK) & (SSID # "") THEN
      status := UDPNet.Join(SSID, WiFiPassword, 20000)
    END;
    IF status = UDPNet.OK THEN status := UDPNet.Bind(Port, Timeout) END;
    IF status = UDPNet.OK THEN
      Out.String("SNMP READY"); Out.Ln;
      REPEAT
        Clock;
        status := UDPNet.ReceiveFrom(request, host, port, length);
        IF status = UDPNet.OK THEN
          length := SNMP.Respond(agent, request, length, Community, response);
          IF length > 0 THEN
            status := UDPNet.SendTo(host, port, response, length, Timeout);
            IF status # UDPNet.OK THEN
              Out.String("SNMP send error "); Out.Int(status, 0); Out.Ln
            END
          END
        ELSIF status = UDPNet.WouldBlock THEN O.Delay(1)
        ELSIF status # UDPNet.Truncated THEN
          Out.String("SNMP receive error "); Out.Int(status, 0); Out.Ln;
          status := UDPNet.Closed
        END
      UNTIL status = UDPNet.Closed
    ELSE
      Out.String("SNMP startup error "); Out.Int(status, 0); Out.Ln
    END;
    REPEAT O.Stop UNTIL FALSE
  END Serve;

BEGIN
  Out.Init(UART.PutCh);
  SNMP.Init(agent);
  Register($2B06010201010100$, Description);
  Register($2B06010201010300$, Uptime);
  Register($2B06010201010500$, Name);
  ticks := 0; lastTime := Timers.Time(); remainder := 0;
  O.InstallLo(O.NewTask(task, Serve, 0, 0), stack); O.Loop
END SNMPDevice.
