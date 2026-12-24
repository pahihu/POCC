# Base64

`Lib/Base64.Mod` encodes binary data using the standard Base64 alphabet
(A–Z, a–z, 0–9, `+`, `/`) with `=` padding. It uses caller-provided buffers.

- `Encode(data: ARRAY OF BYTE; count: INTEGER; VAR text: ARRAY OF CHAR): INTEGER`
  reads the first `count` bytes and writes a `0X`-terminated string.
  Reserve `4 * ((count + 2) DIV 3) + 1` characters, including the terminator.
  The return value excludes the terminator.
- `Decode(text: ARRAY OF CHAR; VAR data: ARRAY OF BYTE): INTEGER` reads
  through the first `0X` and returns the number of bytes written. It requires
  complete groups of four characters, canonical padding and zero pad bits.
  Whitespace and the URL-safe alphabet are rejected. An empty string decodes
  to zero bytes.

Both procedures return `Base64.Invalid` (−1) for invalid input or
`Base64.NoSpace` (−2) when the destination is too small. Encode leaves
its destination untouched on error. Decode checks capacity before writing
and may leave a decoded prefix if it encounters malformed text during
decoding. Use the destination only after a nonnegative result.

Run `make test-base64` for RISC5. Set `BASE64_TARGET=host` or
`BASE64_TARGET=cortexm` to run the same vectors on those targets.
