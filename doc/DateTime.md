# UTC date and time

`Calendar` supplies Gregorian date validation and YYYYMMDD parsing to
`DateTime` and the XML-RPC parser. The XML-RPC parser links the calendar helpers without
the clock and timestamp-formatting code.

`DateTime` defaults to Unix time: seconds since 1970-01-01T00:00:00Z.
`SetEpoch` can select another UTC base datetime. `WatchDog.Seconds` and
explicit Format inputs are interpreted as seconds relative to that base.
It formats UTC timestamps as `YYYY-MM-DDTHH:MM:SSZ`,
using Gregorian leap-year rules and whole seconds. No local-time or daylight
saving adjustment is applied.
ComsTime can seed this epoch at startup with `RTC.SetEpoch`. See
[RTC.md](RTC.md) for clock validity and UTC configuration.

```oberon
VAR stamp: ARRAY DateTime.ISOSize OF CHAR;

DateTime.Now(stamp);
Out.String(stamp)
```

## API

* `ISOSize = 21`: buffer size including the terminating 0X character.
* `Now(VAR text: ARRAY OF CHAR)`: reads WatchDog.Seconds once and formats
  that snapshot, without changing the clock or interrupt state.
* `Format(seconds: INTEGER; VAR text: ARRAY OF CHAR)`: formats an explicit
  offset in seconds relative to the configured epoch.
* `SetEpoch(year, month, day, hour, minute, second: INTEGER)`: sets the UTC
  base datetime. All components are validated before changing the base;
  invalid Gregorian dates or time components cause assertion trap #7.

Both formatting procedures require at least 21 characters of buffer space.
A shorter buffer causes assertion trap #7 before writing. Larger buffers are
accepted; characters beyond the terminating 0X at index 20 remain unchanged.

With the default Unix epoch:

```oberon
DateTime.Format(0, stamp);          (*1970-01-01T00:00:00Z*)
DateTime.Format(951827696, stamp);  (*2000-02-29T12:34:56Z*)
```

## Custom epoch

```oberon
DateTime.SetEpoch(2000, 1, 1, 0, 0, 0);
DateTime.Format(0, stamp);      (*2000-01-01T00:00:00Z*)
DateTime.Format(86400, stamp);  (*2000-01-02T00:00:00Z*)
DateTime.Format(-1, stamp);     (*1999-12-31T23:59:59Z*)
```

Epoch years can be 1 through 9999, with valid month/day values. Hours are
0..23 and minutes/seconds are 0..59. A non-midnight epoch is supported.
Restore Unix interpretation with `SetEpoch(1970, 1, 1, 0, 0, 0)`.

`SetEpoch` changes only DateTime's base; it does not alter WatchDog.Seconds,
WatchDog.Milliseconds, or interrupt state. Set the underlying seconds offset
with `WatchDog.SetSeconds(value)`. Now formats that counter relative to the
selected base. Configuration and conversion do not yield to other tasks;
configure the epoch outside interrupt handlers.


## Range and tests

The RISC5 INTEGER is signed 32-bit. With the default Unix epoch, its range is:

| Unix seconds | UTC timestamp |
|---:|---|
| -2147483648 | 1901-12-13T20:45:52Z |
| 0 | 1970-01-01T00:00:00Z |
| 2147483647 | 2038-01-19T03:14:07Z |

Negative offsets are supported. Epoch dates are kept as a day number and
time of day rather than a Unix-seconds offset, so custom bases beyond 2038
do not cause integer overflow. Conversion splits the signed seconds offset
before adding the base and uses a bounded calendar search.

The formatted result must be within 0001-01-01T00:00:00Z through
9999-12-31T23:59:59Z; a result outside this four-digit-year range causes
assertion trap #7 before any buffer writes.
Unix time uses 86400 seconds per day; leap seconds are not represented.

`orp/tests/DateTimeTest.Mod` contains 96 fixtures generated independently using
Python datetime. They cover negative values, epoch and time-of-day boundaries,
month/year transitions, leap days including 2000, and both INTEGER limits.
It also checks Now against WatchDog.Seconds, NUL termination, and preservation
of a larger buffer's tail. DateTimeBufferInvalidTest checks the expected
assertion for a 20-character buffer. Run the suite with `make test`.

DateTimeEpochTest adds 89 independently generated custom-epoch cases,
including non-midnight bases, negative offsets, both INTEGER limits, years
0001 and 9999, and leap/non-leap centuries 1900, 2000, 2100 and 2400.
It verifies that Now uses the chosen epoch without changing the counter and
that Unix interpretation can be restored. DateTimeEpochInvalidTest and
DateTimeRangeInvalidTest check invalid dates and out-of-range results.

## Calendar dates

`DateTime.Date` holds exported INTEGER `year`, `month`, `day` fields.
`ValidDate(date)` validates Gregorian dates from 0001-01-01 to 9999-12-31.
`ParseDate(text, date)` accepts a 0X-terminated string and reads its first eight
characters as YYYYMMDD, returning
FALSE without changing date if invalid. `FormatDate(date, text)` requires a
nine-character output buffer and writes YYYYMMDD followed by NUL. It returns
FALSE without changing text for invalid dates or insufficient buffer space.
These helpers are independent of the timestamp epoch and are used by DBF.
