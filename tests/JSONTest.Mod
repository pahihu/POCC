MODULE JSONTest;
  IMPORT Main, MainDebug, Out, Riders, StringRiders, SDCard,
    Drive := FlatDrive, Dir := FlatDir, FlatFiles, FlatFileRiders, UTF8, JSON;

  (*The document contains nested values, UTF-8, escaped names and an empty key.*)
  CONST doc = $20 09 7B 22 66 6F 6F 22 20 3A 20 7B 22 62 61 72 22 20 3A 20 5B 31 2C 22 74 77 6F 22 2C 20 7B 22 62 61 7A 22 3A 2D 31 2E 32 35 65 2B 32 7D 20 5D 7D 2C 20 22 5C 75 30 30 36 62 22 3A 74 72 75 65 2C 22 5C 75 44 38 33 44 5C 75 44 45 30 30 22 3A 66 61 6C 73 65 2C 22 63 61 66 C3 A9 22 3A 6E 75 6C 6C 2C 22 61 5C 2F 62 22 20 3A 20 5B 5D 20 2C 22 22 3A 7B 7D 7D 20 0D 0A 00$;
  TYPE CustomRider = RECORD (Riders.Rider)
    failAt: INTEGER
  END;

  VAR r: StringRiders.Rider;
    pos, len, type, cursor, i: INTEGER; pair: JSON.Pair;
    dest: ARRAY 160 OF CHAR; small: ARRAY 3 OF CHAR; full: ARRAY 4 OF CHAR;
    nesting: ARRAY 80 OF CHAR;

  PROCEDURE CheckUTF8;
    VAR d: UTF8.Decoder;
  BEGIN
    UTF8.Init(d); ASSERT(UTF8.Feed(d, 0) = 0);
    ASSERT(UTF8.Feed(d, 0F4H) = UTF8.more);
    ASSERT(UTF8.Feed(d, 8FH) = UTF8.more);
    ASSERT(UTF8.Feed(d, 0BFH) = UTF8.more);
    ASSERT(UTF8.Feed(d, 0BFH) = 10FFFFH);
    ASSERT(UTF8.Feed(d, 0F4H) = UTF8.more);
    ASSERT(UTF8.Feed(d, 90H) = UTF8.invalid);
    ASSERT(UTF8.Feed(d, ORD("x")) = ORD("x"));
    UTF8.InitOptions(d, {UTF8.rejectNul});
    ASSERT(UTF8.Feed(d, 0) = UTF8.invalid);
    ASSERT(UTF8.Feed(d, 0C2H) = UTF8.more);
    ASSERT(UTF8.Feed(d, 80H) = 80H);
    ASSERT(UTF8.Feed(d, 0) = UTF8.invalid);
    UTF8.Init(d); ASSERT(UTF8.Feed(d, 0) = 0)
  END CheckUTF8;

  PROCEDURE Check(text: ARRAY OF CHAR; expected: INTEGER);
  BEGIN
    StringRiders.Open(r, text); JSON.Validate(r); ASSERT(JSON.res = expected)
  END Check;

  PROCEDURE FoundRider(VAR input: Riders.Rider; path, expected: ARRAY OF CHAR; kind: INTEGER);
  BEGIN
    JSON.Search(input, path, pos, len, type);
    ASSERT((JSON.res = JSON.done) & (type = kind));
    JSON.Extract(input, pos, len, dest);
    ASSERT((JSON.res = JSON.done) & (dest = expected))
  END FoundRider;

  PROCEDURE Found(text, path, expected: ARRAY OF CHAR; kind: INTEGER);
  BEGIN
    Check(text, JSON.done); FoundRider(r, path, expected, kind)
  END Found;

  PROCEDURE Missing(path: ARRAY OF CHAR);
  BEGIN
    Check(doc, JSON.done); JSON.Search(r, path, pos, len, type);
    ASSERT((JSON.res = JSON.notFound) & (pos = -1) & (len = 0) & (type = JSON.invalid))
  END Missing;

  PROCEDURE Depth(n: INTEGER);
    VAR p, j: INTEGER;
  BEGIN
    (*Outer array, with an object at the deepest level.*)
    FOR j := 0 TO n-2 DO nesting[j] := "[" END;
    p := n-1; nesting[p] := "{"; nesting[p+1] := "}";
    FOR j := 1 TO n-1 DO nesting[p+1+j] := "]" END;
    nesting[n*2] := 0X
  END Depth;

  PROCEDURE CheckFile;
    CONST start = 255;
    VAR f: FlatFiles.File; input: FlatFileRiders.Rider;
      prefix: ARRAY Drive.SectorSize - 3 OF BYTE;
      source: ARRAY 160 OF CHAR; j, offset: INTEGER;
  BEGIN
    SDCard.Reset(32); Drive.Format(32); ASSERT(Drive.res = Drive.OK);
    Dir.Init(f); Dir.Create(f, "document.json"); ASSERT(f.open);
    FOR j := 0 TO start-1 DO prefix[j] := ORD("#") END;
    FOR j := start TO LEN(prefix)-1 DO prefix[j] := ORD(" ") END;
    ASSERT(Dir.Write(f, prefix, LEN(prefix)) = LEN(prefix));
    source := doc; j := 0;
    WHILE source[j] # 0X DO ASSERT(FlatFiles.WriteChar(f, source[j])); INC(j) END;
    Dir.Seek(f, start); ASSERT(Drive.res = Drive.OK);
    FlatFileRiders.Open(input, f);
    ASSERT(Dir.ReadAt(f, start-1, prefix, 1) = 1);
    ASSERT((Drive.res = Drive.OK) & (prefix[0] = ORD("#")) & (f.pos = start));
    ASSERT(Dir.ReadAt(f, -1, prefix, 1) = 0);
    ASSERT((Drive.res = Drive.BadArgument) & (f.pos = start));
    JSON.Validate(input); ASSERT(JSON.res = JSON.done);
    FoundRider(input, "foo.bar[3].baz", "-1.25e+2", JSON.number);
    FoundRider(input, $F0 9F 98 80 00$, "false", JSON.false);
    JSON.Search(input, "foo.bar", offset, len, type);
    ASSERT((JSON.res = JSON.done) & (offset > Drive.SectorSize));
    JSON.Iterate(input, offset, pair); ASSERT(JSON.res = JSON.done);
    JSON.Extract(input, pair.valuePos, pair.valueLen, dest);
    ASSERT((JSON.res = JSON.done) & (dest = "1"));
    ASSERT((input.pos = start) & (f.pos = start));
    ASSERT(Riders.Read(input) = ORD(" "));
    ASSERT((input.pos = start+1) & (f.pos = start));
    Riders.Set(input, input.length); ASSERT(Riders.Read(input) = Riders.eof);
    Dir.Seek(f, 0); Riders.Set(input, start);
    JSON.Validate(input); ASSERT((JSON.res = JSON.done) & (f.pos = 0));

    (*A NUL byte in a file is data, including after a complete value.*)
    Dir.Seek(f, f.size); ASSERT(FlatFiles.WriteChar(f, 0X));
    Dir.Seek(f, start); FlatFileRiders.Open(input, f);
    JSON.Validate(input); ASSERT(JSON.res = JSON.illegal);
    JSON.Extract(input, f.size-1, 1, dest); ASSERT((JSON.res = JSON.done) & (dest[0] = 0X));
    Dir.Close(f); JSON.Validate(input); ASSERT(JSON.res = JSON.ioError);
    FlatFileRiders.Open(input, f);
    JSON.Validate(input); ASSERT(JSON.res = JSON.ioError);
    Drive.Unmount(); ASSERT(Drive.res = Drive.OK)
  END CheckFile;

  PROCEDURE CustomByte(VAR base: Riders.Rider; offset: INTEGER): INTEGER;
    VAR sample: ARRAY 8 OF CHAR; code: INTEGER;
  BEGIN
    sample := "[17,23]"; code := ORD(sample[offset]);
    IF offset = base(CustomRider).failAt THEN code := Riders.error END
    RETURN code
  END CustomByte;

  PROCEDURE CheckCustom;
    VAR input: CustomRider;
  BEGIN
    input.failAt := -1; Riders.Init(input, 7, CustomByte);
    JSON.Validate(input); ASSERT(JSON.res = JSON.done);
    (*Searching for the first item or the root span can skip the second item.*)
    input.failAt := 4;
    FoundRider(input, "[1]", "17", JSON.number);
    JSON.Search(input, "", pos, len, type);
    ASSERT((JSON.res = JSON.done) & (pos = 0) & (len = 7) & (type = JSON.array));
    input.failAt := 3;
    JSON.Search(input, "[1]", pos, len, type);
    ASSERT((JSON.res = JSON.ioError) & (pos = -1) & (type = JSON.invalid));
    cursor := 0; JSON.Iterate(input, cursor, pair);
    ASSERT((JSON.res = JSON.ioError) & (cursor = 0) & (pair.type = JSON.invalid));
    input.failAt := -1; JSON.Validate(input); ASSERT(JSON.res = JSON.done)
  END CheckCustom;

