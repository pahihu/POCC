MODULE Input;
  (*Device-independent character input; configure both callbacks before use.*)
  IMPORT Out;

  CONST done* = 0; overflow* = 1;

  TYPE
    Reader* = PROCEDURE(): CHAR;
    Ready* = PROCEDURE(): BOOLEAN;
  VAR res*: INTEGER;
    read: Reader;
    available: Ready;
    afterCR: BOOLEAN;

  PROCEDURE Init*(get: Reader; ready: Ready);
  BEGIN ASSERT((get # NIL) & (ready # NIL));
    read := get; available := ready; afterCR := FALSE; res := done
  END Init;

  PROCEDURE Available*(): INTEGER;
    VAR count: INTEGER;
  BEGIN IF available() THEN count := 1 ELSE count := 0 END
    RETURN count
  END Available;

  PROCEDURE Read*(VAR ch: CHAR);
  BEGIN ch := read()
  END Read;

  PROCEDURE ReadLine*(VAR s: ARRAY OF CHAR);
    VAR len, last: INTEGER; ch: CHAR; full: BOOLEAN;
  BEGIN
    len := 0; last := LEN(s) - 1; full := last < 0;
    ch := read();
    IF afterCR & (ch = 0AX) THEN ch := read() END;
    WHILE (ch # 0DX) & (ch # 0AX) DO
      IF (ch = 08X) OR (ch = 7FX) THEN
        IF ~full & (len > 0) THEN
          DEC(len); Out.String($08200800$)
        END
      ELSIF (ch = 09X) OR ((" " <= ch) & (ch <= "~")) THEN
        IF len < last THEN
          s[len] := ch; INC(len); Out.Char(ch)
        ELSE full := TRUE
        END
      END;
      ch := read()
    END;
    afterCR := ch = 0DX;
    IF LEN(s) > 0 THEN s[len] := 0X END;
    Out.Ln;
    IF full THEN res := overflow ELSE res := done END
  END ReadLine;
END Input.
