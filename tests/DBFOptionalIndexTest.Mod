MODULE DBFOptionalIndexTest;
  IMPORT Main, MainDebug, Storage, Out, WatchDog, SDDrive, D := FlatDrive,
    Raw := FlatDir, F := FlatFiles, DBF, IX := DBFIndex;
  VAR fileOK: BOOLEAN; a: DBF.Table; def: ARRAY 1 OF DBF.Field; f: F.File;
    flag: BYTE; text: ARRAY 20 OF CHAR;
  PROCEDURE Key(VAR t: DBF.Table; VAR key: ARRAY OF CHAR);
    VAR good: BOOLEAN;
  BEGIN good := DBF.ReadString(t, 0, key) END Key;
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


BEGIN
  Raw.Init(f);
  WatchDog.Disable; SDDrive.Reset(64); ASSERT(D.Format(64));
  DBF.Init(a);
  def[0].name := "NAME"; def[0].type := "C"; def[0].length := 12; def[0].precision := 0;
  ASSERT(DBF.Create(a, "optional", def)); ASSERT(a.beforeWrite = NIL);
  ASSERT(~IX.Last(a)); ASSERT(IX.res = IX.NoIndex);
  ASSERT(~IX.Next(a)); ASSERT(IX.res = IX.NoIndex);
  ASSERT(~IX.Previous(a)); ASSERT(IX.res = IX.NoIndex);
  ASSERT(DBF.Blank(a)); ASSERT(DBF.WriteString(a, 0, "Original")); ASSERT(DBF.WriteRecord(a));
  ASSERT(IX.CreateIndex(a, Key)); ASSERT(a.beforeWrite # NIL); ASSERT(a.onClose # NIL);
  ASSERT(IX.SeekKey(a, "Original")); ASSERT(a.indexCount = 1);
  ASSERT(DBF.Close(a)); ASSERT(a.beforeWrite = NIL); ASSERT(a.onClose = NIL);
  (*Reopening DBF alone installs no hooks, even though DBFIndex is imported.*)
  ASSERT(DBF.Open(a, "optional")); ASSERT(a.beforeWrite = NIL);
  ASSERT(DBF.ReadRecord(a, 0)); ASSERT(DBF.WriteString(a, 0, "Changed")); ASSERT(DBF.WriteRecord(a));
  fileOK := Raw.Open(f, "optional.IDX"); ASSERT(f.open);
  ASSERT(Raw.Seek(f, 4)); ASSERT(F.ReadByte(f, flag)); ASSERT(flag = 0); Raw.Close(f);
  ASSERT(DBF.WriteString(a, 0, "unsaved"));
  ASSERT(~IX.OpenIndex(a, Key)); ASSERT(IX.res = IX.StaleIndex);
  ASSERT(a.beforeWrite = NIL); ASSERT(a.onClose = NIL);
  ASSERT(DBF.ReadString(a, 0, text)); ASSERT(text = "unsaved"); ASSERT(a.recordNo = 0);
  ASSERT(IX.RebuildIndex(a, Key));
  ASSERT(DBF.ReadString(a, 0, text)); ASSERT(text = "unsaved");
  ASSERT(IX.SeekKey(a, "Changed")); ASSERT(IX.CloseIndex(a));
  ASSERT(a.beforeWrite = NIL); ASSERT(a.afterWrite = NIL); ASSERT(a.onSelect = NIL);
  ASSERT(IX.OpenIndex(a, Key)); ASSERT(a.beforeWrite # NIL); ASSERT(a.afterWrite # NIL);
  ASSERT(DBF.WriteString(a, 0, "Hooked")); ASSERT(DBF.WriteRecord(a));
  ASSERT(IX.SeekKey(a, "Hooked")); ASSERT(IX.CloseIndex(a));
  ASSERT(IX.OpenIndex(a, Key)); ASSERT(IX.SeekKey(a, "Hooked"));
  ASSERT(DBF.WriteString(a, 0, "unsaved"));
  ASSERT(~IX.RebuildIndex(a, FailedKey)); ASSERT(IX.res = IX.BufferSmall);
  ASSERT(DBF.ReadString(a, 0, text)); ASSERT(text = "unsaved");
  ASSERT(~IX.First(a)); ASSERT(IX.res = IX.StaleIndex);
  ASSERT(IX.RebuildIndex(a, UpperKey)); ASSERT(IX.SeekKey(a, "HOOKED"));
  ASSERT(~IX.SeekKey(a, "Hooked")); ASSERT(IX.res = IX.NotFound);
  ASSERT(IX.CloseIndex(a)); ASSERT(IX.OpenIndex(a, UpperKey)); ASSERT(IX.SeekKey(a, "HOOKED"));
  ASSERT(DBF.Close(a)); ASSERT(D.Unmount());
  Out.String("DBFOptionalIndexTest PASS"); Out.Ln; Main.Abort
END DBFOptionalIndexTest.
