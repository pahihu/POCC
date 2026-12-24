MODULE FlatFilesTest;
  IMPORT Main, MainDebug, Storage, Out, WatchDog, SDDrive, Raw := FlatDir, F := FlatFiles, D := FlatDrive, SYSTEM;
  TYPE Packet = RECORD id: INTEGER; flag: BOOLEAN; ch: CHAR END;
  VAR f, g: F.File;
    data, actual: ARRAY 4096 OF BYTE;
    patch: ARRAY 3 OF BYTE;
    raw: ARRAY 8 OF BYTE;
    packet, decoded: Packet;
    name: ARRAY 4 OF CHAR;
    n, i, k, x, before, boundary: INTEGER;
    b: BYTE; ch: CHAR; yes: BOOLEAN; r: REAL; bits: SET;

  PROCEDURE Name(value: INTEGER);
  BEGIN name[0] := "f"; name[1] := CHR(ORD("0") + value DIV 10);
    name[2] := CHR(ORD("0") + value MOD 10); name[3] := 0X
  END Name;

BEGIN
  WatchDog.Disable; SDDrive.Reset(64);
  ASSERT(~D.Mount()); ASSERT(D.res = D.Corrupt);
  ASSERT(~D.Format(2)); ASSERT(D.res = D.BadArgument);
  ASSERT(D.Format(64));
  f := Raw.Create(""); ASSERT((f = NIL) & (D.res = D.BadName));
  f := Raw.Create("a/b"); ASSERT((f = NIL) & (D.res = D.BadName));
  f := Raw.Create("12345678901234567890123456789012");
  ASSERT((f = NIL) & (D.res = D.BadName));
  f := Raw.Create("1234567890123456789012345678901"); ASSERT(f # NIL); Raw.Close(f);

  WatchDog.SetSeconds(123); f := Raw.Create("types");
  ASSERT((f # NIL) & (f.size = 0) & (f.pos = 0) & (f.modified = 123));
  g := Raw.Open("types"); ASSERT((g = NIL) & (D.res = D.Busy));
  g := Raw.Create("types"); ASSERT((g = NIL) & (D.res = D.Exists));
  ASSERT(~Raw.Delete("types")); ASSERT(D.res = D.Busy);
  ASSERT(~D.Unmount()); ASSERT(D.res = D.Busy);
  WatchDog.SetSeconds(456);
  ASSERT(F.WriteByte(f, 255)); ASSERT(F.WriteBoolean(f, TRUE));
  ASSERT(F.WriteBoolean(f, FALSE)); ASSERT(F.WriteChar(f, "Z"));
  ASSERT(F.WriteInt(f, 80000000H)); ASSERT(F.WriteInt(f, 7FFFFFFFH));
  ASSERT(F.WriteInt(f, -42)); ASSERT(F.WriteReal(f, 1.25));
  ASSERT(F.WriteSet(f, {0, 7, 31}));
  ASSERT((f.size = 24) & (f.pos = 24) & (f.modified = 456));
  ASSERT(Raw.Seek(f, 4)); n := Raw.Read(f, actual, 4);
  ASSERT((n = 4) & (actual[0] = 0) & (actual[1] = 0) & (actual[2] = 0) & (actual[3] = 128));
  Raw.Close(f); ASSERT((f = NIL) & (D.res = D.OK));
  ASSERT(~F.ReadByte(f, b)); ASSERT(D.res = D.Closed);
  ASSERT(D.Unmount()); ASSERT(D.Mount());
  f := Raw.Open("types"); ASSERT((f # NIL) & (f.size = 24) & (f.modified = 456));
  ASSERT(f.name = "types");
  ASSERT(F.ReadByte(f, b)); ASSERT(b = 255);
  ASSERT(F.ReadBoolean(f, yes)); ASSERT(yes);
  ASSERT(F.ReadBoolean(f, yes)); ASSERT(~yes);
  ASSERT(F.ReadChar(f, ch)); ASSERT(ch = "Z");
  ASSERT(F.ReadInt(f, x)); ASSERT(x = 80000000H);
  ASSERT(F.ReadInt(f, x)); ASSERT(x = 7FFFFFFFH);
  ASSERT(F.ReadInt(f, x)); ASSERT(x = -42);
  ASSERT(F.ReadReal(f, r)); ASSERT(r = 1.25);
  ASSERT(F.ReadSet(f, bits)); ASSERT(bits = {0, 7, 31});
  x := 777; ASSERT(~F.ReadInt(f, x));
  ASSERT((D.res = D.EndOfFile) & (x = 777) & (f.pos = 24));
  ASSERT(~Raw.Seek(f, -1)); ASSERT(f.pos = 24);
  ASSERT(~Raw.Seek(f, 25)); ASSERT(f.pos = 24); Raw.Close(f);
  g := Raw.Open("Types"); ASSERT((g = NIL) & (D.res = D.NotFound));

  (*Two live handles: close the older list entry without disturbing its peer.*)
  f := Raw.Create("alpha"); g := Raw.Create("beta");
  ASSERT((f # NIL) & (g # NIL)); ASSERT(F.WriteInt(f, 1)); ASSERT(F.WriteInt(g, 2));
  Raw.Close(f); ASSERT(F.WriteInt(g, 3)); Raw.Close(g);
  f := Raw.Open("alpha"); ASSERT(F.ReadInt(f, x)); ASSERT(x = 1); Raw.Close(f);
  g := Raw.Open("beta"); ASSERT(F.ReadInt(g, x)); ASSERT(x = 2);
  ASSERT(F.ReadInt(g, x)); ASSERT(x = 3); Raw.Close(g);
  ASSERT(Raw.Delete("alpha")); ASSERT(Raw.Delete("beta"));
  f := Raw.Create("badbool"); ASSERT(F.WriteByte(f, 2)); ASSERT(Raw.Seek(f, 0));
  yes := TRUE; ASSERT(~F.ReadBoolean(f, yes));
  ASSERT((D.res = D.Corrupt) & yes & (f.pos = 1)); Raw.Close(f); ASSERT(Raw.Delete("badbool"));

  f := Raw.Create("blob"); ASSERT(f # NIL);
  FOR i := 0 TO 4095 DO data[i] := i MOD 251 END;
  n := Raw.Write(f, data, 4096); ASSERT((n = 4096) & (f.size = 4096));
  ASSERT(Raw.Seek(f, 1019)); n := Raw.Read(f, actual, 2000); ASSERT(n = 2000);
  FOR i := 0 TO 1999 DO ASSERT(actual[i] = (1019 + i) MOD 251) END;
  patch[0] := 77; patch[1] := 78; patch[2] := 79;
  ASSERT(Raw.Seek(f, 1023)); n := Raw.Write(f, patch, 3);
  ASSERT((n = 3) & (f.size = 4096)); ASSERT(Raw.Seek(f, 0));
  n := Raw.Read(f, actual, 4096); ASSERT(n = 4096);
  FOR i := 0 TO 4095 DO
    IF (i >= 1023) & (i <= 1025) THEN ASSERT(actual[i] = patch[i - 1023])
    ELSE ASSERT(actual[i] = i MOD 251)
    END
  END;
  n := Raw.Write(f, patch, 3); ASSERT((n = 3) & (f.size = 4099));
  ASSERT(Raw.Seek(f, 4090)); n := Raw.Read(f, actual, 20);
  ASSERT((n = 9) & (D.res = D.EndOfFile) & (actual[6] = 77) & (actual[8] = 79));
  ASSERT(Raw.Seek(f, 4096)); x := 999; ASSERT(~F.ReadInt(f, x));
  ASSERT((D.res = D.EndOfFile) & (x = 999) & (f.pos = 4096));
  (*Warm the four-sector working set after the earlier boundary reads.*)
  FOR i := 1 TO 4 DO ASSERT(Raw.Seek(f, 0)); n := Raw.Read(f, actual, 1) END;
  before := SDDrive.reads;
  FOR i := 1 TO 8 DO ASSERT(Raw.Seek(f, 0)); n := Raw.Read(f, actual, 1) END;
  ASSERT(SDDrive.reads = before); Raw.Close(f);

  (*Opaque records use byte arrays; COPY's count is in words on RISC5.*)
  FOR i := 0 TO 7 DO raw[i] := 0 END;
  SYSTEM.COPY(SYSTEM.ADR(raw), SYSTEM.ADR(packet), 2);
  packet.id := -314159; packet.flag := TRUE; packet.ch := "R";
  SYSTEM.COPY(SYSTEM.ADR(packet), SYSTEM.ADR(raw), 2);
  f := Raw.Create("record"); n := Raw.Write(f, raw, 8); ASSERT(n = 8);
  ASSERT(Raw.Seek(f, 0)); n := Raw.Read(f, raw, 8); ASSERT(n = 8);
  SYSTEM.COPY(SYSTEM.ADR(raw), SYSTEM.ADR(decoded), 2);
  ASSERT((decoded.id = -314159) & decoded.flag & (decoded.ch = "R")); Raw.Close(f);

  (*More than two directory pages, then deletion and tombstone reuse.*)
  FOR i := 0 TO 39 DO Name(i); f := Raw.Create(name); ASSERT(f # NIL); Raw.Close(f) END;
  ASSERT(D.Unmount()); ASSERT(D.Mount());
  FOR i := 0 TO 39 DO Name(i); f := Raw.Open(name); ASSERT(f # NIL); Raw.Close(f) END;
  Name(10); ASSERT(Raw.Delete(name)); f := Raw.Open(name);
  ASSERT((f = NIL) & (D.res = D.NotFound));
  f := Raw.Create("replacement"); ASSERT(f # NIL); Raw.Close(f);
  ASSERT(Raw.Delete("blob")); ASSERT(Raw.Delete("record")); ASSERT(D.Unmount());

  (*Repeated format/remount with the fixed four-sector cache.*)
  FOR k := 1 TO 3 DO
    SDDrive.Reset(16); ASSERT(D.Format(16));
    f := Raw.Create("cache"); ASSERT(F.WriteInt(f, -1234567)); Raw.Close(f);
    ASSERT(D.Unmount()); ASSERT(D.Mount()); f := Raw.Open("cache");
    ASSERT(F.ReadInt(f, x)); ASSERT(x = -1234567); Raw.Close(f); ASSERT(D.Unmount())
  END;

  (*Out-of-space writes report their prefix; deletion reuses all file pages.*)
  SDDrive.Reset(7); ASSERT(D.Format(7)); f := Raw.Create("full");
  n := Raw.Write(f, data, 4096);
  ASSERT((n = 3072) & (D.res = D.NoSpace) & (f.size = 3072)); Raw.Close(f);
  ASSERT(Raw.Delete("full")); f := Raw.Create("again");
  n := Raw.Write(f, data, 3072); ASSERT((n = 3072) & (D.res = D.OK)); Raw.Close(f);
  ASSERT(D.Unmount()); ASSERT(D.Mount()); f := Raw.Open("again");
  n := Raw.Read(f, actual, 4096); ASSERT((n = 3072) & (D.res = D.EndOfFile));
  FOR i := 0 TO 3071 DO ASSERT(actual[i] = data[i]) END;
  Raw.Close(f); ASSERT(D.Unmount());

  (*No-space while allocating either index level still leaves deletable files.*)
  FOR k := 3 TO 4 DO
    SDDrive.Reset(k); ASSERT(D.Format(k)); f := Raw.Create("empty");
    n := Raw.Write(f, patch, 1); ASSERT((n = 0) & (D.res = D.NoSpace) & (f.size = 0));
    Raw.Close(f); f := Raw.Open("empty"); ASSERT((f # NIL) & (f.size = 0)); Raw.Close(f);
    ASSERT(Raw.Delete("empty")); f := Raw.Create("reused");
    n := Raw.Write(f, patch, 1); ASSERT((n = 0) & (D.res = D.NoSpace));
    Raw.Close(f); ASSERT(D.Unmount())
  END;

  (*A generated, valid large image exercises a new root page and leaf link
    on append, without storing the 66 MB prefix in simulator RAM.*)
  SDDrive.LargeImage(FALSE); ASSERT(D.Mount()); f := Raw.Open("large");
  boundary := 64516 * SDDrive.SectorSize;
  ASSERT(f.size = boundary); ASSERT(Raw.Seek(f, boundary));
  n := Raw.Write(f, patch, 3); ASSERT((n = 3) & (f.size = boundary + 3)); Raw.Close(f);
  ASSERT(D.Unmount()); ASSERT(D.Mount()); f := Raw.Open("large");
  ASSERT(Raw.Seek(f, boundary - 1)); n := Raw.Read(f, actual, 4);
  ASSERT((n = 4) & (actual[0] = 64515 MOD 251));
  ASSERT((actual[1] = 77) & (actual[2] = 78) & (actual[3] = 79));
  Raw.Close(f); ASSERT(D.Unmount());

  (*Full signed-size limit and seeking across 33 linked root pages.*)
  SDDrive.LargeImage(TRUE); ASSERT(D.Mount()); f := Raw.Open("large");
  ASSERT(f.size = F.MaxFileSize); ASSERT(Raw.Seek(f, F.MaxFileSize));
  n := Raw.Write(f, patch, 1);
  ASSERT((n = 0) & (D.res = D.TooLarge) & (f.size = F.MaxFileSize));
  ASSERT(Raw.Seek(f, F.MaxFileSize - 3)); n := Raw.Read(f, actual, 4);
  ASSERT((n = 3) & (D.res = D.EndOfFile));
  ASSERT((actual[0] = 2097151 MOD 251) & (actual[2] = actual[0]));
  ASSERT(Raw.Seek(f, F.MaxFileSize - 2)); n := Raw.Write(f, patch, 3);
  ASSERT((n = 2) & (D.res = D.TooLarge) & (f.pos = F.MaxFileSize));
  ASSERT(Raw.Seek(f, F.MaxFileSize - 3)); n := Raw.Read(f, actual, 4);
  ASSERT((n = 3) & (actual[1] = 77) & (actual[2] = 78));
  Raw.Close(f); ASSERT(D.Unmount());
  Out.String("FlatFilesTest PASS"); Out.Ln; Main.Abort
END FlatFilesTest.
