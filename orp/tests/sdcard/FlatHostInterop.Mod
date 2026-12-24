MODULE FlatHostInterop;
  IMPORT Main, MainDebug, Out, UART, WatchDog, D := FlatDrive, Dir := FlatDir;

  CONST Boundary = 253 * 254 * D.SectorSize;
  VAR file: Dir.File; data: ARRAY 4 OF BYTE; n: INTEGER;
BEGIN
  Out.Init(UART.PutCh); WatchDog.Disable;
  D.Mount; ASSERT(D.res = D.OK);
  Dir.OpenExact(file, "large.bin");
  ASSERT(file.open & (file.size = Boundary + 3));
  Dir.Seek(file, Boundary - 1); ASSERT(D.res = D.OK);
  n := Dir.Read(file, data, LEN(data));
  ASSERT((n = 4) & (data[0] = 201) & (data[1] = 17) & (data[2] = 33) & (data[3] = 49));
  Dir.Seek(file, 0); ASSERT(D.res = D.OK);
  n := Dir.Read(file, data, 1); ASSERT((n = 1) & (data[0] = 123));
  Dir.Seek(file, file.size); ASSERT(D.res = D.OK);
  data[0] := 88; n := Dir.Write(file, data, 1); ASSERT(n = 1);
  Dir.Close(file); ASSERT(D.res = D.OK);
  Dir.DeleteExact("remove.me", NIL); ASSERT(D.res = D.OK);
  Dir.Create(file, "guest.bin"); ASSERT(D.res = D.OK);
  data[0] := 0; data[1] := 255; data[2] := 13; data[3] := 10;
  n := Dir.Write(file, data, LEN(data)); ASSERT(n = LEN(data));
  Dir.Close(file); ASSERT(D.res = D.OK);
  D.Unmount; ASSERT(D.res = D.OK);
  Out.String("FlatHostInterop PASS"); Out.Ln; Main.Abort
END FlatHostInterop.
