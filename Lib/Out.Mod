MODULE Out; (*Phu 11.9.26*)
  (*String writes without padding. Integer output is right-aligned.*)
  IMPORT Machine;

  CONST
    crlf = $0D0A00$;
    Left* = 0; Right* = 1; Center* = 2;
    DefaultWidth* = 80;

  TYPE Writer* = PROCEDURE(ch: CHAR);

  VAR
    write: Writer;
    digits: ARRAY 37 OF CHAR;

  PROCEDURE Init*(put: Writer);
    (*Choose the character device before the first output operation.*)
  BEGIN ASSERT(put # NIL); write := put
  END Init;

  PROCEDURE Char*(ch: CHAR);
  BEGIN write(ch)
  END Char;

  PROCEDURE Pad(i, width: INTEGER);
  BEGIN
    WHILE i < width DO Char(" "); INC(i) END
  END Pad;

  PROCEDURE PutString(s: ARRAY OF CHAR; print: BOOLEAN): INTEGER;
    VAR i: INTEGER;
  BEGIN i := 0;
    WHILE (i < LEN(s)) & (s[i] # 0X) DO
      IF print THEN Char(s[i]) END ;
      INC(i)
    END ;
    RETURN i
  END PutString;

  PROCEDURE Field*(s: ARRAY OF CHAR; width: INTEGER; align: INTEGER);
    VAR i, padWidth: INTEGER;
  BEGIN
    IF align = Left THEN
      i := PutString(s, TRUE);
      Pad(i, width)
    ELSE
      i := PutString(s, FALSE);
      padWidth := width;
      IF (align = Center) & (width > i) THEN padWidth := i + (width-i) DIV 2 END;
      Pad(i, padWidth);
      i := PutString(s, TRUE);
      IF align = Center THEN Pad(padWidth, width) END
    END
  END Field;

  PROCEDURE String*(s: ARRAY OF CHAR);
  (* Writes all of the characters in s up to the terminating 0X *)
  BEGIN Field(s, 0, Left)
  END String;

  PROCEDURE Ln*();
  (* Writes the carriage return / line feed pair of characters (0DX, 0AX) *)
  BEGIN String(crlf)
  END Ln;

  PROCEDURE RevField(s: ARRAY OF CHAR; i, width: INTEGER);
  BEGIN
    WHILE i < width DO Char(" "); DEC(width) END ;
    REPEAT DEC(i); Char(s[i]) UNTIL i = 0
  END RevField;

  PROCEDURE* IntToBased(VAR s: ARRAY OF CHAR; n, base: INTEGER): INTEGER;
    VAR i, digit: INTEGER; sign: BOOLEAN;
  BEGIN i := 0; sign := n < 0;
    IF n > 0 THEN n := -n END;
    REPEAT
      digit := n MOD base;
      IF digit # 0 THEN digit := base - digit END;
      s[i] := digits[digit]; INC(i); n := (n + digit) DIV base
    UNTIL n = 0 ;
    IF sign THEN s[i] := "-"; INC(i) END ;
    RETURN i
  END IntToBased;

  PROCEDURE IntB*(n, width, base: INTEGER);
    VAR s: ARRAY Machine.BitsPerWord + 1 OF CHAR;
        i: INTEGER;
  BEGIN ASSERT((1 < base) & (base < 37), 10);
    i := IntToBased(s, n, base); RevField(s, i, width)
  END IntB;

  PROCEDURE Int*(n, width: INTEGER);
  BEGIN IntB(n, width, 10)
  END Int;

  PROCEDURE* IntToHex(VAR s: ARRAY OF CHAR; n: INTEGER);
    VAR i: INTEGER;
  BEGIN i := 0;
    REPEAT
      s[i] := digits[n MOD 16];
      n := n DIV 16; (* -1 DIV 16 = -1 !!! *)
      INC(i)
    UNTIL i = 2 * Machine.WordSize
  END IntToHex;

  PROCEDURE Hex*(n, width: INTEGER);
    VAR s: ARRAY 2 * Machine.WordSize + 1 OF CHAR;
  BEGIN IntToHex(s, n); RevField(s, 2 * Machine.WordSize, width)
  END Hex;

BEGIN digits := "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ";
END Out.
(* vim:set ts=2 sw=2 et: *)
