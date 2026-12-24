MODULE DateTime;
  IMPORT WatchDog;

  CONST ISOSize* = 21; (*20 ISO 8601 characters plus terminating 0X*)

  TYPE Date* = RECORD year*, month*, day*: INTEGER END;

  VAR epochDay, epochTime: INTEGER;

  PROCEDURE LeapYear(year: INTEGER): BOOLEAN;
  BEGIN
    RETURN (year MOD 4 = 0) & ((year MOD 100 # 0) OR (year MOD 400 = 0))
  END LeapYear;

  PROCEDURE FirstDay(year: INTEGER): INTEGER;
    (*Days preceding January 1, with 0001-01-01 as day zero.*)
    VAR y: INTEGER;
  BEGIN y := year - 1;
    RETURN y * 365 + y DIV 4 - y DIV 100 + y DIV 400
  END FirstDay;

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

  PROCEDURE ValidDate*(date: Date): BOOLEAN;
  BEGIN
    RETURN (date.year >= 1) & (date.year <= 9999) &
      (date.month >= 1) & (date.month <= 12) &
      (date.day >= 1) & (date.day <= MonthDays(date.year, date.month))
  END ValidDate;

  PROCEDURE ParseDate*(text: ARRAY OF CHAR; VAR date: Date): BOOLEAN;
    (*Exactly eight YYYYMMDD digits; output unchanged on failure.*)
    VAR d: Date; i, n: INTEGER; good: BOOLEAN;
  BEGIN good := LEN(text) >= 8; n := 0; i := 0;
    WHILE good & (i < 8) DO
      good := (text[i] >= "0") & (text[i] <= "9");
      IF good THEN n := n * 10 + ORD(text[i]) - ORD("0") END;
      INC(i)
    END;
    d.year := n DIV 10000; d.month := n DIV 100 MOD 100; d.day := n MOD 100;
    good := good & ValidDate(d); IF good THEN date := d END
    RETURN good
  END ParseDate;

  PROCEDURE FormatDate*(date: Date; VAR text: ARRAY OF CHAR): BOOLEAN;
    VAR n, i: INTEGER; good: BOOLEAN;
  BEGIN good := (LEN(text) >= 9) & ValidDate(date);
    IF good THEN
      n := date.year * 10000 + date.month * 100 + date.day;
      FOR i := 7 TO 0 BY -1 DO text[i] := CHR(ORD("0") + n MOD 10); n := n DIV 10 END;
      text[8] := 0X
    END
    RETURN good
  END FormatDate;

  PROCEDURE SetEpoch*(year, month, day, hour, minute, second: INTEGER);
    VAR days, m: INTEGER;
  BEGIN
    ASSERT((year >= 1) & (year <= 9999));
    ASSERT((month >= 1) & (month <= 12));
    ASSERT((day >= 1) & (day <= MonthDays(year, month)));
    ASSERT((hour >= 0) & (hour <= 23));
    ASSERT((minute >= 0) & (minute <= 59));
    ASSERT((second >= 0) & (second <= 59));
    days := FirstDay(year) + day - 1;
    FOR m := 1 TO month - 1 DO days := days + MonthDays(year, m) END;
    epochDay := days;
    epochTime := hour * 3600 + minute * 60 + second
  END SetEpoch;

  PROCEDURE Put2(value, pos: INTEGER; VAR text: ARRAY OF CHAR);
  BEGIN
    text[pos] := CHR(ORD("0") + value DIV 10);
    text[pos + 1] := CHR(ORD("0") + value MOD 10)
  END Put2;

  PROCEDURE Format*(seconds: INTEGER; VAR text: ARRAY OF CHAR);
    VAR days, daytime, year, month, count, lo, hi, mid: INTEGER;
  BEGIN ASSERT(LEN(text) >= ISOSize);
    (*Split the offset before adding the epoch, avoiding overflow for all
      signed 32-bit offsets even when the epoch is later than Unix time.*)
    days := epochDay + seconds DIV 86400;
    daytime := epochTime + seconds MOD 86400;
    IF daytime >= 86400 THEN DEC(daytime, 86400); INC(days) END;
    ASSERT((days >= 0) & (days < 3652059)); (*0001-01-01 through 9999-12-31*)
    lo := 1; hi := 10000;
    WHILE lo + 1 < hi DO
      mid := (lo + hi) DIV 2;
      IF days >= FirstDay(mid) THEN lo := mid ELSE hi := mid END
    END;
    year := lo; days := days - FirstDay(year);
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
BEGIN epochDay := FirstDay(1970); epochTime := 0
END DateTime.
