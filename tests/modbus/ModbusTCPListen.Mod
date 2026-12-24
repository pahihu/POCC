MODULE ModbusTCPListen;
  IMPORT Main, MainDebug, O := COberon, Modbus, ModbusDemoMap, ModbusTCP,
         TCPNet, TCPUART, Out, UART;

  VAR s: Modbus.Slave;
    server, peer: O.TaskDesc;
    serverStack: ARRAY 2048 OF BYTE;
    peerStack: ARRAY 512 OF BYTE;

  PROCEDURE Inject;
    VAR i: INTEGER;
  BEGIN
    WHILE TCPUART.LastCommand # "AT+CIPSERVER=1,502" DO O.Delay(1) END;
    TCPUART.Text($312C434F4E4E4543540D0A00$); (*1,CONNECT*)
    TCPUART.Text("+IPD,1,12:");
    FOR i := 0 TO 11 DO
      CASE i OF
        1: TCPUART.Feed(42)
      | 5, 7: TCPUART.Feed(6)
      | 6: TCPUART.Feed(1)
      | 9: TCPUART.Feed(2)
      | 10: TCPUART.Feed(12H)
      | 11: TCPUART.Feed(34H)
      | 0, 2, 3, 4, 8: TCPUART.Feed(0)
      END
    END;
    WHILE TCPUART.Bytes < 12 DO O.Delay(1) END;
    ASSERT((TCPUART.Bytes = 12) & (TCPUART.Hash = 127));
    TCPUART.Text($72656164790D0A00$); (*ESP reset stops Run*)
    O.Stop
  END Inject;

  PROCEDURE Run;
    VAR status: INTEGER;
  BEGIN
    Out.Init(UART.PutCh);
    ASSERT(Modbus.InitTCP(s, Modbus.AnyUnit));
    ModbusDemoMap.Register(s);
    ASSERT(TCPNet.Init(5000) = TCPNet.OK);
    O.InstallLo(O.NewTask(peer, Inject, 0, 0), peerStack);
    status := ModbusTCP.Run(s, ModbusTCP.Port, 2000);
    ASSERT(status = TCPNet.Disconnected);
    Out.String("Modbus TCP listener PASS"); Out.Ln; Main.Abort
  END Run;

BEGIN
  O.InstallLo(O.NewTask(server, Run, 0, 0), serverStack); O.Loop
END ModbusTCPListen.
