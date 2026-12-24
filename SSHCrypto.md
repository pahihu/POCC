# SSH crypto primitives for RISC5

`SSHCrypto.Mod` implements the cryptographic portion of
`curve25519-sha256` and `hmac-sha2-256-etm@openssh.com`. The code shares a
single SHA-256 implementation between SSH exchange hashing, key derivation
and packet HMAC.

## Key exchange

1. Supply a fresh 32-byte private scalar from a cryptographically secure
   random source. Call `PublicKey` to form the local ephemeral public key.
2. Call `X25519` with the peer's exact 32-byte public key. Abort the exchange
   if the call returns FALSE, which indicates an all-zero shared result.
3. Call `Init` and append seven SSH strings with `String` in this order:
   client and server identification strings without CRLF, client and server
   KEXINIT payloads including the message type byte, server host-key blob,
   client ephemeral public key and server ephemeral public key. Append the
   shared result with `Secret`, then use `Finish` to obtain the exchange hash.
4. The transport signs or verifies that exchange hash with the server host
   key. Use the first exchange hash as the session ID, including on rekey.
   `Derive` produces 32 bytes per RFC 4253 label A–F: client-to-server and
   server-to-client IVs, encryption keys, and MAC keys in that order. For
   AES-128-CTR, take the first 16 bytes of each IV and encryption key.

The scalar multiplication uses a Montgomery ladder and 13-bit field limbs
so the convolution fits signed 32-bit RISC5 arithmetic. Use a dedicated
`Work` record per invocation. A non-NIL checkpoint is called between field
multiplications and can yield to the scheduler. Keep scalar and peer buffers
unchanged across yields. `Work` is cleared before return. The caller owns
the private scalar, shared secret, and derived keys and clears them when
finished. The exchange encoding follows RFC 8731's SSH mpint byte order.

## Packet MAC

Call `BeginMAC` with the 32-byte directional MAC key, sequence number and
unencrypted packet length. Append exactly that many ciphertext bytes with
one or more `Bytes` calls, then call `FinishMAC` with the same key. The result
is a 32-byte tag. Use `EqualTag` to check it before processing plaintext.
The transport supplies packet length validation, AES-CTR, sequence counters,
rekey handling, and disconnects on authentication failure.

The package contains the listener and crypto primitives. An SSH endpoint
still needs the transport state machine, AES-CTR, entropy, host-key and user
authentication, and session channels. The primitives have simulated RISC5
test coverage and have not undergone a side-channel audit.

## Build and footprint

Use `make ssh-crypto` to compile and `make test-ssh-crypto` to compile and
execute the vectors in ORTool0. The test exercises RFC 7748 public keys and
shared secret, rejection of zero, non-canonical public-key input, exchange
hashing, key derivation, and a packet MAC with a high sequence-number bit.
The cooperative test checks an independent OpenSSL 3 X25519 vector while
a high-priority task continues to run. The MAC vector independently matches
OpenSSL 3 HMAC-SHA-256.

With numeric-case ORP 00ffda58 and runtime checks enabled, SSHCrypto has
1,730 RISC5 instruction words (6,920 bytes). Its global mutable data is
zero bytes. Each caller supplies 880 bytes for a curve workspace and
100 bytes for a hash context. The module allocates no heap storage.
The cooperative ORTool0 test takes approximately 117 million simulated
RISC5 cycles for one scalar multiplication and scheduler activity, or about
10 seconds at a 12 MHz clock under that model. One key exchange needs two
scalar multiplications. Actual board latency was not measured.

References: RFC 7748 section 5, RFC 8731 section 3, RFC 5656 section 4, RFC 4253
section 7.2, and OpenSSH PROTOCOL section 1.5.
