# Leaf scheduling experiment

Each result uses the unchanged ten-by-20,000 ComsTime workload, the same
numeric-case compiler and options, and `ORTool0 Execute ComsTime.bin/i`.
All times are simulated 12 MHz target times with cache disabled. Means are
calculated from all ten printed millisecond durations, not the benchmark's
truncated integer microsecond display.

| Pause implementation | Suspend/Wake channels | Wait/Signal channels |
|---|---:|---:|
| Previous inline queue logic | 93.355 us | 98.005 us |
| Leaf SelectTask | 93.230 us | 97.575 us |
| Leaf NextTask: requeue and select | 92.980 us | 96.760 us |

| Change from previous inline version | Suspend/Wake | Wait/Signal |
|---|---:|---:|
| Leaf SelectTask | 0.13% less time | 0.44% less time |
| Leaf NextTask | 0.40% less time | 1.27% less time |

`leaf-select-*` makes SelectTask a leaf procedure and calls it from Pause
instead of inlining the dequeue. Its empty-queue assertion is moved into
Pause and Loop before the call, because this compiler omits ASSERTs inside
leaf procedures. The enqueue remains in Pause, and Suspend remains unchanged.

`leaf-schedule-*` instead adds a leaf NextTask that performs both requeueing
and selection. Pause retains only validation, the call, and the conditional
context switch. The helper's current-task and queue-availability assumptions
are explicitly checked by the ordinary Pause procedure before entering the
leaf. Its register locals avoid stack spills during the queue manipulation.
Suspend and the original non-leaf SelectTask used by Loop remain unchanged.

The gains are small: the previous queue logic was already inline, so a leaf
helper exchanges some memory accesses for a call and extra register moves.
Instruction counts alone do not predict the result: these RISC5 timings also
charge for memory accesses. Full simulator counters are in each run.log.

Only COberon.Mod differs from the corresponding prior channel implementation.
The benchmark and Channels.Mod were byte-compared against their respective
prior versions. The root package now uses leaf-schedule-suspend, the fastest
measured variant. Previous sources and logs are in before/.

All four variants passed SchedulerTest and SequenceTest (4,000 checked
values). Both active-wait variants also passed ChannelReuseTest. The expected
WakePreconditionTest assertion trap #7 still occurs in all variants. The
initial short sequence-check runs also asserted every value; their timing
is not used in the table. Each variant includes the full measured binary,
source, Makefile, patch and test/measurement logs.

Build from a variant's directory using the same Makefile commands as the root
README. All toolchain revisions and settings are the same as the root package.
The microsecond means have millisecond measurement resolution across the
whole workload; differences of a few thousandths of a microsecond should not
be interpreted as exact cycle counts for an individual scheduler call.
