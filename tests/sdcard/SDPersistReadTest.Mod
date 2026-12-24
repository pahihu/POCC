MODULE SDPersistReadTest;
  IMPORT Main, MainDebug, Storage, Out, WatchDog, SDCard, D := FlatDrive, F := FlatFiles;
  VAR f: F.File; data: ARRAY 1024 OF BYTE; name: ARRAY 4 OF CHAR; i, j, n, value, modified: INTEGER;
BEGIN
  WatchDog.Disable; SDCard.Init(); SDCard.SetVerify(TRUE);
  ASSERT(D.Mount(8)); ASSERT(D.Capacity() = 8192);
  f := F.Open("persistent"); ASSERT(f # NIL);
  ASSERT((f.size = 260 * 1024 + 17) & (f.modified >= 123456));
  modified := f.modified;
  FOR j := 0 TO 259 DO
    n := F.Read(f, data, 1024); ASSERT(n = 1024);
    FOR i := 0 TO 1023 DO
      IF (j * 1024 + i < 1023) OR (j * 1024 + i > 1026) THEN
        ASSERT(data[i] = (j * 17 + i) MOD 251)
      END
    END
  END;
  n := F.Read(f, data, 1024); ASSERT((n = 17) & (D.res = D.EndOfFile));
  FOR i := 0 TO 16 DO ASSERT(data[i] = 200 + i) END;
  ASSERT(F.Seek(f, 1023)); ASSERT(F.ReadInt(f, value)); ASSERT(value = -1234567);
  ASSERT(f.modified = modified); F.Close(f);
  FOR j := 0 TO 39 DO
    name[0] := "f"; name[1] := CHR(ORD("0") + j DIV 10);
    name[2] := CHR(ORD("0") + j MOD 10); name[3] := 0X;
    f := F.Open(name); ASSERT(f # NIL); ASSERT(F.ReadInt(f, value));
    ASSERT(value = j * 12345); F.Close(f)
  END;
  ASSERT(F.Delete("persistent")); ASSERT(D.Unmount()); ASSERT(D.Mount(1));
  f := F.Open("persistent"); ASSERT((f = NIL) & (D.res = D.NotFound));
  f := F.Create("reused"); ASSERT(f # NIL);
  FOR j := 0 TO 259 DO
    n := F.Write(f, data, 1024); ASSERT(n = 1024)
  END;
  F.Close(f); ASSERT(D.Unmount());
  Out.String("SDPersistReadTest PASS"); Out.Ln; Main.Abort
END SDPersistReadTest.
