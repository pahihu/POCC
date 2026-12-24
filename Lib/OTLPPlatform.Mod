MODULE OTLPPlatform;
  (*Embedded wall clock and number formatting. Each timestamp is a decimal string.*)
  IMPORT DateTime, Calendar, Reals;

  PROCEDURE FormatInt*(value: INTEGER; VAR text: ARRAY OF CHAR): BOOLEAN;
    VAR digits: ARRAY 21 OF CHAR; digit, i, n: INTEGER; negative, ok: BOOLEAN;
  BEGIN
    negative := value < 0;
    IF ~negative THEN value := -value END;
    n := 0;
    REPEAT
      digit := (10 - value MOD 10) MOD 10;
      digits[n] := CHR(ORD("0") + digit); INC(n); value := (value + digit) DIV 10
    UNTIL value = 0;
    IF negative THEN digits[n] := "-"; INC(n) END;
    ok := n < LEN(text);
    IF ok THEN
      FOR i := 0 TO n-1 DO text[i] := digits[n-1-i] END;
      text[n] := 0X
    END
    RETURN ok
  END FormatInt;

  PROCEDURE FormatReal*(value: REAL; VAR text: ARRAY OF CHAR): BOOLEAN;
    VAR i: INTEGER; ok: BOOLEAN;
  BEGIN
    Reals.RealToStrE(value, 9, text);
    ok := (text[0] = "+") OR (text[0] = "-");
    ok := ok & (text[1] >= "0") & (text[1] <= "9");
    IF ok & (text[0] = "+") THEN
      i := 0;
      REPEAT text[i] := text[i+1]; INC(i) UNTIL text[i-1] = 0X
    END
    RETURN ok
  END FormatReal;

  PROCEDURE Decimal(text: ARRAY OF CHAR; first, count: INTEGER): INTEGER;
    VAR i, value: INTEGER;
  BEGIN
    value := 0;
    FOR i := first TO first+count-1 DO value := value*10 + ORD(text[i])-ORD("0") END
    RETURN value
  END Decimal;

  PROCEDURE UnixClock(VAR days, daytime: INTEGER): BOOLEAN;
    VAR iso: ARRAY DateTime.ISOSize OF CHAR; year, prior, month, m: INTEGER;
  BEGIN
    days := -1; daytime := 0;
    IF DateTime.epochSet THEN
      DateTime.Now(iso);
      year := Decimal(iso, 0, 4); prior := year - 1; month := Decimal(iso, 5, 2);
      days := prior*365 + prior DIV 4 - prior DIV 100 + prior DIV 400 - 719162;
      FOR m := 1 TO month-1 DO INC(days, Calendar.MonthDays(year, m)) END;
      INC(days, Decimal(iso, 8, 2)-1);
      daytime := Decimal(iso, 11, 2)*3600 + Decimal(iso, 14, 2)*60 + Decimal(iso, 17, 2)
    END
    RETURN days >= 0
  END UnixClock;

  PROCEDURE Now*(VAR text: ARRAY OF CHAR);
    VAR days, daytime, high, low, n, i: INTEGER; ok: BOOLEAN;
  BEGIN
    IF LEN(text) > 0 THEN
      text[0] := 0X;
      IF UnixClock(days, daytime) & (days <= 213503) THEN
        (*Accumulate seconds in two base-10000 parts on 32-bit targets.*)
        low := days MOD 10000 * 86400 + daytime;
        high := days DIV 10000 * 86400 + low DIV 10000;
        low := low MOD 10000;
        IF (high < 1844674) OR ((high = 1844674) & (low <= 4073)) THEN
          n := 0;
          IF high > 0 THEN
            ok := FormatInt(high, text);
            IF ok THEN
              WHILE text[n] # 0X DO INC(n) END;
              IF n + 13 < LEN(text) THEN
                FOR i := n+3 TO n BY -1 DO text[i] := CHR(ORD("0")+low MOD 10); low := low DIV 10 END;
                INC(n, 4)
              ELSE n := 0
              END
            END
          ELSE
            ok := FormatInt(low, text);
            IF ok THEN WHILE text[n] # 0X DO INC(n) END END
          END;
          IF (n > 0) & (n + 9 < LEN(text)) THEN
            FOR i := n TO n+8 DO text[i] := "0" END;
            text[n+9] := 0X
          ELSE text[0] := 0X
          END
        END
      END
    END
  END Now;

  PROCEDURE Process*(VAR cpu, resident, virtual: ARRAY OF CHAR);
    (*Bare-metal targets have no process resource counters.*)
  BEGIN
    cpu[0] := 0X; resident[0] := 0X; virtual[0] := 0X
  END Process;
END OTLPPlatform.
