MODULE DBFExportIO;
  (*Buffered file output and DBT traversal used by the DBF exporters.*)
  IMPORT Drive := FlatDrive, Raw := FlatDir, FlatFiles, DBF;
  CONST BlockSize = 512; MemoEnd = 1AH;

  TYPE
    Buffer* = RECORD
      data: ARRAY 256 OF BYTE;
      used: INTEGER
    END;
    MemoReader* = RECORD
      data: ARRAY 128 OF BYTE;
      left, pos, count, pending: INTEGER;
      ended: BOOLEAN
    END;

  PROCEDURE SameFile(a, b: FlatFiles.File): BOOLEAN;
  BEGIN RETURN b.open & (a.sector = b.sector) & (a.slot = b.slot)
  END SameFile;

  PROCEDURE Begin*(VAR dest: FlatFiles.File; t: DBF.Table; VAR buf: Buffer): INTEGER;
    VAR status: INTEGER;
  BEGIN
    buf.used := 0; status := DBF.OK;
    IF ~dest.open OR ~t.dbf.open THEN status := DBF.Closed
    ELSIF ~Drive.mounted THEN status := DBF.IOError
    ELSIF (dest.size # 0) OR (dest.pos # 0) OR SameFile(dest, t.dbf) OR
        SameFile(dest, t.dbt) OR SameFile(dest, t.idx) THEN status := DBF.BadArgument
    END
    RETURN status
  END Begin;

  PROCEDURE Flush*(VAR dest: FlatFiles.File; VAR buf: Buffer; VAR status: INTEGER);
    VAR written: INTEGER;
  BEGIN
    IF (status = DBF.OK) & (buf.used > 0) THEN
      written := Raw.Write(dest, buf.data, buf.used);
      IF (written # buf.used) OR (Drive.res # Drive.OK) THEN status := DBF.IOError
      ELSE buf.used := 0
      END
    END
  END Flush;

  PROCEDURE Put*(VAR dest: FlatFiles.File; VAR buf: Buffer; value: BYTE; VAR status: INTEGER);
  BEGIN
    IF status = DBF.OK THEN
      buf.data[buf.used] := value; INC(buf.used);
      IF buf.used = LEN(buf.data) THEN Flush(dest, buf, status) END
    END
  END Put;

  PROCEDURE MemoBlock(t: DBF.Table; field: INTEGER; VAR status: INTEGER): INTEGER;
    VAR lo, hi, n, digit: INTEGER;
  BEGIN
    lo := t.offsets[field]; hi := lo + t.fields[field].length; n := 0;
    WHILE (lo < hi) & (t.data[lo] = 20H) DO INC(lo) END;
    WHILE (hi > lo) & (t.data[hi-1] = 20H) DO DEC(hi) END;
    IF (lo < hi) & (t.data[lo] = 2BH) THEN
      INC(lo); IF lo = hi THEN status := DBF.Corrupt END
    END;
    WHILE (lo < hi) & (status = DBF.OK) DO
      digit := t.data[lo] - 30H;
      IF (digit < 0) OR (digit > 9) OR (n > (7FFFFFFFH-digit) DIV 10) THEN status := DBF.Corrupt
      ELSE n := n*10 + digit; INC(lo)
      END
    END
    RETURN n
  END MemoBlock;

  PROCEDURE OpenMemo*(VAR reader: MemoReader; VAR t: DBF.Table; field: INTEGER; VAR status: INTEGER);
    VAR block: INTEGER;
  BEGIN
    reader.left := 0; reader.pos := 0; reader.count := 0;
    reader.pending := -1; reader.ended := TRUE;
    IF status = DBF.OK THEN
      block := MemoBlock(t, field, status);
      IF (status = DBF.OK) & (block # 0) THEN
        IF ~t.dbt.open OR (t.nextBlock > t.dbt.size DIV BlockSize) OR (block >= t.nextBlock) THEN
          status := DBF.Corrupt
        ELSE
          Raw.Seek(t.dbt, block*BlockSize);
          IF Drive.res # Drive.OK THEN status := DBF.IOError
          ELSE reader.left := (t.nextBlock-block)*BlockSize; reader.ended := FALSE
          END
        END
      END
    END
  END OpenMemo;

  PROCEDURE RawByte(VAR reader: MemoReader; VAR dbt: Raw.File; VAR status: INTEGER): INTEGER;
    VAR n, got, value: INTEGER;
  BEGIN
    value := -1;
    IF reader.pos = reader.count THEN
      n := LEN(reader.data); IF n > reader.left THEN n := reader.left END;
      IF n = 0 THEN status := DBF.Corrupt
      ELSE
        got := Raw.Read(dbt, reader.data, n);
        IF (got # n) OR (Drive.res # Drive.OK) THEN status := DBF.IOError
        ELSE DEC(reader.left, n); reader.count := n; reader.pos := 0
        END
      END
    END;
    IF status = DBF.OK THEN value := reader.data[reader.pos]; INC(reader.pos) END
    RETURN value
  END RawByte;

  PROCEDURE NextMemo*(VAR reader: MemoReader; VAR dbt: Raw.File; VAR status: INTEGER): INTEGER;
    VAR b: INTEGER;
  BEGIN
    b := -1;
    IF (status = DBF.OK) & ~reader.ended THEN
      IF reader.pending >= 0 THEN b := reader.pending; reader.pending := -1
      ELSE b := RawByte(reader, dbt, status)
      END;
      IF b = MemoEnd THEN
        reader.pending := RawByte(reader, dbt, status);
        IF reader.pending = MemoEnd THEN reader.ended := TRUE; b := -1
        ELSIF status # DBF.OK THEN b := -1
        END
      END
    END
    RETURN b
  END NextMemo;

END DBFExportIO.
