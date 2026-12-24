MODULE HostFiles;
  IMPORT Files, D := FlatDrive, Dir := FlatDir, Out, UART, MathLibL, Machine;

  VAR f, staged: Files.File; r: Files.Rider;
    a, b: Dir.File; bytes: ARRAY 8 OF BYTE;
    i, n, status: INTEGER; x: REAL;

BEGIN
  Out.Init(UART.PutCh); Files.Init; ASSERT(D.mounted);
  Dir.OpenExact(a, "seed.bin"); ASSERT(D.res = D.OK); ASSERT(a.modified > 0);
  Dir.OpenExact(b, "seed.bin"); ASSERT(Dir.SameFile(a, b));
  n := Dir.ReadAt(a, 1, bytes, 8);
  ASSERT((n = 2) & (bytes[0] = 255) & (bytes[1] = 7) & (a.pos = 0) & (D.res = D.EndOfFile));
  Dir.Close(a); Dir.Close(b);
  Dir.OpenExact(a, "../seed.bin"); ASSERT(D.res = D.BadName);
  Dir.OpenExact(a, "."); ASSERT(D.res = D.BadName);

  f := Files.New("mixed.bin"); ASSERT(f # NIL);
  Files.Set(r, f, 0);
  Files.WriteInt(r, -2); Files.WriteReal(r, 1.5);
  Files.WriteNum(r, -7FFFFFFFH - 1); ASSERT(r.res = 0);
  Files.WriteNum(r, 7FFFFFFFH); ASSERT(r.res = 0);
  Files.Register(f); ASSERT(D.res = D.OK);
  f := Files.Old("mixed.bin"); ASSERT(f # NIL);
  Files.Set(r, f, 0);
  Files.ReadInt(r, i); ASSERT((r.res = 0) & (i = -2));
  Files.ReadReal(r, x); ASSERT((r.res = 0) & (x = 1.5));
  Files.ReadNum(r, i); ASSERT((r.res = 0) & (i = -7FFFFFFFH - 1));
  Files.ReadNum(r, i); ASSERT((r.res = 0) & (i = 7FFFFFFFH)); Files.Close(f);

  staged := Files.New("mixed.bin"); ASSERT(staged # NIL);
  Files.Set(r, staged, 0); Files.WriteByte(r, 0);
  Files.DiscardStaged(staged);
  ASSERT(Files.Length(f) = 18);
  Files.Rename("mixed.bin", "renamed.bin", status); ASSERT(status = D.OK);
  ASSERT(Files.Old("mixed.bin") = NIL);
  Files.Delete("seed.bin", status); ASSERT(status = D.OK);
  D.Unmount; ASSERT((D.res = D.OK) & ~D.mounted);
  IF Machine.RealSize = 8 THEN
    ASSERT(ABS(MathLibL.sqrt(2.0) - 1.414213562373095) < 1.0E-14)
  END;
  Out.String("HostFiles PASS"); Out.Ln
END HostFiles.
