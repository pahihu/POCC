MODULE Tracer;
  IMPORT D := FlatDrive, Dir := FlatDir, RayUtils, Points, Surfaces, Spheres;

  CONST
    MaxSpheres* = 33;
    MaxResolution* = 200; (*At most five PGM bytes per pixel within FlatDir.MaxFileSize.*)

  TYPE
    Writer = RECORD
      file: Dir.File;
      data: ARRAY 1024 OF BYTE;
      used: INTEGER
    END;

  VAR world: ARRAY MaxSpheres OF Spheres.SphereDesc;
      count: INTEGER;
      eye: Points.Point;

  PROCEDURE FirstHit(pt: Points.Point; r: RayUtils.Vector; VAR hit: Points.Point): INTEGER;
    VAR h: Points.Point; d, dist: REAL; i, closest: INTEGER;
  BEGIN
    closest := -1; dist := 0.0;
    (*The original linked list visits spheres in reverse insertion order.*)
    FOR i := count - 1 TO 0 BY -1 DO
      IF Surfaces.Intersect(world[i], pt, h, r) THEN
        d := Points.QuasiDistance(h, pt);
        IF (closest < 0) OR (d < dist) THEN
          closest := i; dist := d; Points.Init(hit, h.x, h.y, h.z)
        END
      END
    END
    RETURN closest
  END FirstHit;

  PROCEDURE ColorAt(x, y: REAL): INTEGER;
    VAR r, n: RayUtils.Vector; hit: Points.Point; i: INTEGER; shade: REAL;
  BEGIN
    RayUtils.UnitVector(x - eye.x, y - eye.y, -eye.z, r);
    i := FirstHit(eye, r, hit); shade := 0.0;
    IF i >= 0 THEN
      Surfaces.Normal(world[i], hit, n);
      (*Preserve the benchmark's original shading, including n.y in the Z term.*)
      shade := (r.x * n.x + r.y * n.y + r.z * n.y) * world[i].color;
      IF shade < 0.0 THEN shade := 0.0
      ELSIF shade > 1.0 THEN shade := 1.0
      END
    END
    RETURN FLOOR(shade * 255.0 + 0.5)
  END ColorAt;

  PROCEDURE Flush(VAR w: Writer);
    VAR written: INTEGER;
  BEGIN
    IF (D.res = D.OK) & (w.used > 0) THEN
      written := Dir.Write(w.file, w.data, w.used);
      IF (written # w.used) & (D.res = D.OK) THEN D.SetResult(D.NoSpace) END;
      w.used := 0
    END
  END Flush;

  PROCEDURE Put(VAR w: Writer; value: INTEGER);
  BEGIN
    IF w.used = LEN(w.data) THEN Flush(w) END;
    IF D.res = D.OK THEN w.data[w.used] := value; INC(w.used) END
  END Put;

  PROCEDURE Text(VAR w: Writer; s: ARRAY OF CHAR);
    VAR i: INTEGER;
  BEGIN i := 0;
    WHILE s[i] # 0X DO Put(w, ORD(s[i])); INC(i) END
  END Text;

  PROCEDURE Number(VAR w: Writer; value: INTEGER);
    VAR divisor: INTEGER;
  BEGIN
    divisor := 1;
    WHILE value DIV divisor >= 10 DO divisor := divisor * 10 END;
    REPEAT
      Put(w, ORD("0") + value DIV divisor MOD 10); divisor := divisor DIV 10
    UNTIL divisor = 0
  END Number;

  PROCEDURE Ln(VAR w: Writer);
  BEGIN Put(w, 13); Put(w, 10)
  END Ln;

  PROCEDURE Render(VAR w: Writer; res: INTEGER);
    VAR side, row, col: INTEGER; x, y, step: REAL;
  BEGIN
    side := 100 * res; step := 1.0 / FLT(res);
    Text(w, "P2 "); Number(w, side); Put(w, ORD(" ")); Number(w, side);
    Text(w, " 255"); Ln(w);
    row := 0;
    WHILE (row < side) & (D.res = D.OK) DO
      y := -50.0 + FLT(row) * step; col := 0;
      WHILE (col < side) & (D.res = D.OK) DO
        x := -50.0 + FLT(col) * step;
        Number(w, ColorAt(x, y)); Ln(w); INC(col)
      END;
      INC(row)
    END;
    Flush(w)
  END Render;

  PROCEDURE Trace*(path: ARRAY OF CHAR; res: INTEGER);
    VAR w: Writer; name: Dir.Name; status, i: INTEGER; published: BOOLEAN;
  BEGIN
    IF ~D.mounted THEN D.SetResult(D.NotMounted)
    ELSIF (res < 1) OR (res > MaxResolution) THEN D.SetResult(D.BadArgument)
    ELSIF ~Dir.NameOK(path) THEN D.SetResult(D.BadName)
    ELSE
      i := 0;
      WHILE path[i] # 0X DO name[i] := path[i]; INC(i) END;
      name[i] := 0X; w.used := 0; published := FALSE;
      D.SetResult(D.OK); Dir.OpenStaged(w.file, name);
      IF D.res = D.OK THEN
        Render(w, res);
        IF D.res = D.OK THEN published := Dir.Publish(w.file, name) END;
        status := D.res;
        IF ~published THEN Dir.Truncate(w.file) END;
        D.SetResult(status); Dir.CloseReader(w.file)
      END
    END
  END Trace;

  PROCEDURE DefSphere*(x, y, z, r, c: REAL);
  BEGIN
    ASSERT(count < LEN(world));
    Spheres.Init(world[count], x, y, z, r, c); INC(count)
  END DefSphere;

  PROCEDURE SetEye*(x, y, z: REAL);
  BEGIN Points.Init(eye, x, y, z)
  END SetEye;

  PROCEDURE Clear*;
  BEGIN count := 0
  END Clear;
END Tracer.
