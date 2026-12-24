# Record rendezvous

Use [TCPChannel](TCPChannel.md) or [UDPChannel](UDPChannel.md) for rendezvous
between systems, or [MemShareChannel](MemShareChannel.md) between processes
on one host.

```oberon
TYPE Message* = RecordInfo.Base;
PROCEDURE SendMessage*(VAR C: Channel; M: Message);
PROCEDURE ReceiveMessage*(VAR C: Channel; VAR M: Message);
```

Define a concrete type such as `MyMessage = RECORD (Channels.Message)
a, b: BOOLEAN END`. The sender and receiver each provide an existing
`MyMessage` variable. The rendezvous checks that both records have the
same exact type and copies the complete record into the receiver's
variable without allocating memory. A type mismatch asserts before
the copy. Pointer fields, if any, are copied as pointer values.
Keep both records live until the calls return.

**On RISC5, compile every module that defines a record type used in a message
with ORP's `/h` option.** For example, use `ORP Compile MyProtocol.Mod/ash`.
The package Makefile applies this to `RecordInfo.Mod` and `CollatzBench.Mod`.
The requirement follows the module that defines the concrete type,
including when a different module sends or receives it. ORP keeps `/h`
enabled for the remaining files in a single `Compile` invocation, so place
those modules last or compile them in a separate invocation.

All targets use `Lib/Channels.Mod`. `Channels.Message` is an alias for
`RecordInfo.Base`. On RISC5, the channel forwards the record with its
dynamic tag to `RecordInfo.Describe`, which captures the tag in R1 as its
first statement. With `/h`, the descriptor's first word contains the record
size plus `Machine.RecordOverhead`, the eight-byte heap header. The
adapter subtracts the header and returns the number of words to copy.
By default, ORP rounds the allocation size into block classes so Project
Oberon's `Kernel.Mod` can use a small set of free lists. That encoding
cannot give the exact record size and can cause a copy past the record.
`/h` selects the unrounded encoding for embedded builds.

On Cortex-M and the host, the first record word holds the ORPC descriptor
pointer. The descriptor's second word holds the complete record size in
bytes. The ORPC adapter divides that size by `Machine.WordSize` to obtain
the `SYSTEM.COPY` count.

Use `ReceiveMessage(selected, incoming)` to consume a record sender
selected by `AltReceive` or `AltSkip`. Match each channel's send and
receive operation, including after an ALT selection.

# Integer-array rendezvous

```oberon
PROCEDURE Send*(VAR C: Channel; data: ARRAY OF INTEGER);
PROCEDURE Receive*(VAR C: Channel; VAR data: ARRAY OF INTEGER);
```

Initialize each channel with `Channels.Init`. Send and receive rendezvous
and copy the complete array. Use equal-length, non-overlapping buffers
and keep them valid until both calls return. Match array operations with
each other on a channel. For an array sender selected by ALT, call
`Channels.Receive(selected, data)` on the returned handle.

# Non-blocking ALT

```oberon
PROCEDURE AltSkip*(VAR c: ARRAY OF Channel): Channel;
```

Checks incoming channels in array order without suspending or registering the
receiver. Returns the first non-NIL channel and clears that array entry to NIL.
Other entries remain unchanged. If no channel is ready (including an empty
array), returns NIL. Consume a returned channel with `ReceiveInt`,
`Receive`, or `ReceiveMessage`, according to the sender. The same channel contract applies.

# Suspending ALT with timeout

```oberon
PROCEDURE AltReceive*(VAR c: ARRAY OF Channel; timeout: INTEGER): Channel;
```

`timeout` is a relative duration in milliseconds, using Timers.Time:

* 0: no timeout for LoPri tasks; wait indefinitely for a sender. HiPri tasks
  must supply a strictly positive timeout, even for immediate readiness.
* Positive: when no sender is immediately ready, wait on COberon's WaitQ
  until a sender arrives or the timer makes the receiver runnable.
* Negative: assertion failure before any channel registration is changed.

Example, executing in the receiving task:

```oberon
selected := Channels.AltReceive(inputs, 100);
IF selected # NIL THEN
  value := Channels.ReceiveInt(selected)
ELSE
  (*No sender arrived before this timed ALT resumed.*)
END
```

Use `AltReceive(inputs, 0)` for the previous unlimited behavior. A ready sender
is selected immediately even with a positive timeout; it does not enter WaitQ.

## Queue and marker behavior

The receiver registers itself in the empty input slots. An unlimited ALT
uses Suspend(-1), giving it state sleep. A timed ALT sets adr to AltWait (-1)
and calls After(Time() + timeout), which inserts it into WaitQ in state waiting.
It suspends; no polling is used.

All send operations recognize both AltWait (-1) and AltReady (-2). It changes the
receiver's adr to AltReady when a sender arrives. If the receiver is still
sleeping or waiting, it wakes it. Wake now accepts either state and removes
a waiting task from WaitQ through Unlink BEFORE adding it to the runnable FIFO.
If the receiver is already runnable, the sender does not enqueue it again.
The second marker also lets additional senders recognize that same ALT while
the first sender has already made its receiver runnable.

