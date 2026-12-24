MODULE DateTime;
  IMPORT WatchDog;

  CONST ISOSize* = 21; (*20 ISO 8601 characters plus terminating 0X*)

  PROCEDURE LeapYear(year: INTEGER): BOOLEAN;
  BEGIN
    RETURN (year MOD 4 = 0) & ((year MOD 100 # 0) OR (year MOD 400 = 0))
  END LeapYear;

  PROCEDURE YearDays(year: INTEGER): INTEGER;
    VAR days: INTEGER;
  BEGIN
    days := 365;
    IF LeapYear(year) THEN days := 366 END
    RETURN days
  END YearDays;

  PROCEDURE MonthDays(year, month: INTEGER): INTEGER;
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

  PROCEDURE Put2(value, pos: INTEGER; VAR text: ARRAY OF CHAR);
  BEGIN
    text[pos] := CHR(ORD("0") + value DIV 10);
    text[pos + 1] := CHR(ORD("0") + value MOD 10)
  END Put2;

  PROCEDURE Format*(unix: INTEGER; VAR text: ARRAY OF CHAR);
    VAR days, daytime, year, month, count: INTEGER;
  BEGIN ASSERT(LEN(text) >= ISOSize);
    (*Oberon DIV/MOD give a nonnegative remainder for positive divisors.
      Split before conversion, avoiding overflow even for MIN(INTEGER).*)
    days := unix DIV 86400; daytime := unix MOD 86400;
    year := 1970;
    WHILE days < 0 DO DEC(year); days := days + YearDays(year) END;
    count := YearDays(year);
    WHILE days >= count DO
      days := days - count; INC(year); count := YearDays(year)
    END;
    month := 1; count := MonthDays(year, month);
    WHILE days >= count DO
      days := days - count; INC(month); count := MonthDays(year, month)
    END;
    text[0] := CHR(ORD("0") + year DIV 1000);
    text[1] := CHR(ORD("0") + year DIV 100 MOD 10);
    Put2(year MOD 100, 2, text); text[4] := "-";
    Put2(month, 5, text); text[7] := "-";
    Put2(days + 1, 8, text); text[10] := "T";
    Put2(daytime DIV 3600, 11, text); text[13] := ":";
    Put2(daytime DIV 60 MOD 60, 14, text); text[16] := ":";
    Put2(daytime MOD 60, 17, text); text[19] := "Z"; text[20] := 0X
  END Format;

  PROCEDURE Now*(VAR text: ARRAY OF CHAR);
    (*Read Seconds once, so conversion uses one consistent second value.*)
  BEGIN Format(WatchDog.Seconds, text)
  END Now;
END DateTime.
