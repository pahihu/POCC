# Read-only SNMPv2c agent

`SNMPDevice.Mod` is a standalone ESP8266/UDPNet device. It binds IPv4 UDP port
161 and serves this read-only MIB on the COberon scheduler.

| Object | Numeric OID | Value |
|---|---|---|
| sysDescr.0 | 1.3.6.1.2.1.1.1.0 | RISC5 ComsTime |
| sysUpTime.0 | 1.3.6.1.2.1.1.3.0 | TimeTicks since agent startup |
| sysName.0 | 1.3.6.1.2.1.1.5.0 | Configurable device name |

Edit `Community` and `SysName` in `SNMPDevice.Mod` for your device. Set
`SSID` and `WiFiPassword` if the ESP needs to join Wi-Fi at startup. An empty
`SSID` uses the ESP's existing Wi-Fi configuration. SNMPv2c sends the community
in clear text. Use a restricted management network. UDPNet owns the ESP-AT UART
for the lifetime of this image.

```sh
make snmp-agent
ORTool0 Execute SNMPDevice.bin/im
snmpget -v2c -c risc5-monitor -On 127.0.0.1 1.3.6.1.2.1.1.1.0
snmpbulkwalk -v2c -c risc5-monitor -On 127.0.0.1 1.3.6.1.2.1.1
```

Use the ESP's IPv4 address when running on the board. The simulator uses a host
UDP socket. If the host restricts port 161, set `Port` in
`SNMPDevice.Mod` to a free port above 1023 and specify it in the client target
(e.g. `127.0.0.1:1161`). The `make test-snmp` target selects a free port
automatically. The test passed with ORTool0 at
Oberon07-tools commit `b2fdeed`, which includes the UDP emulator.
The linked `SNMPDevice.bin` occupies 39,668 bytes, including its fixed buffers
and task stacks. The physical board was not used for this test.

## Adding objects

`SNMP.Mod` is independent of UDPNet and COberon. Initialize a caller-owned
`Agent` with `Init`, then register up to 16 scalars with `AddScalar`. Pass the
BER OBJECT IDENTIFIER contents (without tag or length) including the final
instance arc `.0`. The procedure copies the OID and orders it numerically by
arc. Each getter supplies a `Value` of type Integer, Octets, ObjectID,
Counter32, Gauge32, or TimeTicks. For Octets and ObjectID, fill `bytes` and set
`length` (maximum 96). For numeric types, set `number`. For the unsigned
types, `number` holds the raw 32-bit value.

Use distinct request and response arrays and call `Respond` serially for each
agent. Its return value is the response length, or zero for a discarded
request. Requests and replies are capped at 512 bytes. GET and GETNEXT return
`tooBig` if the full reply would overflow. GETBULK returns the complete
bindings that fit. SET on a nonempty binding list normally returns
`notWritable` with error index 1. The device exposes no write callbacks.
