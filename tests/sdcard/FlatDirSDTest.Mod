MODULE FlatDirSDTest;
  IMPORT Main, MainDebug, Out, WatchDog, SDDrive, D := FlatDrive, R := FlatDir, UART;
  VAR e, other: R.File; a, b, c, i: INTEGER;
    f, g: R.File; data, actual: ARRAY 8 OF BYTE;
BEGIN Out.Init(UART.PutCh);
  R.Init(e); R.Init(f);
  (*Open initializes a fresh record even when the volume is not mounted.*)
  R.Open(other, "missing"); ASSERT(D.res # D.OK); ASSERT(D.res = D.NotMounted);
  ASSERT(~other.open & (other.name = "") & (other.size = 0) & (other.pos = 0));
  (*Directory/volume operations work independently of the FlatFiles module.*)
  ASSERT(~D.mounted); ASSERT((D.capacity = 0) & (D.directory = 0));
  WatchDog.Disable; SDDrive.Init; D.Format(32); ASSERT(D.res = D.OK);
  ASSERT(D.mounted); ASSERT((D.capacity = 32) & (D.directory = 1));
  WatchDog.SetSeconds(77); R.Create(e, "directory-only");
  ASSERT((e.open) & (e.name = "directory-only") & (e.size = 0) & (e.head = 0));
  ASSERT(e.modified = 77);
  D.Unmount(); ASSERT(D.res # D.OK); ASSERT(D.res = D.Busy);
  D.Format(32); ASSERT(D.res # D.OK); ASSERT(D.res = D.Busy);
  R.Open(other, "directory-only"); ASSERT(other.open); R.Close(other);
  R.Close(other); ASSERT(D.res = D.Closed);
  D.Unmount(); ASSERT(D.res # D.OK); ASSERT(D.res = D.Busy);
  R.Create(other, "directory-only"); ASSERT((~other.open) & (D.res = D.Exists));
  D.SetResult(D.OK); R.Update(e, 0, 88, 0); ASSERT(e.modified = 88);
  D.Sync(); ASSERT(D.res = D.OK); R.Close(e); ASSERT((~e.open) & (D.res = D.OK));
  D.Unmount(); ASSERT(D.res = D.OK); D.Mount(); ASSERT(D.res = D.OK);
  R.Open(e, "directory-only"); ASSERT((e.open) & (e.modified = 88));
  R.Update(e, -1, 99, 0); ASSERT((D.res = D.BadArgument) & (e.size = 0) & (e.modified = 88));
  R.Remove(e); ASSERT(D.res = D.OK); ASSERT(~e.open);
  R.Open(other, "directory-only"); ASSERT((~other.open) & (D.res = D.NotFound));

  (*Raw files work directly through FlatDir, with no FlatFiles import.*)
  R.Create(f, "raw-only"); ASSERT(f.open); ASSERT(f.pos = 0);
  R.Create(f, "must-not-exist"); ASSERT(D.res # D.OK); ASSERT(D.res = D.Busy);
  R.Open(g, "must-not-exist"); ASSERT(D.res # D.OK); ASSERT(D.res = D.NotFound);
  ASSERT(~g.open & (g.name = "") & (g.size = 0) & (g.pos = 0));
  FOR i := 0 TO 7 DO data[i] := i * 31 + 3 END;
  ASSERT(R.Write(f, data, 8) = 8); ASSERT((f.size = 8) & (f.pos = 8));
  R.Seek(f, 0); ASSERT(D.res = D.OK); ASSERT(R.Read(f, actual, 8) = 8);
  FOR i := 0 TO 7 DO ASSERT(actual[i] = data[i]) END;
  R.Open(g, "raw-only"); ASSERT(g.open); R.Close(g);
  R.Close(f); ASSERT(~f.open);
  R.Open(f, "raw-only"); ASSERT(f.open); R.Seek(f, 1); ASSERT(D.res = D.OK);
  ASSERT(R.Read(f, actual, 1) = 1); ASSERT(actual[0] = data[1]); R.Close(f);
  R.Delete("raw-only"); ASSERT(D.res = D.OK); R.Open(f, "raw-only");
  ASSERT((~f.open) & (D.res = D.NotFound));

  (*Allocator/cache state remains owned by the drive and survives remount.*)
  D.SetResult(D.OK); a := D.Allocate(); ASSERT(a >= 2); D.SetWord(a, 4, 99);
  b := D.Allocate(); ASSERT((b >= 2) & (b # a));
  D.Free(a); c := D.Allocate(); ASSERT((c = a) & (D.Word(c, 4) = 0));
  D.Free(b); D.Free(c); D.Sync(); ASSERT(D.res = D.OK); D.Unmount(); ASSERT(D.res = D.OK); D.Mount(); ASSERT(D.res = D.OK);
  a := D.Allocate(); ASSERT(a = c); D.Free(a); D.Unmount(); ASSERT(D.res = D.OK);
  Out.String("FlatDirSDTest PASS"); Out.Ln; Main.Abort
END FlatDirSDTest.
