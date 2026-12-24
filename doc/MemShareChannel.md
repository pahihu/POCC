# MemShareChannel

MemShareChannel provides shared-memory rendezvous between native POCC
processes on one host. Each runtime claims one node ID from 0 through 31.
Other processes can address any node by its ID and one of four channel IDs
from 0 through 3.

```oberon
(* Receiver process *)
ASSERT(MemShareChannel.Start(31) = MemShareChannel.OK);
MemShareChannel.Init(incoming, 31, 0);
n := MemShareChannel.ReceiveInt(incoming);

(* Sender process *)
ASSERT(MemShareChannel.Start(0) = MemShareChannel.OK);
MemShareChannel.Init(outgoing, 31, 0);
MemShareChannel.SendInt(outgoing, 42);
```

`Start` claims the process's node ID until exit. It returns `Busy` if another
process owns the ID. Initializing with your own node ID registers an incoming
channel. Initializing with another node ID selects its outgoing destination.
Register an incoming channel before sending to it. Each incoming channel
has one pending-message slot and one receiving task. Different channels
can wait independently.

## Operations

- `SendInt` and `ReceiveInt` transfer one signed integer. `Send` and
  `Receive` transfer equal-length arrays of up to 32 integers.
- `SendMessage` and `ReceiveMessage` transfer up to 256 bytes using a
  `Message` with fields `length` and `data`.
- `AltSkip` checks for a ready channel immediately. `AltReceive` waits for
  a channel or for its timeout in milliseconds. Zero waits indefinitely.
  Both select the first ready channel in array order and clear its entry.
  Consume the returned channel with the matching receive procedure.

Each operation reports its status in the channel's read-only `res` field.
A send completes when the receiver consumes the message. The routines
yield cooperatively while waiting. A mismatched kind, length, or integer
range returns `Protocol` at both ends. `ReceiveInt` returns zero on error.
Sending to an offline node returns `Disconnected`, and an unregistered
destination channel returns `Invalid`. When a process exits, the OS
releases its node ID. Unconsumed data from an exited sender is discarded.

## Sharing a group

All participating processes use the same memory-mapped file
`.pocc-memshare-v1`. The default directory is the user's home directory
on POSIX or local application data directory on Windows. To run independent
groups, set `POCC_MEMSHARE_DIR` to a different existing local directory for
each group and use the same setting in every process within a group.
The file stays in place after processes exit. Keep it in place while any
process in the group is running.

Run `make test-memshare-channel` with the native ORPC toolchain configured.
The test covers all four channels across separate processes, duplicate
node IDs, ALT, payload mismatch, and process exit during a rendezvous.
