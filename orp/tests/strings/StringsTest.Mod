MODULE StringsTest;
  IMPORT Main, MainDebug, Out, UART, S := Strings;

  VAR text: ARRAY 12 OF CHAR;
    small: ARRAY 5 OF CHAR;
    raw: ARRAY 3 OF CHAR;
    empty: ARRAY 1 OF CHAR;

  PROCEDURE Expect(text, expected: ARRAY OF CHAR);
    VAR i, n: INTEGER;
  BEGIN
    n := S.Length(expected);
    ASSERT(S.Length(text) = n);
    ASSERT((n < LEN(text)) & (text[n] = 0X));
    FOR i := 0 TO n - 1 DO ASSERT(text[i] = expected[i]) END
  END Expect;

BEGIN
  Out.Init(UART.PutCh);
  ASSERT(S.Length("") = 0); ASSERT(S.Length("abc") = 3);
  raw[0] := "a"; raw[1] := "b"; raw[2] := "c";
  ASSERT(S.Length(raw) = 3);
  text := "abef"; S.Insert("cd", 2, text); Expect(text, "abcdef");
  S.Insert("0", 0, text); Expect(text, "0abcdef");
  S.Append("!", text); Expect(text, "0abcdef!");
  S.Insert("", 4, text); Expect(text, "0abcdef!");
  small := "abcd"; S.Insert("XYZ", 2, small); Expect(small, "abXY");
  small := "abcd"; S.Insert("Z", 1, small); Expect(small, "aZbc");
  small := "ab"; S.Append("cdef", small); Expect(small, "abcd");
  empty := ""; S.Insert("abc", 0, empty); Expect(empty, "");

  text := "abcdef"; S.Delete(text, 2, 2); Expect(text, "abef");
  S.Delete(text, 1, 99); Expect(text, "a");
  S.Delete(text, 1, 1); Expect(text, "a");
  S.Delete(text, 0, 0); Expect(text, "a");
  S.Delete(text, 0, 1); Expect(text, "");
  S.Delete(raw, 1, 0); Expect(raw, "ab");

  text := "abcdef"; S.Replace("XY", 2, text); Expect(text, "abXYef");
  S.Replace("", 1, text); Expect(text, "abXYef");
  S.Replace("1234", 4, text); Expect(text, "abXY1234");
  S.Replace("!", 8, text); Expect(text, "abXY1234!");
  small := "ab"; S.Replace("WXYZ", 1, small); Expect(small, "aWXY");

  S.Extract("abcdef", 1, 3, text); Expect(text, "bcd");
  S.Extract("abcdef", 4, 99, text); Expect(text, "ef");
  S.Extract("abcdef", 6, 99, text); Expect(text, "");
  S.Extract("abcdef", 0, 99, small); Expect(small, "abcd");
  S.Extract("abcdef", 1, 0, small); Expect(small, "");

  ASSERT(S.Pos("aba", "ababa", 0) = 0);
  ASSERT(S.Pos("aba", "ababa", 1) = 2);
  ASSERT(S.Pos("aba", "ababa", 3) = -1);
  ASSERT(S.Pos("abcd", "abc", 0) = -1);
  ASSERT(S.Pos("Ab", "abc", 0) = -1);
  ASSERT(S.Pos("", "abc", 3) = 3);
  ASSERT(S.Pos("", "abc", 4) = -1);
  ASSERT(S.Pos("", "", 0) = 0);
  ASSERT(S.Pos("a", "abc", -1) = -1);

  text := "aAz-09"; text[7] := "b"; S.Cap(text);
  Expect(text, "AAZ-09"); ASSERT(text[7] = "b");

  text := "abc"; S.Insert(text, 1, text); Expect(text, "aabcbc");
  text := "abcd"; S.Append(text, text); Expect(text, "abcdabcd");
  text := "abc"; S.Replace(text, 1, text); Expect(text, "aabc");
  text := "abcd"; S.Extract(text, 1, 2, text); Expect(text, "bc");

  Out.String("StringsTest PASS"); Out.Ln; Main.Abort
END StringsTest.
