MODULE DBFIndexTest;
  IMPORT Main, MainDebug, Storage, Out, WatchDog, SDDrive, D := FlatDrive,
    Raw := FlatDir, F := FlatFiles, DBF, IX := DBFIndex, UART;
  VAR t: DBF.Table; def: ARRAY 1 OF DBF.Field;
    key: IX.Key; text: ARRAY 110 OF CHAR; f: F.File;
    i, n: INTEGER; invalid: BOOLEAN;

  PROCEDURE Key(VAR table: DBF.Table; VAR value: ARRAY OF CHAR);
    VAR i: INTEGER;
  BEGIN
    IF invalid THEN FOR i := 0 TO LEN(value)-1 DO value[i] := "X" END
    ELSE DBF.ReadString(table, 0, value) END
  END Key;

  PROCEDURE Append(value: ARRAY OF CHAR);
  BEGIN DBF.Blank(t); ASSERT(DBF.res = DBF.OK); DBF.WriteString(t, 0, value); ASSERT(DBF.res = DBF.OK); DBF.WriteRecord(t); ASSERT(DBF.res = DBF.OK)
  END Append;

  PROCEDURE Is(value: ARRAY OF CHAR; number: INTEGER);
  BEGIN ASSERT(t.recordNo = number); DBF.ReadString(t, 0, text); ASSERT(DBF.res = DBF.OK); ASSERT(text = value)
  END Is;

