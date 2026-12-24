# ComsTime scheduler optimization

The benchmark and channel implementation are unchanged. Only `COberon.Mod`
was modified. `ComsTime.bin` is the compiled standalone program.

## Build and run

Build the Oberon-2 compiler from the `feature-64bit-port` branch of
https://github.com/pahihu/o2c, then build the numeric-case RISC5 compiler:

```sh
cd Oberon07-tools/Oberon07
make numcase
cd ../Oberon0
make ORTool0
```

On Linux these host tools need exported symbols for their command lookup:
pass `DYNEXPORT="--ldflags -Wl,--export-dynamic"` to both make commands.
The host compiler also needs its normal source/symbol redirection configured,
including `Oberon07-tools/lib` and the platform-specific `System.Mod` alias.

From this package directory:

```sh
make ORP=/path/to/Oberon07/ORP ORL=/path/to/Oberon07/ORL
ORTool0 Execute ComsTime.bin/i
make test ORP=/path/to/Oberon07/ORP ORL=/path/to/Oberon07/ORL \
  ORTOOL0=/path/to/Oberon0/ORTool0
```

The makefile compiles with `/as` (Astrobe extensions and new symbol files),
links with `/i` (initialize imported modules), and runs with `/i` (timer
interrupts). These `/i` options belong to different tools and are both needed.
The `make run` target uses the exact simulator command shown above.

## Changes

* Inline enqueue/dequeue operations into `Pause`, avoiding calls to `EnQ`
  and `SelectTask` on every yield.
* Schedule directly from `Suspend`, avoiding the general `Pause` path for a
  task already known to be blocking. Retain FIFO order; do not hand control
  directly to a channel peer.
* Inline enqueue in `Wake`, while retaining its sleeping-state assertion.
* Make the internal `EnQ` helper a leaf procedure. This compiler keeps leaf
  arguments in registers and avoids the ordinary stack frame.
* Use the existing `Coroutines.FastTransfer` implementation supplied in the
  original package. Its seven RISC5 instructions keep the original 12-byte
  saved-context layout and avoid argument spills in the ordinary transfer.
  No new machine-code sequence or coroutine ABI is introduced.
* Suppress redundant generated pointer checks locally after validating task
  pointers/state. Keep assertions enabled. Pointer checks remain enabled in
  the rest of the module. The fast transfer pointer is initialized by the
  imported Coroutines module before the scheduler runs.
* Clear queue links on enqueue and dequeue. In particular, a timer waiter
  moved into the runnable queue must not retain its link into the timer list.
  As in the original queue, the tail pointer is meaningful only when the head
  is non-NIL; enqueue into an empty queue replaces it.

The idle task still runs every round, resets the watchdog, and checks timer
waiters. Sleeping tasks stay outside both queues; timed waiters stay in their
sorted queue. The running task stays outside the runnable queue. No compiler
or simulator sources were changed for measurement.

## Verification

* Full original workload: ten runs of 20,000 values, with timer interrupts.
* `SequenceTest`: two runs of 2,000 values, asserting every received value is
  exactly the next integer, starting at zero.
* `SchedulerTest`: FIFO yields; wake-at-tail ordering; sleeping-task states;
  positive and zero delays; an already-due deadline; out-of-order timer
  insertion and expiration; removal of a ready task; sleeping a non-running
  ready task; removal of a timer waiter; sleepers remaining asleep.
* `WakePreconditionTest`: intentionally wakes an idle task. It must report
  assertion trap #7; `make test` treats this expected trap as success.

The benchmark and sequence test reported a maximum main-stack excursion of
96 bytes in this simulator. The simulator's stack statistic is not a bound on
all coroutine stacks; the supplied task stack allocation is unchanged.

## Toolchain revisions

* Oberon07-tools: `58f934c8abb47ac525abbc02eeda66e026fab10f`
* o2c (`feature-64bit-port`): `8c8f1960fa11e2b8c0e41e4631bc1648efae1704`

See `results/` for raw output and `scheduler.patch` for the complete source
change. Baseline was run with `/ip` (interrupts and profiling); the final binary
was run with exactly `/i`. Profiling counts instructions without changing the
simulated CPU clock. All times below are simulated target times, not host
execution time. The simulator uses a 12 MHz timer model, with cache disabled.

## Measured results

| Metric | Original | Optimized |
|---|---:|---:|
| Total timed workload (200,000 iterations) | 22,791 ms | 18,671 ms |
| Mean iteration | 113.955 us | 93.355 us |
| Mean / four channel operations | 28.489 us | 23.339 us |
| Entire-program clocks | 285,540,562 | 236,112,360 |
| Entire-program instructions | 180,100,725 | 144,063,558 |

Iteration time decreased by 18.08% (throughput 1.221x).
Means above are calculated from the ten printed millisecond measurements;
the benchmark itself truncates its displayed microsecond averages to integers.
The per-channel figure is the benchmark's iteration/4 convention, including
scheduler/idle work; it is not an isolated measurement of a context switch.
Whole-program counters include startup, output, and the final one-second wait.

Binary SHA-256:
`d48a5e0bfba073e76cfbbc7d2fb6f91cfa97aac21aa2a8bff50037ac02935394`
