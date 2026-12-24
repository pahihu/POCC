MODULE DBFIndexSDReadTest;
  IMPORT Main, MainDebug, Storage, Out, WatchDog, SDDrive, D := FlatDrive, DBF, IX := DBFIndex, UART;
  VAR t: DBF.Table; i: INTEGER;
  PROCEDURE Key(VAR table: DBF.Table; VAR key: ARRAY OF CHAR);
  BEGIN DBF.ReadString(table, 0, key) END Key;
BEGIN Out.Init(UART.PutCh);
  WatchDog.Disable; SDDrive.Init; D.Mount(); ASSERT(D.res = D.OK);
  DBF.Init(t); DBF.Open(t, "sdindex"); ASSERT(DBF.res = DBF.OK); IX.Open(t, Key); ASSERT(IX.res = IX.OK);
  ASSERT(t.indexCount = 23); IX.SeekKey(t, "Alpha"); ASSERT(IX.res = IX.OK); ASSERT(t.recordNo = 3);
  FOR i := 5 TO 23 BY 2 DO IX.Next(t); ASSERT(IX.res = IX.OK); ASSERT(t.recordNo = i) END;
  IX.Next(t); ASSERT(IX.res = IX.OK); ASSERT(t.recordNo = 0);
  DBF.ReadRecord(t, 1); ASSERT(DBF.res = DBF.OK); DBF.SetDeleted(t, FALSE); ASSERT(DBF.res = DBF.OK); DBF.WriteRecord(t); ASSERT(DBF.res = DBF.OK);
  IX.SeekKey(t, "Alpha"); ASSERT(IX.res = IX.OK); ASSERT(t.recordNo = 1);
  DBF.Close(t); ASSERT(DBF.res = DBF.OK); D.Unmount(); ASSERT(D.res = D.OK);
  Out.String("DBFIndexSDReadTest PASS"); Out.Ln; Main.Abort
END DBFIndexSDReadTest.
