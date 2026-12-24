# TCPChannel

TCPChannel provides unidirectional rendezvous between two POCC tasks over
TCPNet. Initialize TCPNet on both systems and complete any Wi-Fi join before
initializing the receiver. Each endpoint owns its channel variable for the
life of the application.

```oberon
(* On the receiving system *)
TCPChannel.Init(incoming, "", 4700);
n := TCPChannel.ReceiveInt(incoming);

(* On the sending system *)
TCPChannel.Init(outgoing, "192.168.1.20", 4700);
TCPChannel.SendInt(outgoing, 42);
```

An empty host starts the `TCPChannelServer` coroutine on that port. The
server accepts one TCP connection for each rendezvous and holds one complete
message until the receiving task consumes it. `SendInt`, `Send`, and
`SendMessage` return after the receiver acknowledges the matching receive
operation or the transport reports a failure.

Check the channel's read-only `res` field after an operation. Results use
TCPNet's status codes. A receive with the wrong kind or array length returns
`TCPNet.Protocol` on both ends and leaves the destination unchanged.
`ReceiveInt` returns zero on error. If the connection fails before the
sender reads its acknowledgment, delivery is uncertain. TCPChannel never
retries a send automatically.

Use `AltSkip` for a nonblocking check or `AltReceive` for a waiting check.
An ALT returns the ready receiving channel and clears the selected array
entry. Call the corresponding receive procedure on the returned channel.
An ALT can also select a channel whose listener has failed. The receive
then reports the listener's error. A timeout of zero waits indefinitely.

## Payloads and limits

- `Send` and `Receive` transfer equal-length arrays of up to
  `MaxIntegers` (32) integers. Integers travel as signed 64-bit little-endian
  values. A narrower receiver reports `TCPNet.Protocol` for an out-of-range
  value.
- `SendMessage` and `ReceiveMessage` use `TCPChannel.Message`. Set
  `length` and encode your record into `data[0..length-1]` before sending.
  The receiver gets those bytes and their length. For example, set
  `message.length := 1; message.data[0] := 42` to send one byte.
  `MaxPayload` is 256 bytes.
- Each runtime can initialize up to `MaxChannels` (five) endpoints and uses
  one listening port and one receiving endpoint. This matches TCPNet's
  single-listener interface. Use one sender task per outgoing endpoint and
  one receiver task for the incoming endpoint.

## Wire format

Each connection carries a six-byte header and then its payload. The
header consists of the bytes 54H and 43H, version 1, message kind, and
a two-byte little-endian payload length. Message kinds are 1 for a single
integer, 2 for an integer array, and 3 for an application message. After
consumption, the server replies with one status byte and closes the
connection. It closes connections with invalid headers or incomplete
payloads without publishing a message.

## Integration test

```sh
make test-tcp-channel
make test-tcp-channel TCP_CHANNEL_TARGET=cortexm
make test-tcp-channel TCP_CHANNEL_TARGET=host
```

The test runs a sender and receiver in separate processes on a loopback
connection. It checks integer, array, and byte-message rendezvous, both
ALT variants, timeout, and recovery after a malformed frame.
