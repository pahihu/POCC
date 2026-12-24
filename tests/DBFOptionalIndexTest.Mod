MODULE DBFOptionalIndexTest;
  IMPORT Main, MainDebug, Storage, Out, WatchDog, SDDrive, D := FlatDrive,
    Raw := FlatDir, F := FlatFiles, DBF, IX := DBFIndex, UART;
  VAR a: DBF.Table; def: ARRAY 1 OF DBF.Field; f: F.File;
    flag: BYTE; text: ARRAY 20 OF CHAR;
  PROCEDURE Key(VAR t: DBF.Table; VAR key: ARRAY OF CHAR);
  BEGIN DBF.ReadString(t, 0, key) END Key;
  PROCEDURE FailedKey(VAR table: DBF.Table; VAR value: ARRAY OF CHAR);
    VAR small: ARRAY 1 OF CHAR;
  BEGIN DBF.ReadString(table, 0, small) END FailedKey;

  PROCEDURE UpperKey(VAR table: DBF.Table; VAR value: ARRAY OF CHAR);
    VAR i: INTEGER;
  BEGIN DBF.ReadString(table, 0, value);
    IF (DBF.res = DBF.OK) THEN i := 0;
      WHILE value[i] # 0X DO
        IF (value[i] >= "a") & (value[i] <= "z") THEN value[i] := CHR(ORD(value[i])-32) END;
        INC(i)
      END
    END
  END UpperKey;


BEGIN Out.Init(UART.PutCh);
  Raw.Init(f);
  WatchDog.Disable; SDDrive.Reset(64); D.Format(64); ASSERT(D.res = D.OK);
  DBF.Init(a);
  def[0].name := "NAME"; def[0].type := "C"; def[0].length := 12; def[0].precision := 0;
  DBF.Create(a, "optional", def); ASSERT(DBF.res = DBF.OK); ASSERT(a.beforeWrite = NIL);
  IX.Last(a); ASSERT(IX.res # IX.OK); ASSERT(IX.res = IX.NoIndex);
  IX.Next(a); ASSERT(IX.res # IX.OK); ASSERT(IX.res = IX.NoIndex);
  IX.Previous(a); ASSERT(IX.res # IX.OK); ASSERT(IX.res = IX.NoIndex);
  DBF.Blank(a); ASSERT(DBF.res = DBF.OK); DBF.WriteString(a, 0, "Original"); ASSERT(DBF.res = DBF.OK); DBF.WriteRecord(a); ASSERT(DBF.res = DBF.OK);
  IX.Create(a, Key); ASSERT(IX.res = IX.OK); ASSERT(a.beforeWrite # NIL); ASSERT(a.onClose # NIL);
  IX.SeekKey(a, "Original"); ASSERT(IX.res = IX.OK); ASSERT(a.indexCount = 1);
  DBF.Close(a); ASSERT(DBF.res = DBF.OK); ASSERT(a.beforeWrite = NIL); ASSERT(a.onClose = NIL);
  (*Reopening DBF alone installs no hooks, even though DBFIndex is imported.*)
  DBF.Open(a, "optional"); ASSERT(DBF.res = DBF.OK); ASSERT(a.beforeWrite = NIL);
  DBF.ReadRecord(a, 0); ASSERT(DBF.res = DBF.OK); DBF.WriteString(a, 0, "Changed"); ASSERT(DBF.res = DBF.OK); DBF.WriteRecord(a); ASSERT(DBF.res = DBF.OK);
  Raw.Open(f, "optional.IDX"); ASSERT(f.open);
  Raw.Seek(f, 4); ASSERT(D.res = D.OK); ASSERT(F.ReadByte(f, flag)); ASSERT(flag = 0); Raw.Close(f);
  DBF.WriteString(a, 0, "unsaved"); ASSERT(DBF.res = DBF.OK);
  IX.Open(a, Key); ASSERT(IX.res # IX.OK); ASSERT(IX.res = IX.StaleIndex);
  ASSERT(a.beforeWrite = NIL); ASSERT(a.onClose = NIL);
  DBF.ReadString(a, 0, text); ASSERT(DBF.res = DBF.OK); ASSERT(text = "unsaved"); ASSERT(a.recordNo = 0);
  IX.Rebuild(a, Key); ASSERT(IX.res = IX.OK);
  DBF.ReadString(a, 0, text); ASSERT(DBF.res = DBF.OK); ASSERT(text = "unsaved");
  IX.SeekKey(a, "Changed"); ASSERT(IX.res = IX.OK); IX.Close(a); ASSERT(IX.res = IX.OK);
  ASSERT(a.beforeWrite = NIL); ASSERT(a.afterWrite = NIL); ASSERT(a.onSelect = NIL);
  IX.Open(a, Key); ASSERT(IX.res = IX.OK); ASSERT(a.beforeWrite # NIL); ASSERT(a.afterWrite # NIL);
  DBF.WriteString(a, 0, "Hooked"); ASSERT(DBF.res = DBF.OK); DBF.WriteRecord(a); ASSERT(DBF.res = DBF.OK);
  IX.SeekKey(a, "Hooked"); ASSERT(IX.res = IX.OK); IX.Close(a); ASSERT(IX.res = IX.OK);
  IX.Open(a, Key); ASSERT(IX.res = IX.OK); IX.SeekKey(a, "Hooked"); ASSERT(IX.res = IX.OK);
  DBF.WriteString(a, 0, "unsaved"); ASSERT(DBF.res = DBF.OK);
  IX.Rebuild(a, FailedKey); ASSERT(IX.res # IX.OK); ASSERT(IX.res = IX.BufferSmall);
  DBF.ReadString(a, 0, text); ASSERT(DBF.res = DBF.OK); ASSERT(text = "unsaved");
  IX.First(a); ASSERT(IX.res # IX.OK); ASSERT(IX.res = IX.StaleIndex);
  IX.Rebuild(a, UpperKey); ASSERT(IX.res = IX.OK); IX.SeekKey(a, "HOOKED"); ASSERT(IX.res = IX.OK);
  IX.SeekKey(a, "Hooked"); ASSERT(IX.res # IX.OK); ASSERT(IX.res = IX.NotFound);
  IX.Close(a); ASSERT(IX.res = IX.OK); IX.Open(a, UpperKey); ASSERT(IX.res = IX.OK); IX.SeekKey(a, "HOOKED"); ASSERT(IX.res = IX.OK);
  DBF.Close(a); ASSERT(DBF.res = DBF.OK); D.Unmount(); ASSERT(D.res = D.OK);
  Out.String("DBFOptionalIndexTest PASS"); Out.Ln; Main.Abort
END DBFOptionalIndexTest.
