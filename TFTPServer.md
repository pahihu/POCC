# TFTP server

`TFTPServerDevice.Mod` serves files on a Flat v3 SD volume over the ESP8266.
It accepts binary reads and writes on UDP port 69 by default. Set `SSID` and
`WiFiPassword` if the ESP needs to join Wi-Fi at startup. Disable uploads by
setting `AllowUploads = FALSE`.

Remote names map to the Flat filesystem's `tftp.` namespace. For example,
a request for `config.bin` refers to the Flat file `tftp.config.bin`. With the
default prefix, remote names can be up to 14 characters and may use letters,
digits, dots, underscores, and hyphens. A whole name of `.` or `..` is rejected.
Uploads create new files and refuse to overwrite existing names. The server
flushes a finished upload before acknowledging its final block and attempts
to remove the partial file if a transfer fails.

```sh
make tftp-server
python3 flatsystem.py put config.bin tftp.config.bin
ORTool0 Execute TFTPServerDevice.bin/ims
```

For the simulator, set `Port` above 1023 on hosts that restrict low ports and
configure the TFTP client to use that port. Use the ESP's IPv4 address with a
physical board. TFTP carries file contents without authentication or encryption.
Use it on a trusted network.

## Transfer behavior

The server uses octet mode with 512-byte blocks, as described in
[RFC 1350](https://www.rfc-editor.org/rfc/rfc1350.html). It accepts requests
with extra options using the base protocol's DATA or ACK response. See
[RFC 2347](https://www.rfc-editor.org/rfc/rfc2347.html).

UDPNet has one bound endpoint. The server monitors the request port while
idle, then closes it and binds a separate high-numbered UDP port for each
transfer. Requests from other clients can be retried after the listener
reopens. The transfer port remains bound for twice `Timeout` after acknowledging
the last upload block so duplicate final blocks can be acknowledged without
being stored twice. `Timeout` defaults to 3,000 ms. The client and server share
`TFTPTransfer.Mod` and its two fixed packet buffers. They use the same UDPNet
binding and therefore run separately.

## Using another storage backend

Call `TFTPServer.Run(listenPort, timeout, handler)` from a COberon task.
The timeout is in milliseconds and must be in the range 1–30,000. `Run`
returns a UDPNet status if it cannot keep listening.

- `open(filename, upload)` reserves the file or stream. Return
  `TFTPServer.OK` or a wire error such as `NotFound`, `Access`, `DiskFull`,
  or `Exists`.
- `source` supplies up to 512 bytes for a read and returns the count,
  or a negative value on failure. A short block signifies EOF. The sender
  caches each block until its ACK arrives.
- `sink` consumes each data block for a write. A length below 512 signifies
  the last block. Finalize the file before returning TRUE for this block.
  Return FALSE on storage failure.
- `finish(upload, result)` is called once after a successful open, including
  when binding the transfer port or transferring data fails. Release any
  resources and clean up incomplete writes.
- A NIL `source` or `sink` disables the corresponding operation.

`make test-tftp-server` covers reads, uploads, retries, transfer port checks,
partial upload cleanup, namespace restrictions, and read-only mode. It also
connects the bundled RISC5 client and server in separate ORTool0 instances.
