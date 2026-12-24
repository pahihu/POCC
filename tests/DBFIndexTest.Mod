MODULE DBFIndexTest;
  IMPORT Main, MainDebug, Storage, Out, WatchDog, SDDrive, D := FlatDrive,
    F := FlatFiles, DBF;
  VAR t: DBF.Table; def: ARRAY 1 OF DBF.Field;
    key: DBF.Key; text: ARRAY 110 OF CHAR; f: F.File;
    i, n: INTEGER; invalid: BOOLEAN;

  PROCEDURE Key(VAR table: DBF.Table; VAR value: ARRAY OF CHAR);
    VAR good: BOOLEAN; i: INTEGER;
  BEGIN
    IF invalid THEN FOR i := 0 TO LEN(value)-1 DO value[i] := "X" END
    ELSE good := DBF.ReadString(table, 0, value) END
  END Key;

  PROCEDURE UpperKey(VAR table: DBF.Table; VAR value: ARRAY OF CHAR);
    VAR good: BOOLEAN; i: INTEGER;
  BEGIN good := DBF.ReadString(table, 0, value);
    IF good THEN i := 0;
      WHILE value[i] # 0X DO
        IF (value[i] >= "a") & (value[i] <= "z") THEN value[i] := CHR(ORD(value[i])-32) END;
        INC(i)
      END
    END
  END UpperKey;

  PROCEDURE Append(value: ARRAY OF CHAR);
  BEGIN ASSERT(DBF.Blank(t)); ASSERT(DBF.WriteString(t, 0, value)); ASSERT(DBF.WriteRecord(t))
  END Append;

  PROCEDURE Is(value: ARRAY OF CHAR; number: INTEGER);
  BEGIN ASSERT(t.recordNo = number); ASSERT(DBF.ReadString(t, 0, text)); ASSERT(text = value)
  END Is;

