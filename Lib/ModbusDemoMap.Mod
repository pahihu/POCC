MODULE ModbusDemoMap;
  IMPORT MB := Modbus;

  CONST Points = 16;
  VAR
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

  PROCEDURE Register*(VAR slave: MB.Slave);
  BEGIN
    MB.SetCoils(slave, ReadCoils, WriteCoils);
    MB.SetDiscreteInputs(slave, ReadDiscrete);
    MB.SetHoldingRegisters(slave, ReadHolding, WriteHolding);
    MB.SetInputRegisters(slave, ReadInputs)
  END Register;

BEGIN
  FOR i := 0 TO Points - 1 DO coils[i] := FALSE; holding[i] := 0 END
END ModbusDemoMap.
