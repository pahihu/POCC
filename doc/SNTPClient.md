# SNTP client over ESP-AT

SNTPClient is an optional, heap-free SNTP client for ComsTime. It sends one
NTPv4 unicast request and accepts a matching version 3 or 4 server reply.
Use a trusted IPv4 time server. The exchange is unauthenticated, and the
clock is set at whole-second precision using the server transmit timestamp.
The client performs no delay correction, polling, or automatic retries.

## Build and run

Set `Host` in `SNTPDevice.Mod` to the server's dotted-decimal IPv4 address.
The default remote port is 123. Set `LocalPort` to a free client UDP port.
Set `SSID` and `WiFiPassword` if the ESP8266 needs to join Wi-Fi at startup.
The example binds the UDP endpoint, synchronizes the clock once, and prints
UTC on the console UART.

```sh
make sntp-device
ORTool0 Execute SNTPDevice.bin/i
make test-sntp
```

The recorded Oberon07-tools revision includes ORTool0 UDP support. For a
local simulator test, use `127.0.0.1` and the UDP port of a host NTP server
or run `make test-sntp`, which starts a loopback responder on a free port.

## API

Call from a COberon task after `UDPNet.Init`, optional `UDPNet.Join`, and
`UDPNet.Bind`. Reserve the UDPNet endpoint for the client during the call,
since it consumes queued datagrams while waiting for the reply. The caller
controls when to close or reuse that endpoint. The timeout is in milliseconds
(1–30,000) and covers send and receive.

| Operation | Effect |
| --- | --- |
| `Query(host, port, timeout, VAR unixSeconds)` | Returns the server's UTC time as signed 32-bit Unix seconds on success. The output and local clock are preserved on failure. |
| `Sync(host, port, timeout)` | Queries the server and sets the DateTime epoch to Unix and WatchDog.Seconds to the returned time on success. It preserves the watchdog's millisecond phase. |
| `ServerPort`, `DefaultTimeout` | Defaults of 123 and 5,000 ms. |
| `networkResult` | UDPNet status for a call that returns `Network`. |

The reply must match the request's address, port and eight-byte transmit
token. Malformed or unsynchronized replies are discarded. A matching
stratum-zero reply returns `KissOfDeath`. Other results are `OK`,
`Invalid`, `Busy`, `TimedOut`, `Network` and `OutOfRange`.

Unix seconds cover 1970-01-01T00:00:00Z through 2038-01-19T03:14:07Z.
The decoder handles the February 2036 NTP era rollover within that window.
If the application previously used `RTC.SetEpoch` or another custom epoch,
`Sync` changes the interpretation of offsets previously stored under that
epoch. Use `Query` to read server time without changing the clock.
