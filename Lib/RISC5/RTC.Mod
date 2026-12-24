MODULE RTC;
  (*Read-only DS3234 on the shared SPI bus. The RTC is configured in UTC.*)
  IMPORT SPI, DateTime;

  PROCEDURE BCD(value: INTEGER): INTEGER;
    VAR lo, hi, result: INTEGER;
  BEGIN lo := value MOD 16; hi := value DIV 16; result := -1;
    IF (lo < 10) & (hi < 10) THEN result := hi * 10 + lo END
    RETURN result
  END BCD;

  PROCEDURE Read(VAR d: DateTime.Date; VAR h, m, s: INTEGER): BOOLEAN;
    VAR raw: ARRAY 7 OF INTEGER; i, hour, status: INTEGER; valid: BOOLEAN;
  BEGIN
    SPI.Select(SPI.RTC); SPI.Send(0);
    FOR i := 0 TO 6 DO raw[i] := SPI.ByteIn() END;
    SPI.Select(0);
    SPI.Select(SPI.RTC); SPI.Send(0FH); status := SPI.ByteIn(); SPI.Select(0);

    s := BCD(raw[0]); m := BCD(raw[1]); hour := raw[2];
    IF (hour >= 40H) & (hour < 80H) THEN
      h := BCD(hour MOD 20H);
      IF (h >= 1) & (h <= 12) THEN h := h MOD 12 + (hour DIV 20H MOD 2) * 12
      ELSE h := -1
      END
    ELSE h := BCD(hour)
    END;
    d.day := BCD(raw[4]); d.month := BCD(raw[5] MOD 80H);
    d.year := BCD(raw[6]);
    (*Older ORTool0 returns FF for the unimplemented status register.*)
    valid := ((status < 80H) OR (status = 0FFH)) & (hour < 80H) & (raw[3] >= 1) & (raw[3] <= 7) &
      (d.year >= 0) & (s >= 0) & (s < 60) & (m >= 0) & (m < 60) & (h >= 0) & (h < 24);
    INC(d.year, 2000 + raw[5] DIV 80H * 100)
    RETURN valid & DateTime.ValidDate(d)
  END Read;

  PROCEDURE GetHMS*(VAR hrs, mins, secs: INTEGER);
    VAR d: DateTime.Date;
  BEGIN
    IF ~Read(d, hrs, mins, secs) THEN hrs := 0; mins := 0; secs := 0 END
  END GetHMS;

  PROCEDURE GetDMY*(VAR dd, mm, yy: INTEGER);
    VAR d: DateTime.Date; h, m, s: INTEGER;
  BEGIN
    IF Read(d, h, m, s) THEN dd := d.day; mm := d.month; yy := d.year MOD 100
    ELSE dd := 0; mm := 0; yy := 0
    END
  END GetDMY;

  PROCEDURE Clock*(): INTEGER;
    VAR d: DateTime.Date; h, m, s, packed: INTEGER;
  BEGIN packed := 0;
    IF Read(d, h, m, s) THEN
      packed := LSL(d.year MOD 100 MOD 64, 26) + LSL(d.month, 22) +
        LSL(d.day, 17) + LSL(h, 12) + LSL(m, 6) + s
    END
    RETURN packed
  END Clock;

  PROCEDURE SetEpoch*;
    (*Call at startup, while WatchDog.Seconds is still zero.*)
    VAR d: DateTime.Date; h, m, s: INTEGER;
  BEGIN
    IF Read(d, h, m, s) THEN DateTime.SetEpoch(d.year, d.month, d.day, h, m, s) END
  END SetEpoch;
END RTC.
