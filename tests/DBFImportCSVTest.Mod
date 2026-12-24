MODULE DBFImportCSVTest;
  IMPORT Main, MainDebug, Out, WatchDog, SDCard, D := FlatDrive,
    Raw := FlatDir, F := FlatFiles, DBF, DBFText, DBFImportCSV, UART;

  VAR t: DBF.Table; def: ARRAY 5 OF DBF.Field;
    csv: F.File; memo: ARRAY 530 OF CHAR; value: ARRAY 40 OF CHAR;
    i, blocks, stop: INTEGER;

  PROCEDURE Field(index: INTEGER; name: ARRAY OF CHAR; kind: CHAR; length, precision: INTEGER);
  BEGIN
    def[index].name := name; def[index].type := kind;
    def[index].length := length; def[index].precision := precision
  END Field;

  PROCEDURE Byte(ch: CHAR);
    VAR ok: BOOLEAN;
  BEGIN ok := F.WriteChar(csv, ch); ASSERT(ok)
  END Byte;

  PROCEDURE Put(text: ARRAY OF CHAR);
    VAR i: INTEGER;
  BEGIN i := 0; WHILE text[i] # 0X DO Byte(text[i]); INC(i) END
  END Put;

  PROCEDURE Open(name: ARRAY OF CHAR);
  BEGIN Raw.Create(csv, name); ASSERT(D.res = D.OK)
  END Open;

  PROCEDURE Run(expected, position: INTEGER);
  BEGIN
    Raw.Seek(csv, 0); ASSERT(D.res = D.OK);
    DBFImportCSV.Import(t, csv);
    ASSERT((DBFImportCSV.res = expected) & (csv.pos = position) & csv.open & t.dbf.open);
    Raw.Close(csv); ASSERT(D.res = D.OK);
    Raw.DeleteExact("check.csv", NIL); ASSERT(D.res = D.OK)
  END Run;

BEGIN
  Out.Init(UART.PutCh); WatchDog.Disable; SDCard.Reset(256);
  D.Format(256); ASSERT(D.res = D.OK);
  Field(0, "NAME", "C", 20, 0); Field(1, "AMOUNT", "N", 18, 6);
  Field(2, "ACTIVE", "L", 1, 0); Field(3, "DATE", "D", 8, 0); Field(4, "NOTE", "M", 10, 0);
  Raw.Init(csv); DBF.Init(t); DBF.Create(t, "ledger", def); ASSERT(DBF.res = DBF.OK);
  DBFImportCSV.Import(t, csv); ASSERT(DBFImportCSV.res = DBFImportCSV.Closed);

  Open("ledger.csv"); Put("PREFIX");
  (*BOM followed by NOTE,"name",AMOUNT,ACTIVE,DATE.*)
  Put($EF BB BF 4E 4F 54 45 2C 22 6E 61 6D 65 22 2C 41 4D 4F 55 4E 54 2C 41 43 54 49 56 45 2C 44 41 54 45 0D 0A 00$);
  Byte(22X);
  FOR i := 0 TO 510 DO Byte("x") END;
  Put($0D 0A 22 22 22 2C 22 20 2C 77 69 74 68 20 22 22 71 75 6F 74 65 73 22 22 22 2C 2B 30 30 31 32 33 2E 31 32 30 30 30 30 2C 54 2C 32 30 32 34 30 32 32 39 0D 0A 00$);
  Put(",Plain,,,");
  Raw.Seek(csv, 6); ASSERT(D.res = D.OK);
  DBFImportCSV.Import(t, csv);
  ASSERT((DBFImportCSV.res = DBFImportCSV.OK) & (t.recordCount = 2) & (csv.pos = csv.size));
  Raw.Close(csv); ASSERT(D.res = D.OK);
  Raw.DeleteExact("ledger.csv", NIL); ASSERT(D.res = D.OK);

  DBF.ReadRecord(t, 0); ASSERT(DBF.res = DBF.OK);
  DBF.ReadString(t, 0, value); ASSERT((DBF.res = DBF.OK) & (value = $20 2C 77 69 74 68 20 22 71 75 6F 74 65 73 22 00$));
  DBFText.Read(t, 1, value); ASSERT((DBF.res = DBF.OK) & (value = "+00123.120000"));
  DBFText.Read(t, 2, value); ASSERT((DBF.res = DBF.OK) & (value = "T"));
  DBFText.Read(t, 3, value); ASSERT((DBF.res = DBF.OK) & (value = "20240229"));
  DBF.ReadMemo(t, 4, memo); ASSERT(DBF.res = DBF.OK);
  FOR i := 0 TO 510 DO ASSERT(memo[i] = "x") END;
  ASSERT((memo[511] = 0DX) & (memo[512] = 0AX) & (memo[513] = 22X) & (memo[514] = 0X));
  DBF.ReadRecord(t, 1); ASSERT(DBF.res = DBF.OK);
  DBF.ReadMemo(t, 4, memo); ASSERT((DBF.res = DBF.OK) & (memo = ""));
  DBFText.Read(t, 3, value); ASSERT((DBF.res = DBF.OK) & (value = ""));

  blocks := t.nextBlock;
  Open("check.csv"); Put("NOTE,NAME,AMOUNT,ACTIVE,DATE"); Byte(0AX);
  Put("memo,Third,2,F,"); Byte(0AX);
  Put("must not allocate,Fourth,no-number,"); stop := csv.pos; Put("F,");
  Run(DBF.BadArgument, stop); ASSERT((t.recordCount = 3) & (t.nextBlock = blocks+1));

  Open("check.csv"); Put("NAME,NAME,"); stop := csv.pos; Put("AMOUNT,ACTIVE,DATE"); Byte(0AX);
  Run(DBFImportCSV.BadArgument, stop); ASSERT(t.recordCount = 3);
  Open("check.csv"); Put("NOTE,NAME,AMOUNT,ACTIVE,DATE"); Byte(0AX);
  Byte(22X); Put("unclosed"); Run(DBFImportCSV.Corrupt, csv.size); ASSERT(t.recordCount = 3);
  Open("check.csv"); Put("NOTE,NAME,AMOUNT,ACTIVE,DATE"); Byte(0AX);
  Put(",NAME,3,F,,"); Run(DBFImportCSV.Corrupt, csv.size); ASSERT(t.recordCount = 3);
  Open("check.csv"); Put("NOTE,NAME,AMOUNT,ACTIVE,DATE"); Byte(0AX);
  Put("unquoted"); stop := csv.pos; Byte(22X); Put(",NAME,3,F,");
  Run(DBFImportCSV.Corrupt, stop); ASSERT(t.recordCount = 3);
  Open("check.csv"); Put("NOTE,NAME,AMOUNT,ACTIVE,DATE"); Byte(0AX);
  FOR i := 1 TO DBFImportCSV.MaxField DO Byte("x") END;
  stop := csv.pos; Put("x,NAME,3,F,");
  Run(DBFImportCSV.BufferSmall, stop); ASSERT(t.recordCount = 3);

  DBF.Close(t); ASSERT(DBF.res = DBF.OK);
  Out.String("DBFImportCSVTest PASS"); Out.Ln; Main.Abort
END DBFImportCSVTest.
