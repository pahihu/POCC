# UDP networking over ESP-AT

`UDPNet.Mod` is a separate, heap-free Oberon-07 driver for one IPv4 UDP
endpoint. It uses the ESP8266EX UART at byte addresses `-24/-20` and a
periodic COberon receive task. Build it with `make udpnet`.

The ESP-AT UART has one owner for the lifetime of the application.
The first driver to initialize claims it, and the other driver's `Init`
returns `Busy`. `UDPNet.Close` closes the UDP endpoint so it can be bound
again. The UART remains claimed. Applications that need concurrent TCP
and UDP on one ESP will need a shared AT dispatcher.

## API

Call the command procedures from a COberon task. Timeouts are in
milliseconds and apply to the entire call. `Init` sets up the ESP-AT
UART protocol. If Wi-Fi was already configured on the ESP, call `Bind`
directly after `Init`. Otherwise call `Join` first.

| Call | Behaviour |
| --- | --- |
| `Init(timeout)` | Claim the UART and configure normal AT mode with active receive and sender metadata. |
| `Join(ssid, password, timeout)` | Join an access point before binding. |
| `Bind(port, timeout)` | Bind the endpoint to a local UDP port in the range 1–65535. |
| `SendTo(host, port, data, length, timeout)` | Send one datagram of 1–1,460 bytes to a dotted-decimal IPv4 address terminated by `0X`. An unterminated address returns `Invalid`. |
| `ReceiveFrom(VAR data, VAR host, VAR port, VAR length)` | Return one queued datagram and its source. Returns `WouldBlock` immediately when the queue is empty. |
| `Close(timeout)` | Close the endpoint and discard queued data. |
| `Recover(timeout)` | Reinitialize the driver after an external ESP reset, once the ESP is ready and stale UART data has been drained. Bind again afterward. |

Receive buffers have type `ARRAY OF BYTE`, and the source address output
has type `UDPNet.Host`, an `ARRAY 16 OF CHAR`. A short receive buffer
consumes the entire datagram, copies its prefix, and returns `Truncated`
with the copied length. An empty incoming datagram returns `OK` and
length zero. The two-packet receive queue preserves boundaries and
drops a new packet when full. Incoming packets exceeding 1,460 bytes
are also discarded. `UDPNet.dropped` counts packets the guest driver
discards. Host OS, ESP firmware, and UART losses cannot be counted there.

For an echo service, pass the returned `host` and `port` to
`SendTo`. The driver supplies both on every `AT+CIPSEND`, so the
destination stays correct even if another peer sends a packet before the
reply. `OK` from `SendTo` means the ESP accepted the send.

The driver uses the same UART timing assumptions as TCPNet. Match the
baud rate and provision enough RX buffering for the 1 ms receive task.
See [TCPNet.md](TCPNet.md) for the UART requirements. A timeout or parser
fault can leave a partial AT transfer, so reset the ESP externally before
calling `Recover`.

## ORTool0

Build `Oberon0/ORTool0` from the Oberon07-tools revision recorded in
`oberon07-tools-revision.txt`. It already includes UDP support. For the
legacy patch and its base revision, see [orp/simulator/README.md](../orp/simulator/README.md).

The ESP-AT emulator opens real nonblocking IPv4 UDP sockets on the host.
The bound port is a host UDP port. Use a free port, and send to
`127.0.0.1` for a local test. The emulator handles UDP `CIPSTART`,
per-send destinations, `+IPD` sender metadata and `CIPCLOSE`.

```sh
make test-udpnet ORTOOL0=/path/to/Oberon0/ORTool0
```

The integration test uses two host peers to check packet boundaries,
sender addresses and ports, explicit reply destinations, queue overflow,
empty incoming datagrams, receive truncation, close and rebind, and
1,460-byte transfers. It also checks UART ownership.
