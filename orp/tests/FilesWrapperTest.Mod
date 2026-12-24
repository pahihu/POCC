MODULE FilesWrapperTest;
  IMPORT Main, MainDebug, D := FlatDrive, Files, WatchDog, UART, Out;
  VAR f, g, previous: Files.File; r, s: Files.Rider; i, n, res: INTEGER;
    bytes, read: ARRAY 2100 OF BYTE;
    word: ARRAY 4 OF CHAR; ch: CHAR; real: REAL; bits: SET;
BEGIN
  f := Files.New(""); ASSERT((f # NIL) & (Files.Length(f) = 0));
  D.Format(64); ASSERT(D.res = D.OK);
  Files.Init; Files.RestoreList;
  WatchDog.SetSeconds(1709254923); (*2024-03-01 01:02:03 UTC*)
  ASSERT(Files.Old("notes") = NIL);
  Files.Set(r, f, 0); Files.WriteNum(r, -65);
  Files.Set(r, f, 0); Files.ReadNum(r, n); ASSERT(n = -65);
  Files.Register(f); ASSERT(Files.Old("") = NIL); Files.Purge(f);
  ASSERT((D.res = D.OK) & (Files.Length(f) = 0));

  f := Files.New("notes"); ASSERT(f # NIL);
  Files.Set(r, f, -3); ASSERT((Files.Base(r) = f) & (Files.Pos(r) = 0));
  FOR i := 0 TO LEN(bytes)-1 DO bytes[i] := i MOD 251 END;
  Files.WriteBytes(r, bytes, LEN(bytes)); ASSERT(r.res = 0);
  ASSERT(Files.Old("notes") = NIL);
  Files.Set(s, f, 1023); Files.ReadBytes(s, read, 3);
  ASSERT((r.res = 0) & (s.res = 0) & (Files.Pos(r) = LEN(bytes)));
  ASSERT((read[0] = bytes[1023]) & (read[1] = bytes[1024]) & (read[2] = bytes[1025]));
  Files.WriteInt(r, -1234567); Files.WriteReal(r, -2.5); Files.WriteSet(r, {0, 5, 31});
  Files.WriteString(r, "testing");
  Files.WriteNum(r, -80000000H); Files.WriteNum(r, 7FFFFFFFH);
  Files.WriteNum(r, 64); Files.WriteNum(r, -64);
  Files.Write(r, "Z"); ASSERT(r.res = 0);
  Files.Close(f); ASSERT((D.res = D.OK) & (Files.Old("notes") = NIL));
  Files.Register(f); ASSERT(D.res = D.OK);
  ASSERT(Files.Old("notes") = f);

  Files.Close(f); ASSERT(D.res = D.OK);
  D.Unmount(); ASSERT(D.res = D.OK); Files.Init; ASSERT(D.res = D.OK);
  g := Files.Old("notes"); ASSERT(g = f);
  ASSERT(Files.Date(g) = (((((24 * 16 + 3) * 32 + 1) * 32 + 1) * 64 + 2) * 64 + 3));
  Files.Set(s, g, LEN(bytes));
  Files.ReadInt(s, n); ASSERT(n = -1234567);
  Files.ReadReal(s, real); ASSERT(real = -2.5);
  Files.ReadSet(s, bits); ASSERT(bits = {0, 5, 31});
  Files.ReadString(s, word); ASSERT(word = "tes");
  Files.ReadNum(s, n); ASSERT(n = -80000000H);
  Files.ReadNum(s, n); ASSERT(n = 7FFFFFFFH);
  Files.ReadNum(s, n); ASSERT(n = 64);
  Files.ReadNum(s, n); ASSERT(n = -64);
  Files.ReadInt(s, n); ASSERT((n = ORD("Z")) & s.eof & (s.res = 3));
  Files.Read(s, ch); ASSERT((ch = 0X) & s.eof & (s.res = 1));
  Files.Set(s, g, 7FFFFFFFH); ASSERT((Files.Pos(s) = Files.Length(g)) & ~s.eof);

  previous := g; f := Files.New("notes");
  Files.Set(r, f, 0); Files.WriteInt(r, 42);
  ASSERT(Files.Old("notes") = previous);
  Files.Register(f); ASSERT((D.res = D.OK) & (Files.Old("notes") = f));
  ASSERT(Files.Length(previous) = 0);
  g := Files.New("other"); Files.Register(g);
  Files.Rename("notes", "other", res);
  ASSERT((res = D.OK) & (Files.Old("notes") = NIL) & (Files.Old("other") = f));
  Files.Set(r, f, 0); Files.ReadInt(r, n); ASSERT(n = 42);
  Files.Purge(f); ASSERT((D.res = D.OK) & (Files.Length(f) = 0));
  Files.Set(r, f, 0); Files.WriteInt(r, 88);
  Files.Delete("other", res); ASSERT((res = D.OK) & (Files.Old("other") = NIL));
  Files.Delete("other", res); ASSERT(res = D.NotFound);

  (*Repeated replacements must recycle the prior block chains.*)
  FOR i := 0 TO 50 DO
    f := Files.New("reuse"); Files.Set(r, f, 0);
    Files.WriteBytes(r, bytes, LEN(bytes)); ASSERT(r.res = 0);
    Files.Register(f); ASSERT(D.res = D.OK)
  END;
  Files.Delete("reuse", res); ASSERT(res = D.OK);
  D.Unmount(); ASSERT(D.res = D.OK);
  Out.Init(UART.PutCh); Out.String("FilesWrapperTest PASS"); Out.Ln
END FilesWrapperTest.
