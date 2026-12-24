# TCPNet: cooperative ESP8266 TCP connections

`TCPNet.Mod` implements outbound TCP connections and a single-peer TCP listener through an ESP8266EX running
ESP-AT firmware. `TCPUART.Mod` accesses the second UART: data at -24, status at
-20, with RX-ready bit 0 and TX-ready bit 1, matching the existing UART's bit
convention. The first UART and its console driver are unchanged.

## Memory on the GateMateA1 RISC5

All TCPNet connection descriptors, receive buffers and request records are
statically allocated in the code/data region. TCPNet contains no `NEW` calls.
Defaults are five connection slots, 512 receive bytes per slot, and eight
44-byte request records. A NIL task pointer marks a free request slot. The
caller releases the slot after consuming its completion or rejecting the
request before submission. The listener and optional receive ring reuse this
pool. Historical size measurements are in TCPNet-size.md.

TCPNet owns a static worker descriptor, a 256-byte worker stack, and one
32-byte command buffer for the serialized worker. Join and Open/OpenRelay
format the full command into a 256-byte local array on the calling task's
stack. The queued request refers to that snapshot until completion. Budget
an additional 256 bytes of stack for those calls plus normal call overhead.
The echo-client example provides a 576-byte stack. Send streams directly
from the caller's buffer.

`BufferSize` and `MaxRequests` are compile-time constants; adjust them for the
112 KiB code/data/stack limit. Increasing BufferSize consumes
`MaxLinks * delta` bytes of static data. Request exhaustion returns Busy. A
full receive ring reports Overflow; it never silently presents a truncated
stream as complete. Smaller rings require applications to receive promptly.

## Hardware and firmware prerequisites

* Treat the chip name in the request as ESP8266EX (ESP8255EX appears to be a typo).
* Use a module/board with EN, reset and boot straps already correctly biased,
  an adequate regulated 3.3 V supply, and appropriate UART voltage levels.
  A bare chip needs its supporting circuit; four wires alone do not provide it.
* UART and firmware baud rates must already match. The supplied MMIO map does
  not specify baud-control bits, so the driver does not invent a control value.
  This is a two-wire UART with no RTS/CTS.
* Power up in normal AT command mode, wait for boot completion, and drain boot
  UART noise before Init. Boot-ready received during an operation is a reset
  event and faults the driver. Saved transparent/autoconnect modes must be
  disabled in the ESP firmware configuration.
* Firmware must support CWMODE, CIPMODE, CIPMUX, CIPDINFO and CIPRECVMODE, as
  documented for ESP8266 ESP-AT 2.2.0. Legacy firmware lacking these commands
  is rejected during Init; it is not silently assumed compatible.

Init sends AT, ATE0, AT+CWMODE=1, AT+CIPMODE=0, AT+CIPMUX=1,
AT+CIPDINFO=0 and AT+CIPRECVMODE=0, in order. Join sends CWJAP.
This selects active receive mode, with binary frames `+IPD,<id>,<length>:...`.
Firmware command reference:
https://docs.espressif.com/projects/esp-at/en/release-v2.2.0.0_esp8266/AT_Command_Set/TCP-IP_AT_Commands.html

## API

All routines returning INTEGER return one of the exported result constants.
Call blocking operations from an installed scheduler task, after the scheduler
has begun running. They suspend only the calling coroutine; other tasks keep
running. There are no loops that repeatedly Pause while awaiting completion.
This is a synchronous task-facing API with cooperative waits, rather than a
callback or future API.

```oberon
TYPE Connection = INTEGER; (*opaque handle; zero is invalid*)

PROCEDURE Init(timeout: INTEGER): INTEGER;
PROCEDURE Join(ssid, password: ARRAY OF CHAR; timeout: INTEGER): INTEGER;
PROCEDURE Listen(port, timeout: INTEGER): INTEGER;
PROCEDURE Accept(timeout: INTEGER; VAR c: Connection): INTEGER;
PROCEDURE Open(host: ARRAY OF CHAR; port, timeout: INTEGER;
               VAR c: Connection): INTEGER;
PROCEDURE Close(c: Connection; timeout: INTEGER): INTEGER;
PROCEDURE Send(c: Connection; VAR data: ARRAY OF BYTE;
               length, timeout: INTEGER; VAR count: INTEGER): INTEGER;
PROCEDURE Receive(c: Connection; VAR data: ARRAY OF BYTE;
                  maximum, timeout: INTEGER; VAR count: INTEGER): INTEGER;
PROCEDURE Status(): INTEGER;
PROCEDURE Recover(timeout: INTEGER): INTEGER;
```

