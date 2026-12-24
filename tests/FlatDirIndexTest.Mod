MODULE FlatDirIndexTest;
  IMPORT Main, Out, WatchDog, SDDrive, D := FlatDrive, F := FlatDir;
  CONST RootBytes = 253 * 254 * SDDrive.SectorSize;
  VAR f: F.File; ok: BOOLEAN; i, before, n: INTEGER; b: ARRAY 1 OF BYTE;

  PROCEDURE Evict;
    VAR i, ignored: INTEGER;
  BEGIN FOR i := 1 TO 4 DO ignored := D.Word(i, 0) END END Evict;

BEGIN
  WatchDog.Disable; F.Init(f);
  SDDrive.LargeImage(TRUE); ASSERT(D.Mount()); ok := F.Open(f, "large"); ASSERT(ok);
  ASSERT(F.Seek(f, 30 * RootBytes + 11));
  (*Even after eviction, nearby seeks must not rewalk thirty root pages.*)
  FOR i := 0 TO 4 DO
    Evict; before := SDDrive.reads;
    ASSERT(F.Seek(f, 30 * RootBytes + i * 254 * SDDrive.SectorSize));
    ASSERT(SDDrive.reads - before <= 4)
  END;
  Evict; before := SDDrive.reads;
  ASSERT(F.Seek(f, 29 * RootBytes)); ASSERT(SDDrive.reads - before <= 5);
  n := F.Read(f, b, 1); ASSERT((n = 1) & (b[0] = (29 * 253 * 254) MOD 251));
  Evict; before := SDDrive.reads;
  ASSERT(F.Seek(f, 30 * RootBytes)); ASSERT(SDDrive.reads - before <= 5);
  ASSERT(F.Seek(f, 0)); n := F.Read(f, b, 1); ASSERT((n = 1) & (b[0] = 0));
  ASSERT(F.Seek(f, f.size)); ASSERT(F.Seek(f, f.size - 1));
  F.Close(f); ASSERT(D.Unmount());
  (*The generated image puts roots in sectors 2..34. Reject bad back links.*)
  SDDrive.LargeImage(TRUE); ASSERT(D.Mount()); ok := F.Open(f, "large"); ASSERT(ok);
  D.SetWord(3, 8, 0);
  ASSERT(~F.Seek(f, RootBytes)); ASSERT(D.res = D.Corrupt);
  F.Close(f); ASSERT(D.Unmount());
  SDDrive.LargeImage(TRUE); ASSERT(D.Mount()); ok := F.Open(f, "large"); ASSERT(ok);
  ASSERT(F.Seek(f, 30 * RootBytes));
  D.SetWord(31, 4, 0);
  ASSERT(~F.Seek(f, 29 * RootBytes)); ASSERT(D.res = D.Corrupt);
  F.Close(f); ASSERT(D.Unmount());
  Out.String("FlatDirIndexTest PASS"); Out.Ln; Main.Abort
END FlatDirIndexTest.
