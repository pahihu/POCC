# SSH console on RISC5

Build the standalone image with `make ssh-server`. It links
`SSHDevice.bin` with the normal ESP8266 TCP listener, FlatDrive, and Shell.
The example listens on TCP port 2222 after mounting the volume. It uses
the modem's existing Wi-Fi association when `SSID` in `SSHDevice.Mod` is empty.
Set `SSID` and `WiFiPassword` there to join a network during startup.

## Password file

Create `ssh.users` on the FlatDrive volume using the filesystem's usual
provisioning path. It is a byte stream with one `user:password` entry per line.

```text
operator:example-change-this-value
```

The first colon is the separator. Further colons and spaces are part of the
password. Matching is case-sensitive and byte-exact. The parser accepts LF,
CRLF and a final line without a newline. Empty users and passwords are
denied. Limits are 64 username bytes and 128 password bytes. The server
opens the file for each password attempt so edits take effect at the next
login. A missing file, unmounted volume or read error denies access. Leave
one entry per username. The file stores passwords in plaintext.

## Host key and entropy

The RISC5 image uses the first UART as a dedicated trusted connection to
`ssh_host.py`. ESP8266 TCP traffic still uses the second UART. The provider
keeps an Ed25519 private key on the attached host and uses the host operating
system's random source. Use a stable, per-device key.

```sh
umask 077
openssl genpkey -algorithm ED25519 -out hostkey.pem
python3 ssh_host.py hostkey.pem --device /dev/ttyUSB0 --baud 115200
```

Keep the provider running while the image runs. Configure the serial baud
rate to match the board. The provider writes one response byte after each
board acknowledgement, which works with a single-byte UART receive register.
A provider error latches until the image restarts. Use a key with no
interactive passphrase for this provider. For a native source of entropy
and Ed25519 signing, pass its callbacks to `SSHServer.Serve` in place of
`SSHUART.Random` and `SSHUART.Sign`. The server verifies the packet MAC before
decrypting inbound ciphertext. Confirm the host key from a trusted copy on
the first client connection.

## Use

```sh
ssh -p 2222 -o PreferredAuthentications=password operator@BOARD_IP
ssh -p 2222 -o PreferredAuthentications=password operator@BOARD_IP ShowModules
```

The interactive shell accepts the usual Shell commands, Backspace, and an
`exit` line. The server also handles single-command `exec` requests. The
dedicated image routes `Out` to the SSH session while a shell or command is
active. Commands exposed by the linked image are administrative commands.
Provision only accounts that should have that access. A command's output
queue holds 1,024 bytes. When it fills, extra output is discarded and a
truncation marker is added where there is space.

## Transport profile and validation

The implementation negotiates one suite: Curve25519/SHA-256, Ed25519 host
signatures, AES-128-CTR and HMAC-SHA-256 encrypt-then-MAC. It requires a client
advertising the OpenSSH strict key-exchange extension and uses strict
sequence resets when switching keys. Compression is disabled. The server
accepts one session channel per connection, with shell, exec and basic
terminal requests. It handles peer-initiated rekey. Forwarding, subsystems
and password changes are outside this profile.

Each received SSH packet is capped at 8 KiB including framing and tag to
fit the GateMateA1 image limit. That cap is below the general SSH transport
packet-size requirement. Numeric-case ORP/ORL produces a 97,108-byte image,
including the dedicated 2 KiB session stack. The console advertises a 4 KiB channel window and
packet limit. The SSH connection attaches a 2 KiB TCP receive ring. TCPNet retains its
active receive mode and fails on a ring overflow. Expect approximately 20 seconds for the two Curve25519 scalar
multiplications at 12 MHz, based on the ORTool0 cycle model.

`make test-ssh-crypto` includes the NIST AES-CTR known-answer test and
the key exchange and MAC vectors. `make test-ssh-server` also uses a
disposable emulated SD card, a real OpenSSH client and an OpenSSL 3 key
provider. The test covers valid and rejected passwords, exec, interactive
shell and peer-initiated rekey. The interop test connects the guest to the loopback relay using
TCPNet.Open because the supplied host-side ESP-AT emulator supports outgoing
sockets only. `make test-tcpnet` exercises the firmware listener protocol
against its AT test double.
