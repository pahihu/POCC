MODULE DBFIndexSDReadTest;
  IMPORT Main, MainDebug, Storage, Out, WatchDog, SDDrive, D := FlatDrive, DBF, IX := DBFIndex;
  VAR t: DBF.Table; i: INTEGER;
  PROCEDURE Key(VAR table: DBF.Table; VAR key: ARRAY OF CHAR);
    VAR good: BOOLEAN;
  BEGIN good := DBF.ReadString(table, 0, key) END Key;
BEGIN
  WatchDog.Disable; SDDrive.Init; D.Mount(); ASSERT(D.res = D.OK);
  DBF.Init(t); ASSERT(DBF.Open(t, "sdindex")); ASSERT(IX.Open(t, Key));
  ASSERT(t.indexCount = 23); ASSERT(IX.SeekKey(t, "Alpha")); ASSERT(t.recordNo = 3);
  FOR i := 5 TO 23 BY 2 DO ASSERT(IX.Next(t)); ASSERT(t.recordNo = i) END;
  ASSERT(IX.Next(t)); ASSERT(t.recordNo = 0);
  ASSERT(DBF.ReadRecord(t, 1)); ASSERT(DBF.SetDeleted(t, FALSE)); ASSERT(DBF.WriteRecord(t));
  ASSERT(IX.SeekKey(t, "Alpha")); ASSERT(t.recordNo = 1);
  ASSERT(DBF.Close(t)); D.Unmount(); ASSERT(D.res = D.OK);
  Out.String("DBFIndexSDReadTest PASS"); Out.Ln; Main.Abort
END DBFIndexSDReadTest.
