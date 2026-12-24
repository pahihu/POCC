# RISC5 scheduler performance

## Blocking integer rendezvous

POCC v184 shares one register-local runnable-queue selector between
`Pause`, `Suspend`, and the scheduler's initial dispatch. The ordinary
callers check that the selector found a task. `Wake` handles a sleeping
task directly and unlinks a timer waiter before enqueuing it.
`SendInt` reads the peer's address once and still handles both ALT markers.

| Interval (cycles) | v183 LoPri | v184 LoPri | v183 HiPri | v184 HiPri |
|---|---:|---:|---:|---:|
| Call `ReceiveInt`, block, and reach the sender's `SendInt` call | 182 | 149 | 201 | 153 |
| Call `SendInt`, queue the receiver, and return | 118 | 102 | 117 | 101 |
| Sender calls `Suspend(0)`, receiver resumes, and `ReceiveInt` returns | 377 | 318 | 168 | 120 |
| **Total** | **677** | **569** | **486** | **374** |

The benchmark installs a receiver and a sender at the same priority.
The receiver calls `ReceiveInt` on an empty channel and checks the
delivered integer and empty channel before halting. The sender calls
`SendInt` and then `Suspend(0)`. The LoPri FIFO dispatches the idle task
once on the return leg. The HiPri case has two direct coroutine transfers.

Built with the pinned numeric-case ORP (Oberon07-tools `ec246f86e631`),
using `/as` and the package's record-channel `/ash` settings. Measured
with ORTool0 at 12 MHz, `/i` enabled and cache disabled. The trace reads
the simulator cycle counter immediately before executing the call or
return-site instruction. No guest code is inserted at those sites.
The whole-program counters agree with an uninstrumented run. The
`Coroutines.FastTransfer` body takes 10 cycles per transfer.

## Current ComsTime workload

The ten batches of 20,000 iterations in the unchanged `ComsTime.Mod`
ran with the same compiler and ORTool0 settings.

| Measurement | v183 | v184 |
|---|---:|---:|
| Mean simulated time per iteration | 128.255 µs | 111.320 µs |
| Whole-program cycles | 319,896,484 | 279,252,515 |
| Linked binary | 22,528 bytes | 22,200 bytes |

The mean includes all four channel operations and the scheduler activity
in each ComsTime iteration. Whole-program cycles also include startup,
output, and the benchmark's final one-second wait.

## Round-robin ComsTime

`ComsTimeRR` runs the same four-task ring as `ComsTime`. Its
`Channels` and `RS232` imports resolve to `COberonRR` through staged
copies of those modules. Each measurement runs ten batches of
20,000 iterations.

| Target | ComsTime | ComsTimeRR | Time reduction |
|---|---:|---:|---:|
| RISC5 with ORTool0 at 12 MHz | 111.320 µs | 90.005 µs | 19.1% |
| Cortex-M0 with Thumbulator at 12 MHz | 139.075 µs | 108.415 µs | 22.0% |
| Native Linux x86-64 | 1.295 µs | 1.060 µs | 18.1% |

Times are means per iteration. The native numbers are medians of three
full runs per binary on one logical CPU. Individual native run means
were 1.235–1.315 µs for ComsTime and 1.055–1.135 µs for ComsTimeRR.

RISC5 used the pinned numeric-case ORP and ORTool0
(`ec246f86e631`), with interrupts enabled and the memory cache disabled.
The RISC5 executable went from 22,200 to 20,796 bytes. Dividing each
iteration by four gives 27.830 µs and 22.501 µs per rendezvous,
respectively. This includes scheduler work and any idle turns during
the timed batches. Cortex-M used ORPC, Arm GCC 14.2, and Thumbulator
`f06a320f05bc`.

```sh
make run
make comstime-rr-run
make cortexm-run CORTEXM_APP=ComsTimeRR
make host-run HOST_APP=ComsTimeRR
```

## Round-robin channel handoff in v187

`COberonRR.Suspend` now marks the current task asleep and dispatches
directly through the same circular-list selector as `Pause`. Idle
guarantees a runnable successor. `Wake` keeps the state check and
avoids rechecking the same pointer before marking the task runnable.

| RISC5 interval (cycles) | v186 | v187 |
|---|---:|---:|
| `ReceiveInt` call to the sender's `SendInt` call | 170 | 141 |
| `SendInt` call to its return | 71 | 70 |
| `SendInt` return to the receiver's `ReceiveInt` return | 250 | 217 |
| **Total** | **491** | **428** |

