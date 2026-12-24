MODULE DBFExportCSVTest;
  IMPORT Main, MainDebug, Out, WatchDog, SDCard, D := FlatDrive,
    Raw := FlatDir, F := FlatFiles, DBF, DBFText, DBFExportCSV, UART;

  VAR t: DBF.Table; def: ARRAY 5 OF DBF.Field;
    csv: F.File; memo: ARRAY 1538 OF CHAR; i: INTEGER;

  PROCEDURE Field(index: INTEGER; name: ARRAY OF CHAR; kind: CHAR; length, precision: INTEGER);
  BEGIN
    def[index].name := name; def[index].type := kind;
    def[index].length := length; def[index].precision := precision
  END Field;

  PROCEDURE ExpectByte(ch: CHAR);
    VAR got: CHAR; ok: BOOLEAN;
  BEGIN
    ok := F.ReadChar(csv, got); ASSERT(ok & (got = ch))
  END ExpectByte;

  PROCEDURE Expect(text: ARRAY OF CHAR);
    VAR i: INTEGER;
  BEGIN
    i := 0; WHILE text[i] # 0X DO ExpectByte(text[i]); INC(i) END
  END Expect;

BEGIN
  Out.Init(UART.PutCh); WatchDog.Disable; SDCard.Reset(256);
  D.Format(256); ASSERT(D.res = D.OK);
  Field(0, "NAME", "C", 20, 0); Field(1, "AMOUNT", "N", 18, 6);
  Field(2, "ACTIVE", "L", 1, 0); Field(3, "DATE", "D", 8, 0); Field(4, "NOTE", "M", 10, 0);
  Raw.Init(csv); DBF.Init(t);
  DBFExportCSV.Export(csv, t); ASSERT(DBFExportCSV.res = DBFExportCSV.Closed);
  DBF.Create(t, "ledger", def); ASSERT(DBF.res = DBF.OK);

  Raw.Create(csv, "empty.csv"); ASSERT(D.res = D.OK);
  DBFExportCSV.Export(csv, t); ASSERT(DBFExportCSV.res = DBFExportCSV.OK);
  Raw.Seek(csv, 0); ASSERT(D.res = D.OK);
  Expect("NAME,AMOUNT,ACTIVE,DATE,NOTE"); Expect($0D0A00$);
  ASSERT(csv.pos = csv.size);
  DBFExportCSV.Export(csv, t); ASSERT(DBFExportCSV.res = DBFExportCSV.BadArgument);
  Raw.Close(csv); ASSERT(D.res = D.OK);

  DBF.Blank(t); ASSERT(DBF.res = DBF.OK);
  DBF.WriteString(t, 0, $20412C22422200$); ASSERT(DBF.res = DBF.OK); (* A,"B" *)
  DBFText.Write(t, 1, "-123456789.120000"); ASSERT(DBF.res = DBF.OK);
  DBF.WriteBoolean(t, 2, TRUE); ASSERT(DBF.res = DBF.OK);
  DBFText.Write(t, 3, "20240229"); ASSERT(DBF.res = DBF.OK);
  FOR i := 0 TO 1534 DO memo[i] := "x" END;
  memo[4] := 22X; memo[127] := 1AX; memo[511] := 0DX; memo[512] := 0AX;
  memo[1535] := 0X; (*DBT terminator straddles a block boundary.*)
  DBF.WriteMemo(t, 4, memo); ASSERT(DBF.res = DBF.OK);
  DBF.WriteRecord(t); ASSERT(DBF.res = DBF.OK);

  DBF.Blank(t); ASSERT(DBF.res = DBF.OK);
  DBF.WriteString(t, 0, "Plain"); ASSERT(DBF.res = DBF.OK);
  DBF.WriteBoolean(t, 2, FALSE); ASSERT(DBF.res = DBF.OK);
  DBF.WriteMemo(t, 4, "plain memo"); ASSERT(DBF.res = DBF.OK);
  DBF.SetDeleted(t, TRUE); ASSERT(DBF.res = DBF.OK);
  DBF.WriteRecord(t); ASSERT(DBF.res = DBF.OK);

  DBF.Blank(t); ASSERT(DBF.res = DBF.OK);
  DBF.WriteRecord(t); ASSERT(DBF.res = DBF.OK);

  Raw.Create(csv, "ledger.csv"); ASSERT(D.res = D.OK);
  DBFExportCSV.Export(csv, t); ASSERT(DBFExportCSV.res = DBFExportCSV.OK);
  ASSERT(csv.open & t.dbf.open & (t.recordNo = 2));
  Raw.Close(csv); ASSERT(D.res = D.OK);
  Raw.Open(csv, "ledger.csv"); ASSERT(D.res = D.OK);
  Expect("NAME,AMOUNT,ACTIVE,DATE,NOTE"); Expect($0D0A00$);
  Expect($2220412C22224222222200$);
  Expect(",-123456789.120000,T,20240229,"); ExpectByte(22X);
  FOR i := 0 TO 1534 DO
    ExpectByte(memo[i]); IF memo[i] = 22X THEN ExpectByte(22X) END
  END;
  Expect($220D0A00$);
  Expect("Plain,,F,,plain memo"); Expect($0D0A00$);
  Expect(",,,,"); Expect($0D0A00$);
  ASSERT(csv.pos = csv.size);
  Raw.Close(csv); ASSERT(D.res = D.OK);
  DBF.Close(t); ASSERT(DBF.res = DBF.OK);

  Out.String("DBFExportCSVTest PASS"); Out.Ln; Main.Abort
END DBFExportCSVTest.
