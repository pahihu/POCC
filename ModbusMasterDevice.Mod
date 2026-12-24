MODULE ModbusMasterDevice;
  IMPORT SYSTEM, Main, MainDebug, O := COberon, M := ModbusMaster, ModbusControl, TCPNet, UART, Timers;

  CONST TCPControl = TRUE; ControlPort = 1502;
    SSID = ""; WiFiPassword = ""; Baud = 115200; BitsPerChar = 10;
  VAR master: M.Master; task: O.TaskDesc; stack: ARRAY 4096 OF BYTE;

  PROCEDURE ReadUART(VAR b: BYTE): BOOLEAN;
    VAR ready: BOOLEAN;
  BEGIN
    ready := UART.Available();
    IF ready THEN b := UART.Receive() END
    RETURN ready
  END ReadUART;

  PROCEDURE WriteUART(data: ARRAY OF BYTE; length: INTEGER);
    VAR i: INTEGER;
  BEGIN FOR i := 0 TO length - 1 DO UART.Send(data[i]) END
  END WriteUART;

  PROCEDURE SendUART(data: ARRAY OF BYTE; length, timeout: INTEGER): BOOLEAN;
    VAR i, deadline: INTEGER;
  BEGIN
    i := 0; deadline := Timers.Time() + timeout;
    WHILE (i < length) & (Timers.Time() - deadline < 0) DO
      IF SYSTEM.BIT(-52, 1) THEN UART.Send(data[i]); INC(i) END
    END;
    IF i = length THEN Timers.USecDelay(1 + (BitsPerChar * 1000000 - 1) DIV Baud) END
    RETURN i = length
  END SendUART;

  PROCEDURE Idle;
  BEGIN O.Pause
  END Idle;

  PROCEDURE Run;
    VAR status: INTEGER; serial: BOOLEAN;
  BEGIN
    M.Init(master);
    status := TCPNet.Init(5000);
    IF (status = TCPNet.OK) & (SSID # "") THEN status := TCPNet.Join(SSID, WiFiPassword, 15000) END;
    IF status = TCPNet.OK THEN
      IF TCPControl THEN
        serial := M.SetSerial(master, ReadUART, SendUART, Baud, BitsPerChar);
        IF serial THEN status := ModbusControl.Listen(master, ControlPort, 30000, 3000) END
      ELSE ModbusControl.ServeSerial(master, ReadUART, WriteUART, 3000, Idle)
      END
    END;
    Main.Abort
  END Run;

BEGIN
  O.InstallLo(O.NewTask(task, Run, 0, 0), stack); O.Loop
END ModbusMasterDevice.
