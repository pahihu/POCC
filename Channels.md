# Suspending ALT receive

Channels.Mod is the user's supplied implementation, unchanged. It retains
`Channel = COberon.Task` and allocates no channel descriptors.

Each channel is unidirectional and connects exactly one sending task and one
receiving task. There is at most one channel in each direction between a pair
of tasks. Each input in an ALT therefore has a distinct sender. The ALT is
executed by the receiving task.

## API and storage

```oberon
PROCEDURE Init*(VAR C: Channel);
PROCEDURE SendInt*(VAR C: Channel; data: INTEGER);
PROCEDURE ReceiveInt*(VAR C: Channel): INTEGER;
PROCEDURE AltReceive*(VAR c: ARRAY OF Channel): Channel;
```

The array entries must be the actual channel variables used by the senders:

```oberon
VAR inputs: ARRAY 2 OF Channels.Channel;
    selected: Channels.Channel;
    value: INTEGER;

(*Initialization*)
Channels.Init(inputs[0]); Channels.Init(inputs[1]);

(*Sender A*)
Channels.SendInt(inputs[0], 10);

(*Sender B*)
Channels.SendInt(inputs[1], 20);

(*Receiver*)
selected := Channels.AltReceive(inputs);
value := Channels.ReceiveInt(selected)
```

The sender and receiver examples execute in their respective tasks. Do not
copy separate channel variables into a temporary array: copying Task values
does not make those variables share mutable channel storage.

NIL means no participant is currently registered on that channel. An array
whose entries are all NIL is a valid ALT input; ALT registers the receiver and
suspends until a sender arrives. NIL entries are not disabled guards. Pass a
nonempty array of actual incoming channels; no empty-array assertion was
added to the supplied implementation.

## Selection and suspension

ALT registers the current task in empty channel entries. If it encounters a
ready sender, it stops enabling and cleans up the inspected prefix. Otherwise
it calls Suspend(-1), removing the receiver from the runnable queue.

A sender encountering the ALT marker wakes the receiver if it is still
sleeping, replaces that channel entry with itself, and suspends with the data
address. Further senders can register before the receiver runs without trying
to wake the already-runnable receiver a second time.

Cleanup chooses the first ready sender in array order, removes the receiver's
remaining registrations, and detaches the selected sender from its array
entry. Other ready senders remain registered for a later ALT.

The returned Channel is the detached sender task, not a persistent shared
channel handle. ReceiveInt(selected) reads its value, wakes it, and clears the
local selected variable. This receive does not suspend. The sender remains
blocked until that receive completes; the ALT test also verifies consumption
after the receiver deliberately yields once. Consume each returned selection
exactly once using ReceiveInt.

## Verification

AltReceiveTest covers readiness in the last array entry, cleanup of earlier
empty entries, an actually suspended ALT receiver, two arriving senders before
the receiver resumes, avoidance of double Wake, deterministic selection,
preservation of the unselected ready sender, detachment, repeated use of the
same channel slots, and a timer-delayed sender. A runnable probe verifies that
ReceiveInt on the selected sender does not yield. Deferred consumption after
one deliberate Pause is also checked.

SchedulerTest, SequenceTest (4,000 checked values), WatchDogTest and the
expected WakePreconditionTest assertion trap #7 also pass. AltReceiveTest.bin
is included as a working standalone example. The old all-NIL-invalid test
belongs only to the historical polling implementation and is removed from
the current test target.
