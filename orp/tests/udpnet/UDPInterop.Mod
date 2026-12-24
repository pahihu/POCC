MODULE UDPInterop;
  IMPORT O := COberon, UDPNet, TCPNet, UART, MainDebug;

  CONST Port = 30123;
  VAR job: O.TaskDesc; stack: ARRAY 1024 OF BYTE;
    data: ARRAY UDPNet.MaxDatagram OF BYTE;
    small: ARRAY 3 OF BYTE;
    host: UDPNet.Host;
    rawHost: ARRAY 9 OF CHAR;

  PROCEDURE Line(msg: ARRAY OF CHAR);
    VAR i: INTEGER;
  BEGIN
    i := 0; WHILE msg[i] # 0X DO UART.PutCh(msg[i]); INC(i) END;
    UART.PutCh(0AX)
  END Line;

  PROCEDURE Run;
    VAR status, length, port, i: INTEGER;
  BEGIN
    status := UDPNet.Init(4000); ASSERT(status = UDPNet.OK);
    status := TCPNet.Init(4000); ASSERT(status = TCPNet.Busy);
    status := UDPNet.Join("test-wifi", "test-password", 4000); ASSERT(status = UDPNet.OK);
    status := UDPNet.Bind(Port, 4000); ASSERT(status = UDPNet.OK);
    host := "127.0.0.1";
    FOR i := 0 TO LEN(rawHost)-1 DO rawHost[i] := host[i] END;
    data[0] := 0;
    ASSERT(UDPNet.SendTo(rawHost, Port, data, 1, 4000) = UDPNet.Invalid);
    status := UDPNet.ReceiveFrom(data, host, port, length);
    ASSERT(status = UDPNet.WouldBlock);
    Line("UDP READY");

    WHILE UDPNet.dropped = 0 DO O.Delay(1) END;
    FOR i := 1 TO 2 DO
      status := UDPNet.ReceiveFrom(data, host, port, length);
      ASSERT((status = UDPNet.OK) & (host = "127.0.0.1"));
      status := UDPNet.SendTo(host, port, data, length, 4000);
      ASSERT(status = UDPNet.OK)
    END;
    status := UDPNet.ReceiveFrom(data, host, port, length);
    ASSERT(status = UDPNet.WouldBlock);
    Line("UDP SECOND");

    REPEAT
      status := UDPNet.ReceiveFrom(small, host, port, length);
      IF status = UDPNet.WouldBlock THEN O.Delay(1) END
    UNTIL status # UDPNet.WouldBlock;
    ASSERT((status = UDPNet.OK) & (length = 0) & (port > 0));

    REPEAT
      status := UDPNet.ReceiveFrom(small, host, port, length);
      IF status = UDPNet.WouldBlock THEN O.Delay(1) END
    UNTIL status # UDPNet.WouldBlock;
    ASSERT((status = UDPNet.Truncated) & (length = 3));
    status := UDPNet.SendTo(host, port, small, length, 4000); ASSERT(status = UDPNet.OK);

    status := UDPNet.Close(4000); ASSERT(status = UDPNet.OK);
    status := UDPNet.ReceiveFrom(data, host, port, length); ASSERT(status = UDPNet.Closed);
    status := UDPNet.Bind(Port, 4000); ASSERT(status = UDPNet.OK);
    Line("UDP REBOUND");

    REPEAT
      status := UDPNet.ReceiveFrom(data, host, port, length);
      IF status = UDPNet.WouldBlock THEN O.Delay(1) END
    UNTIL status # UDPNet.WouldBlock;
    ASSERT((status = UDPNet.OK) & (length = LEN(data)));
    status := UDPNet.SendTo(host, port, data, length, 4000); ASSERT(status = UDPNet.OK);
    status := UDPNet.Close(4000); ASSERT(status = UDPNet.OK);
    Line("UDP PASS")
  END Run;

BEGIN
  O.InstallLo(O.NewTask(job, Run, 0, 0), stack); O.Loop
END UDPInterop.
