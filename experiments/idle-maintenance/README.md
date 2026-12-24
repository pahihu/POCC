# Idle maintenance measurements

All results use the same leaf-NextTask blocking-channel scheduler and the
unchanged ComsTime workload: ten runs of 20,000 iterations. The baseline is
the previous fastest default, 92.980 us/iteration. Each new binary was run
with exactly `ORTool0 Execute ComsTime.bin/i`, enabling timer interrupts.
Compiler, options, 12 MHz simulated clock model, and disabled cache are
unchanged. These are simulated target times, not host execution times.

| Idle variant | Total timed workload | Mean iteration | Reduction from baseline |
|---|---:|---:|---:|
| Previous default | 18,596 ms | 92.980 us | -- |
| Leaf WatchDog.Reset only | 18,446 ms | 92.230 us | 0.81% |
| Guarded TimerCheck call only | 18,395 ms | 91.975 us | 1.08% |
| Both changes | 18,245 ms | 91.225 us | 1.89% |

Means are calculated from all ten printed millisecond measurements, rather
than the benchmark's truncated integer-microsecond display. Whole-program
clock/instruction counts in each run.log include startup, output and the
final one-second wait as well as the timed workload.

## Exact changes

The leaf reset changes `PROCEDURE Reset*` to `PROCEDURE* Reset*` in WatchDog.
It still writes the same Timeout value (100) into WDT on every idle turn.
The timeout and reset frequency are unchanged. The leaf body compiles to
four instructions instead of eight, avoiding its stack frame.

The guard changes Idle's unconditional `TimerCheck` call to
`IF WPtr # NIL THEN TimerCheck END`. TimerCheck retains its existing internal
check. No timer clock read or time-based throttling was added. When a waiter
exists, the original check runs on every idle turn, preserving deadline
behavior. ComsTime has no timer waiters during its timed workload, so the
outer guard avoids empty calls. Workloads with persistent timer waiters can
have a different benefit, including the cost of a redundant head check.

Only WatchDog.Mod and/or COberon.Mod differ from the previous default.
ComsTime.Mod and Channels.Mod were byte-compared against that baseline.
The previous source and full output are preserved in before/.

All three variants passed SchedulerTest and SequenceTest, checking FIFO,
sleep/wake and timer behavior plus every one of 4,000 received sequence values.
The expected WakePreconditionTest assertion trap #7 is retained. The combined
version also passed WatchDogTest, covering timeout firing, repeated resets
preventing timeout, disable, and re-enable via Reset. Its Makefile test target
runs that additional test. All other tests must complete without traps.

Each variant includes source, the measured standalone ComsTime.bin, Makefile,
patch and raw measurement/test logs. Use the same build/run commands as the
root README from the variant directory. The combined version is the new root
default if it is the fastest measured version.
