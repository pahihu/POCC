MODULE LZ77Test;
  IMPORT Main, MainDebug, Out, WatchDog, SDCard, D := FlatDrive,
    Raw := FlatDir, F := FlatFiles, LZ77, UART;

  VAR source, packed, dest: F.File;
    block: ARRAY 256 OF BYTE;

  PROCEDURE Put(VAR f: F.File; b: BYTE);
    VAR ok: BOOLEAN;
  BEGIN ok := F.WriteByte(f, b); ASSERT(ok)
  END Put;

  PROCEDURE Fetch(VAR f: F.File): INTEGER;
    VAR b: BYTE; ok: BOOLEAN; value: INTEGER;
  BEGIN
    ok := F.ReadByte(f, b); ASSERT(ok); value := b
    RETURN value
  END Fetch;

  PROCEDURE Write(VAR f: F.File; size, style: INTEGER);
    VAR offset, n, i, seed, written: INTEGER;
  BEGIN
    offset := 0; seed := 42;
    WHILE offset < size DO
      n := size-offset; IF n > LEN(block) THEN n := LEN(block) END;
      FOR i := 0 TO n-1 DO
        IF style = 0 THEN block[i] := 41H
        ELSIF style = 1 THEN block[i] := (offset+i) MOD 9
        ELSE
          seed := (seed*25173+13849) MOD 65536; block[i] := seed DIV 256
        END
      END;
      written := Raw.Write(f, block, n); ASSERT((written = n) & (D.res = D.OK));
      INC(offset, n)
    END
  END Write;

  PROCEDURE Drop(VAR f: F.File; name: ARRAY OF CHAR);
  BEGIN
    Raw.Close(f); ASSERT(D.res = D.OK);
    Raw.DeleteExact(name, NIL); ASSERT(D.res = D.OK)
  END Drop;

  PROCEDURE Bytes(VAR f: F.File; data: ARRAY OF CHAR; n: INTEGER);
    VAR i: INTEGER;
  BEGIN FOR i := 0 TO n-1 DO Put(f, ORD(data[i])) END
  END Bytes;

  PROCEDURE Expect(VAR f: F.File; data: ARRAY OF CHAR; n: INTEGER);
    VAR i: INTEGER;
  BEGIN FOR i := 0 TO n-1 DO ASSERT(Fetch(f) = ORD(data[i])) END
  END Expect;

  PROCEDURE RoundTrip(size, style: INTEGER);
    VAR endFirst, i, value: INTEGER;
  BEGIN
    Raw.Create(source, "source"); ASSERT(D.res = D.OK);
    Raw.Create(packed, "packed"); ASSERT(D.res = D.OK);
    Raw.Create(dest, "restored"); ASSERT(D.res = D.OK);
    Put(source, 11); Write(source, size, style);
    Put(packed, 22); Put(dest, 33);
    Raw.Seek(source, 1); ASSERT(D.res = D.OK);
    LZ77.Compress(packed, source);
    ASSERT((LZ77.res = LZ77.OK) & (source.pos = source.size));
    endFirst := packed.pos;
    IF (size >= 4096) & (style = 1) THEN ASSERT(endFirst < size DIV 4) END;
    LZ77.Compress(packed, source);
    ASSERT((LZ77.res = LZ77.OK) & (packed.size = endFirst+13));

    Raw.Seek(packed, 1); ASSERT(D.res = D.OK);
    IF size = 5 THEN
      Expect(packed, $4C5A3737010500000000418101004601D40300$, 18);
      ASSERT(packed.pos = endFirst);
      Raw.Seek(packed, 1); ASSERT(D.res = D.OK)
    END;
    LZ77.Decompress(dest, packed);
    ASSERT((LZ77.res = LZ77.OK) & (dest.size = size+1) & (packed.pos = endFirst));
    LZ77.Decompress(dest, packed);
    ASSERT((LZ77.res = LZ77.OK) & (dest.size = size+1) & (packed.pos = packed.size));
    Raw.Seek(source, 1); ASSERT(D.res = D.OK);
    Raw.Seek(dest, 0); ASSERT(D.res = D.OK); ASSERT(Fetch(dest) = 33);
    FOR i := 1 TO size DO value := Fetch(source); ASSERT(Fetch(dest) = value) END;
    ASSERT((source.pos = source.size) & (dest.pos = dest.size));

    Raw.Seek(dest, 0); ASSERT(D.res = D.OK);
    LZ77.Compress(dest, source); ASSERT(LZ77.res = LZ77.BadArgument);
    LZ77.Compress(source, source); ASSERT(LZ77.res = LZ77.BadArgument);
    Drop(source, "source"); Drop(packed, "packed"); Drop(dest, "restored")
  END RoundTrip;

  PROCEDURE FullDistance;
    VAR i, j: INTEGER;
  BEGIN
    Raw.Create(packed, "packed"); ASSERT(D.res = D.OK);
    Raw.Create(dest, "restored"); ASSERT(D.res = D.OK);
    (*2048 literal zeros followed by a four-byte match at distance 2048.*)
    Bytes(packed, $4C5A3737010408000000$, 9);
    FOR i := 1 TO 16 DO
      Put(packed, 127);
      FOR j := 1 TO 128 DO Put(packed, 0) END
    END;
    Bytes(packed, $8100080100040800$, 7);
    Raw.Seek(packed, 0); ASSERT(D.res = D.OK);
    LZ77.Decompress(dest, packed);
    ASSERT((LZ77.res = LZ77.OK) & (dest.size = 2052) & (packed.pos = packed.size));
    Raw.Seek(dest, 0); ASSERT(D.res = D.OK);
    FOR i := 1 TO 2052 DO ASSERT(Fetch(dest) = 0) END;
    Drop(packed, "packed"); Drop(dest, "restored")
  END FullDistance;

  PROCEDURE Bad(data: ARRAY OF CHAR; n: INTEGER);
  BEGIN
    Raw.Create(packed, "packed"); ASSERT(D.res = D.OK);
    Raw.Create(dest, "restored"); ASSERT(D.res = D.OK);
    Bytes(packed, data, n); Raw.Seek(packed, 0); ASSERT(D.res = D.OK);
    LZ77.Decompress(dest, packed); ASSERT(LZ77.res = LZ77.Corrupt);
    Drop(packed, "packed"); Drop(dest, "restored")
  END Bad;

BEGIN
  Out.Init(UART.PutCh); WatchDog.Disable; SDCard.Reset(256);
  D.Format(256); ASSERT(D.res = D.OK);
  Raw.Init(source); Raw.Init(packed); Raw.Init(dest);
  LZ77.Compress(packed, source); ASSERT(LZ77.res = LZ77.Closed);
  RoundTrip(0, 0); RoundTrip(1, 0); RoundTrip(5, 0);
  RoundTrip(128, 2); RoundTrip(129, 2);
  RoundTrip(4300, 2); RoundTrip(4500, 1); FullDistance;
  Bad($4C5A3738010000000000$, 9);
  Bad($4C5A3737020000000000$, 9);
  Bad($4C5A3737010000008000$, 9);
  Bad($4C5A3737010300000080010000$, 12);
  Bad($4C5A3737010100000001414200$, 12);
  Bad($4C5A37370102000000014100$, 11);
  Bad($4C5A3737010100000000414200430000$, 15);
  Bad($4C5A37370100000000010000$, 11);
  Out.String("LZ77Test PASS"); Out.Ln; Main.Abort
END LZ77Test.
