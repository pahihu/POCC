MODULE DBFExportCSV;
  IMPORT FlatFiles, DBF, DBFText, IO := DBFExportIO;

  CONST OK* = DBF.OK; Closed* = DBF.Closed; BadArgument* = DBF.BadArgument;
    IOError* = DBF.IOError; Corrupt* = DBF.Corrupt;
    Comma = 2CH; Quote = 22H; CR = 0DH; LF = 0AH;

  VAR res*: INTEGER;

  PROCEDURE Special(value: BYTE): BOOLEAN;
  BEGIN RETURN (value = Comma) OR (value = Quote) OR (value = CR) OR (value = LF)
  END Special;

  PROCEDURE PutTextByte(VAR csv: FlatFiles.File; VAR buf: IO.Buffer; value: BYTE);
  BEGIN
    IF value = Quote THEN IO.Put(csv, buf, Quote, res) END;
    IO.Put(csv, buf, value, res)
  END PutTextByte;

  PROCEDURE Text(VAR csv: FlatFiles.File; VAR buf: IO.Buffer; value: ARRAY OF CHAR);
    VAR i, n: INTEGER; quoted: BOOLEAN;
  BEGIN
    n := 0; quoted := FALSE;
    WHILE (n < LEN(value)) & (value[n] # 0X) DO
      quoted := quoted OR Special(ORD(value[n])); INC(n)
    END;
    IF quoted THEN IO.Put(csv, buf, Quote, res) END;
    i := 0;
    WHILE (i < n) & (res = OK) DO PutTextByte(csv, buf, ORD(value[i])); INC(i) END;
    IF quoted THEN IO.Put(csv, buf, Quote, res) END
  END Text;

  PROCEDURE Memo(VAR csv: FlatFiles.File; VAR buf: IO.Buffer; VAR t: DBF.Table; field: INTEGER);
    VAR reader: IO.MemoReader; b: INTEGER; quoted: BOOLEAN;
  BEGIN
    IO.OpenMemo(reader, t, field, res);
    b := IO.NextMemo(reader, t.dbt, res);
    IF b >= 0 THEN
      WHILE (b >= 0) & ~Special(b) DO b := IO.NextMemo(reader, t.dbt, res) END;
      quoted := b >= 0;
      IF res = OK THEN
        IO.OpenMemo(reader, t, field, res);
        IF quoted THEN IO.Put(csv, buf, Quote, res) END;
        b := IO.NextMemo(reader, t.dbt, res);
        WHILE b >= 0 DO
          PutTextByte(csv, buf, b);
          b := IO.NextMemo(reader, t.dbt, res)
        END;
        IF quoted THEN IO.Put(csv, buf, Quote, res) END
      END
    END
  END Memo;

  PROCEDURE Row(VAR csv: FlatFiles.File; VAR buf: IO.Buffer; VAR t: DBF.Table; header: BOOLEAN);
    VAR i: INTEGER; value: ARRAY 256 OF CHAR;
  BEGIN
    i := 0;
    WHILE (i < t.fieldCount) & (res = OK) DO
      IF i > 0 THEN IO.Put(csv, buf, Comma, res) END;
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
    IO.Put(csv, buf, CR, res); IO.Put(csv, buf, LF, res)
  END Row;

  PROCEDURE Export*(VAR csv: FlatFiles.File; VAR t: DBF.Table);
    VAR buf: IO.Buffer; row: INTEGER;
  BEGIN
    res := IO.Begin(csv, t, buf);
    IF res = OK THEN
      Row(csv, buf, t, TRUE); row := 0;
      WHILE (row < t.recordCount) & (res = OK) DO
        DBF.ReadRecord(t, row); res := DBF.res;
        IF res = OK THEN Row(csv, buf, t, FALSE) END;
        INC(row)
      END;
      IO.Flush(csv, buf, res)
    END
  END Export;

BEGIN res := OK
END DBFExportCSV.
