# Active-wait channel experiment

The straightforward Wait/Signal change is **4.98% slower**
than the optimized Suspend/Wake scheduler from the previous version.

| Metric | Suspend/Wake | Submit + Wait / Signal |
|---|---:|---:|
| Timed workload: 200,000 iterations | 18,671 ms | 19,601 ms |
| Mean iteration | 93.355 us | 98.005 us |
| Mean iteration / four channel operations | 23.339 us | 24.501 us |
| Whole-program cycles | 236,112,360 | 247,272,630 |
| Whole-program instructions | 144,063,558 | 152,231,088 |

The exact benchmark source, scheduler, compiler, flags and simulator are the
same. Both binaries were run with `ORTool0 Execute ComsTime.bin/i`, enabling
timer interrupts, using the simulator's 12 MHz clock model and no cache.
Times are simulated CPU times, not host execution times. Means are computed
from all ten printed millisecond durations rather than the benchmark's
truncated integer microsecond display. Whole-program counters also include
startup, output and the final one-second wait.

## What changed

Only Channels.Mod changed for the timed run. The first participant publishes
its task and data address using Submit, then calls Wait. The matching
participant copies the integer and calls Signal instead of Wake. Wait calls
Pause until its per-task signal is set. Waiting tasks stay runnable.

The completion check uses a per-task flag, not `C = NIL`. Channel reuse before
the original participant resumes can make a channel-NIL polling loop miss its
completion. The included ChannelReuseTest specifically exercises that case,
including sender-first and receiver-first rendezvous, and passes.

The root package retains the faster Suspend/Wake version. This subdirectory
contains the measured active-wait version, including its standalone binary.
Use the same Makefile commands documented in the root README, from here.
The active version's test target additionally runs ChannelReuseTest.

## Correctness and diagnostic evidence

SequenceTest passed: every one of 4,000 received values was checked against
its expected sequence value. ChannelReuseTest passed and confirmed that a
waiting sender remained in the runnable state. Logs are included in results/.

Separate instrumented runs counted actual coroutine transfers and calls to
Pause over 4,000 iterations. Their timing is NOT used in the comparison above.
Counts include idle/output work during each measured receive loop and are
therefore approximate workload rates:

| Diagnostic rate | Suspend/Wake | Active wait |
|---|---:|---:|
| Transfers per iteration | 5.520 | 5.013 |
| General Pause calls per iteration | 1.520 | 5.013 |

Active waiting actually uses fewer transfers for this benchmark's scheduling
pattern, but routes every wait through the general Pause scheduler, and adds
Submit and Wait calls plus completion-flag checks. The optimized blocking
version has a specialized Suspend path. This is consistent with the measured
increase in executed instructions and runtime; fewer transfers alone do not
make this implementation faster.

Instrumented COberon.Mod and ComsTime.Mod files and their output are provided
in diagnostics/ so the counts can be reproduced. They are separate from the
unmodified timed benchmark and runtime used in this directory.

The benchmark, sequence test, and channel-reuse test completed without traps.
No further optimization (for example, making Submit and Signal leaf
procedures) was included: this measures the exact change proposed.

Active binary SHA-256:
`82cb33db03099e3587ac508773a7a139f8e353f2cd98f939311c4c6f49620773`
