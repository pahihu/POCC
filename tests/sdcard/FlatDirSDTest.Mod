MODULE FlatDirSDTest;
  IMPORT Main, MainDebug, Storage, Out, WatchDog, SDDrive, D := FlatDrive, R := FlatDir;
  VAR e, other: R.Entry; a, b, c, i: INTEGER;
    f, g: R.File; data, actual: ARRAY 8 OF BYTE;
BEGIN
  (*Directory/volume operations work independently of the FlatFiles module.*)
  ASSERT(~D.mounted); ASSERT((D.capacity = 0) & (D.directory = 0));
  WatchDog.Disable; SDDrive.Init; ASSERT(D.Format(32));
  ASSERT(D.mounted); ASSERT((D.capacity = 32) & (D.directory = 1));
  WatchDog.SetSeconds(77); e := R.Create("directory-only");
  ASSERT((e # NIL) & (e.name = "directory-only") & (e.size = 0) & (e.head = 0));
  ASSERT(e.modified = 77);
  ASSERT(~D.Unmount()); ASSERT(D.res = D.Busy);
  ASSERT(~D.Format(32)); ASSERT(D.res = D.Busy);
  other := R.Open("directory-only"); ASSERT((other = NIL) & (D.res = D.Busy));
  other := R.Create("directory-only"); ASSERT((other = NIL) & (D.res = D.Exists));
  D.SetResult(D.OK); R.Update(e, 0, 88, 0); ASSERT(e.modified = 88);
  ASSERT(D.Sync()); R.Close(e); ASSERT((e = NIL) & (D.res = D.OK));
  ASSERT(D.Unmount()); ASSERT(D.Mount());
  e := R.Open("directory-only"); ASSERT((e # NIL) & (e.modified = 88));
  R.Update(e, -1, 99, 0); ASSERT((D.res = D.BadArgument) & (e.size = 0) & (e.modified = 88));
  ASSERT(R.Remove(e)); ASSERT(e = NIL);
  other := R.Open("directory-only"); ASSERT((other = NIL) & (D.res = D.NotFound));

  (*Raw files work directly through FlatDir, with no FlatFiles import.*)
  f := R.Create("raw-only"); ASSERT(f # NIL); ASSERT(f.pos = 0);
  FOR i := 0 TO 7 DO data[i] := i * 31 + 3 END;
  ASSERT(R.Write(f, data, 8) = 8); ASSERT((f.size = 8) & (f.pos = 8));
  ASSERT(R.Seek(f, 0)); ASSERT(R.Read(f, actual, 8) = 8);
  FOR i := 0 TO 7 DO ASSERT(actual[i] = data[i]) END;
  g := R.Open("raw-only"); ASSERT((g = NIL) & (D.res = D.Busy));
  ASSERT(~R.Delete("raw-only")); ASSERT(D.res = D.Busy); R.Close(f); ASSERT(f = NIL);
  f := R.Open("raw-only"); ASSERT(f # NIL); ASSERT(R.Seek(f, 1));
  ASSERT(R.Read(f, actual, 1) = 1); ASSERT(actual[0] = data[1]); R.Close(f);
  ASSERT(R.Delete("raw-only")); f := R.Open("raw-only");
  ASSERT((f = NIL) & (D.res = D.NotFound));

  (*Allocator/cache state remains owned by the drive and survives remount.*)
  D.SetResult(D.OK); a := D.Allocate(); ASSERT(a >= 2); D.SetWord(a, 4, 99);
  b := D.Allocate(); ASSERT((b >= 2) & (b # a));
  D.Free(a); c := D.Allocate(); ASSERT((c = a) & (D.Word(c, 4) = 0));
  D.Free(b); D.Free(c); ASSERT(D.Sync()); ASSERT(D.Unmount()); ASSERT(D.Mount());
  a := D.Allocate(); ASSERT(a = c); D.Free(a); ASSERT(D.Unmount());
  Out.String("FlatDirSDTest PASS"); Out.Ln; Main.Abort
END FlatDirSDTest.
