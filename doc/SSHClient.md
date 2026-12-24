# SSH client on RISC5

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
| `SessionError` | Session, PTY, or shell request refused |
| `Busy`, `Invalid` | Another session is running or arguments are invalid |
| `KeyExpired` | Per-key traffic or time limit reached |

## Supported SSH profile

The peer must advertise Curve25519/SHA-256, `ssh-ed25519`,
`aes128-ctr`, `hmac-sha2-256-etm@openssh.com`, no compression, and
the OpenSSH strict key-exchange extension. OpenSSH introduced strict
key exchange in 9.6. The peer must allow password authentication and
interactive PTY sessions. The client negotiates one session channel,
handles server-initiated rekey, and closes after 64 MiB of combined
traffic or one hour on a single set of keys. Public-key user
authentication, keyboard-interactive authentication, agent forwarding,
port forwarding, and SFTP are outside this profile.

The transport accepts packets up to 16 KiB including framing and MAC,
below the general SSH transport interoperability limit. Channel flow
control uses a 4 KiB receive window. Large text output can flow in
successive packets as the terminal consumes it.

`make test-ssh-client` runs ORTool0 with 112 KiB RAM against a disposable
local Paramiko server using the production serial companion and OpenSSL 3.
Install Paramiko 3.4 or later for the test and make `ssh-keygen` available.
The test covers the PTY, raw input and screen data, channel flow control,
server-initiated rekey, host pinning, and password failure.

Protocol references: RFC 4252, RFC 4253, RFC 4254, RFC 8731, and the
[OpenSSH 9.6 release notes](https://www.openssh.com/txt/release-9.6).
