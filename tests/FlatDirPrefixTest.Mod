MODULE FlatDirPrefixTest;
  IMPORT Main, MainDebug, Out, UART, SDDrive, D := FlatDrive, F := FlatDir, O := COberon, DBF;
  VAR
    checkDesc, otherDesc: O.TaskDesc;
    other: O.Task; stack, otherStack: ARRAY 2048 OF BYTE; done: BOOLEAN;
    table: DBF.Table; fields: ARRAY 1 OF DBF.Field;

  PROCEDURE Create(name: ARRAY OF CHAR);
    VAR f: F.File;
  BEGIN
    F.Init(f); F.Create(f, name); ASSERT(D.res = D.OK);
    F.Close(f); ASSERT(D.res = D.OK)
  END Create;

  PROCEDURE Expect(name, actual: ARRAY OF CHAR);
    VAR f: F.File;
  BEGIN
    F.Open(f, name); ASSERT((D.res = D.OK) & f.open & (f.name = actual));
    F.Close(f); ASSERT(D.res = D.OK)
  END Expect;

  PROCEDURE Other;
  BEGIN
    ASSERT(O.CurTask.prefix = ""); Expect("item", "item");
    O.SetPrefix("x"); Expect("item", "x.item"); done := TRUE; O.Stop
  END Other;

  PROCEDURE Check;
    VAR f: F.File; sector: INTEGER;
  BEGIN
    ASSERT(O.CurTask.prefix = ""); O.SetPrefix("abc");
    Expect("item", "abc.item"); Expect("fallback", "fallback");
    Expect("123456789012345", "abc.123456789012345");
    Expect("1234567890123456", "1234567890123456");
    F.Open(f, "missing"); ASSERT((D.res = D.NotFound) & ~f.open);
    F.Open(f, ""); ASSERT((D.res = D.BadName) & ~f.open);

    O.InstallLo(other, otherStack); O.Delay(0); ASSERT(done);
    Expect("item", "abc.item");
    F.OpenExact(f, "item"); ASSERT((D.res = D.OK) & f.open & (f.name = "item"));
    F.Close(f);

    DBF.Open(table, "staff"); ASSERT(DBF.res = DBF.OK);
    ASSERT(table.dbf.name = "abc.staff.DBF"); ASSERT(table.dbt.name = "abc.staff.DBT");
    DBF.Close(table); ASSERT(DBF.res = DBF.OK);
    DBF.Open(table, "shared"); ASSERT(DBF.res = DBF.OK);
    ASSERT(table.dbt.name = "shared.DBT");
    DBF.Close(table); ASSERT(DBF.res = DBF.OK);

    F.OpenExact(f, "abc.item"); ASSERT(f.open);
    sector := D.Allocate(); ASSERT(sector # 0);
    F.Update(f, 1, 0, sector); ASSERT(D.res = D.OK);
    F.Close(f); ASSERT(D.res = D.OK);
    F.Open(f, "item"); ASSERT((D.res = D.Corrupt) & ~f.open);

    O.SetPrefix(""); Expect("item", "item");
    Out.String("FlatDirPrefixTest PASS"); Out.Ln; Main.Abort
  END Check;

BEGIN
  Out.Init(UART.PutCh);
  SDDrive.Reset(32); D.Format(32); ASSERT(D.res = D.OK);
  Create("item"); Create("abc.item"); Create("x.item"); Create("fallback");
  Create("abc.123456789012345"); Create("1234567890123456");
  Expect("item", "item");
  fields[0].name := "NOTE"; fields[0].type := "M";
  fields[0].length := 10; fields[0].precision := 0;
  DBF.Init(table); DBF.Create(table, "abc.staff", fields); ASSERT(DBF.res = DBF.OK);
  DBF.Close(table); ASSERT(DBF.res = DBF.OK);
  DBF.Create(table, "shared", fields); ASSERT(DBF.res = DBF.OK);
  DBF.Close(table); ASSERT(DBF.res = DBF.OK);
  Create("abc.shared.DBT");
  other := O.NewTask(otherDesc, Other, 0, 0); done := FALSE;
  O.InstallLo(O.NewTask(checkDesc, Check, 0, 0), stack); O.Loop
END FlatDirPrefixTest.
