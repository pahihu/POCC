# Modbus master and command interface

`ModbusMaster.Mod` sends Modbus ASCII, RTU, and TCP requests. It accepts a raw
Modbus PDU beginning with the function code and returns the response PDU.
The master adds the serial address and checksum or the TCP MBAP header, then
checks the response checksum, unit, function, and TCP transaction identifier
as applicable. It forwards Modbus exception PDUs to the caller. Each master
record uses fixed storage and processes one transaction at a time.

## Command protocol

`ModbusControl.Mod` accepts the same plain-text commands over a serial byte
stream and a TCP connection. Terminate each command with LF or CRLF. Hostnames
and IPv4 addresses are accepted for TCP targets. Unit and port are decimal.
Send PDU bytes as contiguous hexadecimal digits, up to 253 bytes. Send one
command at a time and read its reply before sending the next.

| Command | Target |
| --- | --- |
| `RTU 7 0300000001` | Read one holding register at offset zero from serial RTU unit 7. |
| `ASCII 8 0100000001` | Read one coil at offset zero from serial ASCII unit 8. |
| `TCP 192.168.1.50 502 255 0400000001` | Read one input register at offset zero from TCP unit 255. |
| `RTU 0 060000002A` | Broadcast a write of 42 to holding register offset zero. |

The reply is `OK <hex PDU>\r\n` or `ERR <number>\r\n`. For example,
`OK 03021234` contains a holding register value of `1234H`.
`OK 8302` forwards the slave's illegal data address exception. A serial
broadcast returns `OK` with no PDU after a 100 ms turnaround delay. Broadcasts
accept write functions 05, 06, 0F, and 10. TCP unit zero receives normal
response handling. The master does not retry requests automatically.

| Error | Meaning |
| --- | --- |
| 1 | Invalid command, target, or input length. |
| 2 | The selected transport is unavailable. |
| 4 | The master or TCP transport is busy. |
| 5 | The request or response timed out. |
| 6 | A transport operation failed. |
| 9 | Invalid checksum, frame, or response identifiers. |

The command interface provides no authentication or encryption. The example
ships with TCP control on port **1502** and uses a 30-second controller idle
timeout and a 3-second Modbus transaction timeout.

## Device and wiring

`make modbus-master` builds `ModbusMasterDevice.bin`. The default example
uses the ESP-AT UART at `-24/-20` for the TCP controller and TCP slaves.
It uses the console UART at `-56/-52` for downstream serial Modbus. The TCP
controller uses one accepted ESP-AT link, and each TCP request opens and
closes an outbound link to its target.

Set `TCPControl = FALSE` to put the command interface on the console UART.
This example still reaches TCP slaves through the ESP. To reach ASCII or
RTU slaves from a serial controller, supply a physically separate serial
port for the downstream bus by configuring `SetSerial` in the application.
Never mix command lines and downstream Modbus frames on the same UART.
The example assumes that its UART is already configured for 115200 8N1.
Configure the downstream baud, parity, and stop bits to match the attached
slaves. Use a bidirectional transceiver and manage RS-485 direction and
local echo in the serial callbacks where required.

For applications, call `ModbusMaster.Init`, optionally `SetSerial`, and
`Exchange`. The serial reader must be nonblocking and preserve arrival
timing. The sender transmits a complete frame within its timeout and
handles transmitter drain and return to RX. For TCP, initialize TCPNet
in a COberon task. The command layer offers `ServeSerial`,
`ServeTCP` for an existing connection, and `Listen` for the ESP-AT
listener.

## ORTool0

Apply the packaged UDP patch first, then the TCP listener patch, and rebuild
ORTool0 from the Oberon07-tools checkout.

```sh
git apply /path/to/ComsTime/simulator/ORTool0-udp.patch
git apply /path/to/ComsTime/simulator/ORTool0-tcp-listener.patch
make -C Oberon0 ORTool0
```

The simulator listener binds to host IPv4 loopback. Run
`make test-modbus-master ORTOOL0=/path/to/Oberon0/ORTool0` to test real
controller and downstream TCP sockets plus ASCII and RTU over the simulated
UART.
