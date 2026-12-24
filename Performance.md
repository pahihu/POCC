# ComsTime performance before LoPri time slicing

The guard-optimized pre-slicing version measured **122.105 microseconds per iteration**.
The version immediately before moving the TimerCheck guard to the call sites
and reversing the AltReceive timeout/ready condition measures the same value.

| Version | Total timed milliseconds | Mean microseconds per iteration |
|---|---:|---:|
| Immediately before the two changes | 24,421 | 122.105 |
| Guard-optimized baseline | 24,421 | 122.105 |

The measured iteration-time change is 0.000%.
One iteration contains four channel communications plus context switches,
giving approximately **30.526 microseconds per communication plus switch**.
This quotient does not isolate scheduler or context-switch time.

The earlier pre-priority measurement documented in README.md was 95.070
microseconds per iteration. That pre-slicing result is 28.4% slower
than that historical reference. This difference predates the latest two
changes; that older runtime was not rerun in this comparison.

## Method

* Unmodified ComsTime.Mod: ten batches of 20,000 iterations, 200,000 total.
* Identical ORP numeric-case compiler, /as compilation and ORL /i linking.
* ORTool0 Execute ComsTime.bin/i: clock interrupts enabled, cache disabled,
  simulated 12 MHz RISC5 clock. Times are simulated CPU times, not host times.
* Before sources reconstructed by reverting only the two requested changes.
* Means computed from the sum of the millisecond batch timings. ComsTime's
  printed integer microsecond values truncate the fractional part.
* All benchmark tasks are LoPri. ComsTime uses SendInt/ReceiveInt and does not
  exercise AltReceive, AltSkip or high-priority communication.

Batch timings (milliseconds), identical for both runs:
`2442, 2442, 2442, 2442, 2442, 2442, 2442, 2442, 2443, 2442`.

## Whole-program counters

These include initialization, output and the final one-second timer wait,
so they cover more than the timed 200,000 iterations.

| Version | Clocks | Instructions |
|---|---:|---:|
| Before | 305,112,497 | 200,030,083 |
| Guard-optimized baseline | 305,112,515 | 200,002,758 |

The 18 whole-program clock difference does not change the measured
iteration mean. The latest changes affect startup/timer handling and ALT
selection rather than the repeated channel path measured here.

Raw outputs: orp/results/comstime-before-timer-guards.log and
orp/results/comstime-current-timer-guards.log. At that revision, all 14 regression tests passed
(ten PASS tests and four expected assertion-trap tests).

Toolchain revisions:

* Oberon07-tools: 58f934c8abb47ac525abbc02eeda66e026fab10f
* o2c feature-64bit-port: 8c8f1960fa11e2b8c0e41e4631bc1648efae1704

Measured pre-slicing ComsTime.bin SHA-256: `f3be2836dde298d972ea5ef10de62a03285ab6978146d4bcbc3c4a85a7cac874`.
