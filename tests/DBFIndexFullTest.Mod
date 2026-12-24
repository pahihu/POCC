MODULE DBFIndexFullTest;
  IMPORT Main, MainDebug, Storage, Out, WatchDog, SDDrive, D := FlatDrive, DBF, IX := DBFIndex;
  VAR t: DBF.Table; def: ARRAY 1 OF DBF.Field; i, count: INTEGER; good: BOOLEAN;
  PROCEDURE Key(VAR table: DBF.Table; VAR key: ARRAY OF CHAR);
    VAR good: BOOLEAN;
  BEGIN good := DBF.ReadString(table, 0, key) END Key;
BEGIN
  WatchDog.Disable; SDDrive.Reset(8); D.Format(8); ASSERT(D.res = D.OK);
  DBF.Init(t); def[0].name := "NAME"; def[0].type := "C";
  def[0].length := 100; def[0].precision := 0;
  ASSERT(DBF.Create(t, "full", def)); ASSERT(IX.Create(t, Key));
  i := 0; good := TRUE;
  WHILE good & (i < 20) DO
    ASSERT(DBF.Blank(t)); ASSERT(DBF.WriteString(t, 0, "same"));
    good := DBF.WriteRecord(t); INC(i)
  END;
  ASSERT(~good); ASSERT(DBF.res = DBF.IOError); count := t.recordCount;
  ASSERT(count = 9);
  ASSERT(~IX.First(t)); ASSERT(IX.res = IX.StaleIndex);
  ASSERT(~DBF.WriteRecord(t)); ASSERT(DBF.res = DBF.StaleIndex);
  ASSERT(DBF.Close(t)); D.Unmount(); ASSERT(D.res = D.OK); D.Mount(); ASSERT(D.res = D.OK);
  ASSERT(DBF.Open(t, "full")); ASSERT(t.recordCount = count);
  ASSERT(~IX.Open(t, Key)); ASSERT(IX.res = IX.StaleIndex);
  ASSERT(IX.Rebuild(t, Key)); ASSERT(t.indexCount = count);
  ASSERT(IX.SeekKey(t, "same")); ASSERT(t.recordNo = 0);
  ASSERT(IX.Last(t)); ASSERT(t.recordNo = count-1);
  ASSERT(DBF.Close(t)); D.Unmount(); ASSERT(D.res = D.OK);
  Out.String("DBFIndexFullTest PASS"); Out.Ln; Main.Abort
END DBFIndexFullTest.
