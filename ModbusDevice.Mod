MODULE ModbusDevice;
  IMPORT MB := Modbus, UART, Timers;

  CONST
    Mode = MB.RTU; Unit = 1; Baud = 115200; BitsPerChar = 10;
    Points = 16;

  VAR
    slave: MB.Slave;
    coils: ARRAY Points OF BOOLEAN;
    holding: ARRAY Points OF INTEGER;
    i: INTEGER;

  PROCEDURE ReadCoils(address, count: INTEGER; VAR data: ARRAY OF BYTE): INTEGER;
    VAR i, status: INTEGER;
  BEGIN
    status := MB.IllegalAddress;
    IF address + count <= Points THEN
      FOR i := 0 TO count - 1 DO MB.PutBit(data, i, coils[address + i]) END;
      status := MB.OK
    END
    RETURN status
  END ReadCoils;

  PROCEDURE WriteCoils(address, count: INTEGER; data: ARRAY OF BYTE): INTEGER;
    VAR i, status: INTEGER;
  BEGIN
    status := MB.IllegalAddress;
    IF address + count <= Points THEN
      FOR i := 0 TO count - 1 DO coils[address + i] := MB.GetBit(data, i) END;
      status := MB.OK
    END
    RETURN status
  END WriteCoils;

  PROCEDURE ReadDiscrete(address, count: INTEGER; VAR data: ARRAY OF BYTE): INTEGER;
    VAR i, status: INTEGER;
  BEGIN
    status := MB.IllegalAddress;
    IF address + count <= Points THEN
      FOR i := 0 TO count - 1 DO MB.PutBit(data, i, ODD(address + i)) END;
      status := MB.OK
    END
    RETURN status
  END ReadDiscrete;

  PROCEDURE ReadHolding(address, count: INTEGER; VAR data: ARRAY OF BYTE): INTEGER;
    VAR i, status: INTEGER;
  BEGIN
    status := MB.IllegalAddress;
    IF address + count <= Points THEN
      FOR i := 0 TO count - 1 DO MB.PutRegister(data, i, holding[address + i]) END;
      status := MB.OK
    END
    RETURN status
  END ReadHolding;

  PROCEDURE WriteHolding(address, count: INTEGER; data: ARRAY OF BYTE): INTEGER;
    VAR i, status: INTEGER;
  BEGIN
    status := MB.IllegalAddress;
    IF address + count <= Points THEN
      FOR i := 0 TO count - 1 DO holding[address + i] := MB.GetRegister(data, i) END;
      status := MB.OK
    END
    RETURN status
  END WriteHolding;

  PROCEDURE ReadInputs(address, count: INTEGER; VAR data: ARRAY OF BYTE): INTEGER;
    VAR i, status: INTEGER;
  BEGIN
    status := MB.IllegalAddress;
    IF address + count <= Points THEN
      FOR i := 0 TO count - 1 DO MB.PutRegister(data, i, 1000H + address + i) END;
      status := MB.OK
    END
    RETURN status
  END ReadInputs;

  PROCEDURE Send(frame: ARRAY OF BYTE; length: INTEGER);
    VAR i: INTEGER;
  BEGIN FOR i := 0 TO length - 1 DO UART.Send(frame[i]) END
  END Send;

  PROCEDURE Run;
    VAR ch: CHAR;
  BEGIN
    REPEAT
      IF UART.Available() THEN
        ch := UART.GetCh(); MB.Feed(slave, ch, Timers.UTime())
      ELSE MB.Poll(slave, Timers.UTime())
      END
    UNTIL FALSE
  END Run;

BEGIN
  FOR i := 0 TO Points - 1 DO coils[i] := FALSE; holding[i] := 0 END;
  IF MB.Init(slave, Unit, Mode, Baud, BitsPerChar, Send) THEN
    MB.SetCoils(slave, ReadCoils, WriteCoils);
    MB.SetDiscreteInputs(slave, ReadDiscrete);
    MB.SetHoldingRegisters(slave, ReadHolding, WriteHolding);
    MB.SetInputRegisters(slave, ReadInputs);
    Run
  END
END ModbusDevice.