The receiver starts on an empty channel. The sender delivers one
integer and calls `Suspend(0)`. The return leg includes the idle
turn in the round-robin list. These counts use instruction-boundary
tracing at 12 MHz in ORTool0 with cache disabled and interrupts enabled.

| ComsTimeRR, mean time per iteration | v186 | v187 |
|---|---:|---:|
| RISC5, ORTool0 at 12 MHz | 90.005 µs | 78.600 µs |
| Cortex-M0, Thumbulator at 12 MHz | 108.415 µs | 101.295 µs |

Both versions run ten batches of 20,000 iterations. The linked RISC5
benchmark grows from 20,796 to 20,808 bytes.

## ALT marker check in v188

`Channels.Transfer` and `Channels.SendInt` recognize ALT markers by
an arithmetic shift right by one. Exactly `AltWait` (−1) and
`AltReady` (−2) produce −1. `SendInt` reads the peer address directly
for the test and the write.

| ComsTimeRR at 12 MHz in ORTool0 | v187 | v188 |
|---|---:|---:|
| Mean time per iteration | 78.600 µs | 78.180 µs |
| Mean time divided by four rendezvous | 19.650 µs | 19.545 µs |
| Linked binary | 20,808 bytes | 20,776 bytes |

Both runs used the pinned toolchain, interrupts enabled and cache
disabled. Each run timed ten batches of 20,000 iterations.
The linked image saves 32 bytes and the mean iteration time drops
by 0.53%.

## Channel check order in v189

`Channels.Transfer` and `Channels.SendInt` first check that a peer is
present, then take the ordinary rendezvous path when the peer's
address does not encode an ALT marker.

| ComsTimeRR at 12 MHz in ORTool0 | v188 | v189 |
|---|---:|---:|
| Mean time per iteration | 78.180 µs | 77.260 µs |
| Mean time divided by four rendezvous | 19.545 µs | 19.315 µs |
| Linked binary | 20,776 bytes | 20,776 bytes |

Both versions run ten batches of 20,000 iterations with interrupts
enabled and cache disabled. The mean iteration time drops by 1.18%.
A separate 10,000-iteration run using one-integer arrays measured
121.800 µs per iteration in v188 and 121.300 µs in v189.

## Round-robin self-removal in v191

`COberonRR.Remove` switches away immediately when the running task
removes itself. The selector starts from the removed task's predecessor
for that switch. Normal yields start from `CurTask` and no longer update
a separate scan pointer.

| ComsTimeRR at 12 MHz in ORTool0 | v189 | v191 |
|---|---:|---:|
| Mean time per iteration | 77.260 µs | 74.330 µs |
| Linked binary | 20,776 bytes | 20,788 bytes |

Both runs use the pinned toolchain, interrupts enabled and cache disabled.
Each run times ten batches of 20,000 iterations.

## Shared round-robin dispatch in v192

`COberonRR.NextTask` now handles startup, the ring scan, watchdog polling,
and the coroutine transfer. It polls after selecting a candidate and
before assigning `CurTask`, so a synchronous watchdog reset sees the
outgoing coroutine.

| ComsTimeRR at 12 MHz in ORTool0 | v191 | v192 |
|---|---:|---:|
| Mean time per iteration | 74.330 µs | 90.750 µs |
| Linked binary | 20,788 bytes | 20,748 bytes |

Both runs use the pinned toolchain, interrupts enabled and cache disabled.
Each run times ten batches of 20,000 iterations. Sharing dispatch saves
40 bytes. The scheduler now keeps state across procedure calls inside
the dispatch routine, and iteration time increases by 22.1%.

## Leaf round-robin state transition in v193

`NextTask` is a leaf procedure again. It changes an active starting
task to idle, scans the ring, and activates the selected task when it
was idle. `Pause` polls before selection and switches only when the
selected task differs from the outgoing task.

| ComsTimeRR at 12 MHz in ORTool0 | v191 | v192 | v193 |
|---|---:|---:|---:|
| Mean time per iteration | 74.330 µs | 90.750 µs | 75.420 µs |
| Linked binary | 20,788 bytes | 20,748 bytes | 20,772 bytes |

Each run times ten batches of 20,000 iterations using the pinned
toolchain, with interrupts enabled and cache disabled.

## ComsTime performance before LoPri time slicing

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
