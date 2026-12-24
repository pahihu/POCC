MODULE DBFImportJSONTest;
  IMPORT Main, MainDebug, Out, WatchDog, SDCard, D := FlatDrive,
    Raw := FlatDir, F := FlatFiles, DBF, DBFText, DBFImportJSON, UART;

  VAR t: DBF.Table; def: ARRAY 5 OF DBF.Field;
    json: F.File; memo: ARRAY 525 OF CHAR; value: ARRAY 40 OF CHAR;
    i, blocks, stop: INTEGER;

  PROCEDURE Field(index: INTEGER; name: ARRAY OF CHAR; kind: CHAR; length, precision: INTEGER);
  BEGIN
    def[index].name := name; def[index].type := kind;
    def[index].length := length; def[index].precision := precision
  END Field;

  PROCEDURE Byte(ch: CHAR);
    VAR ok: BOOLEAN;
  BEGIN ok := F.WriteChar(json, ch); ASSERT(ok)
  END Byte;

  PROCEDURE Put(text: ARRAY OF CHAR);
    VAR i: INTEGER;
  BEGIN i := 0; WHILE text[i] # 0X DO Byte(text[i]); INC(i) END
  END Put;

  PROCEDURE Open;
  BEGIN Raw.Create(json, "check.json"); ASSERT(D.res = D.OK)
  END Open;

  PROCEDURE Close;
  BEGIN
    Raw.Close(json); ASSERT(D.res = D.OK);
    Raw.DeleteExact("check.json", NIL); ASSERT(D.res = D.OK)
  END Close;

  PROCEDURE Run(expected, pos: INTEGER);
  BEGIN
    Raw.Seek(json, 0); ASSERT(D.res = D.OK);
    DBFImportJSON.Import(t, json);
    ASSERT((DBFImportJSON.res = expected) & (json.pos = pos) & json.open & t.dbf.open);
    Close
  END Run;

