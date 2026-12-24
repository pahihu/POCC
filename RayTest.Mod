MODULE RayTest;
  IMPORT Main, D := FlatDrive, Dir := FlatDir, Tracer, Timers, Out, UART;

  CONST DefaultResolution = 4;

  PROCEDURE Resolution(): INTEGER;
    VAR f: Dir.File; buf: ARRAY 8 OF BYTE; n, i, res: INTEGER;
  BEGIN
    res := DefaultResolution;
    Dir.OpenExact(f, "raytest.cfg");
    IF D.res = D.NotFound THEN D.SetResult(D.OK)
    ELSIF D.res = D.OK THEN
      IF f.size <= LEN(buf) THEN
        n := Dir.Read(f, buf, f.size);
        IF (D.res = D.OK) & (n = f.size) THEN
          i := 0; res := 0;
          WHILE (i < n) & (buf[i] >= ORD("0")) & (buf[i] <= ORD("9")) & (res <= Tracer.MaxResolution) DO
            res := res * 10 + (buf[i] - ORD("0")); INC(i)
          END;
          IF (i < n) & (buf[i] = 13) THEN INC(i) END;
          IF (i < n) & (buf[i] = 10) THEN INC(i) END;
          IF (i # n) OR (res < 1) OR (res > Tracer.MaxResolution) THEN D.SetResult(D.BadArgument) END
        END
      ELSE D.SetResult(D.BadArgument)
      END;
      Dir.CloseReader(f)
    END
    RETURN res
  END Resolution;

  PROCEDURE Init;
    VAR x, z: INTEGER;
  BEGIN
    Tracer.Clear;
    Tracer.SetEye(0.0, 0.0, 200.0);
    Tracer.DefSphere(  0.0, -300.0, -1200.0, 200.0, 0.8);
    Tracer.DefSphere(-80.0, -150.0, -1200.0, 200.0, 0.7);
    Tracer.DefSphere( 70.0, -100.0, -1200.0, 200.0, 0.9);
    FOR x := -2 TO 2 DO
      FOR z := 2 TO 7 DO
        Tracer.DefSphere(200.0 * FLT(x), 300.0, -400.0 * FLT(z), 40.0, 0.75)
      END
    END
  END Init;

  PROCEDURE Run;
    VAR res, start, elapsed: INTEGER;
  BEGIN
    D.Mount;
    IF D.res = D.OK THEN
      res := Resolution();
      IF D.res = D.OK THEN
        Out.String("World size="); Out.Int(res, 0); Out.Ln;
        start := Timers.Time(); Init; Tracer.Trace("sphere.pgm", res);
        elapsed := Timers.Time() - start;
        IF D.res = D.OK THEN D.Unmount END;
        IF D.res = D.OK THEN
          Out.String("Elapsed time "); Out.Int(elapsed, 0); Out.String("ms"); Out.Ln
        END
      END
    END;
    IF D.res # D.OK THEN
      Out.String("RayTest error "); Out.Int(D.res, 0); Out.Ln
    END
  END Run;

BEGIN
  Out.Init(UART.PutCh); Run; ASSERT(D.res = D.OK); Main.Abort
END RayTest.
