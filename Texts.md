# Text streams

Import `Texts` for plain character input and output. The module is built with
the package and links into applications that import it.

`Text` is a pointer to a `TextDesc` record. `Buffer` is an alias for `Text`.
For heap-free use, declare a `TextDesc`, call `TextView(desc)`, and initialize
the resulting handle with `Open` or `OpenArray`. Copies of the handle share
the same descriptor. Keep both the descriptor and its backing storage alive
for as long as any handle, reader, or writer uses them.

| Procedure | Operation |
| --- | --- |
| `TextView(desc)` | Return a `Text` handle for a caller-owned descriptor. |
| `Open(T, f)` | Bind a `Text` to an existing `Files.File`. Keep the file open for the stream and use `Files` to register or close it. |
| `OpenArray(T, buffer, length)` | Borrow a caller-owned `ARRAY OF CHAR` with an initial character count between 0 and `LEN(buffer)`. The whole array is available for writing. |
| `Length(T)` | Get the current stream length in characters. |
| `OpenReader(R, T, pos)`, `Read(R, ch)`, `Pos(R)` | Read one character and track the zero-based position of the next read. |
| `OpenScanner(S, T, pos)`, `Scan(S)` | Read tokens using a reader with one character of lookahead. |
| `OpenWriter(W, T, pos)`, `Write(W, ch)` | Write at the current position, replacing existing characters or extending the stream. |
| `Append(T, W.buf)` | Copy the writer’s buffered text to the end of `T`, including an exported text such as `POShell.Log`. |
| `WriteString`, `WriteLn`, `WriteInt`, `WriteHex`, `WriteReal`, `WriteRealFix`, `WriteClock` | Write formatted text. `WriteLn` emits CR. `WriteHex` emits a leading space and eight hex digits. |

Positions passed to the open procedures are clamped to the current stream
length. Readers and writers have independent cursors. Keep the array alive
while its stream or any reader uses it. Keep the writer's `Text` descriptor
bound to the same backing storage for the lifetime of the writer. Array
readers and scanners take a snapshot of the length when opened. Reopen them
to see characters appended later.

`Read` reports an unsuccessful read through `R.eot` and returns `0X`.
Inspect `R.res` to distinguish ordinary EOF (`Texts.OK`) from a file
I/O error (`Texts.IOError`). The stream can contain embedded `0X` characters.
Writers report the next position in `W.pos` and preserve the first error in
`W.res` until reopened. Errors include a full array (`Texts.Full`), file I/O
failure, and an unrepresentable fixed-point format (`Texts.Range`).
`WriteString` stops at `0X` or the end of the input array. A writer extends
the stream by the characters it writes. Use `Write(W, 0X)` when a separate
consumer requires a terminated string.

To build a buffer for `Append`, open an empty text with `OpenArray` and
bind a writer to it with `OpenWriter`. `W.buf` refers to the entire backing
text. `Append` consumes the bytes it successfully writes from an array-backed
source. A complete append empties the source, and a partial append leaves the
unwritten suffix ready for retry. The next write with the same writer resumes
at the shortened end if its old position is past it. Reopen a writer with a
latched error before writing with it again. A file-backed source keeps its
contents. Appending a text to itself keeps the appended result. A direct append
updates the backing text without sending bytes through the `Out` callback.

The scanner recognizes ASCII names (leading letter, then letters, digits or
dots), quoted strings, signed decimal integers, hexadecimal integers with
uppercase `H` starting with a decimal digit, REALs with a decimal point and
an optional uppercase `E` exponent, and individual punctuation characters.
Its fields `class`, `s`, `i`, `x`, and `c` contain the token class and
its corresponding value. Names and strings have room for 31 characters plus
a terminator. `S.len` counts the terminator for strings and counts only the
characters for names. `S.line` starts at 0 and counts CR, LF, and CRLF.
`Inval` signals end of input, malformed tokens or file I/O failure. A valid
final token can set `S.eot` while reading lookahead, so handle `S.class`
before checking `S.eot`.

REAL scanning and scientific output use roughly seven significant digits.
Results below the normal REAL range round to zero. `WriteRealFix` clamps
the number of fractional digits to 0–7 and requires the scaled, rounded
magnitude to fit in a nonnegative 32-bit INTEGER.

```oberon
VAR desc: Texts.TextDesc; text: Texts.Text;
    w: Texts.Writer; s: Texts.Scanner;
    buffer: ARRAY 64 OF CHAR;

(*Inside a procedure or module body*)
text := Texts.TextView(desc);
Texts.OpenArray(text, buffer, 0);
Texts.OpenWriter(w, text, 0);
Texts.WriteString(w, "count ");
Texts.WriteInt(w, 42, 0);
Texts.OpenScanner(s, text, 0);
Texts.Scan(s); (*s.class = Texts.Name, s.s = "count"*)
Texts.Scan(s); (*s.class = Texts.Int, s.i = 42*)
```

`make test-texts` runs the stream tests on a disposable Flat SD image in ORTool0.
