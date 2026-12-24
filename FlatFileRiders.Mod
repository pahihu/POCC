MODULE FlatFileRiders;
  IMPORT D := FlatDrive, Dir := FlatDir, FlatFiles, Riders, SYSTEM;

  TYPE Rider* = RECORD (Riders.Rider)
    file: FlatFiles.File;
    start, count: INTEGER;
    data: ARRAY 256 OF BYTE
  END;

  PROCEDURE RiderByte(VAR r: Riders.Rider; pos: INTEGER): INTEGER;
    VAR n, code: INTEGER;
  BEGIN
    code := Riders.error;
    CASE r OF Rider:
      IF (pos < r.start) OR (pos - r.start >= r.count) THEN
        r.count := 0;
        IF r.file.pos # pos THEN Dir.Seek(r.file, pos) END;
        IF r.file.pos = pos THEN
          n := r.file.size - pos;
          IF n > LEN(r.data) THEN n := LEN(r.data) END;
          IF (Dir.Read(r.file, r.data, n) = n) & (D.res = D.OK) THEN
            r.start := pos; r.count := n
          END
        END
      END;
      IF r.count > 0 THEN code := r.data[pos - r.start] END
    END
    RETURN code
  END RiderByte;

  PROCEDURE Open*(VAR r: Rider; f: FlatFiles.File);
    (*Use a private cursor. Keep the original file open and unchanged.*)
  BEGIN
    r.start := 0; r.count := 0;
    IF D.mounted & f.open THEN
      (*ORP can use the rider's tag for assignment to the embedded file.*)
      ASSERT(SYSTEM.SIZE(FlatFiles.File) MOD 4 = 0);
      SYSTEM.COPY(SYSTEM.ADR(f), SYSTEM.ADR(r.file), SYSTEM.SIZE(FlatFiles.File) DIV 4);
      Riders.Init(r, f.size, RiderByte); Riders.Set(r, f.pos)
    ELSE Riders.Init(r, 0, NIL)
    END
  END Open;

END FlatFileRiders.