BEGIN
  WatchDog.Disable; SDDrive.Reset(512); ASSERT(D.Format(512)); invalid := FALSE;
  def[0].name := "KEY"; def[0].type := "C"; def[0].length := 100; def[0].precision := 0;
  DBF.Init(t); ASSERT(DBF.Create(t, "index", def));
  ASSERT(~DBF.OpenIndex(t, Key)); ASSERT(DBF.res = DBF.NoIndex);
  ASSERT(DBF.CreateIndex(t, Key)); ASSERT(t.indexCount = 0);
  ASSERT(~DBF.First(t)); ASSERT(DBF.res = DBF.NotFound);
  Append("Zulu"); Append("Alpha"); Append("Alpha"); Append(""); Append("Beta");
  ASSERT(t.indexCount = 5);
  ASSERT(DBF.First(t)); Is("", 3);
  ASSERT(DBF.Next(t)); Is("Alpha", 1);
  ASSERT(DBF.Next(t)); Is("Alpha", 2);
  ASSERT(DBF.Next(t)); Is("Beta", 4);
  ASSERT(DBF.Next(t)); Is("Zulu", 0);
  ASSERT(~DBF.Next(t)); ASSERT(DBF.res = DBF.NotFound); Is("Zulu", 0);
  ASSERT(DBF.Previous(t)); Is("Beta", 4);
  ASSERT(DBF.Last(t)); Is("Zulu", 0);
  ASSERT(DBF.SeekKey(t, "Alpha")); Is("Alpha", 1);
  ASSERT(~DBF.SeekKey(t, "A")); ASSERT(DBF.res = DBF.NotFound);
  ASSERT(~DBF.SeekKey(t, "ZZZZ")); ASSERT(DBF.res = DBF.NotFound);
  ASSERT(DBF.ReadRecord(t, 0)); ASSERT(DBF.WriteString(t, 0, "Aardvark"));
  ASSERT(DBF.WriteRecord(t)); ASSERT(DBF.SeekKey(t, "Aardvark")); Is("Aardvark", 0);
  ASSERT(DBF.SetDeleted(t, TRUE)); ASSERT(DBF.WriteRecord(t)); ASSERT(t.indexCount = 4);
  ASSERT(~DBF.SeekKey(t, "Aardvark")); ASSERT(DBF.res = DBF.NotFound);
  ASSERT(DBF.ReadRecord(t, 0)); ASSERT(DBF.SetDeleted(t, FALSE)); ASSERT(DBF.WriteRecord(t));
  ASSERT(t.indexCount = 5); ASSERT(DBF.SeekKey(t, "Aardvark"));
  FOR i := 0 TO 99 DO key[i] := "z" END; key[100] := 0X;
  Append(key); ASSERT(DBF.SeekKey(t, key)); Is(key, 5);
  FOR i := 0 TO 100 DO text[i] := "z" END; text[101] := 0X;
  ASSERT(~DBF.SeekKey(t, text)); ASSERT(DBF.res = DBF.BadArgument);
  invalid := TRUE; ASSERT(DBF.WriteString(t, 0, "not saved"));
  ASSERT(~DBF.WriteRecord(t)); ASSERT(DBF.res = DBF.Overflow);
  invalid := FALSE; ASSERT(DBF.ReadRecord(t, 5)); Is(key, 5);
  ASSERT(DBF.Close(t)); ASSERT(D.Unmount()); ASSERT(D.Mount());
  ASSERT(DBF.Open(t, "index")); ASSERT(DBF.OpenIndex(t, Key));
  ASSERT(t.indexCount = 6); ASSERT(DBF.SeekKey(t, "Alpha")); Is("Alpha", 1);
  ASSERT(DBF.CloseIndex(t));
  (*An unsaved record survives a rebuild, and is not indexed.*)
  ASSERT(DBF.ReadRecord(t, 1)); ASSERT(DBF.WriteString(t, 0, "unsaved"));
  ASSERT(DBF.RebuildIndex(t, Key)); Is("unsaved", 1);
  ASSERT(~DBF.SeekKey(t, "unsaved")); ASSERT(DBF.res = DBF.NotFound);
  ASSERT(DBF.SeekKey(t, "Alpha")); Is("Alpha", 1);
  ASSERT(~DBF.CreateIndex(t, Key)); ASSERT(DBF.res = DBF.BadArgument);
  ASSERT(DBF.SeekKey(t, "Alpha"));
  (*Updates without an attached callback invalidate the persistent sidecar.*)
  ASSERT(DBF.CloseIndex(t)); ASSERT(DBF.ReadRecord(t, 4));
  ASSERT(DBF.WriteString(t, 0, "Changed")); ASSERT(DBF.WriteRecord(t));
  ASSERT(~DBF.OpenIndex(t, Key)); ASSERT(DBF.res = DBF.StaleIndex);
  ASSERT(DBF.RebuildIndex(t, Key)); ASSERT(DBF.SeekKey(t, "Changed")); Is("Changed", 4);
  (*Larger rebuild, shifts crossing sector boundaries, and duplicate order.*)
  FOR i := 0 TO 39 DO Append("Many") END;
  ASSERT(DBF.SeekKey(t, "Many")); ASSERT(t.recordNo = 6);
  FOR i := 7 TO 45 DO ASSERT(DBF.Next(t)); ASSERT(t.recordNo = i) END;
  ASSERT(DBF.ReadRecord(t, 10)); ASSERT(DBF.SetDeleted(t, TRUE)); ASSERT(DBF.WriteRecord(t));
  ASSERT(DBF.ReadRecord(t, 20)); ASSERT(DBF.SetDeleted(t, TRUE)); ASSERT(DBF.WriteRecord(t));
  ASSERT(t.indexCount = 44); ASSERT(DBF.RebuildIndex(t, Key)); ASSERT(t.indexCount = 44);
  ASSERT(DBF.SeekKey(t, "Many"));
  FOR i := 7 TO 45 DO
    IF (i # 10) & (i # 20) THEN ASSERT(DBF.Next(t)); ASSERT(t.recordNo = i) END
  END;
  ASSERT(DBF.CloseIndex(t));
  (*Invalid dirty flag, malformed key, and out-of-range record pointer.*)
  f := F.Open("index.IDX"); ASSERT(f # NIL); ASSERT(F.Seek(f, 4)); ASSERT(F.WriteByte(f, 1)); F.Close(f);
  ASSERT(~DBF.OpenIndex(t, Key)); ASSERT(DBF.res = DBF.StaleIndex);
  ASSERT(DBF.RebuildIndex(t, Key)); ASSERT(DBF.CloseIndex(t));
  f := F.Open("index.IDX"); ASSERT(F.Seek(f, 32));
  FOR i := 0 TO 100 DO ASSERT(F.WriteByte(f, 88)) END; F.Close(f);
  ASSERT(~DBF.OpenIndex(t, Key)); ASSERT(DBF.res = DBF.Corrupt);
  ASSERT(DBF.RebuildIndex(t, Key)); ASSERT(DBF.CloseIndex(t));
  f := F.Open("index.IDX"); ASSERT(F.Seek(f, 32+104)); ASSERT(F.WriteInt(f, 999)); F.Close(f);
  ASSERT(~DBF.OpenIndex(t, Key)); ASSERT(DBF.res = DBF.Corrupt);
  ASSERT(DBF.RebuildIndex(t, UpperKey)); ASSERT(DBF.SeekKey(t, "MANY"));
  ASSERT(t.recordNo = 6); ASSERT(~DBF.SeekKey(t, "Many")); ASSERT(DBF.res = DBF.NotFound);
  ASSERT(DBF.CloseIndex(t)); ASSERT(DBF.OpenIndex(t, UpperKey));
  ASSERT(DBF.SeekKey(t, "MANY")); ASSERT(t.recordNo = 6); ASSERT(DBF.DropIndex(t));
  ASSERT(~DBF.First(t)); ASSERT(DBF.res = DBF.NoIndex);
  ASSERT(DBF.Close(t)); ASSERT(D.Unmount());
  Out.String("DBFIndexTest PASS"); Out.Ln
END DBFIndexTest.
