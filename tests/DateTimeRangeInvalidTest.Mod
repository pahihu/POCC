MODULE DateTimeRangeInvalidTest;
  IMPORT MainDebug, DateTime;
  VAR text: ARRAY DateTime.ISOSize OF CHAR;
BEGIN
  DateTime.SetEpoch(9999, 12, 31, 23, 59, 59);
  DateTime.Format(1, text)
END DateTimeRangeInvalidTest.
