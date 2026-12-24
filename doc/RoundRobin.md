# Cooperative round robin

`COberonRR` exports the same interface and task fields as `COberon`.
Select it for every scheduler import in the application and its libraries:

```oberon
IMPORT Oberon := COberonRR, Channels;
```

If an application uses `Channels`, edit its import too. Apply the
same change to modules such as `RS232`, `TCPNet`, and any other module
that imports the scheduler in that application's build. For an unaliased
`IMPORT COberon`, use `IMPORT COberon := COberonRR` to keep existing
references. The two modules define distinct task types and each installs
its own watchdog and file-prefix callbacks, so use one scheduler per image.

Rebuild the complete import graph after switching. The RISC5 package
Makefile compiles `COberonRR` before its library clients. ORPC finds
the module while following imports.

## Scheduling

All installed tasks share a circular list. Each `Pause` selects the next
eligible task in installation order and wraps at the end of the list.
`Sleep`, `Stop`, and `Suspend` park tasks in place. `Wake` and
`WakeWithAdr` make them eligible at their existing position. `Remove`
unlinks the task. If a running task removes itself, `Remove` immediately
switches to the next eligible task in the ring. Reinstalling appends
the removed task with its saved coroutine context. A task that removed
itself resumes inside `Remove` when it next runs. Keep the caller-owned
descriptor and stack live if a task may be reinstalled.

`InstallHi` and `InstallLo` both behave like `Install`. Installed tasks
report `LoPri` for compatibility with callers that inspect `Task.pri`.
When a task procedure returns, a positive period schedules its next call
after that delay. A nonpositive period parks it until woken.

Use `Pause` to yield without setting a deadline. `After(t)` requires
`t >= Timers.Time()` and `Delay(delay)` requires `delay >= 0`. Both timed
waits yield at least once. On each subsequent turn the
waiting task checks its own `nextTime` and yields again if the deadline is
still ahead. An explicit wake ends the wait early. The `waiting` state
lets channel and I/O callers distinguish a timed wait from ordinary work.

Idle runs at startup and once per rotation to reset the watchdog. With
`SetIdleWait`, it may wait for up to 10 ms when the other tasks are
parked or waiting for future deadlines. It caps the wait at the earliest
deadline. There is no CPU time slice. A task hands off control at a yield
or blocking operation.
