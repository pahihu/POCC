# WebSocket on RISC5

`make websocket-server` builds `WebSocketDevice.bin`. It serves ordinary
HTTP routes and an echo endpoint at `ws://<device>/ws` on port 80. The example
omits static-file and POST registration and runs without FlatDrive. See
[HTTP.md](HTTP.md) to enable either feature.

Call `WebSocket.Register(handler)` before starting `HTTP.Run` in your own
firmware. The handler is called synchronously with an opcode, byte count and
payload buffer. The bytes are valid for the duration of the callback. Reply
with `WebSocket.Send(opcode, payload, length)`. Use `WebSocket.Text` for UTF-8
and `WebSocket.Binary` for arbitrary bytes.

The server accepts one connection at a time. It supports version 13, masked
client frames, unmasked server frames, fragmented messages, ping, pong and
close. It limits each message to 1,024 bytes and validates UTF-8 text and
close reasons. It negotiates no extensions or subprotocols. The idle timeout
is 60 seconds, and each started frame has five seconds to complete.

`make test-websocket-server` exercises the handshake and frames in ORTool0
without an SD image. The test uses the simulator's outbound TCP emulator
to drive the same HTTP upgrade and WebSocket handlers as the device build.

## TLS

To offer `wss://` with the existing ESP8266, terminate TLS in a reverse proxy
and forward the upgraded connection to the device over a private network.
An nginx example is below. Replace the hostname, certificate paths and board
address with the deployment values.

```nginx
server {
    listen 443 ssl;
    server_name ws.example.net;
    ssl_certificate /path/to/fullchain.pem;
    ssl_certificate_key /path/to/privkey.pem;

    location = /ws {
        proxy_pass http://192.0.2.10:80;
        proxy_http_version 1.1;
        proxy_set_header Host $host;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection "upgrade";
    }
}
```

The client-to-proxy link is encrypted. The proxy-to-device link uses plain
WebSocket. Espressif's documented ESP8266 ESP-AT firmware does not support
inbound TLS with `AT+CIPSERVER`. ESP32 and ESP32-S2 firmware can support
SSL servers with compatible firmware and provisioned certificates. Native
TLS on the RISC5 would require a TLS stack, key and certificate provisioning,
an entropy source, and measured code and buffer requirements.

- [RFC 6455](https://www.rfc-editor.org/rfc/rfc6455.html)
- [nginx WebSocket proxying](https://nginx.org/en/docs/http/websocket.html)
- [Espressif AT command comparison](https://docs.espressif.com/projects/esp-at/en/release-v2.2.0.0_esp8266/AT_Command_Set/AT_Command_Set_Comparison.html)
