MODULE ModbusTCPDevice;
  IMPORT Main, MainDebug, O := COberon, Modbus, ModbusDemoMap, ModbusTCP, TCPNet;

  CONST Unit = Modbus.AnyUnit; SSID = ""; WiFiPassword = "";
  VAR task: O.TaskDesc; stack: ARRAY 2048 * O.StackScale OF BYTE; slave: Modbus.Slave;

  PROCEDURE Run;
    VAR status: INTEGER;
  BEGIN
    IF Modbus.InitTCP(slave, Unit) THEN
      ModbusDemoMap.Register(slave);
      status := TCPNet.Init(5000);
      IF (status = TCPNet.OK) & (SSID # "") THEN
        status := TCPNet.Join(SSID, WiFiPassword, 15000)
      END;
      IF status = TCPNet.OK THEN status := ModbusTCP.Run(slave, ModbusTCP.Port, 5000) END
    END;
    Main.Abort
  END Run;

BEGIN
  O.InstallLo(O.NewTask(task, Run, 0, 0), stack); O.Loop
END ModbusTCPDevice.
