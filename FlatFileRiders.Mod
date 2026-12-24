MODULE FlatFileRiders;
  IMPORT D := FlatDrive, Dir := FlatDir, FlatFiles, Riders;

  TYPE Rider* = RECORD (Riders.Rider)
    file: FlatFiles.FilePtr;
    start, count: INTEGER;
    data: ARRAY 256 OF BYTE
  END;

  PROCEDURE RiderByte(VAR r: Riders.Rider; pos: INTEGER): INTEGER;
    VAR n, code: INTEGER;
  BEGIN
    code := Riders.error;
    CASE r OF Rider:
      IF r.file.open & D.mounted THEN
        IF (pos < r.start) OR (pos - r.start >= r.count) THEN
          r.count := 0; n := r.length - pos;
          IF n > LEN(r.data) THEN n := LEN(r.data) END;
          IF (Dir.ReadAt(r.file^, pos, r.data, n) = n) & (D.res = D.OK) THEN
            r.start := pos; r.count := n
          END
        END;
        IF r.count > 0 THEN code := r.data[pos - r.start] END
      END
    END
    RETURN code
  END RiderByte;

  PROCEDURE Open*(VAR r: Rider; VAR f: FlatFiles.File);
    (*Borrow the descriptor. Keep the file open and its contents unchanged.*)
  BEGIN
    r.start := 0; r.count := 0;
    IF D.mounted & f.open THEN
      r.file := FlatFiles.FileView(f);
      Riders.Init(r, f.size, RiderByte); Riders.Set(r, f.pos)
    ELSE r.file := NIL; Riders.Init(r, 0, NIL)
    END
  END Open;

END FlatFileRiders.
