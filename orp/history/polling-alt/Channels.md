# Integer channels and ALT receive

```oberon
TYPE Channel* = POINTER TO ChannelDesc; (*Opaque shared handle*)
PROCEDURE Init*(VAR C: Channel);
PROCEDURE SendInt*(VAR C: Channel; data: INTEGER);
PROCEDURE ReceiveInt*(VAR C: Channel): INTEGER;
PROCEDURE AltReceive*(channels: ARRAY OF Channel): Channel;
```

Initialize every channel with Init before using it, then copy its handle into
any arrays. Init allocates a descriptor; copied handles refer to the same
mutable channel state. Do not use NIL as an implicitly initialized channel.
NIL is only a disabled entry in an ALT array. Reinitializing creates a new
channel; it does not update previously copied handles.

```oberon
VAR a, b, selected: Channels.Channel;
    inputs: ARRAY 2 OF Channels.Channel;
    value: INTEGER;

(*Initialization*)
Channels.Init(a); Channels.Init(b);
inputs[0] := a; inputs[1] := b;

(*Inside a scheduled receiving task*)
selected := Channels.AltReceive(inputs);
value := Channels.ReceiveInt(selected)
```

AltReceive is a priority ALT. It scans in array order and returns the first
channel with a pending sender. A pending receiver is not available data and
is ignored. NIL entries are ignored; duplicate handles are allowed. An empty
array or an array containing only NIL entries raises an assertion.

If no sender is ready, AltReceive calls COberon.Pause and scans again. It
actively waits cooperatively; it does not register itself as a receiver on
every channel or consume any data. Other tasks, Idle, timers and the watchdog
continue to run. Sustained traffic on an earlier entry can starve later ones.

Call ReceiveInt on the returned handle immediately, without yielding in
between. Since the scheduler is cooperative, no other task can consume the
selected sender's value between those two calls, and ReceiveInt takes its
non-blocking rendezvous path. ALT does not reserve a value across an arbitrary
yield. Channels retain the original point-to-point restriction of at most
one pending endpoint; this is not a queue for multiple simultaneous senders
or receivers on the same channel.

ReceiveInt clears the selected descriptor's pending task, so all aliases in
caller variables and ALT arrays observe that completion. This shared identity
is why Channel can no longer simply be an alias for COberon.Task. Its fields
are private, and sender-versus-receiver direction is tracked explicitly.
The existing SendInt/ReceiveInt/Init call signatures are otherwise retained.
Code accessing Channel as a Task directly must use the opaque API instead.
All dependent modules must be recompiled.

## Verification

AltReceiveTest exercises two ready channels with deterministic priority,
disabled entries, duplicate/copied handles, repeated selection and channel
reuse, a pending receiver that must be ignored, a delayed sender and an ALT
that must yield. An always-runnable probe counts its own turns. Assertions
verify that neither a ready ALT plus its receive, nor a receive immediately
after a waiting ALT, lets that probe run: these paths do not yield.

AltInvalidTest verifies the expected assertion for no enabled channels.
SchedulerTest, SequenceTest (4,000 checked values), WatchDogTest and the
expected WakePreconditionTest trap remain in make test. The standalone
AltReceiveTest.bin is included as a working multi-channel example.

## Benchmark after this feature

The unchanged 200,000-iteration ComsTime workload, with timer interrupts
enabled, measured 102.920 us per iteration versus 91.225 us with the previous
Task-alias channels: 12.82% more time. Shared descriptors and
direction/initialization checks add cost to ordinary channel operations.
No ALT is executed by ComsTime itself; AltReceiveTest verifies ALT behavior.
The original upload measured 113.955 us. All timing uses the same simulated
12 MHz CPU and compiler settings; raw output is in results/optimized.log.
