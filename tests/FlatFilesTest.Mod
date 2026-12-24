MODULE FlatFilesTest;
  IMPORT Main, MainDebug, Storage, Out, WatchDog, SDDrive, Raw := FlatDir, F := FlatFiles, D := FlatDrive, SYSTEM, UART;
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

BEGIN Out.Init(UART.PutCh);
  Raw.Init(f); Raw.Init(g);
  WatchDog.Disable; SDDrive.Reset(64);
  ASSERT(~F.ReadByte(f, b)); ASSERT(F.res = D.res); ASSERT(F.res = D.NotMounted);
  D.Mount(); ASSERT(D.res # D.OK); ASSERT(D.res = D.Corrupt);
  D.Format(2); ASSERT(D.res # D.OK); ASSERT(D.res = D.BadArgument);
  D.Format(64); ASSERT(D.res = D.OK);
  Raw.Create(f, ""); ASSERT((~f.open) & (D.res = D.BadName));
  Raw.Create(f, "a/b"); ASSERT((~f.open) & (D.res = D.BadName));
  Raw.Create(f, "12345678901234567890");
  ASSERT((~f.open) & (D.res = D.BadName));
  Raw.Create(f, "1234567890123456789"); ASSERT(f.open); Raw.Close(f);

  WatchDog.SetSeconds(123); Raw.Create(f, "types");
  ASSERT((f.open) & (f.size = 0) & (f.pos = 0) & (f.modified = 123));
  Raw.Open(g, "types"); ASSERT(g.open); Raw.Close(g);
  Raw.Create(g, "types"); ASSERT((~g.open) & (D.res = D.Exists));
  Raw.Create(f, "other-types"); ASSERT(D.res # D.OK); ASSERT(D.res = D.Busy); ASSERT(f.open);
  D.Unmount(); ASSERT(D.res # D.OK); ASSERT(D.res = D.Busy);
  WatchDog.SetSeconds(456);
  ASSERT(F.WriteByte(f, 255)); ASSERT(F.res = D.res); ASSERT(F.WriteBoolean(f, TRUE)); ASSERT(F.res = D.res);
  ASSERT(F.WriteBoolean(f, FALSE)); ASSERT(F.res = D.res); ASSERT(F.WriteChar(f, "Z")); ASSERT(F.res = D.res);
  ASSERT(F.WriteInt(f, 80000000H)); ASSERT(F.res = D.res); ASSERT(F.WriteInt(f, 7FFFFFFFH)); ASSERT(F.res = D.res);
  ASSERT(F.WriteInt(f, -42)); ASSERT(F.res = D.res); ASSERT(F.WriteReal(f, 1.25)); ASSERT(F.res = D.res);
  ASSERT(F.WriteSet(f, {0, 7, 31})); ASSERT(F.res = D.res);
  ASSERT((f.size = 24) & (f.pos = 24) & (f.modified = 456));
  Raw.Seek(f, 4); ASSERT(D.res = D.OK); n := Raw.Read(f, actual, 4);
  ASSERT((n = 4) & (actual[0] = 0) & (actual[1] = 0) & (actual[2] = 0) & (actual[3] = 128));
  Raw.Close(f); ASSERT((~f.open) & (D.res = D.OK));
  ASSERT(~F.ReadByte(f, b)); ASSERT(F.res = D.res); ASSERT(D.res = D.Closed);
  D.Unmount(); ASSERT(D.res = D.OK); D.Mount(); ASSERT(D.res = D.OK);
  Raw.Open(f, "types"); ASSERT((f.open) & (f.size = 24) & (f.modified = 456));
  ASSERT(f.name = "types");
  ASSERT(F.ReadByte(f, b)); ASSERT(F.res = D.res); ASSERT(b = 255);
  ASSERT(F.ReadBoolean(f, yes)); ASSERT(F.res = D.res); ASSERT(yes);
  ASSERT(F.ReadBoolean(f, yes)); ASSERT(F.res = D.res); ASSERT(~yes);
  ASSERT(F.ReadChar(f, ch)); ASSERT(F.res = D.res); ASSERT(ch = "Z");
  ASSERT(F.ReadInt(f, x)); ASSERT(F.res = D.res); ASSERT(x = 80000000H);
  ASSERT(F.ReadInt(f, x)); ASSERT(F.res = D.res); ASSERT(x = 7FFFFFFFH);
  ASSERT(F.ReadInt(f, x)); ASSERT(F.res = D.res); ASSERT(x = -42);
  ASSERT(F.ReadReal(f, r)); ASSERT(F.res = D.res); ASSERT(r = 1.25);
  ASSERT(F.ReadSet(f, bits)); ASSERT(F.res = D.res); ASSERT(bits = {0, 7, 31});
  x := 777; ASSERT(~F.ReadInt(f, x)); ASSERT(F.res = D.res);
  ASSERT((D.res = D.EndOfFile) & (x = 777) & (f.pos = 24));
  Raw.Seek(f, -1); ASSERT(D.res # D.OK); ASSERT(f.pos = 24);
  Raw.Seek(f, 25); ASSERT(D.res # D.OK); ASSERT(f.pos = 24); Raw.Close(f);
  Raw.Open(g, "Types"); ASSERT((~g.open) & (D.res = D.NotFound));

  (*Two live handles: close the older list entry without disturbing its peer.*)
  Raw.Create(f, "alpha"); Raw.Create(g, "beta");
  ASSERT((f.open) & (g.open)); ASSERT(F.WriteInt(f, 1)); ASSERT(F.res = D.res); ASSERT(F.WriteInt(g, 2)); ASSERT(F.res = D.res);
  Raw.Close(f); ASSERT(F.WriteInt(g, 3)); ASSERT(F.res = D.res); Raw.Close(g);
  Raw.Open(f, "alpha"); ASSERT(F.ReadInt(f, x)); ASSERT(F.res = D.res); ASSERT(x = 1); Raw.Close(f);
  Raw.Open(g, "beta"); ASSERT(F.ReadInt(g, x)); ASSERT(F.res = D.res); ASSERT(x = 2);
  ASSERT(F.ReadInt(g, x)); ASSERT(F.res = D.res); ASSERT(x = 3); Raw.Close(g);
  Raw.Delete("alpha"); ASSERT(D.res = D.OK); Raw.Delete("beta"); ASSERT(D.res = D.OK);
  Raw.Create(f, "badbool"); ASSERT(F.WriteByte(f, 2)); ASSERT(F.res = D.res); Raw.Seek(f, 0); ASSERT(D.res = D.OK);
  yes := TRUE; ASSERT(~F.ReadBoolean(f, yes)); ASSERT(F.res = D.res);
  ASSERT((D.res = D.Corrupt) & yes & (f.pos = 1)); Raw.Close(f); Raw.Delete("badbool"); ASSERT(D.res = D.OK);

  Raw.Create(f, "blob"); ASSERT(f.open);
  FOR i := 0 TO 4095 DO data[i] := i MOD 251 END;
  n := Raw.Write(f, data, 4096); ASSERT((n = 4096) & (f.size = 4096));
  Raw.Seek(f, 1019); ASSERT(D.res = D.OK); n := Raw.Read(f, actual, 2000); ASSERT(n = 2000);
  FOR i := 0 TO 1999 DO ASSERT(actual[i] = (1019 + i) MOD 251) END;
  patch[0] := 77; patch[1] := 78; patch[2] := 79;
  Raw.Seek(f, 1023); ASSERT(D.res = D.OK); n := Raw.Write(f, patch, 3);
  ASSERT((n = 3) & (f.size = 4096)); Raw.Seek(f, 0); ASSERT(D.res = D.OK);
  n := Raw.Read(f, actual, 4096); ASSERT(n = 4096);
  FOR i := 0 TO 4095 DO
    IF (i >= 1023) & (i <= 1025) THEN ASSERT(actual[i] = patch[i - 1023])
    ELSE ASSERT(actual[i] = i MOD 251)
    END
  END;
  n := Raw.Write(f, patch, 3); ASSERT((n = 3) & (f.size = 4099));
  Raw.Seek(f, 4090); ASSERT(D.res = D.OK); n := Raw.Read(f, actual, 20);
  ASSERT((n = 9) & (D.res = D.EndOfFile) & (actual[6] = 77) & (actual[8] = 79));
  Raw.Seek(f, 4096); ASSERT(D.res = D.OK); x := 999; ASSERT(~F.ReadInt(f, x)); ASSERT(F.res = D.res);
  ASSERT((D.res = D.EndOfFile) & (x = 999) & (f.pos = 4096));
  (*Warm the four-sector working set after the earlier boundary reads.*)
  FOR i := 1 TO 4 DO Raw.Seek(f, 0); ASSERT(D.res = D.OK); n := Raw.Read(f, actual, 1) END;
  before := SDDrive.reads;
  FOR i := 1 TO 8 DO Raw.Seek(f, 0); ASSERT(D.res = D.OK); n := Raw.Read(f, actual, 1) END;
  ASSERT(SDDrive.reads = before); Raw.Close(f);

  (*Opaque records use byte arrays; COPY's count is in words on RISC5.*)
  FOR i := 0 TO 7 DO raw[i] := 0 END;
  SYSTEM.COPY(SYSTEM.ADR(raw), SYSTEM.ADR(packet), 2);
  packet.id := -314159; packet.flag := TRUE; packet.ch := "R";
  SYSTEM.COPY(SYSTEM.ADR(packet), SYSTEM.ADR(raw), 2);
  Raw.Create(f, "record"); n := Raw.Write(f, raw, 8); ASSERT(n = 8);
  Raw.Seek(f, 0); ASSERT(D.res = D.OK); n := Raw.Read(f, raw, 8); ASSERT(n = 8);
  SYSTEM.COPY(SYSTEM.ADR(raw), SYSTEM.ADR(decoded), 2);
  ASSERT((decoded.id = -314159) & decoded.flag & (decoded.ch = "R")); Raw.Close(f);

  (*More than two directory pages, then deletion and tombstone reuse.*)
  FOR i := 0 TO 39 DO Name(i); Raw.Create(f, name); ASSERT(f.open); Raw.Close(f) END;
  D.Unmount(); ASSERT(D.res = D.OK); D.Mount(); ASSERT(D.res = D.OK);
  FOR i := 0 TO 39 DO Name(i); Raw.Open(f, name); ASSERT(f.open); Raw.Close(f) END;
  Name(10); Raw.Delete(name); ASSERT(D.res = D.OK); Raw.Open(f, name);
  ASSERT((~f.open) & (D.res = D.NotFound));
  Raw.Create(f, "replacement"); ASSERT(f.open); Raw.Close(f);
  Raw.Delete("blob"); ASSERT(D.res = D.OK); Raw.Delete("record"); ASSERT(D.res = D.OK); D.Unmount(); ASSERT(D.res = D.OK);

  (*Repeated format/remount with the fixed four-sector cache.*)
  FOR k := 1 TO 3 DO
    SDDrive.Reset(16); D.Format(16); ASSERT(D.res = D.OK);
    Raw.Create(f, "cache"); ASSERT(F.WriteInt(f, -1234567)); ASSERT(F.res = D.res); Raw.Close(f);
    D.Unmount(); ASSERT(D.res = D.OK); D.Mount(); ASSERT(D.res = D.OK); Raw.Open(f, "cache");
    ASSERT(F.ReadInt(f, x)); ASSERT(F.res = D.res); ASSERT(x = -1234567); Raw.Close(f); D.Unmount(); ASSERT(D.res = D.OK)
  END;

  (*Out-of-space writes report their prefix; deletion reuses all file pages.*)
  SDDrive.Reset(7); D.Format(7); ASSERT(D.res = D.OK); Raw.Create(f, "full");
  n := Raw.Write(f, data, 4096);
  ASSERT((n = 3072) & (D.res = D.NoSpace) & (f.size = 3072)); Raw.Close(f);
  Raw.Delete("full"); ASSERT(D.res = D.OK); Raw.Create(f, "again");
  n := Raw.Write(f, data, 3072); ASSERT((n = 3072) & (D.res = D.OK)); Raw.Close(f);
  D.Unmount(); ASSERT(D.res = D.OK); D.Mount(); ASSERT(D.res = D.OK); Raw.Open(f, "again");
  n := Raw.Read(f, actual, 4096); ASSERT((n = 3072) & (D.res = D.EndOfFile));
  FOR i := 0 TO 3071 DO ASSERT(actual[i] = data[i]) END;
  Raw.Close(f); D.Unmount(); ASSERT(D.res = D.OK);

  (*No-space while allocating either index level still leaves deletable files.*)
  FOR k := 3 TO 4 DO
    SDDrive.Reset(k); D.Format(k); ASSERT(D.res = D.OK); Raw.Create(f, "empty");
    n := Raw.Write(f, patch, 1); ASSERT((n = 0) & (D.res = D.NoSpace) & (f.size = 0));
    Raw.Close(f); Raw.Open(f, "empty"); ASSERT((f.open) & (f.size = 0)); Raw.Close(f);
    Raw.Delete("empty"); ASSERT(D.res = D.OK); Raw.Create(f, "reused");
    n := Raw.Write(f, patch, 1); ASSERT((n = 0) & (D.res = D.NoSpace));
    Raw.Close(f); D.Unmount(); ASSERT(D.res = D.OK)
  END;

  (*A generated, valid large image exercises a new root page and leaf link
    on append, without storing the 66 MB prefix in simulator RAM.*)
  SDDrive.LargeImage(FALSE); D.Mount(); ASSERT(D.res = D.OK); Raw.Open(f, "large");
  boundary := 64262 * SDDrive.SectorSize;
  ASSERT(f.size = boundary); Raw.Seek(f, boundary); ASSERT(D.res = D.OK);
  n := Raw.Write(f, patch, 3); ASSERT((n = 3) & (f.size = boundary + 3)); Raw.Close(f);
  D.Unmount(); ASSERT(D.res = D.OK); D.Mount(); ASSERT(D.res = D.OK); Raw.Open(f, "large");
  Raw.Seek(f, boundary - 1); ASSERT(D.res = D.OK); n := Raw.Read(f, actual, 4);
  ASSERT((n = 4) & (actual[0] = 64261 MOD 251));
  ASSERT((actual[1] = 77) & (actual[2] = 78) & (actual[3] = 79));
  Raw.Close(f); D.Unmount(); ASSERT(D.res = D.OK);

  (*Full signed-size limit and seeking across 33 linked root pages.*)
  SDDrive.LargeImage(TRUE); D.Mount(); ASSERT(D.res = D.OK); Raw.Open(f, "large");
  ASSERT(f.size = Raw.MaxFileSize); Raw.Seek(f, Raw.MaxFileSize); ASSERT(D.res = D.OK);
  n := Raw.Write(f, patch, 1);
  ASSERT((n = 0) & (D.res = D.TooLarge) & (f.size = Raw.MaxFileSize));
  Raw.Seek(f, Raw.MaxFileSize - 3); ASSERT(D.res = D.OK); n := Raw.Read(f, actual, 4);
  ASSERT((n = 3) & (D.res = D.EndOfFile));
  ASSERT((actual[0] = 2097151 MOD 251) & (actual[2] = actual[0]));
  Raw.Seek(f, Raw.MaxFileSize - 2); ASSERT(D.res = D.OK); n := Raw.Write(f, patch, 3);
  ASSERT((n = 2) & (D.res = D.TooLarge) & (f.pos = Raw.MaxFileSize));
  Raw.Seek(f, Raw.MaxFileSize - 3); ASSERT(D.res = D.OK); n := Raw.Read(f, actual, 4);
  ASSERT((n = 3) & (actual[1] = 77) & (actual[2] = 78));
  Raw.Close(f); D.Unmount(); ASSERT(D.res = D.OK);
  (*A typed write can fail after transferring a one-byte prefix.*)
  SDDrive.Reset(5); D.Format(5); ASSERT(D.res = D.OK); Raw.Create(f, "partial");
  n := Raw.Write(f, data, 1023); ASSERT(n = 1023);
  ASSERT(~F.WriteInt(f, 12345)); ASSERT(F.res = D.NoSpace); ASSERT(F.res = D.res);
  ASSERT((f.pos = 1024) & (f.size = 1024));
  Raw.Close(f); D.Unmount(); ASSERT(D.res = D.OK);
  Out.String("FlatFilesTest PASS"); Out.Ln; Main.Abort
END FlatFilesTest.
