MODULE FlatDirIndexTest;
  IMPORT Main, Out, WatchDog, SDCard, D := FlatDrive, F := FlatDir, UART;
  CONST RootBytes = 253 * 254 * SDCard.SectorSize;
  VAR f: F.File; ok: BOOLEAN; i, before, n: INTEGER; b: ARRAY 1 OF BYTE;

  PROCEDURE Evict;
    VAR i, ignored: INTEGER;
  BEGIN FOR i := 1 TO 4 DO ignored := D.Word(i, 0) END END Evict;

BEGIN Out.Init(UART.PutCh);
  WatchDog.Disable; F.Init(f);
  SDCard.LargeImage(TRUE); D.Mount(); ASSERT(D.res = D.OK); F.Open(f, "large"); ok := D.res = D.OK; ASSERT(ok);
  F.Seek(f, 30 * RootBytes + 11); ASSERT(D.res = D.OK);
  (*Even after eviction, nearby seeks must not rewalk thirty root pages.*)
  FOR i := 0 TO 4 DO
    Evict; before := SDCard.reads;
    F.Seek(f, 30 * RootBytes + i * 254 * SDCard.SectorSize); ASSERT(D.res = D.OK);
    ASSERT(SDCard.reads - before <= 4)
  END;
  Evict; before := SDCard.reads;
  F.Seek(f, 29 * RootBytes); ASSERT(D.res = D.OK); ASSERT(SDCard.reads - before <= 5);
  n := F.Read(f, b, 1); ASSERT((n = 1) & (b[0] = (29 * 253 * 254) MOD 251));
  Evict; before := SDCard.reads;
  F.Seek(f, 30 * RootBytes); ASSERT(D.res = D.OK); ASSERT(SDCard.reads - before <= 5);
  F.Seek(f, 0); ASSERT(D.res = D.OK); n := F.Read(f, b, 1); ASSERT((n = 1) & (b[0] = 0));
  F.Seek(f, f.size); ASSERT(D.res = D.OK); F.Seek(f, f.size - 1); ASSERT(D.res = D.OK);
  F.Close(f); D.Unmount(); ASSERT(D.res = D.OK);
  (*The generated image puts roots in sectors 2..34. Reject bad back links.*)
  SDCard.LargeImage(TRUE); D.Mount(); ASSERT(D.res = D.OK); F.Open(f, "large"); ok := D.res = D.OK; ASSERT(ok);
  D.SetWord(3, 8, 0);
  F.Seek(f, RootBytes); ASSERT(D.res # D.OK); ASSERT(D.res = D.Corrupt);
  F.Close(f); D.Unmount(); ASSERT(D.res = D.OK);
  SDCard.LargeImage(TRUE); D.Mount(); ASSERT(D.res = D.OK); F.Open(f, "large"); ok := D.res = D.OK; ASSERT(ok);
  F.Seek(f, 30 * RootBytes); ASSERT(D.res = D.OK);
  D.SetWord(31, 4, 0);
  F.Seek(f, 29 * RootBytes); ASSERT(D.res # D.OK); ASSERT(D.res = D.Corrupt);
  F.Close(f); D.Unmount(); ASSERT(D.res = D.OK);
  Out.String("FlatDirIndexTest PASS"); Out.Ln; Main.Abort
END FlatDirIndexTest.
