# SNMPv2c agent

`SNMPDevice.Mod` is a standalone ESP8266/UDPNet device. It binds IPv4 UDP port
161 and runs on the COberon scheduler.

| Object | Numeric OID | Access and value |
|---|---|---|
| sysDescr.0 | 1.3.6.1.2.1.1.1.0 | Read-only. RISC5 ComsTime |
| sysUpTime.0 | 1.3.6.1.2.1.1.3.0 | Read-only. TimeTicks since agent startup |
| sysName.0 | 1.3.6.1.2.1.1.5.0 | Writable when SET is enabled. Starts with `SysName` |

Edit `Community` and `SysName` in `SNMPDevice.Mod` for your device. Set
`SSID` and `WiFiPassword` if the ESP needs to join Wi-Fi at startup. An empty
`SSID` uses the ESP's existing Wi-Fi configuration. UDPNet owns the ESP-AT UART
for the lifetime of this image.

## Enabling SET

Set `WriteCommunity` in `SNMPDevice.Mod` to a nonempty string distinct from
`Community` and rebuild. The bundled image has SET disabled. The write
community can also read the MIB. SNMPv2c sends both communities in clear text.
Use a restricted management network.

`sysName.0` accepts DisplayString values of 0 to 96 bytes. Changes are stored
in RAM. A restart restores the configured `SysName`. When a SET contains
multiple bindings, the agent validates every binding before applying any
change.

```sh
make snmp-agent
ORTool0 Execute SNMPDevice.bin/im
snmpget -v2c -c risc5-monitor -On 127.0.0.1 1.3.6.1.2.1.1.5.0
snmpbulkwalk -v2c -c risc5-monitor -On 127.0.0.1 1.3.6.1.2.1.1
snmpset -v2c -c "$WRITE_COMMUNITY" -On 127.0.0.1 1.3.6.1.2.1.1.5.0 s risc5-node
```

Set the shell variable `WRITE_COMMUNITY` to the configured write community
before running the SET example. Use the ESP's IPv4 address when running on the
board. The simulator uses a host UDP socket. If the host restricts port 161,
set `Port` in `SNMPDevice.Mod` to a free port above 1023 and specify it in the
client target (e.g. `127.0.0.1:1161`).

The bundled `SNMPDevice.bin` occupies 42,132 bytes, including fixed buffers
and task stacks. `make test-snmp` selects a free port and exercises both
configurations. It passed with ORTool0 at Oberon07-tools commit `b2fdeed`.
The physical board was not used for this test.

## Adding objects

`SNMP.Mod` is independent of UDPNet and COberon. Initialize a caller-owned
`Agent` with `Init`, then register up to 16 scalars with `AddScalar` or
`AddWritableScalar`. Pass the BER OBJECT IDENTIFIER contents (without tag or
length) including the final instance arc `.0`. Registration copies the OID
and orders it numerically by arc. Each getter supplies a `Value` of type
Integer, Octets, ObjectID, Counter32, Gauge32, or TimeTicks. For Octets and
ObjectID, fill `bytes` and set `length` (maximum 96). For numeric types, set
`number`. For unsigned types, `number` holds the raw 32-bit value.

A writable scalar supplies two callbacks. The validator receives the BER
value tag and the byte range `[first, last)`. It returns 0 or an SNMP error
status and has no side effects. The writer receives the validated value
range. Writers are for in-memory changes and must complete without failure
or yielding. The core validates all bindings before invoking any writer.

Pass distinct request and response arrays and call the responder serially for
each agent. `Respond` uses one read community. `RespondWithWrite` also
accepts a distinct write community. Both return the response length, or zero
for a discarded request. Requests and replies are capped at 512 bytes. GET
and GETNEXT return `tooBig` if the full reply would overflow. GETBULK returns
the complete bindings that fit.
