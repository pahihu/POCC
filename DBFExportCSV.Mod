MODULE DBFExportCSV;
  IMPORT Drive := FlatDrive, Raw := FlatDir, FlatFiles, DBF, DBFText;

  CONST OK* = DBF.OK; Closed* = DBF.Closed; BadArgument* = DBF.BadArgument;
    IOError* = DBF.IOError; Corrupt* = DBF.Corrupt;
    Comma = 2CH; Quote = 22H; CR = 0DH; LF = 0AH; MemoEnd = 1AH; BlockSize = 512;

  TYPE Buffer = RECORD
    data: ARRAY 256 OF BYTE;
    used: INTEGER
  END;

  VAR res*: INTEGER;

  PROCEDURE Flush(VAR csv: FlatFiles.File; VAR buf: Buffer);
    VAR written: INTEGER;
  BEGIN
    IF (res = OK) & (buf.used > 0) THEN
      written := Raw.Write(csv, buf.data, buf.used);
      IF (written # buf.used) OR (Drive.res # Drive.OK) THEN res := IOError
      ELSE buf.used := 0
      END
    END
  END Flush;

  PROCEDURE Put(VAR csv: FlatFiles.File; VAR buf: Buffer; value: BYTE);
  BEGIN
    IF res = OK THEN
      buf.data[buf.used] := value; INC(buf.used);
      IF buf.used = LEN(buf.data) THEN Flush(csv, buf) END
    END
  END Put;

  PROCEDURE Special(value: BYTE): BOOLEAN;
  BEGIN RETURN (value = Comma) OR (value = Quote) OR (value = CR) OR (value = LF)
  END Special;

  PROCEDURE PutTextByte(VAR csv: FlatFiles.File; VAR buf: Buffer; value: BYTE);
  BEGIN
    IF value = Quote THEN Put(csv, buf, Quote) END;
    Put(csv, buf, value)
  END PutTextByte;

  PROCEDURE Text(VAR csv: FlatFiles.File; VAR buf: Buffer; value: ARRAY OF CHAR);
    VAR i, n: INTEGER; quoted: BOOLEAN;
  BEGIN
    n := 0; quoted := FALSE;
    WHILE (n < LEN(value)) & (value[n] # 0X) DO
      quoted := quoted OR Special(ORD(value[n])); INC(n)
    END;
    IF quoted THEN Put(csv, buf, Quote) END;
    i := 0;
    WHILE (i < n) & (res = OK) DO PutTextByte(csv, buf, ORD(value[i])); INC(i) END;
    IF quoted THEN Put(csv, buf, Quote) END
  END Text;

  PROCEDURE MemoBlock(t: DBF.Table; field: INTEGER): INTEGER;
    VAR lo, hi, n, digit: INTEGER;
  BEGIN
    lo := t.offsets[field]; hi := lo + t.fields[field].length; n := 0;
    WHILE (lo < hi) & (t.data[lo] = 20H) DO INC(lo) END;
    WHILE (hi > lo) & (t.data[hi-1] = 20H) DO DEC(hi) END;
    IF (lo < hi) & (t.data[lo] = 2BH) THEN
      INC(lo); IF lo = hi THEN res := Corrupt END
    END;
    WHILE (lo < hi) & (res = OK) DO
      digit := t.data[lo] - 30H;
      IF (digit < 0) OR (digit > 9) OR (n > (7FFFFFFFH-digit) DIV 10) THEN res := Corrupt
      ELSE n := n*10 + digit; INC(lo)
      END
    END
    RETURN n
  END MemoBlock;

  PROCEDURE MemoPass(VAR csv: FlatFiles.File; VAR buf: Buffer; VAR dbt: Raw.File;
      start, limit: INTEGER; emit: BOOLEAN; VAR quoted: BOOLEAN);
    VAR data: ARRAY 128 OF BYTE; n, got, left, i: INTEGER; b: BYTE;
      previous, ended: BOOLEAN;
  BEGIN
    Raw.Seek(dbt, start);
    IF Drive.res # Drive.OK THEN res := IOError END;
    left := limit - start; previous := FALSE; ended := FALSE;
    WHILE (res = OK) & ~ended & (left > 0) & (emit OR ~quoted) DO
      n := LEN(data); IF n > left THEN n := left END;
      got := Raw.Read(dbt, data, n);
      IF (got # n) OR (Drive.res # Drive.OK) THEN res := IOError
      ELSE
        DEC(left, n); i := 0;
        WHILE (res = OK) & ~ended & (i < n) & (emit OR ~quoted) DO
          b := data[i]; INC(i);
          IF b = MemoEnd THEN ended := previous; previous := TRUE
          ELSE
            IF emit THEN
              IF previous THEN Put(csv, buf, MemoEnd) END;
              PutTextByte(csv, buf, b)
            ELSE quoted := Special(b)
            END;
            previous := FALSE
          END
        END
      END
    END;
    IF (res = OK) & ~ended & (emit OR ~quoted) THEN res := Corrupt END
  END MemoPass;

  PROCEDURE Memo(VAR csv: FlatFiles.File; VAR buf: Buffer; VAR t: DBF.Table; field: INTEGER);
    VAR block, start, limit: INTEGER; quoted: BOOLEAN;
  BEGIN
    block := MemoBlock(t, field);
    IF (res = OK) & (block # 0) THEN
      IF ~t.dbt.open OR (t.nextBlock > t.dbt.size DIV BlockSize) OR (block >= t.nextBlock) THEN
        res := Corrupt
      ELSE
        start := block * BlockSize; limit := t.nextBlock * BlockSize; quoted := FALSE;
        (*Check whether this memo needs quotes before streaming its bytes.*)
        MemoPass(csv, buf, t.dbt, start, limit, FALSE, quoted);
        IF res = OK THEN
          IF quoted THEN Put(csv, buf, Quote) END;
          IF res = OK THEN MemoPass(csv, buf, t.dbt, start, limit, TRUE, quoted) END;
          IF quoted THEN Put(csv, buf, Quote) END
        END
      END
    END
  END Memo;

  PROCEDURE Row(VAR csv: FlatFiles.File; VAR buf: Buffer; VAR t: DBF.Table; header: BOOLEAN);
    VAR i: INTEGER; value: ARRAY 256 OF CHAR;
  BEGIN
    i := 0;
    WHILE (i < t.fieldCount) & (res = OK) DO
      IF i > 0 THEN Put(csv, buf, Comma) END;
      IF res = OK THEN
        IF header THEN Text(csv, buf, t.fields[i].name)
        ELSIF t.fields[i].type = "M" THEN Memo(csv, buf, t, i)
        ELSE
          DBFText.Read(t, i, value); res := DBF.res;
          IF res = OK THEN Text(csv, buf, value) END
        END
      END;
      INC(i)
    END;
    Put(csv, buf, CR); Put(csv, buf, LF)
  END Row;

  PROCEDURE SameFile(a, b: FlatFiles.File): BOOLEAN;
  BEGIN RETURN b.open & (a.sector = b.sector) & (a.slot = b.slot)
  END SameFile;

  PROCEDURE Export*(VAR csv: FlatFiles.File; VAR t: DBF.Table);
    VAR buf: Buffer; row: INTEGER;
  BEGIN
    res := OK;
    IF ~csv.open OR ~t.dbf.open THEN res := Closed
    ELSIF ~Drive.mounted THEN res := IOError
    ELSIF (csv.size # 0) OR (csv.pos # 0) OR SameFile(csv, t.dbf) OR
        SameFile(csv, t.dbt) OR SameFile(csv, t.idx) THEN res := BadArgument
    ELSE
      buf.used := 0; Row(csv, buf, t, TRUE); row := 0;
      WHILE (row < t.recordCount) & (res = OK) DO
        DBF.ReadRecord(t, row); res := DBF.res;
        IF res = OK THEN Row(csv, buf, t, FALSE) END;
        INC(row)
      END;
      Flush(csv, buf)
    END
  END Export;

BEGIN res := OK
END DBFExportCSV.
