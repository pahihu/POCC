MODULE SDCardAutoInitTest;
  IMPORT Main, MainDebug, Storage, Out, WatchDog, SDCard, UART;
  VAR src, dst: SDCard.Sector; i: INTEGER;
BEGIN Out.Init(UART.PutCh);
  (*Deliberately no SDCard.Init: initialization must have run at module load.*)
  WatchDog.Disable; SDCard.SetVerify(TRUE);
  ASSERT(SDCard.SectorLength = 1024); ASSERT(SDCard.SectorSize = SDCard.SectorLength);
  ASSERT(SDCard.SizeToSectors(0) = 0); ASSERT(SDCard.SizeToSectors(1025) = 2);
  FOR i := 0 TO SDCard.SectorLength - 1 DO src[i] := (i * 37 + 11) MOD 251 END;
  SDCard.PutSector(7, src); SDCard.GetSector(7, dst);
  FOR i := 0 TO SDCard.SectorLength - 1 DO ASSERT(dst[i] = src[i]) END;
  Out.String("SDCardAutoInitTest PASS"); Out.Ln; Main.Abort
END SDCardAutoInitTest.