BEGIN
  Check("{}", JSON.done);
  Check("[]", JSON.done);
  Check("[true,false,null,-0,0.0,12e-3,1E+7]", JSON.done);
  Check($7B 22 22 3A 20 22 5C 5C 5C 22 5C 2F 5C 62 5C 66 5C 6E 5C 72 5C 74 5C 75 30 30 30 30 22 7D 00$, JSON.done); (*'{"": "\\\\\\"\\/\\b\\f\\n\\r\\t\\u0000"}'*)
  Check($22 5C 75 44 38 30 30 22 00$, JSON.done); (*'"\\uD800"'*)
  Check($22 63 61 66 C3 A9 20 F0 9F 98 80 22 00$, JSON.done); (*'"caf\xe9 \U0001f600"'*)
  Check($20 09 0D 0A 20 2D 30 2E 31 32 35 45 2D 38 20 00$, JSON.done); (*' \t\r\n -0.125E-8 '*)
  Check("", JSON.partial);
  Check($20 0D 0A 00$, JSON.partial); (*' \r\n'*)
  Check("{", JSON.partial);
  Check($7B 22 78 22 00$, JSON.partial); (*'{"x"'*)
  Check($7B 22 78 22 3A 00$, JSON.partial); (*'{"x":'*)
  Check("[true,", JSON.partial);
  Check("[1", JSON.partial);
  Check($22 00$, JSON.partial); (*'"'*)
  Check($22 5C 00$, JSON.partial); (*'"\\'*)
  Check($22 5C 75 31 32 33 00$, JSON.partial); (*'"\\u123'*)
  Check("tru", JSON.partial);
  Check("-", JSON.partial);
  Check("1.", JSON.partial);
  Check("1e+", JSON.partial);
  Check("{x:0}", JSON.illegal);
  Check($7B 22 78 22 20 30 7D 00$, JSON.illegal); (*'{"x" 0}'*)
  Check("[1,]", JSON.illegal);
  Check($7B 22 78 22 3A 31 2C 7D 00$, JSON.illegal); (*'{"x":1,}'*)
  Check("[}", JSON.illegal);
  Check($7B 22 78 22 3A 31 5D 00$, JSON.illegal); (*'{"x":1]'*)
  Check("true false", JSON.illegal);
  Check("01", JSON.illegal);
  Check("-01", JSON.illegal);
  Check("+1", JSON.illegal);
  Check(".1", JSON.illegal);
  Check("1.e", JSON.illegal);
  Check("1eX", JSON.illegal);
  Check("truu", JSON.illegal);
  Check($22 5C 61 22 00$, JSON.illegal); (*'"\\a"'*)
  Check($22 5C 75 31 32 33 47 22 00$, JSON.illegal); (*'"\\u123G"'*)
  Check($22 78 0A 79 22 00$, JSON.illegal); (*'"x\ny"'*)
  Check($31 0B 00$, JSON.illegal); (*'1\x0b'*)
  Check($22 C2 00$, JSON.partial);
  Check($22 C0 80 22 00$, JSON.illegal);
  Check($22 F4 90 80 80 22 00$, JSON.illegal);
  Check($22 ED A0 80 22 00$, JSON.illegal);
  full[0] := "t"; full[1] := "r"; full[2] := "u"; full[3] := "e";
  Check(full, JSON.done);
  Depth(32); Check(nesting, JSON.done);
  Depth(33); Check(nesting, JSON.maxDepth);

  Found(doc, "", $7B 22 66 6F 6F 22 20 3A 20 7B 22 62 61 72 22 20 3A 20 5B 31 2C 22 74 77 6F 22 2C 20 7B 22 62 61 7A 22 3A 2D 31 2E 32 35 65 2B 32 7D 20 5D 7D 2C 20 22 5C 75 30 30 36 62 22 3A 74 72 75 65 2C 22 5C 75 44 38 33 44 5C 75 44 45 30 30 22 3A 66 61 6C 73 65 2C 22 63 61 66 C3 A9 22 3A 6E 75 6C 6C 2C 22 61 5C 2F 62 22 20 3A 20 5B 5D 20 2C 22 22 3A 7B 7D 7D 00$, JSON.object);
  ASSERT(pos = 2);
  Found(doc, "foo.bar[3].baz", "-1.25e+2", JSON.number);
  ASSERT((pos = 37) & (len = 8));
  Found(doc, "foo.bar[2]", $22 74 77 6F 22 00$, JSON.string);
  Found(doc, "k", "true", JSON.true);
  Found(doc, $F0 9F 98 80 00$, "false", JSON.false);
  Found(doc, $63 61 66 C3 A9 00$, "null", JSON.null);
  Found(doc, "a/b", "[]", JSON.array);
  Found("[ {}, [ 2, 3 ] ]", "[2][1]", "2", JSON.number);
  Found($7B 22 6B 22 3A 31 2C 22 6B 22 3A 32 7D 00$, "k", "1", JSON.number);
  Missing("foo.bar[0]"); Missing("foo.bar[4]"); Missing("foo.bar[-1]");
  Missing("foo.bar[2147483648]"); Missing("foo.bar[2]baz"); Missing("foo..bar");
  Missing("foo.bar[2]."); Missing("foo.bar.[1]"); Missing("foo.bar[1].baz");
  Missing("absent");
  Found($09 74 72 75 65 20 0D 0A 09 00$, "", "true", JSON.true);
  ASSERT((pos = 1) & (len = 4));

  Check(doc, JSON.done); cursor := 0;
  JSON.Iterate(r, cursor, pair);
  ASSERT((JSON.res = JSON.done) & (pair.keyPos = 4) & (pair.keyLen = 3) &
    (pair.type = JSON.object));
  JSON.Extract(r, pair.keyPos, pair.keyLen, dest);
  ASSERT((JSON.res = JSON.done) & (dest = "foo"));
  JSON.Iterate(r, cursor, pair);
  ASSERT((JSON.res = JSON.done) & (pair.keyLen = 6) & (pair.type = JSON.true));
  JSON.Extract(r, pair.keyPos, pair.keyLen, dest);
  ASSERT((JSON.res = JSON.done) & (dest = $5C 75 30 30 36 62 00$));
  FOR i := 1 TO 4 DO JSON.Iterate(r, cursor, pair); ASSERT(JSON.res = JSON.done) END;
  ASSERT((pair.keyLen = 0) & (pair.keyPos >= 0) & (pair.type = JSON.object));
  JSON.Iterate(r, cursor, pair);
  ASSERT((JSON.res = JSON.notFound) & (pair.valuePos = -1));

  JSON.Search(r, "foo.bar", cursor, len, type); ASSERT(JSON.res = JSON.done);
  JSON.Iterate(r, cursor, pair);
  ASSERT((JSON.res = JSON.done) & (pair.type = JSON.number) & (pair.valueLen = 1) &
    (pair.keyPos = -1) & (pair.keyLen = 0));
  JSON.Iterate(r, cursor, pair);
  ASSERT((JSON.res = JSON.done) & (pair.type = JSON.string) & (pair.valueLen = 5) &
    (pair.keyPos = -1));
  JSON.Iterate(r, cursor, pair);
  ASSERT((JSON.res = JSON.done) & (pair.type = JSON.object));
  JSON.Iterate(r, cursor, pair); ASSERT(JSON.res = JSON.notFound);
  JSON.Iterate(r, cursor, pair); ASSERT(JSON.res = JSON.notFound);

  cursor := 0; StringRiders.Open(r, "[  ]"); JSON.Iterate(r, cursor, pair);
  ASSERT((JSON.res = JSON.notFound) & (cursor = 3));
  cursor := 0; StringRiders.Open(r, "{  }"); JSON.Iterate(r, cursor, pair); ASSERT(JSON.res = JSON.notFound);
  cursor := 0; StringRiders.Open(r, "[1"); JSON.Iterate(r, cursor, pair);
  ASSERT((JSON.res = JSON.partial) & (cursor = 0));
  cursor := -1; StringRiders.Open(r, "[]"); JSON.Iterate(r, cursor, pair); ASSERT(JSON.res = JSON.illegal);
  small := "ok"; StringRiders.Open(r, "value"); JSON.Extract(r, 0, 3, small);
  ASSERT((JSON.res = JSON.partial) & (small = "ok"));
  JSON.Extract(r, 7FFFFFFFH, 1, small);
  ASSERT((JSON.res = JSON.illegal) & (small = "ok"));
  JSON.Extract(r, 1, 2, small);
  ASSERT((JSON.res = JSON.done) & (small = "al"));

  CheckFile; CheckCustom; CheckUTF8;
  Out.String("JSONTest PASS"); Out.Ln; Main.Abort
END JSONTest.
