# TCPChannel

TCPChannel provides unidirectional rendezvous between POCC tasks over
TCPNet. Initialize TCPNet on both systems and complete any Wi-Fi join before
initializing the receiver.

```oberon
(* On the receiving system *)
TCPChannel.Init(incoming, "", 3);
n := TCPChannel.ReceiveInt(incoming);

(* On the sending system *)
TCPChannel.Init(outgoing, "192.168.1.20", 3);
TCPChannel.SendInt(outgoing, 42);
```

The last argument is the channel ID, from 0 to 7. Both endpoints use the
same ID. The empty host registers an incoming channel and starts the
`TCPChannelServer` task on TCP port **1978** when the first incoming channel
is initialized. One listener serves all eight incoming channels. A runtime
can also initialize up to eight outgoing endpoints.

Each incoming channel holds one pending message and can have a waiting
receiver. A single ALT task can wait on several channels, and different
tasks can wait on disjoint sets of channels. `AltSkip` returns immediately.
`AltReceive` suspends until a message or listener error is ready, or until
its timeout in milliseconds. Zero waits indefinitely. Both functions
select the first ready channel in array order and clear that entry.
Consume the returned channel with the matching receive procedure.

A send submits its message, then queries its delivery status until the
receiving task consumes it. Each exchange uses a short-lived TCP connection,
so even the ESP-AT listener with one incoming TCP connection can serve
other channels while a message waits. A caller can use one sender and
one receiver per logical channel. Use low-priority sender tasks.

## Results and payloads

Check the channel's read-only `res` field after an operation. Results use
TCPNet status codes. An unregistered channel ID gives the sender
`TCPNet.Invalid`. A second submission to an occupied channel gives
`TCPNet.Busy`. A receive with the wrong kind or array length reports
`TCPNet.Protocol` on both ends and leaves the destination unchanged.
`ReceiveInt` returns zero on error. After a connection failure the sender
may be uncertain whether its message was queued or consumed. The module
does not automatically resubmit a message.

- `Send` and `Receive` transfer equal-length arrays of up to
  `MaxIntegers` (32) integers. Integers travel as signed 64-bit little-endian
  values. A narrower receiver reports `TCPNet.Protocol` for an out-of-range
  value.
- `SendMessage` and `ReceiveMessage` use `TCPChannel.Message`. Set
  `length` and encode your record into `data[0..length-1]` before sending.
  The receiver gets those bytes and their length. `MaxPayload` is 256 bytes.

## Wire format

Each exchange carries a seven-byte header and a payload. The header consists
of the bytes 54H and 43H, version 2, message kind, channel ID, and a two-byte
little-endian payload length. Kinds are 1 for a single integer, 2 for an integer
array, and 3 for an application message. Kind 0 queries previous consumption
and carries a four-byte little-endian token. The reply is a status byte and
a four-byte token. A successful submission returns a nonzero token. A query
returns `TCPNet.Busy` while delivery is pending or the final receive result
after consumption. Both peers must use this protocol version.

## Integration test

```sh
make test-tcp-channel
make test-tcp-channel TCP_CHANNEL_TARGET=cortexm
make test-tcp-channel TCP_CHANNEL_TARGET=host
```

Run one integration test at a time because it binds TCP port 1978. The test
runs a sender and receiver in separate processes. It checks all eight channel
IDs, concurrent receive and ALT waiters, and traffic on the other channels
while channel zero has an unread message. It also exercises integer, array,
and byte-message rendezvous, ALT timeout, and malformed-frame handling.
