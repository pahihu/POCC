# Modbus relay tree

Each master has an ID from 1 to 255. A global slave address is a dotted
path of master IDs followed by a slave tag. In `1.2.3.4`, master 1 forwards
to its child 2, master 2 forwards to its child 3, and master 3 exchanges
the Modbus PDU with local slave 4. The response travels back on the same
chain. The controller connects to the first master in the path.

## Commands

Send one line at a time and wait for its reply. The relay commands work
over the same TCP or serial command channel as the direct commands in
[ModbusMaster.md](ModbusMaster.md).

| Command | Example reply | Meaning |
| --- | --- | --- |
| `RELAY 1.2.3.4 0300000001` | `OK 03021234` | Send the hex PDU and return the slave's PDU. Modbus exception PDUs are returned unchanged. |
| `TREE 1.2` | `OK 1.2 1.2.3 1.2.3.5@ 1.2.6!` | List the selected master and its downstream paths. |
| `PING` | `PONG 1` | Report the receiving master's ID. |

In a tree listing, `!` marks a child whose subtree could not be read, and
`@` marks a configured slave tag. The listing does not probe every Modbus
unit on a serial bus. It includes the targets registered with `AddTarget`.
`ERR 7` means the route is missing or its next hop is offline. `ERR 8`
means the listing exceeds the 511-byte command reply buffer. The tree
traversal and routed request paths are bounded to 12 master hops.
Serial write broadcasts can use zero as the final tag and return a
bare `OK` after turnaround.

## Configure a master

`make modbus-relay` builds `ModbusRelayDevice.bin`. Set `MasterID`,
`ControlPort`, and the heartbeat settings in `ModbusRelayDevice.Mod`.
The example uses TCP control on port 1502 and waits indefinitely for the
upstream connection. Add each immediate child in `Configure` before
starting the monitor. For example, on master 1:

```oberon
ok := ok & ModbusRelay.AddTCP(2, "192.168.1.22", 1502);
```

The listener on master 2 waits for master 1. A child may itself register
other children. Configure a tree with one parent per node and distinct
IDs among siblings. Each master accepts one upstream TCP peer and can
configure up to four immediate children. Persistent TCP children and
outbound TCP slave requests share the ESP's five TCP link slots.

Use `SetUART` to register the board's open, close, read, and write
callbacks for indexed serial ports, then register a child with
`AddUART(childID, uartNumber)`. The child listens on that serial command
channel using `ModbusControl.ServeSerial`. The example maps `uart0` to
the console UART. Set `UARTChild` on the upstream example to use
`uart0` for that child, and set `TCPControl = FALSE` on the downstream
example to receive upstream commands on its console UART. These example
configurations use the console UART for relay messages, so a separate
UART is needed to attach a local serial Modbus bus at those nodes.

A final tag defaults to the Modbus unit number on the local serial bus,
using the mode passed to `ModbusRelay.Init`. Use
`AddTarget(tag, mode, host, port, unit)` to map a tag to another unit,
select ASCII or RTU per slave, or name a TCP slave endpoint. Up to 16
explicit targets can be configured per master.

## Heartbeats and reconnects

Call `ModbusRelay.Poll` in a scheduler task. The example starts its
monitor at startup. It connects to children in the table and sends
`PING` at the configured interval. A child becomes routable after its
`PONG` matches the configured ID. A lost connection, failed heartbeat,
or failed downstream exchange marks that child offline. The monitor
closes the child link and tries it again after the interval. The TCP
connection timeout is separate from the heartbeat timeout. If ESP-AT
itself becomes desynchronized, use the existing TCPNet modem reset
and recovery procedure. The relay does not retry a forwarded Modbus
request after an uncertain delivery.

Use `make test-modbus-relay` with the ORTool0 UDP and TCP listener patches
applied in that order. The test covers a three-master TCP tree, an RTU
slave, a mapped TCP slave, exception replies, a downstream restart, and
an indexed UART relay link. The command channel is plain text and
provides no authentication or encryption.
