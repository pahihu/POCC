MODULE RTC;
  IMPORT SYSTEM, DateTime, WatchDog;
  CONST HostSeconds = 0E000004CH;

  PROCEDURE UnixTime(): INTEGER;
    VAR seconds: INTEGER;
  BEGIN SYSTEM.GET(HostSeconds, seconds)
    RETURN seconds
  END UnixTime;

  PROCEDURE Days(year, month: INTEGER): INTEGER;
    VAR count: INTEGER;
  BEGIN
    IF month = 2 THEN
      count := 28 + ORD((year MOD 4 = 0) & ((year MOD 100 # 0) OR (year MOD 400 = 0)))
    ELSIF (month = 4) OR (month = 6) OR (month = 9) OR (month = 11) THEN count := 30
    ELSE count := 31 END
    RETURN count
  END Days;

  PROCEDURE Read(VAR y, m, d, h, min, sec: INTEGER);
    VAR seconds, days, span: INTEGER;
  BEGIN
    seconds := UnixTime(); days := seconds DIV 86400;
    seconds := seconds MOD 86400;
    y := 1970;
    IF days < 0 THEN
      REPEAT DEC(y); INC(days, 337 + Days(y, 2)) UNTIL days >= 0
    ELSE
      span := 337 + Days(y, 2);
      WHILE days >= span DO DEC(days, span); INC(y); span := 337 + Days(y, 2) END
    END;
    m := 1; span := 31;
    WHILE days >= span DO DEC(days, span); INC(m); span := Days(y, m) END;
    d := days + 1; h := seconds DIV 3600;
    min := seconds DIV 60 MOD 60; sec := seconds MOD 60
  END Read;

  PROCEDURE GetHMS*(VAR hrs, mins, secs: INTEGER);
    VAR y, m, d: INTEGER;
  BEGIN Read(y, m, d, hrs, mins, secs)
  END GetHMS;

  PROCEDURE GetDMY*(VAR dd, mm, yy: INTEGER);
    VAR h, m, s: INTEGER;
  BEGIN Read(yy, mm, dd, h, m, s)
  END GetDMY;

  PROCEDURE Clock*(): INTEGER;
    VAR y, m, d, h, min, sec: INTEGER;
  BEGIN Read(y, m, d, h, min, sec)
    RETURN LSL(y MOD 100 MOD 64, 26) + LSL(m, 22) + LSL(d, 17) + LSL(h, 12) + LSL(min, 6) + sec
  END Clock;

  PROCEDURE SetEpoch*;
  BEGIN DateTime.SetEpoch(1970, 1, 1, 0, 0, 0); WatchDog.SetSeconds(UnixTime())
  END SetEpoch;
END RTC.
