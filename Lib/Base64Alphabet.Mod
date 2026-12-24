MODULE Base64Alphabet;

  PROCEDURE Sextet*(ch: CHAR): INTEGER;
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

END Base64Alphabet.
