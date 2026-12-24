# Modbus ASCII and RTU slave

`Modbus.Mod` implements the serial slave protocol in Oberon-07. An application
owns a `Modbus.Slave` record with fixed buffers and chooses ASCII or RTU at
initialization. The module needs no heap, scheduler, or UART driver.

| Function | Data area | Limit per request |
| --- | --- | ---: |
| 01 | Read coils | 2,000 bits |
| 02 | Read discrete inputs | 2,000 bits |
| 03 | Read holding registers | 125 registers |
| 04 | Read input registers | 125 registers |
| 05 | Write a single coil | 1 bit |
| 06 | Write a single holding register | 1 register |
| 0F | Write multiple coils | 1,968 bits |
| 10 | Write multiple holding registers | 123 registers |

Function codes in the table are hexadecimal. Unit addresses are 1–247.
A write addressed to unit 0 calls the same writer and sends no reply.
Broadcast reads and frames for other units are ignored. Invalid checksums,
invalid ASCII framing and incomplete RTU frames are discarded. A valid
addressed request with an unsupported function or invalid parameters receives
a Modbus exception.

## Callbacks

Call `Init(slave, unit, mode, baud, bitsPerChar, send)` and check its BOOLEAN
result. Then install the callbacks with `SetCoils`, `SetDiscreteInputs`,
`SetHoldingRegisters` and `SetInputRegisters`. Initialization clears the
previous callbacks. Setting one to `NIL` disables the corresponding operation.

```oberon
Modbus.Reader = PROCEDURE(address, count: INTEGER;
                          VAR data: ARRAY OF BYTE): INTEGER;
Modbus.Writer = PROCEDURE(address, count: INTEGER;
                          data: ARRAY OF BYTE): INTEGER;
Modbus.Sender = PROCEDURE(frame: ARRAY OF BYTE; length: INTEGER);
```

Addresses are the zero-based values on the wire. The callback receives one
entire request range. Index zero in the callback buffer represents its
first point. Use `GetBit` and `PutBit` for bits packed least-significant bit
first, and `GetRegister` and `PutRegister` for unsigned 16-bit values in
big-endian order. Access only the bytes covered by `count`. The library
zeros the active bytes before calling a reader. A writer should validate
the entire requested range and values before changing application state.

Return `OK`, `IllegalAddress`, `IllegalValue`, `DeviceFailure`, `Busy`, or
`IllegalFunction`. The sender gets the fully encoded wire reply and its
valid byte count. Transmit those bytes in order or copy them into an owned
TX queue before returning. Callback buffers are temporary. Do not call
`Feed`, `Poll`, or `Init` on the same slave from a callback.

## Serial integration

Give each byte to `Feed(slave, ch, receivedAtUS)` with its completion
timestamp from a monotonic microsecond counter. When there is no byte ready,
call `Poll(slave, nowUS)`. On RISC5, `Timers.UTime()` reads the microsecond
counter at byte address `-12`. This also works in ORTool0.

Configure the physical port separately and pass its actual baud rate and
total bits per character, including start, parity, and stop bits. For
reliable RTU framing, service RX promptly or capture timestamps in the UART
driver. Polling waits one additional character time after the RTU t3.5
interval because a byte may have started arriving without completing yet.
RTU uses baud-derived t1.5 and t3.5 through 19,200 baud and 750 µs and
1,750 µs above it. ASCII uses a colon, hex pairs, CRLF, LRC and a one-second
character timeout. It accepts lowercase hex and transmits uppercase hex.

On half-duplex RS-485, manage driver enable in the send callback or the
UART driver. Keep the transmitter enabled through the last stop bit and
suppress local transmit echo at the receiver.

## Example and tests

`make modbus-slave` builds `ModbusDevice.bin`, a standalone UART example
with 16 points in each area and unit address 1. It defaults to RTU at
115200 baud using 8N1 to match the example UART setup. Select `MB.ASCII`
in `ModbusDevice.Mod` for ASCII and match the settings on the master.
The example uses the console UART at `-56/-52` exclusively for Modbus.

`make test-modbus` runs the UART interoperability tests and timestamped
framing tests in ORTool0. The tests cover both encodings, reads and writes
across all four data areas, broadcasts, exception replies, checksums,
RTU gap thresholds, and the largest supported read responses.

[Modbus Organization specifications](https://www.modbus.org/modbus-specifications)
