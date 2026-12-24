MODULE Strings;

  PROCEDURE Length*(s: ARRAY OF CHAR): INTEGER;
    VAR i: INTEGER;
  BEGIN
    i := 0;
    WHILE (i < LEN(s)) & (s[i] # 0X) DO INC(i) END
    RETURN i
  END Length;

  PROCEDURE Insert*(source: ARRAY OF CHAR; pos: INTEGER; VAR dest: ARRAY OF CHAR);
    VAR oldLength, limit, count, tail, i: INTEGER;
  BEGIN
    oldLength := Length(dest); limit := LEN(dest) - 1;
    ASSERT((limit >= 0) & (pos >= 0) & (pos <= oldLength));
    IF pos > limit THEN pos := limit END;
    count := Length(source);
    IF count > limit - pos THEN count := limit - pos END;
    tail := oldLength - pos;
    IF tail > limit - pos - count THEN tail := limit - pos - count END;
    FOR i := tail - 1 TO 0 BY -1 DO dest[pos + count + i] := dest[pos + i] END;
    (* Copy backward so a string can be inserted into itself. *)
    FOR i := count - 1 TO 0 BY -1 DO dest[pos + i] := source[i] END;
    dest[pos + count + tail] := 0X
  END Insert;

  PROCEDURE Append*(extra: ARRAY OF CHAR; VAR dest: ARRAY OF CHAR);
  BEGIN Insert(extra, Length(dest), dest)
  END Append;

  PROCEDURE Delete*(VAR s: ARRAY OF CHAR; pos, n: INTEGER);
    VAR oldLength, newLength, i: INTEGER;
  BEGIN
    oldLength := Length(s);
    ASSERT((LEN(s) > 0) & (pos >= 0) & (pos <= oldLength) & (n >= 0));
    IF n > oldLength - pos THEN n := oldLength - pos END;
    newLength := oldLength - n;
    IF newLength = LEN(s) THEN DEC(newLength) END;
    FOR i := pos TO newLength - 1 DO s[i] := s[i + n] END;
    s[newLength] := 0X
  END Delete;

  PROCEDURE Replace*(source: ARRAY OF CHAR; pos: INTEGER; VAR dest: ARRAY OF CHAR);
    VAR oldLength, limit, count, newLength, i: INTEGER;
  BEGIN
    oldLength := Length(dest); limit := LEN(dest) - 1;
    ASSERT((limit >= 0) & (pos >= 0) & (pos <= oldLength));
    IF pos > limit THEN pos := limit END;
    count := Length(source);
    IF count > limit - pos THEN count := limit - pos END;
    FOR i := count - 1 TO 0 BY -1 DO dest[pos + i] := source[i] END;
    newLength := pos + count;
    IF oldLength > newLength THEN newLength := oldLength END;
    IF newLength > limit THEN newLength := limit END;
    dest[newLength] := 0X
  END Replace;

  PROCEDURE Extract*(source: ARRAY OF CHAR; pos, n: INTEGER; VAR dest: ARRAY OF CHAR);
    VAR length, i: INTEGER;
  BEGIN
    length := Length(source);
    ASSERT((LEN(dest) > 0) & (pos >= 0) & (pos <= length) & (n >= 0));
    IF n > length - pos THEN n := length - pos END;
    IF n >= LEN(dest) THEN n := LEN(dest) - 1 END;
    FOR i := 0 TO n - 1 DO dest[i] := source[pos + i] END;
    dest[n] := 0X
  END Extract;

  PROCEDURE Pos*(pattern, s: ARRAY OF CHAR; pos: INTEGER): INTEGER;
    VAR count, last, i, found: INTEGER;
  BEGIN
    count := Length(pattern); last := Length(s) - count; found := -1;
    WHILE (pos >= 0) & (pos <= last) & (found < 0) DO
      i := 0;
      WHILE (i < count) & (s[pos + i] = pattern[i]) DO INC(i) END;
      IF i = count THEN found := pos ELSE INC(pos) END
    END
    RETURN found
  END Pos;

  PROCEDURE Cap*(VAR s: ARRAY OF CHAR);
    VAR i: INTEGER; ch: CHAR;
  BEGIN
    i := 0;
    WHILE (i < LEN(s)) & (s[i] # 0X) DO
      ch := s[i];
      IF (ch >= "a") & (ch <= "z") THEN s[i] := CHR(ORD(ch) - 32) END;
      INC(i)
    END
  END Cap;

END Strings.