BEGIN
  Out.Init(UART.PutCh); WatchDog.Disable; SDCard.Reset(256);
  D.Format(256); ASSERT(D.res = D.OK);
  Field(0, "NAME", "C", 20, 0); Field(1, "AMOUNT", "N", 18, 6);
  Field(2, "ACTIVE", "L", 1, 0); Field(3, "DATE", "D", 8, 0); Field(4, "NOTE", "M", 10, 0);
  Raw.Init(json); DBF.Init(t); DBF.Create(t, "ledger", def); ASSERT(DBF.res = DBF.OK);
  DBFImportJSON.Import(t, json); ASSERT(DBFImportJSON.res = DBFImportJSON.Closed);

  Open; Put(" [] "); Run(DBFImportJSON.OK, json.size); ASSERT(t.recordCount = 0);
  Open; Put("PREFIX");
  (*Reordered fields with escaped Unicode, a date and an exponent.*)
  Put($20 5B 20 7B 22 5C 75 30 30 34 65 41 4D 45 22 3A 22 63 61 66 5C 75 30 30 65 39 20 5C 75 44 38 33 44 5C 75 44 45 30 30 22 2C 22 44 41 54 45 22 3A 22 32 30 32 34 2D 30 32 2D 32 39 22 2C 22 41 43 54 49 56 45 22 3A 74 72 75 65 2C 22 41 4D 4F 55 4E 54 22 3A 2D 31 2E 32 33 34 35 30 30 30 65 2D 32 2C 22 4E 4F 54 45 22 3A 22 00$);
  FOR i := 0 TO 510 DO Byte("x") END;
  Put($5C 6E 5C 22 22 7D 2C 0A 7B 22 4E 41 4D 45 22 3A 22 C3 A9 22 2C 22 41 4D 4F 55 4E 54 22 3A 32 2E 30 30 30 65 2B 32 2C 22 41 43 54 49 56 45 22 3A 66 61 6C 73 65 2C 22 44 41 54 45 22 3A 6E 75 6C 6C 2C 22 4E 4F 54 45 22 3A 6E 75 6C 6C 7D 2C 00$);
  Put($7B 22 4E 41 4D 45 22 3A 6E 75 6C 6C 2C 22 41 4D 4F 55 4E 54 22 3A 6E 75 6C 6C 2C 22 41 43 54 49 56 45 22 3A 6E 75 6C 6C 2C 22 44 41 54 45 22 3A 6E 75 6C 6C 2C 22 4E 4F 54 45 22 3A 22 22 7D 5D 20 0D 0A 00$);
  Raw.Seek(json, 6); ASSERT(D.res = D.OK);
  DBFImportJSON.Import(t, json);
  ASSERT((DBFImportJSON.res = DBFImportJSON.OK) & (t.recordCount = 3) & (json.pos = json.size));
  Close;

  DBF.ReadRecord(t, 0); ASSERT(DBF.res = DBF.OK);
  DBF.ReadString(t, 0, value); ASSERT((DBF.res = DBF.OK) & (value = $63 61 66 C3 A9 20 F0 9F 98 80 00$));
  DBFText.Read(t, 1, value); ASSERT((DBF.res = DBF.OK) & (value = "-0.012345"));
  DBFText.Read(t, 2, value); ASSERT((DBF.res = DBF.OK) & (value = "T"));
  DBFText.Read(t, 3, value); ASSERT((DBF.res = DBF.OK) & (value = "20240229"));
  DBF.ReadMemo(t, 4, memo); ASSERT(DBF.res = DBF.OK);
  FOR i := 0 TO 510 DO ASSERT(memo[i] = "x") END;
  ASSERT((memo[511] = 0AX) & (memo[512] = 22X) & (memo[513] = 0X));

  DBF.ReadRecord(t, 1); ASSERT(DBF.res = DBF.OK);
  DBF.ReadString(t, 0, value); ASSERT((DBF.res = DBF.OK) & (value = $C3 A9 00$));
  DBFText.Read(t, 1, value); ASSERT((DBF.res = DBF.OK) & (value = "200.0"));
  DBFText.Read(t, 2, value); ASSERT((DBF.res = DBF.OK) & (value = "F"));
  DBF.ReadRecord(t, 2); ASSERT(DBF.res = DBF.OK);
  DBFText.Read(t, 1, value); ASSERT((DBF.res = DBF.OK) & (value = ""));
  DBFText.Read(t, 2, value); ASSERT((DBF.res = DBF.OK) & (value = ""));

  blocks := t.nextBlock;
  Open; Put($5B 7B 22 4E 41 4D 45 22 3A 22 6F 6B 22 2C 22 41 4D 4F 55 4E 54 22 3A 31 2C 22 44 41 54 45 22 3A 6E 75 6C 6C 2C 22 41 43 54 49 56 45 22 3A 74 72 75 65 2C 22 4E 4F 54 45 22 3A 6E 75 6C 6C 7D 2C 00$);
  Put($7B 22 4E 4F 54 45 22 3A 22 6D 75 73 74 20 6E 6F 74 20 61 6C 6C 6F 63 61 74 65 22 2C 22 4E 41 4D 45 22 3A 22 62 61 64 22 2C 22 41 4D 4F 55 4E 54 22 3A 31 65 2D 37 00$);
  stop := json.pos; Put($2C 22 44 41 54 45 22 3A 6E 75 6C 6C 2C 22 41 43 54 49 56 45 22 3A 66 61 6C 73 65 7D 5D 00$);
  Run(DBF.Overflow, stop); ASSERT((t.recordCount = 4) & (t.nextBlock = blocks));

  Open; Put($5B 7B 22 4E 41 4D 45 22 3A 22 66 69 72 73 74 22 2C 22 6E 61 6D 65 22 00$); stop := json.pos; Put($3A 22 64 75 70 6C 69 63 61 74 65 22 7D 5D 00$);
  Run(DBFImportJSON.BadArgument, stop); ASSERT(t.recordCount = 4);
  Open; Put($5B 7B 22 4E 41 4D 45 22 3A 22 5C 75 44 38 33 44 00$); stop := json.pos; Put($78 22 7D 5D 00$);
  Run(DBFImportJSON.Corrupt, stop); ASSERT(t.recordCount = 4);
  Open; Put("[]"); stop := json.pos; Put("[]");
  Run(DBFImportJSON.Corrupt, stop); ASSERT(t.recordCount = 4);

  DBF.Close(t); ASSERT(DBF.res = DBF.OK);
  Out.String("DBFImportJSONTest PASS"); Out.Ln; Main.Abort
END DBFImportJSONTest.
