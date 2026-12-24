MODULE ModbusTCPInterop;
  IMPORT MainDebug, O := COberon, Modbus, ModbusDemoMap, ModbusTCP, TCPNet, Out, UART, SYSTEM;

  VAR s: Modbus.Slave; listenerPort: INTEGER;
    task: O.TaskDesc; stack: ARRAY 2048 OF BYTE; ring: ARRAY 1024 OF BYTE;

  PROCEDURE ReadInputs(address, count: INTEGER; VAR data: ARRAY OF BYTE): INTEGER;
    VAR i: INTEGER;
  BEGIN
    FOR i := 0 TO count - 1 DO Modbus.PutRegister(data, i, (address + i) MOD 65536) END
    RETURN Modbus.OK
  END ReadInputs;

  PROCEDURE Run;
    VAR c: TCPNet.Connection; status, i: INTEGER;
  BEGIN
    Out.Init(UART.PutCh);
    ASSERT(Modbus.InitTCP(s, Modbus.AnyUnit));
    ModbusDemoMap.Register(s); Modbus.SetInputRegisters(s, ReadInputs);
    ASSERT(TCPNet.Init(5000) = TCPNet.OK);
    FOR i := 1 TO 7 DO
      IF i = 7 THEN
        ASSERT(Modbus.InitTCP(s, 1)); ModbusDemoMap.Register(s)
      END;
      ASSERT(TCPNet.Open("127.0.0.1", listenerPort, 10000, c) = TCPNet.OK);
      ASSERT(TCPNet.AttachReceiveBuffer(c, ring) = TCPNet.OK);
      status := ModbusTCP.Serve(s, c, 3000);
      IF (i >= 2) & (i <= 4) THEN ASSERT(status = TCPNet.Protocol)
      ELSIF i = 6 THEN ASSERT(status = TCPNet.Timeout)
      ELSE ASSERT(status = TCPNet.Closed)
      END;
      ASSERT(TCPNet.Close(c, 5000) = TCPNet.OK)
    END;
    Out.String("Modbus TCP PASS"); Out.Ln;
    REPEAT O.Delay(1000) UNTIL FALSE
  END Run;

BEGIN
  SYSTEM.GET(-60, listenerPort);
  O.InstallLo(O.NewTask(task, Run, 0, 0), stack); O.Loop
END ModbusTCPInterop.
