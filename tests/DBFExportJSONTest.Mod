MODULE DBFExportJSONTest;
  IMPORT Main, MainDebug, Out, WatchDog, SDCard, D := FlatDrive,
    Raw := FlatDir, F := FlatFiles, DBF, DBFText, DBFExportJSON, UART;

  VAR t: DBF.Table; def: ARRAY 6 OF DBF.Field;
    dest: F.File; memo: ARRAY 512 OF CHAR; i: INTEGER;

  PROCEDURE Field(index: INTEGER; name: ARRAY OF CHAR; kind: CHAR; length, precision: INTEGER);
  BEGIN
    def[index].name := name; def[index].type := kind;
    def[index].length := length; def[index].precision := precision
  END Field;

  PROCEDURE ExpectByte(ch: CHAR);
    VAR got: CHAR; ok: BOOLEAN;
  BEGIN
    ok := F.ReadChar(dest, got); ASSERT(ok & (got = ch))
  END ExpectByte;

  PROCEDURE Expect(text: ARRAY OF CHAR);
    VAR i: INTEGER;
  BEGIN
    i := 0; WHILE text[i] # 0X DO ExpectByte(text[i]); INC(i) END
  END Expect;

BEGIN
  Out.Init(UART.PutCh); WatchDog.Disable; SDCard.Reset(256);
  D.Format(256); ASSERT(D.res = D.OK);
  Field(0, "NAME", "C", 20, 0); Field(1, "AMOUNT", "N", 20, 6);
  Field(2, "SMALL", "N", 10, 2); Field(3, "ACTIVE", "L", 1, 0);
  Field(4, "DATE", "D", 8, 0); Field(5, "NOTE", "M", 10, 0);
  Raw.Init(dest); DBF.Init(t);
  DBFExportJSON.Export(dest, t); ASSERT(DBFExportJSON.res = DBFExportJSON.Closed);
  DBF.Create(t, "ledger", def); ASSERT(DBF.res = DBF.OK);
  Raw.Create(dest, "empty.json"); ASSERT(D.res = D.OK);
  DBFExportJSON.Export(dest, t); ASSERT(DBFExportJSON.res = DBFExportJSON.OK);
  Raw.Seek(dest, 0); ASSERT(D.res = D.OK);
  Expect($5B 5D 0A 00$); ASSERT(dest.pos = dest.size);
  DBFExportJSON.Export(dest, t); ASSERT(DBFExportJSON.res = DBFExportJSON.BadArgument);
  Raw.Close(dest); ASSERT(D.res = D.OK);

  DBF.Blank(t); ASSERT(DBF.res = DBF.OK);
  (*Valid UTF-8, then ASCII requiring escapes, then two invalid UTF-8 bytes.*)
  DBF.WriteString(t, 0, $63 61 66 C3 A9 2C 22 5C 09 E9 C2 00$); ASSERT(DBF.res = DBF.OK);
  DBFText.Write(t, 1, "+000123456789.120000"); ASSERT(DBF.res = DBF.OK);
  DBFText.Write(t, 2, ".5"); ASSERT(DBF.res = DBF.OK);
  DBF.WriteBoolean(t, 3, TRUE); ASSERT(DBF.res = DBF.OK);
  DBFText.Write(t, 4, "20240229"); ASSERT(DBF.res = DBF.OK);
  FOR i := 0 TO 510 DO memo[i] := "x" END;
  memo[127] := 0F0X; memo[128] := 9FX; memo[129] := 98X; memo[130] := 80X;
  memo[301] := 0AX; memo[511] := 0X;
  DBF.WriteMemo(t, 5, memo); ASSERT(DBF.res = DBF.OK);
  DBF.WriteRecord(t); ASSERT(DBF.res = DBF.OK);

  DBF.Blank(t); ASSERT(DBF.res = DBF.OK);
  DBF.WriteString(t, 0, "Plain"); ASSERT(DBF.res = DBF.OK);
  DBFText.Write(t, 1, "-000."); ASSERT(DBF.res = DBF.OK);
  DBF.WriteBoolean(t, 3, FALSE); ASSERT(DBF.res = DBF.OK);
  DBF.WriteMemo(t, 5, $61 1A 62 00$); ASSERT(DBF.res = DBF.OK);
  DBF.SetDeleted(t, TRUE); ASSERT(DBF.res = DBF.OK);
  DBF.WriteRecord(t); ASSERT(DBF.res = DBF.OK);
  DBF.Blank(t); ASSERT(DBF.res = DBF.OK);
  DBF.WriteRecord(t); ASSERT(DBF.res = DBF.OK);

  Raw.Create(dest, "ledger.json"); ASSERT(D.res = D.OK);
  DBFExportJSON.Export(dest, t); ASSERT(DBFExportJSON.res = DBFExportJSON.OK);
  ASSERT(dest.open & t.dbf.open & (t.recordNo = 2));
  Raw.Close(dest); ASSERT(D.res = D.OK);
  Raw.Open(dest, "ledger.json"); ASSERT(D.res = D.OK);
  Expect($5B 7B 22 4E 41 4D 45 22 3A 22 63 61 66 C3 A9 2C 5C 22 5C 5C 5C 75 30 30 30 39 5C 75 30 30 65 39 5C 75 30 30 63 32 22 2C 22 41 4D 4F 55 4E 54 22 3A 31 32 33 34 35 36 37 38 39 2E 31 32 30 30 30 30 2C 22 53 4D 41 4C 4C 22 3A 30 2E 35 2C 22 41 43 54 49 56 45 22 3A 74 72 75 65 2C 22 44 41 54 45 22 3A 22 32 30 32 34 2D 30 32 2D 32 39 22 2C 22 4E 4F 54 45 22 3A 22 00$);
  FOR i := 0 TO 510 DO
    IF i = 301 THEN Expect($5C 75 30 30 30 61 00$)
    ELSE ExpectByte(memo[i])
    END
  END;
  Expect($22 7D 00$);
  Expect($2C 0A 7B 22 4E 41 4D 45 22 3A 22 50 6C 61 69 6E 22 2C 22 41 4D 4F 55 4E 54 22 3A 2D 30 2C 22 53 4D 41 4C 4C 22 3A 6E 75 6C 6C 2C 22 41 43 54 49 56 45 22 3A 66 61 6C 73 65 2C 22 44 41 54 45 22 3A 6E 75 6C 6C 2C 22 4E 4F 54 45 22 3A 22 61 5C 75 30 30 31 61 62 22 7D 2C 0A 00$);
  Expect($7B 22 4E 41 4D 45 22 3A 22 22 2C 22 41 4D 4F 55 4E 54 22 3A 6E 75 6C 6C 2C 22 53 4D 41 4C 4C 22 3A 6E 75 6C 6C 2C 22 41 43 54 49 56 45 22 3A 6E 75 6C 6C 2C 22 44 41 54 45 22 3A 6E 75 6C 6C 2C 22 4E 4F 54 45 22 3A 22 22 7D 5D 0A 00$);
  ASSERT(dest.pos = dest.size);
  Raw.Close(dest); ASSERT(D.res = D.OK);
  DBF.Close(t); ASSERT(DBF.res = DBF.OK);
  Out.String("DBFExportJSONTest PASS"); Out.Ln; Main.Abort
END DBFExportJSONTest.
