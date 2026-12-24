MODULE ModbusRelayDevice;
  IMPORT Main, MainDebug, O := COberon, M := ModbusMaster, ModbusControl, ModbusRelay,
         TCPNet, UART, Timers;

  CONST MasterID = 1; ControlPort = 1502;
    TCPControl = TRUE; UARTChild = 0;
    PingInterval = 5000; PingTimeout = 1500; ConnectTimeout = 15000; CommandTimeout = 5000;
    SSID = ""; WiFiPassword = ""; Baud = 115200; BitsPerChar = 10;
  VAR master: M.Master; control, monitor: O.TaskDesc;
    controlStack: ARRAY 6144 * O.StackScale OF BYTE; monitorStack: ARRAY 2048 * O.StackScale OF BYTE;

  PROCEDURE ReadByte(VAR b: BYTE): BOOLEAN;
    VAR ready: BOOLEAN;
  BEGIN
    ready := UART.Available(); IF ready THEN b := UART.Receive() END
    RETURN ready
  END ReadByte;

  PROCEDURE WriteBytes(data: ARRAY OF BYTE; length: INTEGER);
    VAR i: INTEGER;
  BEGIN FOR i := 0 TO length - 1 DO UART.Send(data[i]) END
  END WriteBytes;

  PROCEDURE Send(data: ARRAY OF BYTE; length, timeout: INTEGER): BOOLEAN;
    VAR i, deadline: INTEGER;
  BEGIN
    i := 0; deadline := Timers.Time() + timeout;
    WHILE (i < length) & (Timers.Time() - deadline < 0) DO
      IF UART.TrySend(data[i]) THEN INC(i) END
    END;
    IF i = length THEN Timers.USecDelay(1 + (BitsPerChar * 1000000 - 1) DIV Baud) END
    RETURN i = length
  END Send;

  PROCEDURE OpenPort(uart, timeout: INTEGER): BOOLEAN;
  BEGIN RETURN uart = 0
  END OpenPort;

  PROCEDURE ClosePort(uart: INTEGER);
    VAR b: BYTE; n: INTEGER;
  BEGIN
    n := 0;
    WHILE (n < 256) & ReadByte(b) DO INC(n) END
  END ClosePort;

  PROCEDURE ReadPort(uart: INTEGER; VAR b: BYTE): BOOLEAN;
  BEGIN RETURN (uart = 0) & ReadByte(b)
  END ReadPort;

  PROCEDURE WritePort(uart: INTEGER; VAR data: ARRAY OF BYTE; length, timeout: INTEGER): BOOLEAN;
  BEGIN RETURN (uart = 0) & Send(data, length, timeout)
  END WritePort;

  PROCEDURE Idle;
  BEGIN O.Pause
  END Idle;

  PROCEDURE Monitor;
  BEGIN REPEAT ModbusRelay.Poll; O.Delay(10) UNTIL FALSE
  END Monitor;

  PROCEDURE Configure(): BOOLEAN;
    VAR ok: BOOLEAN;
  BEGIN
    ok := ModbusRelay.Init(MasterID, PingInterval, PingTimeout, ConnectTimeout, M.RTU);
    IF ok & TCPControl THEN
      IF UARTChild > 0 THEN
        ModbusRelay.SetUART(OpenPort, ClosePort, ReadPort, WritePort);
        ok := ModbusRelay.AddUART(UARTChild, 0)
      ELSE ok := M.SetSerial(master, ReadByte, Send, Baud, BitsPerChar)
      END
    END;
    (*AddTCP and AddTarget entries here, before starting the monitor.*)
    RETURN ok
  END Configure;

  PROCEDURE Run;
    VAR status: INTEGER;
  BEGIN
    M.Init(master); status := TCPNet.Init(5000);
    IF (status = TCPNet.OK) & (SSID # "") THEN status := TCPNet.Join(SSID, WiFiPassword, 15000) END;
    IF (status = TCPNet.OK) & Configure() THEN
      ModbusControl.SetExtension(ModbusRelay.Handler);
      O.InstallLo(O.NewTask(monitor, Monitor, 0, 0), monitorStack);
      IF TCPControl THEN status := ModbusControl.Listen(master, ControlPort, 0, CommandTimeout)
      ELSE ModbusControl.ServeSerial(master, ReadByte, WriteBytes, CommandTimeout, Idle)
      END
    END;
    Main.Abort
  END Run;

BEGIN
  O.InstallLo(O.NewTask(control, Run, 0, 0), controlStack); O.Loop
END ModbusRelayDevice.