* Timeouts are milliseconds. Init/Join/Open/Close/Send require positive values.
  Listen also requires a positive timeout. Accept and Receive accept zero for
  an indefinite sleep. Follow the scheduler's existing
  timer range/wrap limitations; do not use deadlines near signed clock rollover.
* Init is idempotent after successful setup. Join requires no reserved connection
  slots, including remotely closed connections not yet released with Close.
* Open accepts an IPv4 address or DNS hostname and port 1..65535. Its output
  handle is zero on failure. Text parameters must be NUL-terminated, fit the
  256-character command buffer including CRLF and numeric arguments, and contain
  no control characters. Quotes, commas and backslashes are escaped. An overly
  long parameter returns Invalid.
* Handles carry a generation as well as a slot number. Copying a handle is
  allowed. After Close or Recover, old copies return Invalid, even if the slot
  has been reopened. Exhausting the generation counter returns NoSlot rather
  than wrapping to a stale handle.
* Send accepts arbitrary binary bytes, including NUL, CR/LF, `>` and `+`.
  It splits larger arrays into CIPSEND chunks of at most 1460 bytes. `count`
  includes only chunks acknowledged by SEND OK. On a failed/timed-out chunk,
  delivery is uncertain; do not blindly resend it. Keep the source array valid
  and unchanged by other tasks until Send returns.
* Receive returns up to maximum bytes as soon as any bytes are available.
  TCP is a stream: callers must implement their own application message framing.
  It returns OK only with a positive count. Buffered bytes remain readable after
  remote CLOSED; after draining them Receive returns Closed. Close releases the
  slot and discards remaining buffered bytes.
* One reader and one writer may operate concurrently on a connection. A second
  reader, a second writer, or Close during a read/write returns Busy. A Send
  holds the writer reservation across all chunks.
* Results: OK=0, Invalid=1, NotReady=2, NoSlot=3, Busy=4, Timeout=5,
  ATError=6, Closed=7, Overflow=8, Protocol=9, Disconnected=10.
  Overflow is sticky for that connection until Close; the unread buffer is
  discarded on overflow so an incomplete stream cannot be consumed unnoticed.
  Status returns global readiness/fault, rather than a per-connection state.

An application that expects larger bursts can call
`AttachReceiveBuffer(c, storage)` to attach one caller-owned receive ring.
Call it before starting a reader on a connection. It preserves any
buffered bytes, requires at least the default ring size, and returns Busy
if a ring is already attached. Keep the array valid until Close succeeds,
the handle is retired on link-ID reuse, or Recover succeeds.

## Inbound connections

After Init and Join, call `Listen(port, timeout)` for a port in 1..65535.
It applies `AT+CIPSERVERMAXCONN=1` and starts a TCP listener with
`AT+CIPSERVER=1,<port>`, using one deadline for both operations.

Call `Accept(timeout, c)` from a scheduler task. A second concurrent acceptor
returns Busy. A successful Accept returns a normal generation-stamped handle
for Send, Receive and Close. The driver buffers data arriving before Accept.
A peer that disconnects before Accept is discarded. If ESP-AT reuses a link ID
after a disconnect, the old handle is retired and unread data for that handle
is dropped. A pending reader on the old connection returns Closed.

This configuration supports one inbound peer at a time. With a buffered
listener, the accepted peer that owns the receive ring allows outbound
`Open` calls on free links. This lets a controller send commands while
its session stays connected. `Open` returns Busy while the listener is
starting or has no accepted ring owner. If that peer closes during an
outbound AT open, the driver rejects the ambiguous link assignment.
`Join` returns Busy while listening. Close the handles and finish any
Accept call before calling `Listen(0, timeout)` to stop the server.

`OpenRelay` keeps downstream relay links independent of the upstream
controller. It can open a child connection while the listener is waiting
for its first peer. If an incoming connection takes the selected link
ID during the open, the AT error leaves the incoming peer available to
`Accept` and the relay open returns `Busy`.

