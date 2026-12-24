# MQTT client on RISC5

`make mqtt-client` builds `MQTTDevice.bin`. In the example, set the broker
address in `MQTTDevice.Mod`, choose a unique client ID, and set the Wi-Fi
credentials if the ESP8266 is not already associated. The example subscribes
to `risc5/demo`, publishes `hello` to it and prints incoming messages to UART.
The example starts with port 1883.

`MQTT.Mod` uses MQTT 3.1.1 over plain TCP. It supports one Clean Session
connection, optional username and password, QoS 0 publish and subscribe,
retained messages, unsubscribe, and keepalive. TCP carries both credentials
and application data in plaintext. Every buffer is statically allocated.
Payloads can contain up to 1,024 arbitrary bytes. Topic names and filters
can contain up to 127 bytes of UTF-8. A filter can use the MQTT `+` and `#`
wildcards.

## API

Call the client from a COberon task after `TCPNet.Init` and optionally
`TCPNet.Join`. Operations return one of the exported `MQTT` status codes.

| Operation | Behavior |
| --- | --- |
| `Connect(host, port, clientId, user, password, keepAlive, timeout)` | Open TCP and wait for CONNACK. Use empty credential strings for anonymous access. Keepalive is in seconds. Zero disables it. |
| `SetHandler(handler)` | Register a callback, or pass NIL to discard incoming publications. |
| `Subscribe(filter, timeout)` | Subscribe at QoS 0 and wait for SUBACK. Retained messages can reach the handler first. |
| `Unsubscribe(filter, timeout)` | Remove a subscription and wait for UNSUBACK. |
| `Publish(topic, data, length, retain, timeout)` | Send a QoS 0 publication. Success means TCPNet accepted the send. |
| `Poll(timeout)` | Process one incoming packet and service keepalive. Zero checks current input and services a due heartbeat. |
| `Disconnect(timeout)` | Send DISCONNECT when connected and release the TCP connection. |

Operation timeouts are in milliseconds. Call `Poll` regularly when connected,
including when there is no expected inbound traffic. For short cycles,
`Poll(1000)` is a reasonable starting point with a 30-second keepalive.
`Poll` can return `MQTT.Timeout` with `MQTT.connected` still true. A
keepalive failure closes the connection. Reconnect and resubscribe explicitly
after a disconnect.

A callback receives an open topic array, an open byte array, the number of
valid payload bytes, and the retained flag. Copy data needed after it returns.
It runs synchronously inside the active MQTT call. Save any work for later
if it requires another MQTT operation.

On `MQTT.Refused`, `MQTT.brokerCode` gives the CONNACK code. For transport
diagnostics, `MQTT.netResult` contains the underlying TCPNet status. The
MQTT client uses TCPNet's one optional larger receive ring until disconnect.

`make test-mqtt-client` runs the client against a loopback MQTT wire fixture
through ORTool0. It covers fragmented packets, binary payloads, rejected
operations, heartbeat timeouts and reconnects.

- [OASIS MQTT 3.1.1 specification](https://docs.oasis-open.org/mqtt/mqtt/v3.1.1/mqtt-v3.1.1.html)
