MODULE DBFIndexIsolationTest;
  IMPORT Main, MainDebug, Storage, Out, WatchDog, SDDrive, D := FlatDrive,
    DBF, IX := DBFIndex;
  VAR a: DBF.Table; def: ARRAY 1 OF DBF.Field;
  PROCEDURE Key(VAR t: DBF.Table; VAR key: ARRAY OF CHAR);
    VAR good: BOOLEAN;
  BEGIN good := DBF.ReadString(t, 0, key) END Key;
  PROCEDURE Other;
    VAR b: DBF.Table;
  BEGIN DBF.Init(b); ASSERT(DBF.Create(b, "plain", def)); ASSERT(b.beforeWrite = NIL);
    ASSERT(DBF.Blank(b)); ASSERT(DBF.WriteString(b, 0, "Other")); ASSERT(DBF.WriteRecord(b));
    ASSERT(DBF.Close(b))
  END Other;
BEGIN
  WatchDog.Disable; SDDrive.Reset(64); D.Format(64); ASSERT(D.res = D.OK);
  def[0].name := "NAME"; def[0].type := "C"; def[0].length := 12; def[0].precision := 0;
  DBF.Init(a); ASSERT(DBF.Create(a, "indexed", def));
  ASSERT(DBF.Blank(a)); ASSERT(DBF.WriteString(a, 0, "Original")); ASSERT(DBF.WriteRecord(a));
  ASSERT(IX.Create(a, Key)); Other;
  ASSERT(IX.SeekKey(a, "Original")); ASSERT(a.indexCount = 1); ASSERT(a.recordNo = 0);
  ASSERT(DBF.WriteString(a, 0, "Changed")); ASSERT(DBF.WriteRecord(a));
  ASSERT(IX.SeekKey(a, "Changed")); ASSERT(a.indexCount = 1);
  ASSERT(DBF.Close(a)); D.Unmount(); ASSERT(D.res = D.OK);
  Out.String("DBFIndexIsolationTest PASS"); Out.Ln; Main.Abort
END DBFIndexIsolationTest.
