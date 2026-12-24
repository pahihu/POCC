# Task priorities

`COberon.HiPri` and `COberon.LoPri` select two independent runnable FIFOs
and two timer queues, each sorted by `nextTime`. `Task.pri` exposes the
installed priority. Sleeping tasks belong to neither queue.

```oberon
O.InstallHi(O.NewTask(HandleEvent, 0, 1));
O.InstallLo(O.NewTask(Worker, 0, 2));
O.Install(O.NewTask(Child, 0, 3))
```

`Install` inherits `CurTask.pri`. Before scheduling starts (`CurTask = NIL`),
it defaults to `LoPri`. `InstallHi` and `InstallLo` explicitly select a
priority. All three retain the existing off-only rule: calling them on an
installed task has no effect and does not change its priority. Remove a
non-running task before reinstalling it at another priority; a priority
change creates a new coroutine starting at the procedure entry.

## Dispatch and suspension

Both priorities have coroutine contexts and private 256-byte stacks
(`Coroutines.MinStkSize`), allocated on first installation. High tasks no
longer execute on the low caller's stack or have to run to completion.
A blocked task resumes the same invocation with its local variables intact.

At every `Loop`, `Pause` and `Suspend` scheduling boundary, due high timers
are checked. The scheduler selects a runnable high task whenever one exists;
otherwise it selects a low task. `Pause` queues an active task at the tail
of its own priority's FIFO. This gives round-robin scheduling among tasks of
the same priority, while runnable high work takes precedence over low work.
Scheduling is cooperative: waking a high task does not interrupt the current
procedure before its next scheduling boundary. The low Idle task services
the low timer queue. Continuously runnable high tasks can starve low tasks.

For either priority, `Suspend` and blocking channel operations sleep until
woken. `After` and `Delay` enter the task's priority-specific timer queue,
suspend, and resume after expiry or an explicit wake. `Stop`/`Sleep` suspend
until `Wake`. They no longer return immediately for high tasks. `Wake` and
`WakeWithAdr` cancel any outstanding timer and enqueue the task at its own
priority. `CurTask` always identifies the task whose coroutine is running.

A high procedure may also return normally. Its coroutine wrapper then sleeps
if `period <= 0`, or waits `period` milliseconds before invoking it again.
A blocked procedure resumes at the blocking call; a returned procedure starts
at its entry on the next wake or periodic invocation. Low procedures retain
the original convention of looping or suspending instead of returning.
The active-wait helpers `Wait` and contested `Get` retain their LoPri-only
restriction.

## Channels and timeout

Channel communication may connect either equal or different priorities.
There is no same-priority enforcement. `SendInt` and `ReceiveInt` may block
high tasks, and their stored data addresses remain valid on those tasks'
private stacks. `AltSkip` remains a non-blocking poll.

```oberon
selected := Channels.AltReceive(inputs, 100);
IF selected # NIL THEN value := Channels.ReceiveInt(selected) END
```

High tasks must pass a strictly positive timeout to `AltReceive`, including
when a sender is immediately ready. This is checked before channel
registrations change. Low tasks may still use zero for an indefinite wait;
negative timeouts assert for either priority. A timed high ALT uses the high
timer queue. Sender wake-up cancels its timer; expiry with an unchanged
AltWait marker returns NIL and removes the receiver's registrations.
The existing rule accepting a sender before receiver resumption, even after
timer expiry has made it runnable, is unchanged.

## Tests

Run `make test` from the package directory. Sources and outputs are under
`tests/`; simulator logs are under `tests/results/`.

* `PriorityTest`: high dispatch before low work, FIFO rotation on high Pause,
  inherited/explicit installation, private high stacks, wake, sleep, removal
  and task counts.
* `PriorityTimerTest`: sorted high timers and independent low timers,
  resumption after After/Delay, head/middle/tail timer cancellation, periodic
  procedures and tasks removing themselves.
* `PriorityChannelTest`: cross-priority notification and immediate reads.
* `HiChannelTest`: blocking high SendInt/ReceiveInt, timed ALT with one or two
  high senders, immediate selection, repeated timeout cleanup, low work while
  high tasks wait, local continuation, and blocking cross-priority channels
  in both directions.
* `HiAltInvalidTest` and `HiAltReadyInvalidTest`: expected assertion trap #7
  for a high AltReceive with zero timeout, without and with a ready sender.

The scheduler, sequence, watchdog, AltSkip and low-priority ALT regression
tests also run. WakePreconditionTest and AltTimeoutInvalidTest retain their
expected assertion traps.
