# SSH and SCP clients

`SSHClient` runs one SSH session in a COberon task. It uses TCPNet for
the connection, SSHCrypto and AESCTR for transport security, and VT100 for
the 80×24 terminal profile. It passes terminal bytes through Input and Out,
including cursor and function-key escape sequences. The terminal attached
to Out renders the remote screen.

## Build and run on the board

`make ssh-client` builds `SSHClientDevice.bin`. It fits the 112 KiB GateMate
RAM layout. Load it as a standalone boot image. Set `SSID` and `WiFiPassword`
in `SSHClientDevice.Mod` before building if the modem needs to join a network.
An empty SSID uses the modem's existing association.

From a POSIX terminal on the trusted machine connected to the board UART,
run the companion with the remote server's Ed25519 **public** host key in
OpenSSH `.pub` format. Obtain the key through a trusted channel.

```sh
python3 ssh_client_host.py /dev/ttyUSB0 server.example.net operator \
  --host-key server_ed25519.pub --port 22 --baud 115200
```

The companion needs OpenSSL 3. It prompts for the remote password with echo
disabled. Start it when loading or starting the image so it can answer the
board's initial configuration request. The serial link carries terminal
traffic and provides the board with the password, random bytes from the
host OS, and Ed25519 signature verification. The second UART remains
the ESP8266 TCPNet link. The serial companion and its link are trusted.

Use the remote shell's normal `exit` command or press Ctrl-] to end the
session locally. The standalone image serves one session per boot.
The companion restores local terminal settings when it exits.

## Copying files with SCP

`make scp-client` builds `SCPClientDevice.bin` for large-memory RISC5. Run
it in ORTool0 with a Flat v3 card named `risk.img` in the working directory.
The `l` flag selects 8 MiB of RAM and `s` attaches the card. The firmware
uses the 128 KiB static region, which exceeds the standard 112 KiB boot slots.

```sh
ORTool0 Execute SCPClientDevice.bin/ailmsu
```

For Cortex-M0, build the same device module and attach the Flat card to
Thumbulator. The firmware uses POCC's UART, ESP-AT, and IDE interfaces.

```sh
make cortexm CORTEXM_APP=SCPClientDevice
./cortexm/run.sh SCPClientDevice -h risk.img
```

The native build is available through `make host HOST_APP=SCPClientDevice`.
On Host, `FLATDIR` selects the native directory used for local files and the
serial provider uses standard input and output.

Use the same serial companion and pinned host key as for a terminal session.
In either simulator, the serial companion needs to be connected to the
guest console over a paired serial bridge. The file data moves between the
guest's Flat card and the remote server. The companion supplies the copy
arguments, entropy, and signature verification.

```sh
python3 ssh_client_host.py /dev/ttyUSB0 server.example.net operator \
  --host-key server_ed25519.pub --put local.bin /srv/incoming/upload.bin

python3 ssh_client_host.py /dev/ttyUSB0 server.example.net operator \
  --host-key server_ed25519.pub --get /srv/outgoing/report.bin report.bin
```

The firmware copies one file per boot. The local name is an explicit
Flat filename of up to 19 bytes. The remote path can be absolute or relative
to the remote account's shell working directory and can be up to 120 bytes.
The client quotes shell metacharacters and treats the path literally.
Downloads stage the bytes and publish the local filename after the SCP
exchange and a zero remote exit status. A failed transfer leaves an
existing local file intact. For uploads, the remote SCP program controls
destination permissions, overwrite behavior, and cleanup after failure.

The server must provide the legacy `scp` executable through SSH exec
requests. Transfers use the SCP source and sink modes used by OpenSSH
`scp -O`. Each request carries one regular file, including empty files.
Recursive copies, timestamp preservation, and wildcard expansion are
outside the supported interface.

## Calling the module from an application

Initialize TCPNet, Input, and Out, then call from a COberon task.

```oberon
status := SSHClient.Run(host, port, user, password, hostKey, random, verify)
```

