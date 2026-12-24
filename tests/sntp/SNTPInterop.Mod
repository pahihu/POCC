MODULE SNTPInterop;
  IMPORT Main, MainDebug, O := COberon, Out, UART, UDPNet, C := SNTPClient,
    DateTime, WatchDog;

  CONST LocalPort = 30123; Port = 30124; Host = "127.0.0.1"; Timeout = 2000;

  VAR task: O.TaskDesc; stack: ARRAY 1024 OF BYTE;

  PROCEDURE Run;
    VAR r, seconds, i: INTEGER; stamp: ARRAY DateTime.ISOSize OF CHAR;
      hostText: UDPNet.Host; exactHost: ARRAY 9 OF CHAR;
  BEGIN
    r := UDPNet.Init(Timeout); ASSERT(r = UDPNet.OK);
    r := UDPNet.Bind(LocalPort, Timeout); ASSERT(r = UDPNet.OK);
    hostText := Host;
    FOR i := 0 TO LEN(exactHost) - 1 DO exactHost[i] := hostText[i] END;
    WatchDog.SetSeconds(10);
    r := C.Query(Host, Port, Timeout, seconds);
    ASSERT((r = C.OK) & (seconds = 1760000000) & (WatchDog.Seconds < 20));
    r := C.Query(exactHost, Port, Timeout, seconds);
    ASSERT((r = C.OK) & (seconds = 2085978496));
    r := C.Query(Host, Port, Timeout, seconds);
    ASSERT((r = C.OK) & (seconds = 7FFFFFFFH));
    r := C.Query(Host, Port, Timeout, seconds);
    ASSERT((r = C.OutOfRange) & (seconds = 7FFFFFFFH));
    r := C.Query(Host, Port, Timeout, seconds);
    ASSERT((r = C.KissOfDeath) & (seconds = 7FFFFFFFH));
    r := C.Query(Host, Port, Timeout, seconds);
    ASSERT((r = C.TimedOut) & (seconds = 7FFFFFFFH));
    DateTime.SetEpoch(2000, 1, 1, 0, 0, 0);
    r := C.Sync(Host, Port, Timeout);
    ASSERT(r = C.OK);
    DateTime.Now(stamp); ASSERT(stamp = "2036-02-07T06:28:17Z");
    r := UDPNet.Close(Timeout); ASSERT(r = UDPNet.OK);
    Out.String("SNTP PASS"); Out.Ln;
    REPEAT O.Stop UNTIL FALSE
  END Run;

BEGIN
  Out.Init(UART.PutCh); O.InstallLo(O.NewTask(task, Run, 0, 0), stack); O.Loop
END SNTPInterop.
