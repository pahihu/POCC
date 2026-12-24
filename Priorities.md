# Task priorities

`COberon.HiPri` and `COberon.LoPri` select two independent runnable FIFOs
and two timer queues, each sorted by `nextTime`. `Task.pri` exposes the
installed priority. Sleeping tasks belong to neither queue.

```oberon
O.InstallHi(O.NewTask(HandleEvent, 0, 1));
O.InstallLo(O.NewTask(Worker, 0, 2));
O.Install(O.NewTask(Child, 0, 3))
```

`Install` inherits `CurTask.pri`. Before the scheduler starts (`CurTask = NIL`),
it defaults to `LoPri`. Explicit installation overrides the caller's priority.
All three installation procedures retain the existing off-only rule: calling
them on an installed task has no effect and does not change its priority.
Remove a non-running task before reinstalling it at another priority.

## Dispatch

At `Loop`, and at low-priority `Pause` and `Suspend` boundaries, due high
timers are checked and the high FIFO is drained before selecting a low task.
Callbacks queued by a high handler run after that handler returns, in FIFO
order. High timer expiry is checked between callbacks as well. A low task
that never reaches a scheduling boundary is not asynchronously preempted.
The low-priority Idle task continues servicing the low timer queue.

High-priority handlers execute by calling their stored procedure. They need
no coroutine or private stack. `CurTask` identifies the high task during its
call and is restored afterwards. `Pause` in a high handler does not yield.
High handlers must finish by returning normally; continuously queued high
work can starve low work.

On normal return, an otherwise active high task:

* Sleeps when `period <= 0`, remaining installed and eligible for `Wake`.
* Enters its timer queue when `period > 0`, with the next call scheduled
  `period` milliseconds after completion.

For high handlers, `After` and `Delay` schedule the next invocation and return
immediately. Execution continues after the scheduling call. `Stop`/`Sleep`
mark a task sleeping, and `Remove` takes it off the scheduler; these state
changes override automatic periodic scheduling. They do not abort a running
handler. A handler that wakes or explicitly reschedules itself runs again
from its entry point, rather than resuming at a suspension point.

Low tasks retain coroutine-based execution, blocking calls and round-robin
scheduling. Their private stack is allocated on first low-priority
installation and is 256 bytes (`Coroutines.MinStkSize`), including the space
used by any directly invoked high handlers. Application handlers must fit
within the caller's available stack.

## Blocking operations

A high handler cannot suspend its call stack. `Suspend`, `Wait`, and `Get`
on an occupied resource assert when called at high priority. Channel
operations are allowed when they complete immediately; a blocking
`SendInt`/`ReceiveInt`, or an `AltReceive` with no ready sender, asserts.
Use `AltSkip` to poll without waiting. `Wake` and `WakeWithAdr` put the target
in the FIFO for its own priority and cancel its timer if necessary.

## Tests

`make test` runs the existing suite and these additions under `tests/`:

* `PriorityTest`: initial high dispatch, FIFO order, run to completion,
  inherited/explicit installation, no high stack allocation, callbacks on
  the low caller's stack, wake, sleep, removal and task counts.
* `PriorityTimerTest`: sorted high timers, independent low timers,
  head/middle/tail timer cancellation, periodic callbacks, and handlers that
  cancel their own scheduled invocation.
* `PriorityChannelTest`: a high sender waking a low task inside `Suspend`,
  and a high consumer polling and consuming an already-ready low sender.
* `HiSuspendInvalidTest` and `HiAltInvalidTest`: expected assertion trap #7
  for attempts to block a high handler.
