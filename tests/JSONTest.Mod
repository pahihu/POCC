MODULE JSONTest;
  IMPORT Main, MainDebug, Out, JSON;

  (*The document contains nested values, UTF-8, escaped names and an empty key.*)
  CONST doc = $20 09 7B 22 66 6F 6F 22 20 3A 20 7B 22 62 61 72 22 20 3A 20 5B 31 2C 22 74 77 6F 22 2C 20 7B 22 62 61 7A 22 3A 2D 31 2E 32 35 65 2B 32 7D 20 5D 7D 2C 20 22 5C 75 30 30 36 62 22 3A 74 72 75 65 2C 22 5C 75 44 38 33 44 5C 75 44 45 30 30 22 3A 66 61 6C 73 65 2C 22 63 61 66 C3 A9 22 3A 6E 75 6C 6C 2C 22 61 5C 2F 62 22 20 3A 20 5B 5D 20 2C 22 22 3A 7B 7D 7D 20 0D 0A 00$;
  VAR pos, len, type, cursor, i: INTEGER; pair: JSON.Pair;
    dest: ARRAY 160 OF CHAR; small: ARRAY 3 OF CHAR; full: ARRAY 4 OF CHAR;
    nesting: ARRAY 80 OF CHAR;

  PROCEDURE Check(text: ARRAY OF CHAR; expected: INTEGER);
  BEGIN
    JSON.Validate(text); ASSERT(JSON.res = expected)
  END Check;

  PROCEDURE Found(text, path, expected: ARRAY OF CHAR; kind: INTEGER);
  BEGIN
    JSON.Search(text, path, pos, len, type);
    ASSERT((JSON.res = JSON.done) & (type = kind));
    JSON.Extract(text, pos, len, dest);
    ASSERT((JSON.res = JSON.done) & (dest = expected))
  END Found;

  PROCEDURE Missing(path: ARRAY OF CHAR);
  BEGIN
    JSON.Search(doc, path, pos, len, type);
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
  JSON.Search("[1,", "[1]", pos, len, type);
  ASSERT((JSON.res = JSON.partial) & (pos = -1) & (type = JSON.invalid));

  cursor := 0;
  JSON.Iterate(doc, cursor, pair);
  ASSERT((JSON.res = JSON.done) & (pair.keyPos = 4) & (pair.keyLen = 3) &
    (pair.type = JSON.object));
  JSON.Extract(doc, pair.keyPos, pair.keyLen, dest);
  ASSERT((JSON.res = JSON.done) & (dest = "foo"));
  JSON.Iterate(doc, cursor, pair);
  ASSERT((JSON.res = JSON.done) & (pair.keyLen = 6) & (pair.type = JSON.true));
  JSON.Extract(doc, pair.keyPos, pair.keyLen, dest);
  ASSERT((JSON.res = JSON.done) & (dest = $5C 75 30 30 36 62 00$));
  FOR i := 1 TO 4 DO JSON.Iterate(doc, cursor, pair); ASSERT(JSON.res = JSON.done) END;
  ASSERT((pair.keyLen = 0) & (pair.keyPos >= 0) & (pair.type = JSON.object));
  JSON.Iterate(doc, cursor, pair);
  ASSERT((JSON.res = JSON.notFound) & (pair.valuePos = -1));

  JSON.Search(doc, "foo.bar", cursor, len, type); ASSERT(JSON.res = JSON.done);
  JSON.Iterate(doc, cursor, pair);
  ASSERT((JSON.res = JSON.done) & (pair.type = JSON.number) & (pair.valueLen = 1) &
    (pair.keyPos = -1) & (pair.keyLen = 0));
  JSON.Iterate(doc, cursor, pair);
  ASSERT((JSON.res = JSON.done) & (pair.type = JSON.string) & (pair.valueLen = 5) &
    (pair.keyPos = -1));
  JSON.Iterate(doc, cursor, pair);
  ASSERT((JSON.res = JSON.done) & (pair.type = JSON.object));
  JSON.Iterate(doc, cursor, pair); ASSERT(JSON.res = JSON.notFound);
  JSON.Iterate(doc, cursor, pair); ASSERT(JSON.res = JSON.notFound);

  cursor := 0; JSON.Iterate("[  ]", cursor, pair);
  ASSERT((JSON.res = JSON.notFound) & (cursor = 3));
  cursor := 0; JSON.Iterate("{  }", cursor, pair); ASSERT(JSON.res = JSON.notFound);
  cursor := 0; JSON.Iterate("[1", cursor, pair);
  ASSERT((JSON.res = JSON.partial) & (cursor = 0));
  cursor := -1; JSON.Iterate("[]", cursor, pair); ASSERT(JSON.res = JSON.illegal);
  small := "ok"; JSON.Extract("value", 0, 3, small);
  ASSERT((JSON.res = JSON.partial) & (small = "ok"));
  JSON.Extract("value", 7FFFFFFFH, 1, small);
  ASSERT((JSON.res = JSON.illegal) & (small = "ok"));
  JSON.Extract("value", 1, 2, small);
  ASSERT((JSON.res = JSON.done) & (small = "al"));

  Out.String("JSONTest PASS"); Out.Ln; Main.Abort
END JSONTest.
