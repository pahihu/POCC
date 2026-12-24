MODULE SimSpeed;
  IMPORT Main, Timers, Out, UART;

  CONST SimulatedUS = 1000000; HostMS = 1000;

  PROCEDURE Measure(VAR simulated, absolute: INTEGER);
    VAR iterations, startSim, startHost, elapsedSim, elapsedHost: INTEGER;
  BEGIN
    simulated := 0; absolute := 0; iterations := 0;
    startSim := Timers.UTime(); startHost := Timers.Time();
    REPEAT
      INC(iterations);
      elapsedSim := Timers.UTime() - startSim;
      elapsedHost := Timers.Time() - startHost;
      IF (simulated = 0) & (elapsedSim >= SimulatedUS) THEN simulated := iterations END;
      IF (absolute = 0) & (elapsedHost >= HostMS) THEN absolute := iterations END
    UNTIL (simulated # 0) & (absolute # 0)
  END Measure;

  PROCEDURE Run;
    VAR simulated, absolute: INTEGER;
  BEGIN
    Measure(simulated, absolute);
    Out.String("Simulated 1000 ms: "); Out.Int(simulated, 0); Out.Ln;
    Out.String("Absolute 1000 ms:  "); Out.Int(absolute, 0); Out.Ln;
    IF absolute < simulated THEN Out.String("Slower than 12 MHz")
    ELSIF absolute > simulated THEN Out.String("Faster than 12 MHz")
    ELSE Out.String("Matches 12 MHz (equal counts)")
    END;
    Out.Ln
  END Run;

BEGIN
  Out.Init(UART.PutCh); Run; Main.Abort
END SimSpeed.
