MODULE ModbusDevice;
  IMPORT MB := Modbus, UART, Timers, ModbusDemoMap;

  CONST
    Mode = MB.RTU; Unit = 1; Baud = 115200; BitsPerChar = 10;

  VAR slave: MB.Slave;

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
  IF MB.Init(slave, Unit, Mode, Baud, BitsPerChar, Send) THEN
    ModbusDemoMap.Register(slave);
    Run
  END
END ModbusDevice.
