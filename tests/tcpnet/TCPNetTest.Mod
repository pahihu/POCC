MODULE TCPNetTest;
  IMPORT Storage, Main, MainDebug, Out, O := COberon, Timers, TCPNet, TCPUART, UART;
  VAR
    tickDesc, checkDesc, readerDesc: O.TaskDesc;
    tickStack, readerStack: ARRAY 256 OF BYTE; checkStack: ARRAY 576 OF BYTE;
    a, b: TCPNet.Connection;
    data: ARRAY 3000 OF BYTE;
    small: ARRAY 32 OF BYTE;
    long: ARRAY 256 OF CHAR;
    reader: O.Task;
    readDone, running: BOOLEAN;
    ticks: INTEGER;

  PROCEDURE Tick;
  BEGIN INC(ticks) END Tick;

  PROCEDURE Read;
    VAR n, result: INTEGER;
  BEGIN result := TCPNet.Receive(b, small, 32, 100, n);
    ASSERT((result = TCPNet.OK) & (n = 6));
    ASSERT((small[0] = 0) & (small[1] = 255) & (small[2] = 13) &
      (small[3] = 10) & (small[4] = 62) & (small[5] = 58));
    readDone := TRUE; O.Stop
  END Read;

  PROCEDURE Check;
    VAR n, i, result, start, allocated: INTEGER;
      all: ARRAY 5 OF TCPNet.Connection;
      c: TCPNet.Connection;
  BEGIN
    ASSERT(TCPNet.Init(500) = TCPNet.OK);
    ASSERT(TCPUART.Commands = 7);
    ASSERT(TCPNet.Close(-1, 100) = TCPNet.Invalid);
    ASSERT(TCPNet.Send(0, data, 0, 100, n) = TCPNet.Invalid); ASSERT(n = 0);
    ASSERT(TCPNet.Receive(7FFFFFFFH, small, 1, 0, n) = TCPNet.Invalid); ASSERT(n = 0);
    FOR i := 0 TO 254 DO long[i] := "x" END; long[255] := 0X;
    FOR i := 1 TO TCPNet.MaxRequests DO
      ASSERT(TCPNet.Open(long, 65535, 100, c) = TCPNet.Invalid);
      ASSERT(TCPNet.Join("ssid", long, 100) = TCPNet.Invalid)
    END;
    ASSERT(TCPUART.Commands = 7);
    ASSERT(TCPNet.Join("test", "pass", 200) = TCPNet.OK);
    ASSERT(TCPUART.LastCommand = $41542B43574A41503D2274657374222C22706173732200$); (*AT+CWJAP="test","pass"*)
    (*Cross several 64-byte TX service passes while the caller is suspended.*)
    long[200] := 0X;
    ASSERT(TCPNet.Join("test", long, 200) = TCPNet.OK);
    ASSERT(TCPUART.LastCommand = $
      41542B43574A41503D2274657374222C22787878787878787878787878787878
      7878787878787878787878787878787878787878787878787878787878787878
      7878787878787878787878787878787878787878787878787878787878787878
      7878787878787878787878787878787878787878787878787878787878787878
      7878787878787878787878787878787878787878787878787878787878787878
      7878787878787878787878787878787878787878787878787878787878787878
      787878787878787878787878787878787878787878787878782200$);
    ASSERT(TCPNet.Open("bad", 0, 100, c) = TCPNet.Invalid);
    ASSERT(TCPNet.Open("localhost", 80, 200, a) = TCPNet.OK);
    ASSERT(TCPUART.LastCommand = $41542B43495053544152543D302C22544350222C226C6F63616C686F7374222C383000$); (*AT+CIPSTART=0,"TCP","localhost",80*)
    ASSERT(TCPNet.Close(a, 0) = TCPNet.Invalid);
    i := TCPUART.Commands;
    ASSERT(TCPNet.Send(a, data, 0, 100, n) = TCPNet.OK); ASSERT(n = 0);
    ASSERT(TCPUART.Commands = i);
    ASSERT(TCPNet.Receive(a, small, LEN(small)+1, 0, n) = TCPNet.Invalid); ASSERT(n = 0);
    ASSERT(TCPNet.Open("127.0.0.1", 7, 200, b) = TCPNet.OK);
    ASSERT(TCPNet.Join("test", "pass", 200) = TCPNet.Busy);
    O.InstallLo(reader, readerStack); O.Delay(0); ASSERT(~readDone);
    allocated := Storage.allocated;
    TCPUART.Text("+IPD,1,6:"); TCPUART.Feed(0); TCPUART.Feed(255);
    TCPUART.Feed(13); TCPUART.Feed(10); TCPUART.Feed(62); TCPUART.Feed(58);
    FOR i := 0 TO 2999 DO data[i] := i MOD 256 END;
    result := TCPNet.Send(a, data, 3000, 500, n);
    ASSERT((result = TCPNet.OK) & (n = 3000) & (TCPUART.Bytes = 3000));
    ASSERT(TCPUART.LastCommand = $41542B43495053454E443D302C383000$); (*AT+CIPSEND=0,80*)
    ASSERT(TCPUART.Hash = 48196); ASSERT(readDone);
    TCPUART.Text("+IPD,0,10:0123456789"); O.Delay(3);
    ASSERT(TCPNet.Receive(a, small, 4, 10, n) = TCPNet.OK); ASSERT(n = 4);
    ASSERT((small[0] = 48) & (small[3] = 51));
    ASSERT(TCPNet.Receive(a, small, 32, 10, n) = TCPNet.OK); ASSERT(n = 6);
    start := Timers.Time(); ASSERT(TCPNet.Receive(a, small, 32, 5, n) = TCPNet.Timeout);
    ASSERT((n = 0) & (Timers.Time() - start >= 5));
    TCPUART.Text("+IPD,0,3:bye"); TCPUART.Text("0,CLOSED"); TCPUART.Feed(13); TCPUART.Feed(10);
    O.Delay(3);
    ASSERT(TCPNet.Receive(a, small, 32, 10, n) = TCPNet.OK); ASSERT(n = 3);
    ASSERT(TCPNet.Receive(a, small, 32, 10, n) = TCPNet.Closed);
    ASSERT(TCPNet.Close(a, 100) = TCPNet.OK);
    ASSERT(TCPNet.Open("localhost", 80, 200, c) = TCPNet.OK);
    ASSERT(TCPNet.Close(a, 100) = TCPNet.Invalid); (*stale handle*)
    TCPUART.Configure(FALSE, FALSE, TRUE);
    ASSERT(TCPNet.Send(c, data, 1, 100, n) = TCPNet.ATError); ASSERT(n = 0);
    ASSERT(TCPNet.Send(c, data, 1, 100, n) = TCPNet.OK);
    ASSERT(TCPNet.Close(c, 100) = TCPNet.OK);
    TCPUART.Text("+IPD,1,513:");
    FOR i := 0 TO 512 DO TCPUART.Feed(65) END;
    O.Delay(30);
    ASSERT(TCPNet.Receive(b, small, 32, 10, n) = TCPNet.Overflow); ASSERT(n = 0);
    ASSERT(TCPNet.Close(b, 100) = TCPNet.OK);
    FOR i := 0 TO 4 DO
      ASSERT(TCPNet.Open("localhost", 7, 100, all[i]) = TCPNet.OK)
    END;
    ASSERT(TCPNet.Open("localhost", 7, 100, c) = TCPNet.NoSlot);
    FOR i := 0 TO 4 DO ASSERT(TCPNet.Close(all[i], 100) = TCPNet.OK) END;
    FOR i := 0 TO 19 DO
      ASSERT(TCPNet.Open("localhost", 7, 100, c) = TCPNet.OK);
      ASSERT(TCPNet.Send(c, data, 1, 100, n) = TCPNet.OK);
      ASSERT(TCPNet.Close(c, 100) = TCPNet.OK)
    END;
    ASSERT(Storage.allocated = allocated);
    ASSERT(ticks > 10);
    Out.String("TCPNetTest PASS"); Out.Ln; Main.Abort
  END Check;
BEGIN Out.Init(UART.PutCh);
  ticks := 0; readDone := FALSE;
  reader := O.NewTask(readerDesc, Read, 0, 0);
  O.InstallHi(O.NewTask(tickDesc, Tick, 1, 0), tickStack);
  O.InstallLo(O.NewTask(checkDesc, Check, 0, 0), checkStack); O.Loop
END TCPNetTest.
