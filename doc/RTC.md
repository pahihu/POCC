# DS3234 real-time clock

`RTC.GetHMS(VAR hrs, mins, secs: INTEGER)` returns 24-hour time.
`RTC.GetDMY(VAR dd, mm, yy: INTEGER)` returns day, month and a two-digit year.
`RTC.Clock()` returns an INTEGER with year, month, day, hour, minute and
second in bits 31–26, 25–22, 21–17, 16–12, 11–6 and 5–0 respectively. The year
field contains the low six bits of the two-digit year and bit 31 may be set.

Each call takes a calendar snapshot in one SPI burst. A missing device, an
invalid calendar, or a set oscillator-stop flag yields zero from Clock and
zeroes all outputs of either getter. The module uses the RTC read-only.
A stopped clock must be set and its oscillator-stop flag cleared externally
before it can supply time.

`RTC.SetEpoch` applies a valid UTC snapshot to DateTime. It uses 2000–2099
when the century bit is clear, and 2100–2199 when set. Call it during startup
while WatchDog.Seconds is zero, as ComsTime does. When the RTC cannot supply
time, the current DateTime epoch is preserved. Set the hardware clock to UTC.
SetEpoch changes DateTime's interpretation of elapsed seconds, so applications
using persistent timestamps must choose a consistent epoch across boots.

## Shared SPI

| Control bit | Function |
| --- | --- |
| 0 | Select SD |
| 1 | Select RTC |
| 3 | Fast mode |
| 4 | Word mode |

RTC transactions use slow byte mode and deselect before returning. SD and
RTC transactions run synchronously without yielding. Do not call the bus
drivers from interrupt handlers.

Run ORTool0 with `TZ=UTC` on POSIX so its host-clock emulation supplies UTC.
Existing versions that return FF for the unimplemented status register can
still supply time when the calendar snapshot validates. The optional
[ORTool0 patch](../orp/simulator/README.md) adds status emulation and the `r` flag
for testing an absent RTC. `make test-rtc` checks the RTC against host time
with SD reads and writes surrounding it. With the patch applied, run
`RTC_TEST_ABSENT=1 make test-rtc` to also test the absent-device fallback.
