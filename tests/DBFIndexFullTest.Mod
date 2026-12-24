MODULE DBFIndexFullTest;
  IMPORT Main, MainDebug, Storage, Out, WatchDog, SDDrive, D := FlatDrive, DBF, IX := DBFIndex, UART;
  VAR t: DBF.Table; def: ARRAY 1 OF DBF.Field; i, count: INTEGER;
  PROCEDURE Key(VAR table: DBF.Table; VAR key: ARRAY OF CHAR);
  BEGIN DBF.ReadString(table, 0, key) END Key;
BEGIN Out.Init(UART.PutCh);
  WatchDog.Disable; SDDrive.Reset(8); D.Format(8); ASSERT(D.res = D.OK);
  DBF.Init(t); def[0].name := "NAME"; def[0].type := "C";
  def[0].length := 100; def[0].precision := 0;
  DBF.Create(t, "full", def); ASSERT(DBF.res = DBF.OK); IX.Create(t, Key); ASSERT(IX.res = IX.OK);
  i := 0; DBF.SetResult(DBF.OK);
  WHILE (DBF.res = DBF.OK) & (i < 20) DO
    DBF.Blank(t); ASSERT(DBF.res = DBF.OK); DBF.WriteString(t, 0, "same"); ASSERT(DBF.res = DBF.OK);
    DBF.WriteRecord(t); INC(i)
  END;
  ASSERT((DBF.res # DBF.OK)); ASSERT(DBF.res = DBF.IOError); count := t.recordCount;
  ASSERT(count = 9);
  IX.First(t); ASSERT(IX.res # IX.OK); ASSERT(IX.res = IX.StaleIndex);
  DBF.WriteRecord(t); ASSERT(DBF.res # DBF.OK); ASSERT(DBF.res = DBF.StaleIndex);
  DBF.Close(t); ASSERT(DBF.res = DBF.OK); D.Unmount(); ASSERT(D.res = D.OK); D.Mount(); ASSERT(D.res = D.OK);
  DBF.Open(t, "full"); ASSERT(DBF.res = DBF.OK); ASSERT(t.recordCount = count);
  IX.Open(t, Key); ASSERT(IX.res # IX.OK); ASSERT(IX.res = IX.StaleIndex);
  IX.Rebuild(t, Key); ASSERT(IX.res = IX.OK); ASSERT(t.indexCount = count);
  IX.SeekKey(t, "same"); ASSERT(IX.res = IX.OK); ASSERT(t.recordNo = 0);
  IX.Last(t); ASSERT(IX.res = IX.OK); ASSERT(t.recordNo = count-1);
  DBF.Close(t); ASSERT(DBF.res = DBF.OK); D.Unmount(); ASSERT(D.res = D.OK);
  Out.String("DBFIndexFullTest PASS"); Out.Ln; Main.Abort
END DBFIndexFullTest.