`hostKey` is the pinned 32-byte Ed25519 key for that endpoint.
`random` must fill 32 bytes from a cryptographically secure source on
every successful call. `verify` receives the server's Ed25519 public key,
32-byte exchange hash, and 64-byte signature, and returns TRUE only for a
valid signature. The module checks the pinned key and verifies the exchange
signature before sending the password. A custom application can supply
its own trusted callbacks. The caller owns the password and its lifetime.

`Run` closes its TCPNet connection before returning. It reserves TCPNet's
one larger receive ring for the session. On a successful connection,
`SSHClient.exitStatus` gives the received remote exit status, with `-1`
for a session that supplied no status. The returned status reports the
local SSH outcome.

| Result | Meaning |
| --- | --- |
| `OK` | The session closed or the user disconnected |
| `NetworkError` | TCP failure, deadline expiration, or peer disconnect |
| `ProtocolError` | Unsupported negotiation or invalid SSH packet |
| `HostError` | Host-key mismatch, signature rejection, or unavailable entropy |
| `AuthError` | Password authentication failed |
| `SessionError` | Session or channel request refused, or SCP command exited unsuccessfully |
| `Busy`, `Invalid` | Another session is running or arguments are invalid |
| `KeyExpired` | Per-key traffic or time limit reached |

For file transfer, initialize TCPNet and mount the Flat drive. Call
`SSHClient.SetLogin(login, host, port, user, password, hostKey)` and check
its Boolean result, then call the SCP module from a COberon task.

```oberon
status := SSHClientSCP.Copy(login, random, verify, upload, local, remote)
SSHClient.ClearLogin(login)
```

`login` has type `SSHClient.Login`, and `local` has type `FlatDir.Name`.
Set `upload` to TRUE to send a local file and FALSE to receive one. The
copy returns the SSH result codes above, `SSHClientSCP.TransferError`
for an invalid or incomplete SCP exchange, or `SSHClientSCP.FileError`
for a local filesystem failure. Use `SSHClient.ClearLogin` when the
credentials are no longer needed.

## Supported SSH profile

The peer must advertise Curve25519/SHA-256, `ssh-ed25519`,
`aes128-ctr`, `hmac-sha2-256-etm@openssh.com`, no compression, and
the OpenSSH strict key-exchange extension. OpenSSH introduced strict
key exchange in 9.6. The peer must allow password authentication and
the requested SSH service, either a PTY and shell or SCP exec. The client
negotiates one session channel,
handles server-initiated rekey, and closes after 64 MiB of combined
traffic or one hour on a single set of keys. Public-key user
authentication, keyboard-interactive authentication, agent forwarding,
port forwarding, and SFTP are outside this profile.

The transport accepts packets up to 16 KiB including framing and MAC,
below the general SSH transport interoperability limit. Channel flow
control uses a 4 KiB receive window for terminal sessions and a 1 KiB receive window for SCP.

`make test-ssh-client` runs ORTool0 with 112 KiB RAM against a disposable
local Paramiko server using the production serial companion and OpenSSL 3.
Install Paramiko 3.4 or later for the test and make `ssh-keygen` available.
The test covers the PTY, raw input and screen data, channel flow control,
server-initiated rekey, host pinning, and password failure.
`make test-scp-client` uses a disposable Flat card and runs OpenSSH's
legacy `scp` executable behind a local Paramiko SSH server. Set
`SCP_CLIENT_TARGET=cortexm` to run the same test in Thumbulator or
`SCP_CLIENT_TARGET=host` to run it on native Host. The test covers binary and empty files in both directions, names with shell
metacharacters, truncated data, an unexpected peer filename, and a
nonzero remote exit after an otherwise complete download.

Protocol references: RFC 4252, RFC 4253, RFC 4254, RFC 8731, and the
[OpenSSH 9.6 release notes](https://www.openssh.com/txt/release-9.6).
