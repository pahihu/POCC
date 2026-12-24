MODULE SDCardIOTest;
  IMPORT Main, MainDebug, Storage, Out, WatchDog, SDCard, SYSTEM, UART;
  TYPE NativeSector = RECORD
    words: ARRAY 256 OF INTEGER
  END;
  VAR expected, actual: NativeSector; i, sector: INTEGER;
BEGIN Out.Init(UART.PutCh);
  WatchDog.Disable; SDCard.Init(); SDCard.SetVerify(TRUE);
  ASSERT(SYSTEM.SIZE(NativeSector) = SDCard.SectorSize);
  FOR sector := 0 TO 2 DO
    FOR i := 0 TO 255 DO expected.words[i] := sector * 100000 + i * 257 - 123456 END;
    SDCard.PutSector(sector, expected)
  END;
  FOR sector := 0 TO 2 DO
    CLEAR(actual); SDCard.GetSector(sector, actual);
    FOR i := 0 TO 255 DO ASSERT(actual.words[i] = sector * 100000 + i * 257 - 123456) END
  END;
  (*Last logical sector of ORTool0's auto-created 384 MiB image.*)
  FOR i := 0 TO 255 DO expected.words[i] := 80000000H + i END;
  SDCard.PutSector(393215, expected); CLEAR(actual); SDCard.GetSector(393215, actual);
  FOR i := 0 TO 255 DO ASSERT(actual.words[i] = expected.words[i]) END;
  Out.String("SDCardIOTest PASS"); Out.Ln; Main.Abort
END SDCardIOTest.
