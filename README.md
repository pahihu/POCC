# ComsTime optimized RISC5 scheduler

The root package contains the fastest measured blocking-channel version.
Only COberon.Mod differs from the original runtime; the benchmark workload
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

## Runtime changes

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
| Timed workload, 200,000 iterations | 22,791 ms | 18,596 ms |
| Mean iteration | 113.955 us | 92.980 us |
| Mean / four channel operations | 28.489 us | 23.245 us |
| Entire-program cycles | 285,540,562 | 235,212,424 |
| Entire-program instructions | 180,100,725 | 145,334,843 |

Iteration time decreased by 18.41%
(throughput 1.226x). Means are calculated from all ten
printed millisecond measurements; the benchmark itself displays truncated
integer microseconds. The /4 figure includes scheduling and idle work and
is not an isolated context-switch measurement. Whole-program counters also
include startup, output and the final one-second wait.

The previous inline scheduler measured 93.355 us. The leaf NextTask changes
that to 92.980 us, a 0.40% reduction.

## Tests and experiments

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
`527bcb7cd74e4f075ca8dfe52d9bdc41ca6f443367de5d187167f0798bd68167`
