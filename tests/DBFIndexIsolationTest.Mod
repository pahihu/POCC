MODULE DBFIndexIsolationTest;
  IMPORT Main, MainDebug, Storage, Out, WatchDog, SDDrive, D := FlatDrive,
    DBF, IX := DBFIndex, UART;
  VAR a: DBF.Table; def: ARRAY 1 OF DBF.Field;
  PROCEDURE Key(VAR t: DBF.Table; VAR key: ARRAY OF CHAR);
  BEGIN DBF.ReadString(t, 0, key) END Key;
  PROCEDURE Other;
    VAR b: DBF.Table;
  BEGIN DBF.Init(b); DBF.Create(b, "plain", def); ASSERT(DBF.res = DBF.OK); ASSERT(b.beforeWrite = NIL);
    DBF.Blank(b); ASSERT(DBF.res = DBF.OK); DBF.WriteString(b, 0, "Other"); ASSERT(DBF.res = DBF.OK); DBF.WriteRecord(b); ASSERT(DBF.res = DBF.OK);
    DBF.Close(b); ASSERT(DBF.res = DBF.OK)
  END Other;
BEGIN Out.Init(UART.PutCh);
  WatchDog.Disable; SDDrive.Reset(64); D.Format(64); ASSERT(D.res = D.OK);
  def[0].name := "NAME"; def[0].type := "C"; def[0].length := 12; def[0].precision := 0;
  DBF.Init(a); DBF.Create(a, "indexed", def); ASSERT(DBF.res = DBF.OK);
  DBF.Blank(a); ASSERT(DBF.res = DBF.OK); DBF.WriteString(a, 0, "Original"); ASSERT(DBF.res = DBF.OK); DBF.WriteRecord(a); ASSERT(DBF.res = DBF.OK);
  IX.Create(a, Key); ASSERT(IX.res = IX.OK); Other;
  IX.SeekKey(a, "Original"); ASSERT(IX.res = IX.OK); ASSERT(a.indexCount = 1); ASSERT(a.recordNo = 0);
  DBF.WriteString(a, 0, "Changed"); ASSERT(DBF.res = DBF.OK); DBF.WriteRecord(a); ASSERT(DBF.res = DBF.OK);
  IX.SeekKey(a, "Changed"); ASSERT(IX.res = IX.OK); ASSERT(a.indexCount = 1);
  DBF.Close(a); ASSERT(DBF.res = DBF.OK); D.Unmount(); ASSERT(D.res = D.OK);
  Out.String("DBFIndexIsolationTest PASS"); Out.Ln; Main.Abort
END DBFIndexIsolationTest.
