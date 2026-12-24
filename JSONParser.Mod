MODULE JSONParser;
  IMPORT Riders, UTF8;
  CONST done* = 0; partial* = 1; illegal* = 3; bufferSmall* = 6; nul* = 7;
    invalid* = 0; string* = 1; number* = 2; true* = 3; false* = 4; null* = 5;
    object* = 6; array* = 7;

  (*Offsets delimiting the mantissa and the optional exponent marker.*)
  TYPE NumberParts* = RECORD
    whole*, point*, fraction*, exponent*: INTEGER
  END;

  (*Token operations take an absolute byte offset and leave the rider cursor
    in place. Initialize res to done; check text.failed for I/O errors.*)
  PROCEDURE At*(VAR r: Riders.Rider; pos: INTEGER): CHAR;
    VAR code: INTEGER; ch: CHAR;
  BEGIN
    code := Riders.At(r, pos); ch := 0X;
    (*Reserve 0X for end of input. A literal NUL is an illegal control byte.*)
    IF code = 0 THEN ch := 01X
    ELSIF code > 0 THEN ch := CHR(code)
    END
    RETURN ch
  END At;

  PROCEDURE Skip*(VAR text: Riders.Rider; VAR pos: INTEGER);
    VAR ch: CHAR;
  BEGIN
    ch := At(text, pos);
    WHILE (ch = " ") OR (ch = 09X) OR (ch = 0AX) OR (ch = 0DX) DO
      INC(pos); ch := At(text, pos)
    END
  END Skip;

  PROCEDURE Require*(VAR text: Riders.Rider; VAR pos: INTEGER; expected: CHAR; VAR res: INTEGER);
    VAR ch: CHAR;
  BEGIN
    ch := At(text, pos);
    IF ch = expected THEN INC(pos)
    ELSIF ch = 0X THEN res := partial
    ELSE res := illegal
    END
  END Require;

  PROCEDURE Hex(ch: CHAR): INTEGER;
    VAR digit: INTEGER;
  BEGIN
    digit := -1;
    IF (ch >= "0") & (ch <= "9") THEN digit := ORD(ch) - ORD("0")
    ELSIF (ch >= "A") & (ch <= "F") THEN digit := ORD(ch) - ORD("A") + 10
    ELSIF (ch >= "a") & (ch <= "f") THEN digit := ORD(ch) - ORD("a") + 10
    END
    RETURN digit
  END Hex;

  PROCEDURE HexWord(VAR text: Riders.Rider; VAR pos, res: INTEGER): INTEGER;
    VAR code, digit, count: INTEGER; ch: CHAR;
  BEGIN
    code := 0; count := 0;
    WHILE (count < 4) & (res = done) DO
      ch := At(text, pos); digit := Hex(ch);
      IF digit >= 0 THEN code := code*16 + digit; INC(pos); INC(count)
      ELSIF ch = 0X THEN res := partial
      ELSE res := illegal
      END
    END
    RETURN code
  END HexWord;

  PROCEDURE Escape(VAR text: Riders.Rider; VAR pos, res: INTEGER): INTEGER;
    VAR code: INTEGER; ch: CHAR;
  BEGIN
    ch := At(text, pos); code := -1;
    IF (ch = 22X) OR (ch = 5CX) OR (ch = "/") THEN code := ORD(ch)
    ELSIF ch = "b" THEN code := 8
    ELSIF ch = "f" THEN code := 12
    ELSIF ch = "n" THEN code := 10
    ELSIF ch = "r" THEN code := 13
    ELSIF ch = "t" THEN code := 9
    ELSIF ch = "u" THEN INC(pos); code := HexWord(text, pos, res)
    ELSIF ch = 0X THEN res := partial
    ELSE res := illegal
    END;
    IF (res = done) & (ch # "u") THEN INC(pos) END
    RETURN code
  END Escape;

  PROCEDURE Rune*(VAR text: Riders.Rider; VAR pos: INTEGER; VAR res: INTEGER): INTEGER;
    VAR d: UTF8.Decoder; code, b: INTEGER;
  BEGIN
    b := Riders.At(text, pos); code := b;
    IF b < 0 THEN res := partial
    ELSIF b < 80H THEN INC(pos)
    ELSE
      UTF8.Init(d); code := UTF8.Feed(d, b);
      IF code # UTF8.invalid THEN INC(pos) END;
      WHILE code = UTF8.more DO
        b := Riders.At(text, pos);
        IF b < 0 THEN res := partial; code := UTF8.invalid
        ELSE
          code := UTF8.Feed(d, b);
          IF code # UTF8.invalid THEN INC(pos) END
        END
      END;
      IF (res = done) & (code = UTF8.invalid) THEN res := illegal END
    END
    RETURN code
  END Rune;

  PROCEDURE StringCode*(VAR text: Riders.Rider; VAR pos: INTEGER; VAR res: INTEGER): INTEGER;
    VAR ch: CHAR; code: INTEGER;
  BEGIN
    ch := At(text, pos); code := -1;
    IF ch = 5CX THEN INC(pos); code := Escape(text, pos, res)
    ELSIF ch = 0X THEN res := partial
    ELSIF ch < 20X THEN res := illegal
    ELSE code := Rune(text, pos, res)
    END
    RETURN code
  END StringCode;

  PROCEDURE ScanString*(VAR text: Riders.Rider; VAR pos: INTEGER; VAR res: INTEGER);
    VAR code: INTEGER;
  BEGIN
    Require(text, pos, 22X, res);
    WHILE (res = done) & (At(text, pos) # 22X) DO code := StringCode(text, pos, res) END;
    IF res = done THEN INC(pos) END
  END ScanString;

  PROCEDURE Digit*(ch: CHAR): BOOLEAN;
  BEGIN RETURN (ch >= "0") & (ch <= "9")
  END Digit;

  PROCEDURE Digits(VAR text: Riders.Rider; VAR pos: INTEGER; limit: INTEGER; VAR res: INTEGER);
    VAR ch: CHAR;
  BEGIN
    ch := At(text, pos);
    IF Digit(ch) THEN
      WHILE Digit(ch) & (limit > 0) DO
        INC(pos); DEC(limit); ch := At(text, pos)
      END;
      IF Digit(ch) THEN res := bufferSmall END
    ELSIF ch = 0X THEN res := partial
    ELSE res := illegal
    END
  END Digits;

  PROCEDURE ScanNumber*(VAR text: Riders.Rider; VAR pos: INTEGER; limit: INTEGER;
      VAR parts: NumberParts; VAR res: INTEGER);
    VAR ch: CHAR;
  BEGIN
    IF At(text, pos) = "-" THEN INC(pos) END;
    parts.whole := pos;
    IF At(text, pos) = "0" THEN
      IF limit > 0 THEN
        INC(pos); IF Digit(At(text, pos)) THEN res := illegal END
      ELSE res := bufferSmall
      END
    ELSE Digits(text, pos, limit, res)
    END;
    parts.point := pos; parts.fraction := pos;
    IF (res = done) & (At(text, pos) = ".") THEN
      INC(pos); parts.fraction := pos;
      Digits(text, pos, limit-(parts.point-parts.whole), res)
    END;
    parts.exponent := pos;
    IF res = done THEN
      ch := At(text, pos);
      IF (ch = "e") OR (ch = "E") THEN
        INC(pos); ch := At(text, pos);
        IF (ch = "+") OR (ch = "-") THEN INC(pos) END;
        Digits(text, pos, 7FFFFFFFH, res)
      END
    END
  END ScanNumber;

  PROCEDURE Literal*(VAR text: Riders.Rider; VAR pos: INTEGER; word: ARRAY OF CHAR; VAR res: INTEGER);
    VAR i: INTEGER;
  BEGIN
    i := 0;
    WHILE (res = done) & (word[i] # 0X) DO Require(text, pos, word[i], res); INC(i) END
  END Literal;

  PROCEDURE Kind*(ch: CHAR): INTEGER;
    VAR result: INTEGER;
  BEGIN
    IF ch = 22X THEN result := string
    ELSIF (ch = "-") OR Digit(ch) THEN result := number
    ELSIF ch = "t" THEN result := true
    ELSIF ch = "f" THEN result := false
    ELSIF ch = "n" THEN result := null
    ELSIF ch = "{" THEN result := object
    ELSIF ch = "[" THEN result := array
    ELSE result := invalid
    END
    RETURN result
  END Kind;

  PROCEDURE Push(VAR dest: ARRAY OF CHAR; VAR n: INTEGER; b: INTEGER; VAR res: INTEGER);
  BEGIN
    IF res = done THEN
      IF n < LEN(dest)-1 THEN dest[n] := CHR(b); INC(n)
      ELSE res := bufferSmall
      END
    END
  END Push;

  PROCEDURE Encode(VAR dest: ARRAY OF CHAR; VAR n: INTEGER; code: INTEGER; VAR res: INTEGER);
  BEGIN
    IF code = 0 THEN res := nul
    ELSIF code < 80H THEN Push(dest, n, code, res)
    ELSE
      IF code < 800H THEN Push(dest, n, 0C0H+code DIV 64, res)
      ELSE
        IF code < 10000H THEN Push(dest, n, 0E0H+code DIV 4096, res)
        ELSE
          Push(dest, n, 0F0H+code DIV 262144, res);
          Push(dest, n, 80H+code DIV 4096 MOD 64, res)
        END;
        Push(dest, n, 80H+code DIV 64 MOD 64, res)
      END;
      Push(dest, n, 80H+code MOD 64, res)
    END
  END Encode;

  (*Read a quoted string into a NUL-terminated buffer. Invalid escapes,
    unpaired surrogates and decoded NUL are reported at the byte offset.*)
  PROCEDURE ReadString*(VAR text: Riders.Rider; VAR pos: INTEGER;
      VAR dest: ARRAY OF CHAR; VAR n, res: INTEGER);
    VAR start, before, code, low: INTEGER; ch: CHAR;
  BEGIN
    n := 0;
    IF LEN(dest) = 0 THEN res := bufferSmall
    ELSE
      Require(text, pos, 22X, res); ch := At(text, pos);
      WHILE (res = done) & (ch # 22X) DO
        start := pos; before := n;
        code := StringCode(text, pos, res);
        IF (res = done) & (code >= 0D800H) & (code <= 0DFFFH) THEN
          IF code > 0DBFFH THEN res := illegal
          ELSE
            Require(text, pos, 5CX, res);
            IF res = done THEN Require(text, pos, "u", res) END;
            IF res = done THEN
              low := HexWord(text, pos, res);
              IF res = done THEN
                IF (low < 0DC00H) OR (low > 0DFFFH) THEN res := illegal
                ELSE code := 10000H+(code-0D800H)*1024+low-0DC00H
                END
              END
            END
          END
        END;
        IF (res # done) & (ch # 5CX) & (pos-start > LEN(dest)-1-before) THEN
          pos := start+(LEN(dest)-1-before); res := bufferSmall
        END;
        IF res = done THEN
          Encode(dest, n, code, res);
          IF res = bufferSmall THEN
            IF ch # 5CX THEN pos := start+(n-before)
            ELSIF pos-start = 2 THEN pos := start+1
            END
          END
        END;
        IF res = done THEN ch := At(text, pos) END
      END;
      IF res = done THEN INC(pos) END;
      dest[n] := 0X
    END
  END ReadString;

END JSONParser.
