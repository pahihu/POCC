# ComsTime RISC5 scheduler and ALT channels

The root package contains the current scheduler and ALT-capable blocking channels.
COberon.Mod, WatchDog.Mod and Channels.Mod differ from the original runtime; the benchmark workload
and channel implementation are unchanged. ComsTime.bin is standalone.

## Build and run

Build the Oberon-2 compiler from the feature-64bit-port branch of
https://github.com/pahihu/o2c, then run `make numcase` in
Oberon07-tools/Oberon07 and `make ORTool0` in Oberon07-tools/Oberon0.
On Linux, pass `DYNEXPORT="--ldflags -Wl,--export-dynamic"` to both host-tool
builds for dynamic command lookup. Configure the host compiler's redirection
table to include Oberon07-tools/lib and its platform-specific System.Mod.

From this package directory:

```sh
make ORP=/path/to/Oberon07/ORP ORL=/path/to/Oberon07/ORL
ORTool0 Execute ComsTime.bin/i
make test ORP=/path/to/Oberon07/ORP ORL=/path/to/Oberon07/ORL \
  ORTOOL0=/path/to/Oberon0/ORTool0
```

The makefile compiles with /as (Astrobe extensions and new symbol files),
links with /i (initialize imported modules), and runs with /i (timer
interrupts). These /i options belong to different tools and are both needed.
`make run` uses the exact simulator command above.

## ALT receive

Channels now exports `AltReceive(channels: ARRAY OF Channel): Channel`.
Initialize channels with Init, copy their shared handles into an array, then:

```oberon
selected := Channels.AltReceive(inputs);
value := Channels.ReceiveInt(selected)
```

ALT returns the first channel in array order with a pending sender. If none
is ready, it yields and scans again. Receive immediately on the returned
handle without yielding in between; this receive does not block. NIL array
entries are disabled. At least one initialized channel is required.
See Channels.md for the full example, API contract and test coverage.

Channel is now an opaque shared handle rather than an alias for COberon.Task.
This ensures that consuming through ALT's returned copy updates all aliases.
Init must be called before constructing ALT arrays or communicating. Code
that accessed Channel as Task must use the channel API and be recompiled.

## Runtime changes

* WatchDog.Reset is a leaf procedure, removing its stack frame while still
  resetting the same 100-ms watchdog on every idle turn.
* Idle calls TimerCheck only when WPtr is non-NIL. TimerCheck retains its
  internal guard; timer waiters are still checked every idle turn.

* Pause calls a leaf NextTask that requeues an active current task and selects
  the next runnable task. Its queue manipulation uses register locals. Pause
  validates its assumptions before entering the leaf, then switches only
  when the selected task differs from the previous task.
* Suspend schedules directly, avoiding the general Pause path for a task
  already known to be blocking. FIFO ordering is preserved.
* Wake inlines enqueueing while retaining its sleeping-state assertion.
* The internal EnQ helper is a leaf procedure.
* Switching uses the existing Coroutines.FastTransfer supplied in the
  original package: seven RISC5 instructions with the same 12-byte saved
  context layout. No coroutine ABI or machine-code change was introduced.
* Redundant pointer checks are suppressed in specific validated paths;
  assertions remain enabled in ordinary procedures. This compiler omits
  checks and assertions in leaf procedures, whose assumptions are enforced
  by their callers or internal scheduler invariants.
* Queue links are cleared on enqueue and dequeue. A timer waiter moved into
  the runnable queue cannot retain its link into the timer list. BPtr is
  meaningful only when FPtr is non-NIL, as in the original queue.

Idle still runs every round, resets the watchdog and checks the sorted timer
queue. Sleeping tasks remain outside both queues; the current task remains
outside the runnable queue. The task stack allocation is unchanged. No
compiler or simulator sources were modified for measurement.

## Measured results

All numbers use the unchanged ten runs of 20,000 iterations with timer
interrupts, at the simulator's 12 MHz clock model and with cache disabled.
Times are simulated target times, not host execution times.

| Metric | Original | Current optimized |
|---|---:|---:|
| Timed workload, 200,000 iterations | 22,791 ms | 20,584 ms |
| Mean iteration | 113.955 us | 102.920 us |
| Mean / four channel operations | 28.489 us | 25.730 us |
| Entire-program cycles | 285,540,562 | 259,068,363 |
| Entire-program instructions | 180,100,725 | 157,545,369 |

Iteration time decreased by 9.68%
(throughput 1.107x). Means are calculated from all ten
printed millisecond measurements; the benchmark itself displays truncated
integer microseconds. The /4 figure includes scheduling and idle work and
is not an isolated context-switch measurement. Whole-program counters also
include startup, output and the final one-second wait.

Before adding shared ALT-capable channels, the inline scheduler measured
93.355 us. Leaf NextTask alone reduced
that to 92.980 us. The idle-maintenance changes further reduce it to
91.225 us, 1.89% less than the previous default.

Shared ALT-capable channel metadata and validation add 12.82%
to ComsTime relative to the previous 91.225-us Task-alias channel version.
The current benchmark still uses only ordinary SendInt/ReceiveInt; this is
the cost of the new shared-channel representation, not an ALT throughput
measurement. The previous feature-free default is preserved, buildable, in
history/before-alt/. Its timing is also in results/previous-before-alt.log.

## Tests and experiments

AltReceiveTest and AltInvalidTest were added to make test. The first checks
selection, delayed readiness, sender versus receiver direction, alias-safe
reuse and absence of a scheduler yield on the receive-after-ALT path. The
second intentionally checks the assertion for an all-disabled array.
AltReceiveTest.bin is included as a standalone working example.

WatchDogTest also passes, checking timeout, repeated resets, disable and
re-enable. The root Makefile includes this test.

* experiments/idle-maintenance compares leaf WatchDog.Reset, a guarded
  TimerCheck call, and both together. It preserves the previous default and
  all three measured variants with binaries, tests and output.
* results/previous-leaf-scheduler.log preserves the 92.980-us baseline.

SchedulerTest and SequenceTest pass. They cover FIFO scheduling, sleep/wake,
positive and zero delays, already-due deadlines, timer ordering, removal of
ready/timed tasks, and every one of 4,000 sequence values. WakePreconditionTest
intentionally wakes an idle task and must produce assertion trap #7.
The benchmark and sequence test report a 96-byte main-stack excursion in the
simulator; that statistic is not a bound on every coroutine's stack.

* experiments/active-wait preserves the initial Submit + Wait / Signal test:
  98.005 us versus the previous blocking version's 93.355 us.
* experiments/leaf-scheduling compares inline scheduling, leaf SelectTask and
  leaf NextTask with BOTH channel implementations. It includes four complete
  variants, binaries, patches and raw logs. Leaf active waiting reaches
  96.760 us and remains slower than blocking channels.
* results/previous-inline-optimized.log preserves the previous default result.
  results/optimized.log is the current default result; scheduler.patch is the
  complete diff from the uploaded original source.

## Toolchain revisions

* Oberon07-tools: 58f934c8abb47ac525abbc02eeda66e026fab10f
* o2c feature-64bit-port: 8c8f1960fa11e2b8c0e41e4631bc1648efae1704

Baseline used /ip (interrupts and profiling); the optimized runs used /i.
Profiling counts instructions without changing the simulated clock.

Current binary SHA-256:
`651d3fec68f6b1f9651d1126cb1fe4874154b808be7839e2b1244a6c758ca587`
