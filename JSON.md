# JSON on RISC5

JSON works directly on a caller-owned `ARRAY OF CHAR`. The input ends at
the first `0X` or the end of the array. Positions and lengths are byte
offsets and counts, including for UTF-8. The module uses no heap, keeps
no token table, and supports up to 32 nested arrays or objects. It is
compiled by the package build and linked when an application imports it.

## Operations

| Operation | Behavior |
| --- | --- |
| `Validate(json)` | Checks a complete JSON document, including scalar roots. `res` is `done`, `partial` for an unfinished prefix, `illegal` for malformed input, or `maxDepth` at the 33rd container. |
| `Search(json, query, pos, len, type)` | Validates the document and returns the span and type of the selected value. A missing value or malformed query gives `notFound`. An empty query selects the root. |
| `Iterate(json, pos, pair)` | Returns the next direct child of a validated array or object. Start at the opening bracket or brace and reuse the updated `pos` on each call. The closing delimiter returns `notFound`. |
| `Extract(json, pos, len, dest)` | Copies the specified bytes and appends `0X`. A source range outside the array gives `illegal`. A short destination gives `partial`. In both cases it leaves the destination untouched. |

For example, `Search(text, "foo.bar[3].baz", pos, len, type)` selects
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

```oberon
JSON.Search(text, "items", pos, len, type);
IF (JSON.res = JSON.done) & (type = JSON.array) THEN
  JSON.Iterate(text, pos, pair);
  WHILE JSON.res = JSON.done DO
    (*Use pair.valuePos, pair.valueLen and pair.type before advancing.*)
    JSON.Iterate(text, pos, pair)
  END
END
```

Run `make test-json` to exercise validation, depth limits, navigation, and
extraction on ORTool0.
