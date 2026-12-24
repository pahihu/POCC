# UTC date and time

`DateTime` interprets `WatchDog.Seconds` as Unix time: seconds since
1970-01-01T00:00:00Z. It formats UTC timestamps as `YYYY-MM-DDTHH:MM:SSZ`,
using Gregorian leap-year rules and whole seconds. No local-time or daylight
saving adjustment is applied.

```oberon
VAR stamp: ARRAY DateTime.ISOSize OF CHAR;

DateTime.Now(stamp);
Out.String(stamp)
```

## API

* `ISOSize = 21`: buffer size including the terminating 0X character.
* `Now(VAR text: ARRAY OF CHAR)`: reads WatchDog.Seconds once and formats
  that snapshot, without changing the clock or interrupt state.
* `Format(unix: INTEGER; VAR text: ARRAY OF CHAR)`: formats an explicit Unix
  timestamp independently of the current clock.

Both formatting procedures require at least 21 characters of buffer space.
A shorter buffer causes assertion trap #7 before writing. Larger buffers are
accepted; characters beyond the terminating 0X at index 20 remain unchanged.

```oberon
DateTime.Format(0, stamp);          (*1970-01-01T00:00:00Z*)
DateTime.Format(951827696, stamp);  (*2000-02-29T12:34:56Z*)
```

Set the underlying time with `WatchDog.SetSeconds(value)`. DateTime does not
set or synchronize the clock. Until seconds are set, its initial zero value
corresponds to the Unix epoch.

## Range and tests

The RISC5 INTEGER is signed 32-bit. The full supported range is:

| Unix seconds | UTC timestamp |
|---:|---|
| -2147483648 | 1901-12-13T20:45:52Z |
| 0 | 1970-01-01T00:00:00Z |
| 2147483647 | 2038-01-19T03:14:07Z |

Negative seconds are supported. Conversion avoids negating the minimum
integer and avoids intermediate seconds multiplication that could overflow.
Unix time uses 86400 seconds per day; leap seconds are not represented.

`tests/DateTimeTest.Mod` contains 96 fixtures generated independently using
Python datetime. They cover negative values, epoch and time-of-day boundaries,
month/year transitions, leap days including 2000, and both INTEGER limits.
It also checks Now against WatchDog.Seconds, NUL termination, and preservation
of a larger buffer's tail. DateTimeBufferInvalidTest checks the expected
assertion for a 20-character buffer. Run the suite with `make test`.
