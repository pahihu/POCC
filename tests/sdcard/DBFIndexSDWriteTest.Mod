MODULE DBFIndexSDWriteTest;
  IMPORT Main, MainDebug, Storage, Out, WatchDog, SDDrive, D := FlatDrive, DBF, IX := DBFIndex, UART;
  VAR t: DBF.Table; def: ARRAY 1 OF DBF.Field; i: INTEGER;
  PROCEDURE Key(VAR table: DBF.Table; VAR key: ARRAY OF CHAR);
  BEGIN DBF.ReadString(table, 0, key) END Key;
BEGIN Out.Init(UART.PutCh);
  WatchDog.Disable; SDDrive.Init; D.Format(64); ASSERT(D.res = D.OK);
  DBF.Init(t); def[0].name := "NAME"; def[0].type := "C";
  def[0].length := 100; def[0].precision := 0;
  DBF.Create(t, "sdindex", def); ASSERT(DBF.res = DBF.OK);
  IX.Create(t, Key); ASSERT(IX.res = IX.OK);
  FOR i := 0 TO 23 DO
    DBF.Blank(t); ASSERT(DBF.res = DBF.OK);
    IF i MOD 2 = 0 THEN DBF.WriteString(t, 0, "Zulu"); ASSERT(DBF.res = DBF.OK)
    ELSE DBF.WriteString(t, 0, "Alpha"); ASSERT(DBF.res = DBF.OK) END;
    DBF.WriteRecord(t); ASSERT(DBF.res = DBF.OK)
  END;
  DBF.ReadRecord(t, 1); ASSERT(DBF.res = DBF.OK); DBF.SetDeleted(t, TRUE); ASSERT(DBF.res = DBF.OK); DBF.WriteRecord(t); ASSERT(DBF.res = DBF.OK);
  DBF.Close(t); ASSERT(DBF.res = DBF.OK); D.Unmount(); ASSERT(D.res = D.OK);
  Out.String("DBFIndexSDWriteTest PASS"); Out.Ln; Main.Abort
END DBFIndexSDWriteTest.
