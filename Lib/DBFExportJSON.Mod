MODULE DBFExportJSON;
  IMPORT FlatFiles, DateTime, DBF, DBFText, IO := DBFExportIO, UTF8;

  CONST OK* = DBF.OK; Closed* = DBF.Closed; BadArgument* = DBF.BadArgument;
    IOError* = DBF.IOError; Corrupt* = DBF.Corrupt;
    Quote = 22H; Backslash = 5CH;

  TYPE TextState = RECORD
    decoder: UTF8.Decoder;
    bytes: ARRAY 4 OF BYTE;
    used: INTEGER
  END;

  VAR res*: INTEGER;

  PROCEDURE Put(VAR dest: FlatFiles.File; VAR buf: IO.Buffer; b: BYTE);
  BEGIN IO.Put(dest, buf, b, res)
  END Put;

  PROCEDURE Literal(VAR dest: FlatFiles.File; VAR buf: IO.Buffer; text: ARRAY OF CHAR);
    VAR i: INTEGER;
  BEGIN
    i := 0;
    WHILE (i < LEN(text)) & (text[i] # 0X) & (res = OK) DO
      Put(dest, buf, ORD(text[i])); INC(i)
    END
  END Literal;

  PROCEDURE Hex(digit: INTEGER): INTEGER;
    VAR b: INTEGER;
  BEGIN
    b := 30H + digit;
    IF digit >= 10 THEN b := 57H + digit END
    RETURN b
  END Hex;

  PROCEDURE UnicodeByte(VAR dest: FlatFiles.File; VAR buf: IO.Buffer; b: BYTE);
  BEGIN
    Put(dest, buf, Backslash); Literal(dest, buf, "u00");
    Put(dest, buf, Hex(b DIV 16)); Put(dest, buf, Hex(b MOD 16))
  END UnicodeByte;

  PROCEDURE EndUTF8(VAR dest: FlatFiles.File; VAR buf: IO.Buffer; VAR utf: TextState);
    VAR i: INTEGER;
  BEGIN
    FOR i := 0 TO utf.used-1 DO UnicodeByte(dest, buf, utf.bytes[i]) END;
    utf.used := 0
  END EndUTF8;

  PROCEDURE TextByte(VAR dest: FlatFiles.File; VAR buf: IO.Buffer; VAR utf: TextState; b: BYTE);
    VAR i, code: INTEGER; consumed: BOOLEAN;
  BEGIN
    consumed := FALSE;
    IF utf.used > 0 THEN
      code := UTF8.Feed(utf.decoder, b);
      IF code # UTF8.invalid THEN
        utf.bytes[utf.used] := b; INC(utf.used); consumed := TRUE;
        IF code >= 0 THEN
          FOR i := 0 TO utf.used-1 DO Put(dest, buf, utf.bytes[i]) END;
          utf.used := 0
        END
      ELSE EndUTF8(dest, buf, utf)
      END
    END;
    IF ~consumed THEN
      IF b < 80H THEN
        IF b < 20H THEN UnicodeByte(dest, buf, b)
        ELSE
          IF (b = Quote) OR (b = Backslash) THEN Put(dest, buf, Backslash) END;
          Put(dest, buf, b)
        END
      ELSIF UTF8.Feed(utf.decoder, b) = UTF8.more THEN
        utf.bytes[0] := b; utf.used := 1
      ELSE UnicodeByte(dest, buf, b)
      END
    END
  END TextByte;

  PROCEDURE Text(VAR dest: FlatFiles.File; VAR buf: IO.Buffer; text: ARRAY OF CHAR);
    VAR i: INTEGER; utf: TextState;
  BEGIN
    UTF8.Init(utf.decoder); utf.used := 0; i := 0; Put(dest, buf, Quote);
    WHILE (i < LEN(text)) & (text[i] # 0X) & (res = OK) DO
      TextByte(dest, buf, utf, ORD(text[i])); INC(i)
    END;
    EndUTF8(dest, buf, utf); Put(dest, buf, Quote)
  END Text;

  PROCEDURE Memo(VAR dest: FlatFiles.File; VAR buf: IO.Buffer; VAR t: DBF.Table; field: INTEGER);
    VAR reader: IO.MemoReader; utf: TextState; b: INTEGER;
  BEGIN
    IO.OpenMemo(reader, t, field, res);
    UTF8.Init(utf.decoder); utf.used := 0; Put(dest, buf, Quote);
    b := IO.NextMemo(reader, t.dbt, res);
    WHILE b >= 0 DO
      TextByte(dest, buf, utf, b); b := IO.NextMemo(reader, t.dbt, res)
    END;
    EndUTF8(dest, buf, utf); Put(dest, buf, Quote)
  END Memo;

  PROCEDURE Digit(ch: CHAR): BOOLEAN;
  BEGIN RETURN (ch >= "0") & (ch <= "9")
  END Digit;

  PROCEDURE Number(VAR dest: FlatFiles.File; VAR buf: IO.Buffer; text: ARRAY OF CHAR);
    VAR first, wholeEnd, end, i: INTEGER;
  BEGIN
    first := 0;
    IF (text[0] = "-") OR (text[0] = "+") THEN first := 1 END;
    wholeEnd := first;
    WHILE Digit(text[wholeEnd]) DO INC(wholeEnd) END;
    end := wholeEnd;
    IF text[end] = "." THEN INC(end); WHILE Digit(text[end]) DO INC(end) END END;
    IF (text[end] # 0X) OR ((first = wholeEnd) & (end <= wholeEnd+1)) THEN res := Corrupt
    ELSE
      IF text[0] = "-" THEN Put(dest, buf, ORD("-")) END;
      WHILE (first+1 < wholeEnd) & (text[first] = "0") DO INC(first) END;
      IF first = wholeEnd THEN Put(dest, buf, ORD("0")) END;
      FOR i := first TO wholeEnd-1 DO Put(dest, buf, ORD(text[i])) END;
      IF end > wholeEnd+1 THEN
        FOR i := wholeEnd TO end-1 DO Put(dest, buf, ORD(text[i])) END
      END
    END
  END Number;

  PROCEDURE Date(VAR dest: FlatFiles.File; VAR buf: IO.Buffer; text: ARRAY OF CHAR);
    VAR d: DateTime.Date; i: INTEGER;
  BEGIN
    i := 0;
    WHILE (i < 8) & (text[i] # 0X) DO INC(i) END;
    IF (i = 8) & (text[i] = 0X) & DateTime.ParseDate(text, d) THEN
      Put(dest, buf, Quote);
      FOR i := 0 TO 7 DO
        IF (i = 4) OR (i = 6) THEN Put(dest, buf, ORD("-")) END;
        Put(dest, buf, ORD(text[i]))
      END;
      Put(dest, buf, Quote)
    ELSE res := Corrupt
    END
  END Date;

  PROCEDURE Value(VAR dest: FlatFiles.File; VAR buf: IO.Buffer; VAR t: DBF.Table; field: INTEGER);
    VAR text: ARRAY 256 OF CHAR; kind: CHAR;
  BEGIN
    kind := t.fields[field].type;
    IF kind = "M" THEN Memo(dest, buf, t, field)
    ELSE
      DBFText.Read(t, field, text); res := DBF.res;
      IF res = OK THEN
        IF kind = "C" THEN Text(dest, buf, text)
        ELSIF text[0] = 0X THEN Literal(dest, buf, "null")
        ELSIF kind = "N" THEN Number(dest, buf, text)
        ELSIF kind = "D" THEN Date(dest, buf, text)
        ELSIF kind = "L" THEN
          IF text[0] = "T" THEN Literal(dest, buf, "true")
          ELSE Literal(dest, buf, "false")
          END
        ELSE res := Corrupt
        END
      END
    END
  END Value;

  PROCEDURE RecordObject(VAR dest: FlatFiles.File; VAR buf: IO.Buffer; VAR t: DBF.Table);
    VAR field: INTEGER;
  BEGIN
    Put(dest, buf, ORD("{")); field := 0;
    WHILE (field < t.fieldCount) & (res = OK) DO
      IF field > 0 THEN Put(dest, buf, ORD(",")) END;
      Text(dest, buf, t.fields[field].name); Put(dest, buf, ORD(":"));
      IF res = OK THEN Value(dest, buf, t, field) END;
      INC(field)
    END;
    Put(dest, buf, ORD("}"))
  END RecordObject;

  PROCEDURE Export*(VAR json: FlatFiles.File; VAR t: DBF.Table);
    VAR buf: IO.Buffer; row: INTEGER;
  BEGIN
    res := IO.Begin(json, t, buf);
    IF res = OK THEN
      Put(json, buf, ORD("[")); row := 0;
      WHILE (row < t.recordCount) & (res = OK) DO
        DBF.ReadRecord(t, row); res := DBF.res;
        IF res = OK THEN
          IF row > 0 THEN Put(json, buf, ORD(",")); Put(json, buf, 0AH) END;
          RecordObject(json, buf, t)
        END;
        INC(row)
      END;
      Put(json, buf, ORD("]")); Put(json, buf, 0AH);
      IO.Flush(json, buf, res)
    END
  END Export;

BEGIN res := OK
END DBFExportJSON.
