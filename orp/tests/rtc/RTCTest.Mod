MODULE RTCTest;
  IMPORT DateTime, Main, RTC, SDCard, SYSTEM, UART, Out, WatchDog;

  VAR sector: SDCard.Sector;
    clock, d, m, y, h, min, s: INTEGER;
    stamp: ARRAY DateTime.ISOSize OF CHAR;

BEGIN
  WatchDog.Disable; WatchDog.SetSeconds(0); Out.Init(UART.PutCh);
  SDCard.GetSector(0, sector); ASSERT(sector[0] = 0A5H);
  clock := RTC.Clock();
  RTC.GetDMY(d, m, y); RTC.GetHMS(h, min, s); RTC.SetEpoch;
  DateTime.Now(stamp);
  IF SYSTEM.BIT(-60, 0) THEN
    ASSERT((clock = 0) & (d = 0) & (m = 0) & (y = 0) &
      (h = 0) & (min = 0) & (s = 0));
    ASSERT(stamp = "1970-01-01T00:00:00Z")
  ELSE
    ASSERT((clock # 0) & (d >= 1) & (d <= 31) & (m >= 1) & (m <= 12) &
      (y >= 0) & (y <= 99) & (h >= 0) & (h < 24) & (min >= 0) & (min < 60) &
      (s >= 0) & (s < 60))
  END;
  Out.String("PACKED "); Out.Int(clock, 0); Out.Ln;
  Out.String("STAMP "); Out.String(stamp); Out.Ln;
  sector[0] := 05AH; SDCard.PutSector(0, sector);
  SDCard.GetSector(0, sector); ASSERT(sector[0] = 05AH);
  Out.String("RTCTest PASS"); Out.Ln; Main.Abort
END RTCTest.
