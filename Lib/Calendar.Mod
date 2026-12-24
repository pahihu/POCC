MODULE Calendar;
  PROCEDURE LeapYear(year: INTEGER): BOOLEAN;
  BEGIN
    RETURN (year MOD 4 = 0) & ((year MOD 100 # 0) OR (year MOD 400 = 0))
  END LeapYear;

  PROCEDURE MonthDays*(year, month: INTEGER): INTEGER;
    VAR days: INTEGER;
  BEGIN
    days := 31;
    IF month = 2 THEN
      days := 28;
      IF LeapYear(year) THEN days := 29 END
    ELSIF (month = 4) OR (month = 6) OR (month = 9) OR (month = 11) THEN
      days := 30
    END
    RETURN days
  END MonthDays;

  PROCEDURE ValidDate*(year, month, day: INTEGER): BOOLEAN;
  BEGIN
    RETURN (year >= 1) & (year <= 9999) &
      (month >= 1) & (month <= 12) &
      (day >= 1) & (day <= MonthDays(year, month))
  END ValidDate;

  PROCEDURE ParseDate*(text: ARRAY OF CHAR; VAR year, month, day: INTEGER): BOOLEAN;
    (*Exactly eight YYYYMMDD digits; output unchanged on failure.*)
    VAR i, n, y, m, d: INTEGER; good: BOOLEAN;
  BEGIN good := TRUE; n := 0; i := 0;
    WHILE good & (i < 8) DO
      good := (text[i] >= "0") & (text[i] <= "9");
      IF good THEN n := n * 10 + ORD(text[i]) - ORD("0") END;
      INC(i)
    END;
    y := n DIV 10000; m := n DIV 100 MOD 100; d := n MOD 100;
    good := good & ValidDate(y, m, d);
    IF good THEN year := y; month := m; day := d END
    RETURN good
  END ParseDate;

END Calendar.
