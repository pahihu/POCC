MODULE FlatDriveTest;
  IMPORT Main, MainDebug, Storage, Out, WatchDog, SDDrive, D := FlatDrive, UART;
  VAR allocated, reads, i, sector: INTEGER;
BEGIN Out.Init(UART.PutCh);
  WatchDog.Disable; SDDrive.Reset(32); allocated := Storage.allocated;
  ASSERT(D.MaxCache = 4);
  ASSERT(~D.mounted & (D.capacity = 0) & (D.directory = 0));
  D.Format(32); ASSERT(D.res = D.OK);
  ASSERT(D.mounted & (D.capacity = 32) & (D.directory = 1));
  (*More than four dirty sectors force write-back before explicit Sync.*)
  FOR i := 2 TO 11 DO
    sector := D.Allocate(); ASSERT(sector = i); D.SetWord(sector, 0, i * 12345)
  END;
  D.Unmount(); ASSERT(D.res = D.OK); ASSERT(~D.mounted); D.Mount(); ASSERT(D.res = D.OK);
  FOR i := 2 TO 11 DO ASSERT(D.Word(i, 0) = i * 12345) END;
  (*Exactly four distinct sectors fit; a fifth evicts the oldest.*)
  D.Unmount(); ASSERT(D.res = D.OK); D.Mount(); ASSERT(D.res = D.OK);
  FOR i := 2 TO 5 DO ASSERT(D.Word(i, 0) = i * 12345) END;
  reads := SDDrive.reads;
  FOR i := 2 TO 5 DO ASSERT(D.Word(i, 0) = i * 12345) END;
  ASSERT(SDDrive.reads = reads);
  ASSERT(D.Word(6, 0) = 6 * 12345);
  ASSERT(D.Word(2, 0) = 2 * 12345);
  ASSERT(SDDrive.reads = reads + 2);
  D.Unmount(); ASSERT(D.res = D.OK);
  FOR i := 0 TO 9 DO D.Mount(); ASSERT(D.res = D.OK); D.Unmount(); ASSERT(D.res = D.OK) END;
  ASSERT(Storage.allocated = allocated);
  Out.String("FlatDriveTest PASS"); Out.Ln; Main.Abort
END FlatDriveTest.
