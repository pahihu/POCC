# JSON on RISC5

JSON reads from a caller-owned `Riders.Rider`. Position and length values
are byte offsets and counts, including for UTF-8. The parser uses no heap
or token table and supports up to 32 nested arrays or objects.

## Preparing the input

| Source | Initialization |
| --- | --- |
| String or `ARRAY OF CHAR` | Declare a `StringRiders.Rider` and call `StringRiders.Open(r, text)`. The rider borrows the array up to its first `0X` or its declared end. Keep the array alive and unchanged while using it. |
| Open `FlatFiles.File` | Declare a `FlatFileRiders.Rider` and call `FlatFileRiders.Open(r, file)`. The rider starts at `file.pos` and reads to the file's recorded end through a 256-byte buffer. The rider borrows the file handle. Keep the descriptor alive and the file open, with stable contents. The caller and rider can move their cursors independently. |

`Riders.Set(r, pos)` moves the rider's cursor to an offset from zero
through `r.length`. `Riders.Read(r)` returns the next byte as an
`INTEGER` and advances the cursor. `Riders.At(r, pos)` reads by offset
and leaves the cursor in place. Both return `Riders.eof` at the end or
`Riders.error` on a read failure. `Riders.Set` clears a read failure on
an initialized rider.

For another source, extend the record and call
`Riders.Init(r, length, read)`. Supply a module-level callback with the
signature `PROCEDURE (VAR r: Riders.Rider; pos: INTEGER): INTEGER`.
Use a type guard to access the extension's fields. Return a byte from 0
through 255 or `Riders.error`. The callback receives in-range offsets
and must support reads at earlier offsets for search, iteration, and
extraction. The base module handles bounds and end of input. JSON treats
literal NUL bytes in a byte source, such as a file, as illegal input.

## Operations

| Operation | Behavior |
| --- | --- |
| `Validate(r)` | Checks a complete JSON document from `r.pos` through the end, including scalar roots. `res` is `done`, `partial` for an unfinished prefix, `illegal` for malformed input, or `maxDepth` at the 33rd container. |
| `Search(r, query, pos, len, type)` | Returns the span and type of the selected value in a document previously validated from `r.pos`. A missing value or malformed query gives `notFound`. An empty query selects the root. |
| `Iterate(r, pos, pair)` | Returns the next direct child of a validated array or object. Start at the opening bracket or brace and reuse the updated `pos` on each call. The closing delimiter returns `notFound`. |
| `Extract(r, pos, len, dest)` | Copies the specified bytes and appends `0X`. An out-of-range source span gives `illegal`. A short destination gives `partial`. In either case the destination is untouched. A read failure may leave a partially copied destination. |

Import `FlatFileRiders` where file-backed JSON is used.

All four operations leave `r.pos` in place and report a source read
failure as `JSON.ioError`. Spans are absolute offsets from the base of
the source, including when parsing begins at a nonzero cursor.

Validate once at the document start and check for `JSON.done` before
searching. Reuse that validation for subsequent searches from the same
offset while the source remains unchanged. Search scans the values
encountered during lookup. An empty query determines the root span by
trimming the document's surrounding whitespace.

For example, `Search(r, "foo.bar[3].baz", pos, len, type)` selects
`baz` from the third element of `bar`. Array indices are one-based.
Dotted path components match decoded member names, so `name` also matches
the JSON key `"na\u006de"`. Search returns the first match for duplicate
keys. Use iteration to access empty keys and keys containing path
separators (`.`, `[`, or `]`).

On successful iteration, `pos` points to the comma or closing delimiter
after the value. Object key spans exclude their surrounding quotes.
An array item has `keyPos = -1` and `keyLen = 0`. Value spans contain the
complete JSON token, including quotes for a string and delimiters for a
container. Surrounding whitespace is excluded. Both kinds of spans refer
to the original JSON bytes, so extracting a span preserves escape sequences.

With `r: StringRiders.Rider`, the previous array-based calls become:

```oberon
StringRiders.Open(r, text);
JSON.Validate(r);
IF JSON.res = JSON.done THEN
  JSON.Search(r, "items", pos, len, type);
  IF (JSON.res = JSON.done) & (type = JSON.array) THEN
    JSON.Iterate(r, pos, pair);
    WHILE JSON.res = JSON.done DO
      (*Use pair.valuePos, pair.valueLen and pair.type before advancing.*)
      JSON.Iterate(r, pos, pair)
    END
  END
END
```

Run `make test-json` to exercise validation, depth limits, navigation,
and extraction with string, file, and custom riders in ORTool0.

## Token parsing

`JSONParser` provides single-token operations over a rider and an explicit
byte offset. Initialize the status argument to `JSONParser.done` and check
the rider's `failed` flag for I/O errors. The operations advance the supplied
offset and leave `r.pos` in place. `ReadString` decodes a quoted string into a
caller-owned NUL-terminated buffer, reporting a decoded NUL, invalid
surrogate, or capacity error. `ScanNumber` validates the number and returns
the digit spans for exact decimal conversion.

`DBFImportJSON` uses these operations on its file rider as it imports
rows. `JSON` uses the same token rules for document validation and search.
