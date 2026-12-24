MODULE SNMPDevice;
  IMPORT Main, MainDebug, O := COberon, Timers, UDPNet, SNMP, UART, Out;

  CONST Port = 161; Community = "risc5-monitor"; SysName = "risc5";
    WriteCommunity = ""; (*Set a different community to enable SET.*)
    SSID = ""; WiFiPassword = ""; Timeout = 4000;

  VAR agent: SNMP.Agent; task: O.TaskDesc; stack: ARRAY 3072 * O.StackScale OF BYTE;
    request, response: ARRAY SNMP.MaxMessage OF BYTE;
    storedName: SNMP.Value;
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
  BEGIN value := storedName
  END Name;

  PROCEDURE CheckName(tag: INTEGER; data: ARRAY OF BYTE; first, last: INTEGER): INTEGER;
    VAR status, i: INTEGER;
  BEGIN
    status := 0;
    IF tag # SNMP.Octets THEN status := SNMP.WrongType
    ELSIF last-first > LEN(storedName.bytes) THEN status := SNMP.WrongLength
    ELSE
      i := first;
      WHILE (i < last) & (status = 0) DO
        IF data[i] >= 128 THEN status := SNMP.WrongValue
        ELSIF data[i] = 13 THEN
          INC(i);
          IF (i = last) OR ((data[i] # 0) & (data[i] # 10)) THEN status := SNMP.WrongValue END
        END;
        INC(i)
      END
    END
    RETURN status
  END CheckName;

  PROCEDURE WriteName(data: ARRAY OF BYTE; first, last: INTEGER);
    VAR i: INTEGER;
  BEGIN
    storedName.length := last-first;
    FOR i := first TO last-1 DO storedName.bytes[i-first] := data[i] END
  END WriteName;

  PROCEDURE Uptime(VAR value: SNMP.Value);
  BEGIN value.tag := SNMP.TimeTicks; value.number := ticks
  END Uptime;

  PROCEDURE Register(oid: ARRAY OF CHAR; read: SNMP.Reader; validate: SNMP.Validator; write: SNMP.Writer);
    VAR bytes: ARRAY 8 OF BYTE; i: INTEGER; ok: BOOLEAN;
  BEGIN
    FOR i := 0 TO LEN(bytes)-1 DO bytes[i] := ORD(oid[i]) END;
    IF write = NIL THEN ok := SNMP.AddScalar(agent, bytes, LEN(bytes), read)
    ELSE ok := SNMP.AddWritableScalar(agent, bytes, LEN(bytes), read, validate, write)
    END;
    ASSERT(ok)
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
          length := SNMP.RespondWithWrite(agent, request, length, Community, WriteCommunity, response);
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
  SNMP.Init(agent); Text(SysName, storedName);
  Register($2B06010201010100$, Description, NIL, NIL);
  Register($2B06010201010300$, Uptime, NIL, NIL);
  IF (WriteCommunity # "") & (WriteCommunity # Community) THEN
    Register($2B06010201010500$, Name, CheckName, WriteName)
  ELSE Register($2B06010201010500$, Name, NIL, NIL)
  END;
  ticks := 0; lastTime := Timers.Time(); remainder := 0;
  O.InstallLo(O.NewTask(task, Serve, 0, 0), stack); O.Loop
END SNMPDevice.
