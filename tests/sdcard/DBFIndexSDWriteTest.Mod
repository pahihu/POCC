MODULE DBFIndexSDWriteTest;
  IMPORT Main, MainDebug, Storage, Out, WatchDog, SDDrive, D := FlatDrive, DBF, IX := DBFIndex;
  VAR t: DBF.Table; def: ARRAY 1 OF DBF.Field; i: INTEGER;
  PROCEDURE Key(VAR table: DBF.Table; VAR key: ARRAY OF CHAR);
    VAR good: BOOLEAN;
  BEGIN good := DBF.ReadString(table, 0, key) END Key;
BEGIN
  WatchDog.Disable; SDDrive.Init; D.Format(64); ASSERT(D.res = D.OK);
  DBF.Init(t); def[0].name := "NAME"; def[0].type := "C";
  def[0].length := 100; def[0].precision := 0;
  ASSERT(DBF.Create(t, "sdindex", def));
  ASSERT(IX.Create(t, Key));
  FOR i := 0 TO 23 DO
    ASSERT(DBF.Blank(t));
    IF i MOD 2 = 0 THEN ASSERT(DBF.WriteString(t, 0, "Zulu"))
    ELSE ASSERT(DBF.WriteString(t, 0, "Alpha")) END;
    ASSERT(DBF.WriteRecord(t))
  END;
  ASSERT(DBF.ReadRecord(t, 1)); ASSERT(DBF.SetDeleted(t, TRUE)); ASSERT(DBF.WriteRecord(t));
  ASSERT(DBF.Close(t)); D.Unmount(); ASSERT(D.res = D.OK);
  Out.String("DBFIndexSDWriteTest PASS"); Out.Ln; Main.Abort
END DBFIndexSDWriteTest.
