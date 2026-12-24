MODULE SDPersistReadTest;
  IMPORT Main, MainDebug, Storage, Out, WatchDog, SDCard, D := FlatDrive, Raw := FlatDir, F := FlatFiles, UART;
  VAR f: F.File; data: ARRAY 1024 OF BYTE; name: ARRAY 4 OF CHAR; i, j, n, value, modified: INTEGER;
BEGIN Out.Init(UART.PutCh);
  Raw.Init(f);
  WatchDog.Disable; SDCard.Init(); SDCard.SetVerify(TRUE);
  D.Mount(); ASSERT(D.res = D.OK); ASSERT(D.capacity = 8192);
  Raw.Open(f, "persistent"); ASSERT(f.open);
  ASSERT((f.size = 260 * 1024 + 17) & (f.modified >= 123456));
  modified := f.modified;
  FOR j := 0 TO 259 DO
    n := Raw.Read(f, data, 1024); ASSERT(n = 1024);
    FOR i := 0 TO 1023 DO
      IF (j * 1024 + i < 1023) OR (j * 1024 + i > 1026) THEN
        ASSERT(data[i] = (j * 17 + i) MOD 251)
      END
    END
  END;
  n := Raw.Read(f, data, 1024); ASSERT((n = 17) & (D.res = D.EndOfFile));
  FOR i := 0 TO 16 DO ASSERT(data[i] = 200 + i) END;
  Raw.Seek(f, 1023); ASSERT(D.res = D.OK); ASSERT(F.ReadInt(f, value)); ASSERT(value = -1234567);
  ASSERT(f.modified = modified); Raw.Close(f);
  FOR j := 0 TO 39 DO
    name[0] := "f"; name[1] := CHR(ORD("0") + j DIV 10);
    name[2] := CHR(ORD("0") + j MOD 10); name[3] := 0X;
    Raw.Open(f, name); ASSERT(f.open); ASSERT(F.ReadInt(f, value));
    ASSERT(value = j * 12345); Raw.Close(f)
  END;
  Raw.Delete("persistent"); ASSERT(D.res = D.OK); D.Unmount(); ASSERT(D.res = D.OK); D.Mount(); ASSERT(D.res = D.OK);
  Raw.Open(f, "persistent"); ASSERT((~f.open) & (D.res = D.NotFound));
  Raw.Create(f, "reused"); ASSERT(f.open);
  FOR j := 0 TO 259 DO
    n := Raw.Write(f, data, 1024); ASSERT(n = 1024)
  END;
  Raw.Close(f); D.Unmount(); ASSERT(D.res = D.OK);
  Out.String("SDPersistReadTest PASS"); Out.Ln; Main.Abort
END SDPersistReadTest.