Timer expiry removes the receiver from WaitQ and makes it runnable without
changing adr. When ALT resumes, adr still equal to AltWait means timeout:
registrations are cleaned up and the result is NIL. If a sender arrived
before the receiver resumed, adr is AltReady and ALT selects a sender instead.
This includes arrival after the deadline has queued the receiver but before
it runs: sender arrival wins according to the requested adr-based rule.
This is not a strict rejection of every arrival after the wall-clock deadline.

A cancelled timer cannot later enqueue the receiver again. Wake still rejects
an already-runnable task; SendInt checks state so it does not invoke Wake twice.

## Priority interaction

Both priorities may block in scalar and array send/receive operations. Their coroutine stacks keep
local data and continuation state intact while waiting. Channel communication
is allowed between priorities as well as within a priority.

HiPri AltReceive requires `timeout > 0`, checked before registrations change,
even when a sender is immediately ready. LoPri retains `timeout = 0` for an
indefinite wait. A timed HiPri receiver waits on the high timer queue and can
be woken by a sender of either priority. AltSkip remains non-blocking for
both priorities. See Priorities.md for scheduling and test coverage.

## Channel contract

Channel remains COberon.Task. Channels are unidirectional and connect exactly
one sender and one receiver; at most one channel in each direction connects
a given pair of tasks. Each ALT input therefore has its own distinct sender.
The receiving task executes ALT on the actual array entries used by senders:

```oberon
VAR inputs: ARRAY 2 OF Channels.Channel;
    selected: Channels.Channel;
    value: INTEGER;

(*Initialize shared channel VARIABLES, not shared descriptor handles.*)
Channels.Init(inputs[0]); Channels.Init(inputs[1]);
(*Sender A: Channels.SendInt(inputs[0], 10)*)
(*Sender B: Channels.SendInt(inputs[1], 20)*)
(*Receiver:*)
selected := Channels.AltReceive(inputs, 0);
value := Channels.ReceiveInt(selected)
```

Do not copy separate channel variables into a temporary array. NIL means no
participant is registered, not a disabled input. An all-NIL array is valid and
waits for arrivals. Pass a nonempty array of actual incoming channels.

Cleanup selects the first ready sender in array order, detaches it from its
slot and removes the receiver's other registrations. Other ready senders stay
registered. The returned Channel is a one-shot detached sender. The matching receive
operation reads its data, wakes the sender and clears the selected variable.
It does not suspend. Consume each non-NIL returned selection exactly once.

## Tests

All current test sources are in `orp/tests/`; run them with `make test` from the
package directory. AltSkipTest covers empty polling, no receiver registration
or yield, first/middle/last selection, reverse arrival order, preservation of
unselected senders, detached sender lifetime, channel reuse, and one-element
arrays. Test binaries and logs are generated under `orp/tests/`.

ArrayChannelTest covers sender-first and receiver-first transfers and ALT
notification with a pending array sender. RecordChannelTypeTest expects an
assertion trap for different record types of the same size. The Collatz
benchmark exercises successful record transfers, including ALT selection.
AltReceiveTest exercises the unlimited form, immediate readiness, multiple
arrivals without double Wake, selection, cleanup and channel reuse.
AltTimeoutTest covers repeated timeouts and NIL cleanup, observable waiting
state, immediate readiness after an earlier timeout, sender wake-up with the
receiver at the head/middle/tail of WaitQ, no later duplicate timer wake-ups,
a sender arriving after timer expiry has made the receiver runnable, and
two senders arriving on a timed ALT before its receiver resumes.
AltTimeoutInvalidTest expects assertion trap #7 for a negative timeout.
SchedulerTest, SequenceTest, WatchDogTest and the expected WakePreconditionTest
trap also pass. make test runs all of these with timer interrupts enabled.

AltTimeoutTest's busy sender is diagnostic code used to arrange the expiry/
arrival race; the runtime ALT itself does not busy-wait or poll.

## Task field access and the two markers

Channels only reads exported Task fields. The current receiver's AltWait
marker is set through COberon.Submit(AltWait). A sender calls
COberon.WakeWithAdr(receiver, AltReady), which updates Task.adr inside its
owning module and conditionally wakes a sleeping/waiting task. It also permits
an already-runnable receiver, updating its marker without enqueueing it twice.

The receiver and sender are different Task records. After notifying the
receiver, SendInt assigns C := COberon.CurTask and then calls Suspend(dataAdr).
That Suspend writes the SENDER's adr. The RECEIVER's adr remains AltReady.
AltReceive tests that receiver marker on resumption to distinguish sender
arrival from unchanged AltWait after timer expiry. Other registered input
slots also still point to the receiver and must recognize AltReady when more
senders arrive before it resumes. The second marker implements this
adr-based timeout decision; it is not a data address.
