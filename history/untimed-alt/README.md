# ComsTime with a suspending ALT

The root package uses the user's supplied Channels.Mod unchanged. It retains
Channel = COberon.Task and implements ALT by registering, suspending and
cleaning up. There is no polling or channel-descriptor allocation. The
previous scheduler and Idle optimizations are retained.

## Channels

```oberon
selected := Channels.AltReceive(inputs);
value := Channels.ReceiveInt(selected)
```

Use the actual array entries as channel variables: each sender sends through
its corresponding inputs[i]. Channels are unidirectional, connect exactly one
sender and one receiver, and there is at most one channel per direction
between each pair of tasks. NIL means an empty channel, not a disabled input.
The receiver suspends when no sender is ready. The selected sender is detached
from its slot, so ReceiveInt(selected) completes without suspension and other
ready senders remain available. See Channels.md and AltReceiveTest.Mod for the
full contract and example. The returned value is a one-shot selected sender,
not a persistent shared handle.

## Build and run

Build the Oberon-2 compiler from the feature-64bit-port branch of
https://github.com/pahihu/o2c. Build the numeric-case RISC5 compiler using
`make numcase` in Oberon07-tools/Oberon07, and the simulator using
`make ORTool0` in Oberon07-tools/Oberon0.
On Linux, pass `DYNEXPORT="--ldflags -Wl,--export-dynamic"` to these host-tool
builds and configure the host compiler's source/symbol redirection.

From this package directory:

```sh
make ORP=/path/to/Oberon07/ORP ORL=/path/to/Oberon07/ORL
ORTool0 Execute ComsTime.bin/i
make test ORP=/path/to/Oberon07/ORP ORL=/path/to/Oberon07/ORL \
  ORTOOL0=/path/to/Oberon0/ORTool0
```

Compilation uses /as, linking uses /i to initialize modules, and execution
uses /i to enable timer interrupts. `make run` uses that exact simulator
command. AltReceiveTest.bin is an additional standalone ALT example.

## Validation

All current tests pass: SchedulerTest, SequenceTest (4,000 checked values),
WatchDogTest, and AltReceiveTest. WakePreconditionTest must deliberately
produce assertion trap #7. The former AltInvalidTest, which rejected an
all-NIL input array, is removed because that is a valid waiting ALT here.

The ALT test verifies immediate readiness in the last entry; cleanup of empty
entries before it; actual receiver suspension; two senders arriving before
receiver resumption without double Wake; selection and detachment; retention
of the other ready sender; repeated channel use; timer-delayed arrival; and
non-suspending consumption, including after one deliberate receiver yield.

## ComsTime measurement

The original benchmark source is unchanged: ten runs of 20,000 iterations.
All optimized runs use the same compiler/settings and simulated 12 MHz clock,
with cache disabled and timer interrupts enabled. Times are simulated CPU
times, not host wall time. This measures ordinary SendInt/ReceiveInt traffic;
ComsTime does not itself execute ALT.

| Version | Mean iteration |
|---|---:|
| Original uploaded runtime | 113.955 us |
| Optimized runtime before ALT | 91.225 us |
| Previous polling ALT with shared descriptors | 102.920 us |
| Current supplied suspending ALT | 91.975 us |

The current version is 10.63% less time than the previous
polling/shared-descriptor version, 0.82% more than the
pre-ALT optimized version, and 19.29% less than the
original upload. Means are calculated from all ten millisecond measurements;
the benchmark itself displays truncated integer microseconds.

Current timed total: 18,395 ms over 200,000 iterations.
Whole-program clocks: 232,800,272; instructions: 143,503,555.
Whole-program counters also include startup, output and the final one-second
wait. The simulator reports a 96-byte main-stack excursion for ComsTime;
that statistic does not bound every coroutine stack.

Raw current logs are in results/. history/polling-alt/ preserves the replaced
polling implementation and documentation. history/before-alt/ preserves the
pre-ALT runtime. Earlier optimization experiments remain in experiments/.
Their measurements describe their own saved sources, not the current default.
channels.patch is the channel change from the original upload;
scheduler.patch contains all three modified runtime modules.

## Toolchain revisions

* Oberon07-tools: 58f934c8abb47ac525abbc02eeda66e026fab10f
* o2c feature-64bit-port: 8c8f1960fa11e2b8c0e41e4631bc1648efae1704

No compiler/simulator code was modified for measurement. The uploaded
baseline used /ip for interrupts and profiling; profiling does not change
simulated clock accounting. The current run used exactly /i.

ComsTime.bin SHA-256:
`1789686ce4e20dfba74348e19582067e057eb9bb61115052f2c746db5814d403`
