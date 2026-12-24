MODULE SDPersistWriteTest;
  IMPORT Main, MainDebug, Storage, Out, WatchDog, SDCard, D := FlatDrive, Raw := FlatDir, F := FlatFiles, UART;
  VAR f: F.File; data: ARRAY 1024 OF BYTE; name: ARRAY 4 OF CHAR; i, j, n: INTEGER;
BEGIN Out.Init(UART.PutCh);
  Raw.Init(f);
  WatchDog.Disable; SDCard.Init(); SDCard.SetVerify(TRUE);
  D.Format(8192); ASSERT(D.res = D.OK); WatchDog.SetSeconds(123456);
  Raw.Create(f, "persistent"); ASSERT(f.open);
  (*Cross the 254-data-sector leaf boundary using the fixed four-sector cache.*)
  FOR j := 0 TO 259 DO
    FOR i := 0 TO 1023 DO data[i] := (j * 17 + i) MOD 251 END;
    n := Raw.Write(f, data, 1024); ASSERT(n = 1024)
  END;
  FOR i := 0 TO 16 DO data[i] := 200 + i END;
  n := Raw.Write(f, data, 17); ASSERT(n = 17);
  Raw.Seek(f, 1023); ASSERT(D.res = D.OK); ASSERT(F.WriteInt(f, -1234567));
  Raw.Close(f); ASSERT(~f.open);
  FOR j := 0 TO 39 DO
    name[0] := "f"; name[1] := CHR(ORD("0") + j DIV 10);
    name[2] := CHR(ORD("0") + j MOD 10); name[3] := 0X;
    Raw.Create(f, name); ASSERT(f.open); ASSERT(F.WriteInt(f, j * 12345)); Raw.Close(f)
  END;
  D.Unmount(); ASSERT(D.res = D.OK);
  Out.String("SDPersistWriteTest PASS"); Out.Ln; Main.Abort
END SDPersistWriteTest.
