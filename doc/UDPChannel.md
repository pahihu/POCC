# UDPChannel

UDPChannel provides the [TCPChannel](TCPChannel.md) send, receive, and ALT
interface over UDPNet. Each runtime supports four incoming channel IDs (0
through 3) and up to four outgoing endpoints. Initialize UDPNet and complete
any Wi-Fi join before initializing the channels.

```oberon
(* Receiver *)
UDPChannel.Init(incoming, "", 3);
n := UDPChannel.ReceiveInt(incoming);

(* Sender *)
UDPChannel.Init(outgoing, "192.168.1.20", 3);
UDPChannel.SendInt(outgoing, 42);
```

Use a dotted-decimal IPv4 address for an outgoing endpoint and the same
channel ID on both ends. UDPChannel binds UDP port 1978 on a runtime with
incoming channels and port 1979 on a send-only runtime. A runtime that sends
and receives must register an incoming channel before the channel service
binds its socket. UDPChannel owns the runtime's UDPNet socket.

Each channel can hold one pending message and one receiver task. Direct
receives and ALT on disjoint sets of channels can wait concurrently.
`AltSkip` returns immediately. `AltReceive` waits for a ready channel or for
the timeout in milliseconds. Zero waits indefinitely. Either ALT operation
returns the first ready channel and clears its array entry.

## Payloads and results

`SendInt` and `ReceiveInt` transfer one signed integer. `Send` and
`Receive` transfer equal-length arrays of up to 32 integers.
`SendMessage` and `ReceiveMessage` transfer up to 256 bytes using
`UDPChannel.Message`, with fields `length` and `data`.

A send reports `UDPNet.OK` in the channel's read-only `res` field after the
receiver consumes the message. The sender retransmits while it waits for
that acknowledgment and uses a five-second timeout. The receiver suppresses
duplicate datagrams from the same peer. A timeout leaves delivery uncertain.
Use one sending endpoint and one receiving task per channel and use
low-priority tasks for sending.

A receive with the wrong kind, array length, or integer range reports
`UDPNet.Protocol` at both ends. A datagram for an unregistered ID reports
`UDPNet.Invalid`. A channel accepts one source IP and port during its lifetime.
If the sender restarts at the same address and port, restart the receiving
runtime as well so that both start with a fresh message sequence.

## Wire format

Every datagram starts with bytes 55H and 43H, followed by version 1,
message kind, channel ID, a two-byte payload length, and a four-byte
positive message sequence. Multi-byte fields and signed 64-bit integers
use little-endian encoding. Kinds 1, 2, and 3 carry an integer, an array, or
an application message respectively. Kind 0 replies with the same channel ID
and sequence and a one-byte UDPNet result.

## Integration test

```sh
make test-udp-channel
make test-udp-channel UDP_CHANNEL_TARGET=cortexm
make test-udp-channel UDP_CHANNEL_TARGET=host
```

The test runs separate endpoints on loopback. It checks all four IDs,
concurrent direct and ALT receivers, and retry without duplicate delivery.
