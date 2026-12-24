MODULE HostNet;
  IMPORT TCPNet, UDPNet, Out, UART, Timers;

  CONST PeerTCP = 49160; LocalTCP = 49161;
    PeerUDP = 49162; LocalUDP = 49163; Timeout = 3000;
  VAR c: TCPNet.Connection; host: UDPNet.Host;
    rawHost: ARRAY 9 OF CHAR;
    data: ARRAY 8 OF BYTE; n, port, result, start, i: INTEGER;

  PROCEDURE Echo(c: TCPNet.Connection);
    VAR received, sent: INTEGER;
  BEGIN
    ASSERT(TCPNet.Receive(c, data, LEN(data), Timeout, received) = TCPNet.OK);
    ASSERT((received = 3) & (data[0] = 0) & (data[1] = 255) & (data[2] = 7));
    ASSERT(TCPNet.Send(c, data, received, Timeout, sent) = TCPNet.OK); ASSERT(sent = received);
    ASSERT(TCPNet.Close(c, Timeout) = TCPNet.OK)
  END Echo;

BEGIN
  Out.Init(UART.PutCh); ASSERT(TCPNet.Init(Timeout) = TCPNet.OK);
  ASSERT(UDPNet.Init(Timeout) = UDPNet.OK);
  ASSERT(TCPNet.Listen(LocalTCP, Timeout) = TCPNet.OK);
  ASSERT(UDPNet.Bind(LocalUDP, Timeout) = UDPNet.OK);
  ASSERT(TCPNet.Open("localhost", PeerTCP, Timeout, c) = TCPNet.OK); Echo(c);
  ASSERT(TCPNet.Accept(Timeout, c) = TCPNet.OK); Echo(c);
  ASSERT(TCPNet.Listen(0, Timeout) = TCPNet.OK);
  host := "127.0.0.1";
  FOR i := 0 TO LEN(rawHost)-1 DO rawHost[i] := host[i] END;
  ASSERT(UDPNet.SendTo(rawHost, PeerUDP, data, 3, Timeout) = UDPNet.Invalid);
  ASSERT(UDPNet.SendTo("127.0.0.1", PeerUDP, data, 3, Timeout) = UDPNet.OK);
  start := Timers.Time();
  REPEAT
    result := UDPNet.ReceiveFrom(data, host, port, n);
    IF result = UDPNet.WouldBlock THEN Timers.MSecDelay(1) END
  UNTIL (result # UDPNet.WouldBlock) OR (Timers.Time() - start >= Timeout);
  ASSERT((result = UDPNet.Truncated) & (n = 8) & (host = "127.0.0.1") & (port = PeerUDP));
  ASSERT((data[0] = 0) & (data[1] = 255) & (data[2] = 7) & (data[7] = 9));
  ASSERT(UDPNet.Close(Timeout) = UDPNet.OK);
  Out.String("HostNet PASS"); Out.Ln
END HostNet.
