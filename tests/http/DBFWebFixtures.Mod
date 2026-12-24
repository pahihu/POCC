MODULE DBFWebFixtures;
  IMPORT Main, MainDebug, Out, UART, WatchDog, SDDrive, D := FlatDrive, F := FlatDir, DBF, DBFText;

  VAR table: DBF.Table; def: ARRAY 5 OF DBF.Field; cat: ARRAY 1 OF DBF.Field;
    source, target: F.File; data: ARRAY 256 OF BYTE;

  PROCEDURE Field(i: INTEGER; name: ARRAY OF CHAR; kind: CHAR; size, scale: INTEGER);
  BEGIN
    def[i].name := name; def[i].type := kind;
    def[i].length := size; def[i].precision := scale
  END Field;

  PROCEDURE Catalog(name: ARRAY OF CHAR; deleted: BOOLEAN);
  BEGIN
    DBF.Blank(table); DBF.WriteString(table, 0, name); ASSERT(DBF.res = DBF.OK);
    DBF.SetDeleted(table, deleted); DBF.WriteRecord(table); ASSERT(DBF.res = DBF.OK)
  END Catalog;

  PROCEDURE CopyCatalog;
    VAR n: INTEGER;
  BEGIN
    F.OpenExact(source, "pub.tables.DBF"); ASSERT(source.open);
    F.Init(target); F.Create(target, "pub.tables.dbf"); ASSERT(target.open);
    WHILE source.pos < source.size DO
      n := source.size - source.pos;
      IF n > LEN(data) THEN n := LEN(data) END;
      ASSERT(F.Read(source, data, n) = n); ASSERT(F.Write(target, data, n) = n)
    END;
    F.Close(source); F.Close(target)
  END CopyCatalog;

BEGIN
  Out.Init(UART.PutCh); WatchDog.Disable; SDDrive.Init;
  D.Format(128); ASSERT(D.res = D.OK); DBF.Init(table);
  cat[0].name := "NAME"; cat[0].type := "C"; cat[0].length := F.MaxName; cat[0].precision := 0;
  DBF.Create(table, "pub.tables", cat); ASSERT(DBF.res = DBF.OK);
  Catalog("people.DBF", FALSE);
  Catalog("indexed.DBF", FALSE);
  Catalog("pub.hidden.DBF", TRUE);
  Catalog("pub.tables.dbf", FALSE);
  DBF.Close(table); CopyCatalog;

  Field(0, "NAME", "C", 25, 0); Field(1, "AMOUNT", "N", 20, 4);
  Field(2, "BORN", "D", 8, 0); Field(3, "ACTIVE", "L", 1, 0); Field(4, "NOTES", "M", 10, 0);
  DBF.Create(table, "people", def); ASSERT(DBF.res = DBF.OK);
  DBF.Blank(table); DBFText.Write(table, 0, "<A & 'B>");
  DBFText.Write(table, 1, "1234567890123.1234");
  DBFText.Write(table, 2, "20240229"); DBFText.Write(table, 3, "T");
  DBFText.Write(table, 4, "first");
  DBF.WriteRecord(table); ASSERT(DBF.res = DBF.OK); DBF.Close(table);
  DBF.Create(table, "indexed", cat); ASSERT(DBF.res = DBF.OK); DBF.Close(table);
  DBF.Create(table, "pub.hidden", cat); ASSERT(DBF.res = DBF.OK); DBF.Close(table);
  F.Init(target); F.Create(target, "indexed.IDX"); ASSERT(target.open); F.Close(target);
  F.Create(target, "pub.index.html"); ASSERT(target.open);
  data[0] := 79; data[1] := 75; ASSERT(F.Write(target, data, 2) = 2); F.Close(target);
  D.Unmount; ASSERT(D.res = D.OK);
  Out.String("DBFWebFixtures PASS"); Out.Ln; Main.Abort
END DBFWebFixtures.