BEGIN Out.Init(UART.PutCh);
  Raw.Init(f);
  WatchDog.Disable; SDDrive.Reset(512); D.Format(512); ASSERT(D.res = D.OK); invalid := FALSE;
  def[0].name := "KEY"; def[0].type := "C"; def[0].length := 100; def[0].precision := 0;
  DBF.Init(t); DBF.Create(t, "index", def); ASSERT(DBF.res = DBF.OK);
  IX.Open(t, Key); ASSERT(IX.res # IX.OK); ASSERT(IX.res = IX.NoIndex);
  IX.Create(t, Key); ASSERT(IX.res = IX.OK); ASSERT(t.indexCount = 0);
  IX.First(t); ASSERT(IX.res # IX.OK); ASSERT(IX.res = IX.NotFound);
  Append("Zulu"); Append("Alpha"); Append("Alpha"); Append(""); Append("Beta");
  ASSERT(t.indexCount = 5);
  IX.First(t); ASSERT(IX.res = IX.OK); Is("", 3);
  IX.Next(t); ASSERT(IX.res = IX.OK); Is("Alpha", 1);
  IX.Next(t); ASSERT(IX.res = IX.OK); Is("Alpha", 2);
  IX.Next(t); ASSERT(IX.res = IX.OK); Is("Beta", 4);
  IX.Next(t); ASSERT(IX.res = IX.OK); Is("Zulu", 0);
  IX.Next(t); ASSERT(IX.res # IX.OK); ASSERT(IX.res = IX.NotFound); Is("Zulu", 0);
  IX.Previous(t); ASSERT(IX.res = IX.OK); Is("Beta", 4);
  IX.Last(t); ASSERT(IX.res = IX.OK); Is("Zulu", 0);
  IX.SeekKey(t, "Alpha"); ASSERT(IX.res = IX.OK); Is("Alpha", 1);
  IX.SeekKey(t, "A"); ASSERT(IX.res # IX.OK); ASSERT(IX.res = IX.NotFound);
  ASSERT(DBF.res = DBF.OK);
  IX.SeekKey(t, "ZZZZ"); ASSERT(IX.res # IX.OK); ASSERT(IX.res = IX.NotFound);
  DBF.ReadRecord(t, 0); ASSERT(DBF.res = DBF.OK); DBF.WriteString(t, 0, "Aardvark"); ASSERT(DBF.res = DBF.OK);
  DBF.WriteRecord(t); ASSERT(DBF.res = DBF.OK); IX.SeekKey(t, "Aardvark"); ASSERT(IX.res = IX.OK); Is("Aardvark", 0);
  DBF.SetDeleted(t, TRUE); ASSERT(DBF.res = DBF.OK); DBF.WriteRecord(t); ASSERT(DBF.res = DBF.OK); ASSERT(t.indexCount = 4);
  IX.SeekKey(t, "Aardvark"); ASSERT(IX.res # IX.OK); ASSERT(IX.res = IX.NotFound);
  DBF.ReadRecord(t, 0); ASSERT(DBF.res = DBF.OK); DBF.SetDeleted(t, FALSE); ASSERT(DBF.res = DBF.OK); DBF.WriteRecord(t); ASSERT(DBF.res = DBF.OK);
  ASSERT(t.indexCount = 5); IX.SeekKey(t, "Aardvark"); ASSERT(IX.res = IX.OK);
  FOR i := 0 TO 99 DO key[i] := "z" END; key[100] := 0X;
  Append(key); IX.SeekKey(t, key); ASSERT(IX.res = IX.OK); Is(key, 5);
  FOR i := 0 TO 100 DO text[i] := "z" END; text[101] := 0X;
  IX.SeekKey(t, text); ASSERT(IX.res # IX.OK); ASSERT(IX.res = IX.BadArgument);
  invalid := TRUE; DBF.WriteString(t, 0, "not saved"); ASSERT(DBF.res = DBF.OK);
  DBF.WriteRecord(t); ASSERT(DBF.res # DBF.OK); ASSERT(DBF.res = DBF.Overflow);
  invalid := FALSE; DBF.ReadRecord(t, 5); ASSERT(DBF.res = DBF.OK); Is(key, 5);
  DBF.Close(t); ASSERT(DBF.res = DBF.OK); D.Unmount(); ASSERT(D.res = D.OK); D.Mount(); ASSERT(D.res = D.OK);
  DBF.Open(t, "index"); ASSERT(DBF.res = DBF.OK); IX.Open(t, Key); ASSERT(IX.res = IX.OK);
  ASSERT(t.indexCount = 6); IX.SeekKey(t, "Alpha"); ASSERT(IX.res = IX.OK); Is("Alpha", 1);
  IX.Close(t); ASSERT(IX.res = IX.OK);
  (*An unsaved record survives a rebuild, and is not indexed.*)
  DBF.ReadRecord(t, 1); ASSERT(DBF.res = DBF.OK); DBF.WriteString(t, 0, "unsaved"); ASSERT(DBF.res = DBF.OK);
  IX.Rebuild(t, Key); ASSERT(IX.res = IX.OK); Is("unsaved", 1);
  IX.SeekKey(t, "unsaved"); ASSERT(IX.res # IX.OK); ASSERT(IX.res = IX.NotFound);
  IX.SeekKey(t, "Alpha"); ASSERT(IX.res = IX.OK); Is("Alpha", 1);
  IX.Create(t, Key); ASSERT(IX.res # IX.OK); ASSERT(IX.res = IX.BadArgument);
  IX.SeekKey(t, "Alpha"); ASSERT(IX.res = IX.OK);
  (*Updates without an attached callback invalidate the persistent sidecar.*)
  IX.Close(t); ASSERT(IX.res = IX.OK); DBF.ReadRecord(t, 4); ASSERT(DBF.res = DBF.OK);
  DBF.WriteString(t, 0, "Changed"); ASSERT(DBF.res = DBF.OK); DBF.WriteRecord(t); ASSERT(DBF.res = DBF.OK);
  IX.Open(t, Key); ASSERT(IX.res # IX.OK); ASSERT(IX.res = IX.StaleIndex);
  IX.Rebuild(t, Key); ASSERT(IX.res = IX.OK); IX.SeekKey(t, "Changed"); ASSERT(IX.res = IX.OK); Is("Changed", 4);
  (*Larger rebuild, shifts crossing sector boundaries, and duplicate order.*)
  FOR i := 0 TO 39 DO Append("Many") END;
  IX.SeekKey(t, "Many"); ASSERT(IX.res = IX.OK); ASSERT(t.recordNo = 6);
  FOR i := 7 TO 45 DO IX.Next(t); ASSERT(IX.res = IX.OK); ASSERT(t.recordNo = i) END;
  DBF.ReadRecord(t, 10); ASSERT(DBF.res = DBF.OK); DBF.SetDeleted(t, TRUE); ASSERT(DBF.res = DBF.OK); DBF.WriteRecord(t); ASSERT(DBF.res = DBF.OK);
  DBF.ReadRecord(t, 20); ASSERT(DBF.res = DBF.OK); DBF.SetDeleted(t, TRUE); ASSERT(DBF.res = DBF.OK); DBF.WriteRecord(t); ASSERT(DBF.res = DBF.OK);
  ASSERT(t.indexCount = 44); IX.Rebuild(t, Key); ASSERT(IX.res = IX.OK); ASSERT(t.indexCount = 44);
  IX.SeekKey(t, "Many"); ASSERT(IX.res = IX.OK);
  FOR i := 7 TO 45 DO
    IF (i # 10) & (i # 20) THEN IX.Next(t); ASSERT(IX.res = IX.OK); ASSERT(t.recordNo = i) END
  END;
  IX.Close(t); ASSERT(IX.res = IX.OK);
  (*Invalid dirty flag, malformed key, and out-of-range record pointer.*)
  Raw.Open(f, "index.IDX"); ASSERT(f.open); Raw.Seek(f, 4); ASSERT(D.res = D.OK); ASSERT(F.WriteByte(f, 1)); Raw.Close(f);
  IX.Open(t, Key); ASSERT(IX.res # IX.OK); ASSERT(IX.res = IX.StaleIndex);
  IX.Rebuild(t, Key); ASSERT(IX.res = IX.OK); IX.Close(t); ASSERT(IX.res = IX.OK);
  Raw.Open(f, "index.IDX"); Raw.Seek(f, 32); ASSERT(D.res = D.OK);
  FOR i := 0 TO 100 DO ASSERT(F.WriteByte(f, 88)) END; Raw.Close(f);
  IX.Open(t, Key); ASSERT(IX.res # IX.OK); ASSERT(IX.res = IX.Corrupt);
  IX.Rebuild(t, Key); ASSERT(IX.res = IX.OK); IX.Close(t); ASSERT(IX.res = IX.OK);
  Raw.Open(f, "index.IDX"); Raw.Seek(f, 32+104); ASSERT(D.res = D.OK); ASSERT(F.WriteInt(f, 999)); Raw.Close(f);
  IX.Open(t, Key); ASSERT(IX.res # IX.OK); ASSERT(IX.res = IX.Corrupt);
  IX.Rebuild(t, Key); ASSERT(IX.res = IX.OK); IX.Drop(t); ASSERT(IX.res = IX.OK);
  IX.First(t); ASSERT(IX.res # IX.OK); ASSERT(IX.res = IX.NoIndex);
  DBF.Close(t); ASSERT(DBF.res = DBF.OK); D.Unmount(); ASSERT(D.res = D.OK);
  Out.String("DBFIndexTest PASS"); Out.Ln; Main.Abort
END DBFIndexTest.
