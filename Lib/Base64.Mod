MODULE Base64;

  CONST
    Invalid* = -1; NoSpace* = -2;
    Alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

  PROCEDURE WriteText(data: ARRAY OF BYTE; count: INTEGER; alphabet: ARRAY OF CHAR;
                      VAR text: ARRAY OF CHAR): INTEGER;
    VAR i, j, x: INTEGER;
  BEGIN
    i := 0; j := 0;
    WHILE count - i >= 3 DO
      x := LSL(data[i], 16) + LSL(data[i+1], 8) + data[i+2];
      text[j] := alphabet[x DIV 262144]; text[j+1] := alphabet[x DIV 4096 MOD 64];
      text[j+2] := alphabet[x DIV 64 MOD 64]; text[j+3] := alphabet[x MOD 64];
      INC(i, 3); INC(j, 4)
    END;
    IF i < count THEN
      x := LSL(data[i], 8);
      IF count - i = 2 THEN INC(x, data[i+1]) END;
      text[j] := alphabet[x DIV 1024]; text[j+1] := alphabet[x DIV 16 MOD 64];
      IF count - i = 2 THEN text[j+2] := alphabet[LSL(x MOD 16, 2)]
      ELSE text[j+2] := "="
      END;
      text[j+3] := "="; INC(j, 4)
    END;
    text[j] := 0X
    RETURN j
  END WriteText;

  PROCEDURE Encode*(data: ARRAY OF BYTE; count: INTEGER; VAR text: ARRAY OF CHAR): INTEGER;
    VAR groups, result: INTEGER;
  BEGIN
    result := Invalid;
    IF (count >= 0) & (count <= LEN(data)) THEN
      groups := count DIV 3;
      IF count MOD 3 # 0 THEN INC(groups) END;
      (*Check capacity before multiplying the number of groups by four.*)
      IF (LEN(text) > 0) & (groups <= (LEN(text) - 1) DIV 4) THEN
        result := WriteText(data, count, Alphabet, text)
      ELSE result := NoSpace
      END
    END
    RETURN result
  END Encode;

  PROCEDURE Sextet(ch: CHAR): INTEGER;
    VAR x: INTEGER;
  BEGIN
    x := -1;
    IF (ch >= "A") & (ch <= "Z") THEN x := ORD(ch) - ORD("A")
    ELSIF (ch >= "a") & (ch <= "z") THEN x := ORD(ch) - ORD("a") + 26
    ELSIF (ch >= "0") & (ch <= "9") THEN x := ORD(ch) - ORD("0") + 52
    ELSIF ch = "+" THEN x := 62
    ELSIF ch = "/" THEN x := 63
    END
    RETURN x
  END Sextet;

  PROCEDURE Decode*(text: ARRAY OF CHAR; VAR data: ARRAY OF BYTE): INTEGER;
    VAR n, count, i, j, a, b, c, d, padding, result: INTEGER;
  BEGIN
    n := 0;
    WHILE (n < LEN(text)) & (text[n] # 0X) DO INC(n) END;
    result := Invalid;
    IF (n < LEN(text)) & (n MOD 4 = 0) THEN
      padding := 0;
      IF (n > 0) & (text[n-1] = "=") THEN
        padding := 1; IF text[n-2] = "=" THEN padding := 2 END
      END;
      count := n DIV 4 * 3 - padding;
      IF count > LEN(data) THEN result := NoSpace
      ELSE
        result := count; i := 0; j := 0;
        WHILE (i < n) & (result >= 0) DO
          a := Sextet(text[i]); b := Sextet(text[i+1]);
          c := 0; d := 0;
          IF count - j >= 2 THEN c := Sextet(text[i+2]) END;
          IF count - j >= 3 THEN d := Sextet(text[i+3]) END;
          IF (a < 0) OR (b < 0) OR (c < 0) OR (d < 0) OR
             ((count - j = 1) & (b MOD 16 # 0)) OR
             ((count - j = 2) & (c MOD 4 # 0)) THEN result := Invalid
          ELSE
            data[j] := LSL(a, 2) + b DIV 16;
            IF count - j >= 2 THEN data[j+1] := LSL(b MOD 16, 4) + c DIV 4 END;
            IF count - j >= 3 THEN data[j+2] := LSL(c MOD 4, 6) + d END;
            INC(i, 4); INC(j, 3)
          END
        END
      END
    END
    RETURN result
  END Decode;

END Base64.
