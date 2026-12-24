MODULE SDRootBoundaryTest;
  IMPORT Main, MainDebug, Storage, Out, WatchDog, SDCard, SDDrive, D := FlatDrive, Raw := FlatDir, F := FlatFiles, UART;
  VAR f: F.File; boundary, n: INTEGER; patch: ARRAY 3 OF BYTE; actual: ARRAY 4 OF BYTE;
BEGIN Out.Init(UART.PutCh);
  Raw.Init(f);
  WatchDog.Disable; SDCard.Init(); SDCard.SetVerify(TRUE);
  patch[0] := 77; patch[1] := 78; patch[2] := 79;
  (*A generated, valid large image exercises a new root page and leaf link
    on append, without storing the 66 MB prefix in simulator RAM.*)
  D.Mount(); ASSERT(D.res = D.OK); Raw.Open(f, "large");
  boundary := 64262 * SDDrive.SectorSize;
  ASSERT(f.size = boundary); Raw.Seek(f, boundary); ASSERT(D.res = D.OK);
  n := Raw.Write(f, patch, 3); ASSERT((n = 3) & (f.size = boundary + 3)); Raw.Close(f);
  D.Unmount(); ASSERT(D.res = D.OK); D.Mount(); ASSERT(D.res = D.OK); Raw.Open(f, "large");
  Raw.Seek(f, boundary - 1); ASSERT(D.res = D.OK); n := Raw.Read(f, actual, 4);
  ASSERT((n = 4) & (actual[0] = 64261 MOD 251));
  ASSERT((actual[1] = 77) & (actual[2] = 78) & (actual[3] = 79));
  Raw.Close(f); D.Unmount(); ASSERT(D.res = D.OK);

  Out.String("SDRootBoundaryTest PASS"); Out.Ln; Main.Abort
END SDRootBoundaryTest.
