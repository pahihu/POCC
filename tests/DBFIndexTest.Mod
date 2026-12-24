MODULE DBFIndexTest;
  IMPORT Main, MainDebug, Storage, Out, WatchDog, SDDrive, D := FlatDrive,
    F := FlatFiles, DBF, IX := DBFIndex;
  VAR t: DBF.Table; def: ARRAY 1 OF DBF.Field;
    key: IX.Key; text: ARRAY 110 OF CHAR; f: F.File;
    i, n: INTEGER; invalid: BOOLEAN;

  PROCEDURE Key(VAR table: DBF.Table; VAR value: ARRAY OF CHAR);
    VAR good: BOOLEAN; i: INTEGER;
  BEGIN
    IF invalid THEN FOR i := 0 TO LEN(value)-1 DO value[i] := "X" END
    ELSE good := DBF.ReadString(table, 0, value) END
  END Key;

  PROCEDURE FailedKey(VAR table: DBF.Table; VAR value: ARRAY OF CHAR);
    VAR small: ARRAY 1 OF CHAR; good: BOOLEAN;
  BEGIN good := DBF.ReadString(table, 0, small) END FailedKey;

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
  ASSERT(~IX.OpenIndex(t, Key)); ASSERT(IX.res = IX.NoIndex);
  ASSERT(IX.CreateIndex(t, Key)); ASSERT(t.indexCount = 0);
  ASSERT(~IX.First(t)); ASSERT(IX.res = IX.NotFound);
  Append("Zulu"); Append("Alpha"); Append("Alpha"); Append(""); Append("Beta");
  ASSERT(t.indexCount = 5);
  ASSERT(IX.First(t)); Is("", 3);
  ASSERT(IX.Next(t)); Is("Alpha", 1);
  ASSERT(IX.Next(t)); Is("Alpha", 2);
  ASSERT(IX.Next(t)); Is("Beta", 4);
  ASSERT(IX.Next(t)); Is("Zulu", 0);
  ASSERT(~IX.Next(t)); ASSERT(IX.res = IX.NotFound); Is("Zulu", 0);
  ASSERT(IX.Previous(t)); Is("Beta", 4);
  ASSERT(IX.Last(t)); Is("Zulu", 0);
  ASSERT(IX.SeekKey(t, "Alpha")); Is("Alpha", 1);
  ASSERT(~IX.SeekKey(t, "A")); ASSERT(IX.res = IX.NotFound);
  ASSERT(DBF.res = DBF.OK);
  ASSERT(~IX.SeekKey(t, "ZZZZ")); ASSERT(IX.res = IX.NotFound);
  ASSERT(DBF.ReadRecord(t, 0)); ASSERT(DBF.WriteString(t, 0, "Aardvark"));
  ASSERT(DBF.WriteRecord(t)); ASSERT(IX.SeekKey(t, "Aardvark")); Is("Aardvark", 0);
  ASSERT(DBF.SetDeleted(t, TRUE)); ASSERT(DBF.WriteRecord(t)); ASSERT(t.indexCount = 4);
  ASSERT(~IX.SeekKey(t, "Aardvark")); ASSERT(IX.res = IX.NotFound);
  ASSERT(DBF.ReadRecord(t, 0)); ASSERT(DBF.SetDeleted(t, FALSE)); ASSERT(DBF.WriteRecord(t));
  ASSERT(t.indexCount = 5); ASSERT(IX.SeekKey(t, "Aardvark"));
  FOR i := 0 TO 99 DO key[i] := "z" END; key[100] := 0X;
  Append(key); ASSERT(IX.SeekKey(t, key)); Is(key, 5);
  FOR i := 0 TO 100 DO text[i] := "z" END; text[101] := 0X;
  ASSERT(~IX.SeekKey(t, text)); ASSERT(IX.res = IX.BadArgument);
  invalid := TRUE; ASSERT(DBF.WriteString(t, 0, "not saved"));
  ASSERT(~DBF.WriteRecord(t)); ASSERT(DBF.res = DBF.Overflow);
  invalid := FALSE; ASSERT(DBF.ReadRecord(t, 5)); Is(key, 5);
  ASSERT(DBF.Close(t)); ASSERT(D.Unmount()); ASSERT(D.Mount());
  ASSERT(DBF.Open(t, "index")); ASSERT(IX.OpenIndex(t, Key));
  ASSERT(t.indexCount = 6); ASSERT(IX.SeekKey(t, "Alpha")); Is("Alpha", 1);
  ASSERT(IX.CloseIndex(t));
  (*An unsaved record survives a rebuild, and is not indexed.*)
  ASSERT(DBF.ReadRecord(t, 1)); ASSERT(DBF.WriteString(t, 0, "unsaved"));
  ASSERT(IX.RebuildIndex(t, Key)); Is("unsaved", 1);
  ASSERT(~IX.SeekKey(t, "unsaved")); ASSERT(IX.res = IX.NotFound);
  ASSERT(IX.SeekKey(t, "Alpha")); Is("Alpha", 1);
  ASSERT(~IX.CreateIndex(t, Key)); ASSERT(IX.res = IX.BadArgument);
  ASSERT(IX.SeekKey(t, "Alpha"));
  (*Updates without an attached callback invalidate the persistent sidecar.*)
  ASSERT(IX.CloseIndex(t)); ASSERT(DBF.ReadRecord(t, 4));
  ASSERT(DBF.WriteString(t, 0, "Changed")); ASSERT(DBF.WriteRecord(t));
  ASSERT(~IX.OpenIndex(t, Key)); ASSERT(IX.res = IX.StaleIndex);
  ASSERT(IX.RebuildIndex(t, Key)); ASSERT(IX.SeekKey(t, "Changed")); Is("Changed", 4);
  (*Larger rebuild, shifts crossing sector boundaries, and duplicate order.*)
  FOR i := 0 TO 39 DO Append("Many") END;
  ASSERT(IX.SeekKey(t, "Many")); ASSERT(t.recordNo = 6);
  FOR i := 7 TO 45 DO ASSERT(IX.Next(t)); ASSERT(t.recordNo = i) END;
  ASSERT(DBF.ReadRecord(t, 10)); ASSERT(DBF.SetDeleted(t, TRUE)); ASSERT(DBF.WriteRecord(t));
  ASSERT(DBF.ReadRecord(t, 20)); ASSERT(DBF.SetDeleted(t, TRUE)); ASSERT(DBF.WriteRecord(t));
  ASSERT(t.indexCount = 44); ASSERT(IX.RebuildIndex(t, Key)); ASSERT(t.indexCount = 44);
  ASSERT(IX.SeekKey(t, "Many"));
  FOR i := 7 TO 45 DO
    IF (i # 10) & (i # 20) THEN ASSERT(IX.Next(t)); ASSERT(t.recordNo = i) END
  END;
  ASSERT(IX.CloseIndex(t));
  (*Invalid dirty flag, malformed key, and out-of-range record pointer.*)
  f := F.Open("index.IDX"); ASSERT(f # NIL); ASSERT(F.Seek(f, 4)); ASSERT(F.WriteByte(f, 1)); F.Close(f);
  ASSERT(~IX.OpenIndex(t, Key)); ASSERT(IX.res = IX.StaleIndex);
  ASSERT(IX.RebuildIndex(t, Key)); ASSERT(IX.CloseIndex(t));
  f := F.Open("index.IDX"); ASSERT(F.Seek(f, 32));
  FOR i := 0 TO 100 DO ASSERT(F.WriteByte(f, 88)) END; F.Close(f);
  ASSERT(~IX.OpenIndex(t, Key)); ASSERT(IX.res = IX.Corrupt);
  ASSERT(IX.RebuildIndex(t, Key)); ASSERT(IX.CloseIndex(t));
  f := F.Open("index.IDX"); ASSERT(F.Seek(f, 32+104)); ASSERT(F.WriteInt(f, 999)); F.Close(f);
  ASSERT(~IX.OpenIndex(t, Key)); ASSERT(IX.res = IX.Corrupt);
  (*Reader errors cross the callback bridge; rebuilding preserves the buffer.*)
  ASSERT(DBF.ReadRecord(t, 4)); Is("Changed", 4);
  ASSERT(~IX.RebuildIndex(t, FailedKey)); ASSERT(IX.res = IX.BufferSmall);
  Is("Changed", 4); ASSERT(~IX.First(t)); ASSERT(IX.res = IX.StaleIndex);
  ASSERT(IX.RebuildIndex(t, UpperKey)); ASSERT(IX.SeekKey(t, "MANY"));
  ASSERT(t.recordNo = 6); ASSERT(~IX.SeekKey(t, "Many")); ASSERT(IX.res = IX.NotFound);
  ASSERT(IX.CloseIndex(t)); ASSERT(IX.OpenIndex(t, UpperKey));
  ASSERT(IX.SeekKey(t, "MANY")); ASSERT(t.recordNo = 6); ASSERT(IX.DropIndex(t));
  ASSERT(~IX.First(t)); ASSERT(IX.res = IX.NoIndex);
  ASSERT(DBF.Close(t)); ASSERT(D.Unmount());
  Out.String("DBFIndexTest PASS"); Out.Ln
END DBFIndexTest.
