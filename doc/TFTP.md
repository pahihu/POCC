# TFTP client

`TFTPClient.Mod` implements IPv4 TFTP downloads and uploads in octet mode
using UDPNet. It streams through two fixed 516-byte packet buffers and uses
one UDP endpoint per transfer. The client sends the request to the configured
server port, then uses the server transfer port returned by the first valid
DATA or ACK.

## Transfer a file on the Flat SD volume

Edit `TFTPDevice.Mod` and build with `make tftp-device`. Set `Host` to the
server's IPv4 address and set `RemoteName` and `LocalName` independently.
`Port` defaults to 69. Use `Upload = FALSE` to download to the card and
`Upload = TRUE` to upload from the card. Leave `SSID` empty for an ESP8266
already configured for Wi-Fi, or supply `SSID` and `WiFiPassword`.

Boot `TFTPDevice.bin` with a formatted Flat v3 SD volume. In ORTool0 with
UDP and SD emulation, run:

```sh
ORTool0 Execute TFTPDevice.bin/ims
```

Run a TFTP server reachable at the configured address. Use a port above 1023
when the simulator host restricts low ports. The example runs one transfer and
logs its result on the console. It refuses to replace an existing local file
on download. A completed download is flushed before the final ACK. After a
failed download it attempts to remove the newly created partial file.
Upload permissions and existing remote files are controlled by the TFTP server.
TFTP has no authentication or encryption. See [RFC 1350](https://www.rfc-editor.org/rfc/rfc1350.html).

## Module API

Use `make tftp-client` to compile the core without the Flat filesystem. Call
`Get` or `Put` from a COberon task. The client initializes UDPNet if needed.
Call `UDPNet.Join` before transferring if the ESP has to join Wi-Fi. Keep
UDPNet's endpoint available for the duration of the call. UDPNet owns the
ESP-AT UART for the lifetime of the program.

- `Get(host, port, filename, timeout, sink)` calls the sink once per
  accepted block. Consume exactly the supplied length before returning.
  The final call can have a zero length. Return FALSE to abort.
- `Put(host, port, filename, timeout, source)` gives the source a buffer
  of 512 bytes. Return the number of bytes filled, 0 at EOF, or a negative
  value on failure. A short block terminates the transfer. Once a buffer is
  supplied, the client can retry sending it without invoking the source again.
- Both operations return `OK`, `Invalid`, `Busy`, `TimedOut`, `Network`,
  `RemoteError`, or `LocalIO`. For a network error, inspect
  `networkResult`. For a server ERROR packet, inspect `remoteCode` and
  `remoteMessage`.
- Timeout is per reply in milliseconds, from 1 to 30,000. The default is
  3,000 ms. There are four attempts per exchange. After acknowledging the
  final download block, the client listens for duplicates for twice the
  configured timeout and ACKs them without writing the data again.

This client uses the base 512-byte TFTP protocol in octet mode.

## Verification

`make test-tftp` runs the example in ORTool0 with a host-side UDP test server
and disposable Flat SD images. It covers exact-multiple and short transfers
in both directions, lost packets, duplicate blocks and ACKs, changed server
transfer ports, rejection of an unexpected transfer port, server errors,
timeouts, and preservation of an existing destination file. Physical
ESP8266 and SD card behavior was not exercised.