Inbound data uses the existing active-receive mode and 512-byte ring, with
the same Overflow result as outbound connections. Passive receive using
`CIPRECVDATA` would add TCP backpressure before driving bulk SSH traffic.
The listener exposes a raw TCP stream.

## Scheduling and UART capacity

One high-priority service callback runs with a 1 ms scheduler period. Each
invocation reads at most 256 available bytes and writes at most 64 ready bytes;
if a UART operation is not ready, it returns immediately. Waiting callers are
on the scheduler's sleeping/timer lists, and completion wakes them. Receive
processing continues while a different connection's AT command is in flight.
AT commands share one serialized FIFO; all submitted operations have deadlines
including time spent queued. A queued operation that expires before its first
byte is sent returns Timeout without poisoning the AT stream.

These quotas bound work per invocation, not a guaranteed hardware latency. The
scheduler is cooperative: long-running tasks must yield. Without RTS/CTS, lossless
UART reception requires a sufficiently deep hardware RX FIFO and a baud rate
appropriate to the worst interval between service runs (including callback work
and low-priority time slices). A one-byte RX register at 115200 baud is not
reliably serviced by a 1 ms poll. Add an RX FIFO/interrupt capture in hardware or
lower the baud rate as needed. mmio.txt exposes no overrun flag, so the software
cannot detect every byte dropped inside the physical UART. TCP receive-buffer
overflow and malformed AT framing are detected separately.

## Failures and recovery

A timeout after transmission has started is a global fault: a late OK could
otherwise complete the wrong request, or the ESP might still be waiting for
raw CIPSEND payload. Unexpected ready, WIFI DISCONNECT outside setup/Join, or
malformed/overlong framing also fault the driver. It stops writing UART bytes,
wakes all command callers and readers, and rejects new connections. Terminal
AT ERROR/FAIL replies return ATError when command framing remains synchronized.

There is no safe universal in-band reset after a partial payload: `AT+RST` might
be sent as TCP data. With only RX/TX/VDD/GND, externally power-cycle/reset the
ESP, wait for boot, clear old UART FIFO contents, let previously awakened API
calls return, then call Recover. It returns Busy until request slots, readers
and writers have quiesced. Recover invalidates old handles and repeats Init;
call Join again. It assumes the external reset actually occurred and cannot
verify it. A normally running driver cannot be reset through Recover.

## Build and example

```
make network         # compiles production UART, TCPNet and the example
make test-tcpnet     # runs deterministic simulated-ESP tests in ORTool0
```

Set ORP, ORL and ORTOOL0 as for the original package. The test UART is confined
to orp/tests/tcpnet and never substituted into the production build.

TCPNetExample.Mod is an opt-in echo-client example. Replace its Wi-Fi credentials
and echo-server address, then call TCPNetExample.Start before the main O.Loop
(or from a running task). Importing the example alone does not start networking.
The example uses the outbound API. TCPNet itself provides raw TCP in both modes.

Tests cover five simultaneous connections, stale handles, binary payloads,
chunked sends, partial reads, reader/writer concurrency, receive timeout,
remote close with buffered data, AT errors, overflow, stopped UART TX, missing
replies, global fault wake-up, explicit recovery, malformed IPD, disconnects,
request-pool saturation and repeated open/send/close without heap growth. Listener tests cover setup errors,
accept timeouts, wake-up, data arriving before Accept, firmware ID reuse, stop
and restart, and a modem reset while Accept is waiting.
The real UART timing and ESP hardware have not been exercised in this environment.

On ESP-AT targets, `SetOpenBuffer(storage)` loans a ring to the next
successfully opened outgoing link. Keep the array alive until it is
replaced or cleared with an empty array. The ring becomes available for
reuse after the link closes and works alongside the listener's own ring.
Other applications and links can continue using the default receive
buffers.

`ListenBuffered(port, timeout, storage)` starts a listener and lends it a
caller-owned receive ring of at least `BufferSize` bytes. The ring is bound
when the modem reports CONNECT, before Accept returns, so an early request can
exceed the standard per-link ring. Keep it alive until the listener is stopped
or Recover succeeds. Attaching the same ring again to its connection preserves
unread bytes.
