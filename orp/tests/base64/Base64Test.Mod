MODULE Base64Test;
  IMPORT Main, MainDebug, Out, UART, B := Base64;

  VAR input, output: ARRAY 256 OF BYTE;
    encoded: ARRAY 345 OF CHAR;
    shortText: ARRAY 4 OF CHAR;
    exactText: ARRAY 5 OF CHAR;
    unterminated: ARRAY 4 OF CHAR;
    shortData: ARRAY 2 OF BYTE;
    i: INTEGER;

  PROCEDURE Vector(plain, expected: ARRAY OF CHAR; n, width: INTEGER);
    VAR i: INTEGER;
  BEGIN
    FOR i := 0 TO n - 1 DO input[i] := ORD(plain[i]) END;
    ASSERT(B.Encode(input, n, encoded) = width);
    ASSERT((encoded = expected) & (encoded[width] = 0X));
    ASSERT(B.Decode(expected, output) = n);
    FOR i := 0 TO n - 1 DO ASSERT(output[i] = input[i]) END
  END Vector;

BEGIN
  Out.Init(UART.PutCh);
  Vector("", "", 0, 0);
  Vector("f", "Zg==", 1, 4);
  Vector("fo", "Zm8=", 2, 4);
  Vector("foo", "Zm9v", 3, 4);
  Vector("foob", "Zm9vYg==", 4, 8);
  Vector("fooba", "Zm9vYmE=", 5, 8);
  Vector("foobar", "Zm9vYmFy", 6, 8);

  input[0] := 0; input[1] := 251; input[2] := 255;
  ASSERT(B.Encode(input, 3, exactText) = 4);
  ASSERT(exactText = "APv/");
  ASSERT(B.Decode("APv/", output) = 3);
  ASSERT((output[0] = 0) & (output[1] = 251) & (output[2] = 255));
  ASSERT(B.Decode("+/8=", shortData) = 2);
  ASSERT((shortData[0] = 251) & (shortData[1] = 255));
  ASSERT(B.Decode("//8=", shortData) = 2);
  ASSERT((shortData[0] = 255) & (shortData[1] = 255));

  FOR i := 0 TO 255 DO input[i] := i END;
  ASSERT(B.Encode(input, 256, encoded) = 344);
  ASSERT(encoded[344] = 0X);
  ASSERT(B.Decode(encoded, output) = 256);
  FOR i := 0 TO 255 DO ASSERT(output[i] = input[i]) END;

  shortText := "old"; shortData[0] := 42;
  ASSERT(B.Encode(input, 1, shortText) = B.NoSpace);
  ASSERT(B.Encode(input, -1, shortText) = B.Invalid);
  ASSERT(B.Encode(input, 257, shortText) = B.Invalid);
  ASSERT(shortText = "old");
  ASSERT(B.Decode("Zm9v", shortData) = B.NoSpace);
  ASSERT(shortData[0] = 42);

  ASSERT(B.Decode("Zg", output) = B.Invalid);
  ASSERT(B.Decode("Zg= ", output) = B.Invalid);
  ASSERT(B.Decode("Zg==Zg==", output) = B.Invalid);
  ASSERT(B.Decode("Zg=A", output) = B.Invalid);
  ASSERT(B.Decode("Z===", output) = B.Invalid);
  ASSERT(B.Decode("Z!8=", output) = B.Invalid);
  ASSERT(B.Decode("Zm-/", output) = B.Invalid);
  ASSERT(B.Decode("Zm_/", output) = B.Invalid);
  ASSERT(B.Decode("Zh==", output) = B.Invalid);
  ASSERT(B.Decode("Zm9=", output) = B.Invalid);
  FOR i := 0 TO 3 DO unterminated[i] := "A" END;
  ASSERT(B.Decode(unterminated, output) = B.Invalid);
  Out.String("Base64Test PASS"); Out.Ln; Main.Abort
END Base64Test.
