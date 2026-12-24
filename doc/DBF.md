# dBase III Plus tables

DBF.Mod layers standard DBF/DBT file contents on FlatDir/FlatFiles. It supports only
C, N, L, D and M fields (DBF versions 03H and 83H), with an optional DBFIndex extension and no heap
allocations in DBF itself. Each caller owns a fixed Table record, approximately
7.6 KB on RISC5. Table embeds its FlatDir.File records; no file-handle heap allocation is needed.

Build with `make filesystem`; run `make test` for the scheduler, filesystem,
DBF and independent-format fixture tests. `python3 orp/tests/check_dbf.py` additionally
checks the emitted DBF/DBT bytes using the independent `dbfread` Python package
(`python3 -m pip install dbfread`). The Python package is optional and is not
needed on the target.

## Definition and indices

Declare an ARRAY OF DBF.Field, in the desired on-disk field order. Each Field
has `name: ARRAY 11 OF CHAR`, `type: CHAR`, `length: INTEGER`, and
`precision: INTEGER`. Names contain 1–10 ASCII letters, digits or underscores,
start with a letter or underscore, and are unique ignoring ASCII case. Create
copies and uppercases the definition. Non-numeric precision must be zero.
Entries in an open table's `fields` array are 16-byte `DBF.FieldDesc` records.
Their lengths and precisions are stored as `BYTE` after validation.

| Type | Length | Access |
| --- | --- | --- |
| C | 1–254 | ReadString / WriteString, ARRAY OF CHAR |
| N, precision = 0 | 1–20 | ReadInteger for signed 32-bit values, WriteInteger for native INTEGER values that fit the field |
| N, precision > 0 | 3–20 | ReadReal / WriteReal, RISC5 REAL |
| L | 1 | ReadBoolean / WriteBoolean, BOOLEAN |
| D | 8 | ReadDate / WriteDate, DateTime.Date |
| M | 10 | ReadMemo / WriteMemo, ARRAY OF CHAR |

Fractional N precision is 1–15 and must leave at least two characters for a
whole digit and decimal point. A negative value additionally needs sign space.
The module supports up to 128 fields and 4,000 bytes per record, including the
deletion flag. These are deliberate static buffer limits; larger tables are
rejected. RISC5 REAL is single precision: specifying more decimal places does
not increase its approximately 6–7 significant decimal digits of accuracy.
Integer fields preserve the full signed 32-bit range when their width permits.

All field indices are **zero-based**. `FieldIndex(t, name)` scans linearly,
ignoring ASCII case, and returns -1 with `res = NotFound` if absent. Definition
order is preserved. Table metadata (`fields`, `fieldCount`, `recordCount`,
`recordSize`, `recordNo`, `flags`) is exported directly for read-only access.
Test the current record with `DBF.LoadedBit IN t.flags` and
`DBF.DeletedBit IN t.flags`. `DBF.IndexValidBit IN t.flags` tests whether
the attached index is valid. Use `SetDeleted` to change the deletion flag.
Do not copy an active Table or reinitialize it while open.

## Lifecycle and record buffer

Call `Init(t)` once before first use; Oberon module variables are not assumed
to start zeroed. `Create(t, base, definition)` creates `base.DBF` and, when
needed, `base.DBT`. `Open(t, base)` reads the schema from disk. Pass a basename
without an extension, at most 15 bytes. The flat filesystem is case-sensitive;
this API uses uppercase `.DBF` and `.DBT` suffixes. Rename externally supplied
files accordingly. Existing files are never overwritten by Create.

`ReadRecord(t, number)` selects a zero-based existing record, including deleted
records. `Blank(t)` selects a blank append buffer at `recordNo = recordCount`.
Typed writes modify that buffer; `WriteRecord(t)` saves it and appends if needed,
updates the count and last-update date, and maintains the DBF EOF byte.
`SetDeleted(t, boolean)` changes the buffer's deletion flag; save with
WriteRecord. `ClearField(t, index)` sets a field to spaces.

`Sync(t)` flushes the shared volume cache; `Close(t)` closes all table/index handles and
flushes through FlatDir. Neither saves an edited record buffer automatically.
ReadRecord, Blank and Close discard unsaved buffer edits. Check DBF.res after each operation and stop when it is not DBF.OK. Reuse the initialized Table after a successful Close.
Open and Create reject already-open handles. Failed Open releases handles;
failed Create attempts to remove only files created by that call.

```oberon
IMPORT DateTime, DBF;
VAR table: DBF.Table;
    definition: ARRAY 2 OF DBF.Field;
    noteIndex: INTEGER;
    text: ARRAY 1024 OF CHAR;
BEGIN
  DBF.Init(table);
  definition[0].name := "NAME"; definition[0].type := "C";
  definition[0].length := 40; definition[0].precision := 0;
  definition[1].name := "NOTE"; definition[1].type := "M";
  definition[1].length := 10; definition[1].precision := 0;
  DBF.Create(table, "contacts", definition); ASSERT(DBF.res = DBF.OK);
  DBF.Blank(table); ASSERT(DBF.res = DBF.OK);
  DBF.WriteString(table, 0, "Alice"); ASSERT(DBF.res = DBF.OK);
  noteIndex := DBF.FieldIndex(table, "note");
  DBF.WriteMemo(table, noteIndex, "First contact"); ASSERT(DBF.res = DBF.OK);
  DBF.WriteRecord(table); ASSERT(DBF.res = DBF.OK);
  DBF.Close(table); ASSERT(DBF.res = DBF.OK);
  DBF.Open(table, "contacts"); ASSERT(DBF.res = DBF.OK);
  DBF.ReadRecord(table, 0); ASSERT(DBF.res = DBF.OK);
  DBF.ReadMemo(table, noteIndex, text); ASSERT(DBF.res = DBF.OK);
  DBF.Close(table); ASSERT(DBF.res = DBF.OK)
```

Mount/format FlatDrive before opening a table. Set DateTime's epoch and
WatchDog.Seconds to the intended current time for DBF update dates; the default
epoch remains Unix time. DBF's one-byte year stores year minus 1900 and wraps
outside 1900–2155; date field values themselves support 0001–9999.

## CSV export

Build the optional exporter with `make dbf-export-csv`. Pass an open
DBF table and an empty, open `FlatFiles.File` at position zero.

```oberon
PROCEDURE Export*(VAR csv: FlatFiles.File; VAR t: DBF.Table);
```

For example, initialize the output handle with `FlatDir.Init(csv)`,
create it with `FlatDir.Create(csv, "export.csv")`, and check
`FlatDrive.res` before calling `DBFExportCSV.Export(csv, t)`.
Check `DBFExportCSV.res` for `DBFExportCSV.OK`. Close the output with
`FlatDir.Close(csv)` and check `FlatDrive.res` again.

The first row contains the field names in definition order. Each stored
record, including a deleted record, contributes one CSV row in physical
record order. Rows end with CRLF. Fields containing commas, double quotes,
CR or LF are enclosed in double quotes, with any embedded double quote
written twice. Multiline fields retain their line breaks.

Character fields keep leading spaces and drop trailing DBF padding.
Numeric fields use their stored decimal text, including trailing zeroes.
Dates use YYYYMMDD, logical values use T or F, and blank values give
empty fields. Memo text is streamed through bounded buffers.

Export reads stored records through `DBF.ReadRecord`. Save any pending
edits first. Both handles stay open, and a nonempty table is left on the
last record after a successful export. On failure, the result contains the
DBF read status or an exporter error such as `IOError`. The output may
contain a partial export. Use a fresh empty file when retrying.

## CSV import

Build with `make dbf-import-csv`.

```oberon
PROCEDURE Import*(VAR t: DBF.Table; VAR csv: FlatFiles.File);
```

Open the existing destination table and the CSV source. Set the source
position to the start of the CSV header, then call
`DBFImportCSV.Import(t, csv)`. Both handles stay open. A successful import
leaves the CSV position at end of file. The importer uses a
`FlatFileRiders.Rider` for buffered reads and updates the caller's cursor
to the parser's position, including on error. If the final seek fails,
the caller's cursor stays at the initial position.

The header must name every destination field exactly once. Matching is
case-insensitive and the header controls column order. An optional UTF-8
BOM is accepted before the header. The importer accepts CRLF, LF and CR
record endings, quoted commas and line breaks, doubled quotes, and a final
record without a line ending. Empty cells produce blank DBF values. Numeric,
date and logical values use the same text formats as CSV export.

The call appends stored rows as active records. Save any pending edits in
the table buffer before importing. The importer stops at the first error.
Earlier records remain appended. It checks a complete row before writing
its memo blocks, then saves it through `DBF.WriteRecord`.

Check `DBFImportCSV.res` for `DBFImportCSV.OK`. A header mismatch gives
`BadArgument`, malformed CSV gives `Corrupt`, and a field exceeding
`MaxField` bytes gives `BufferSmall`. The fixed field buffer holds up to
4,095 decoded bytes, including for memos. Values must also fit their
destination field. The module uses one shared buffer and returns `Busy`
for a concurrent import. Use `DBF.Sync` or close the table after import
to flush storage.

## JSON export

Build the optional exporter with `make dbf-export-json`. Open the DBF
table, then create an empty output file with `FlatDir.Create` and check
`FlatDrive.res` before exporting.

```oberon
PROCEDURE Export*(VAR json: FlatFiles.File; VAR t: DBF.Table);
```

`DBFExportJSON.Export(json, t)` writes a UTF-8 JSON array. Each stored
record, including a deleted record, becomes one object with field names
as keys in definition order. An empty table produces an empty array.

| DBF field | JSON representation |
| --- | --- |
| C, M | String. Empty values produce the empty string. Memo text streams through fixed-size buffers. |
| N | Number. Formatting preserves stored decimal digits without converting through REAL. Blank values become null. |
| L | Boolean. Blank or unknown values become null. |
| D | YYYY-MM-DD string. Blank values become null. |

String escaping covers quotes, backslashes and control bytes. Valid UTF-8
passes through. Bytes outside valid UTF-8 sequences use U+00xx escapes.
The exporter uses no DBF code-page conversion table.

Check `DBFExportJSON.res` for `DBFExportJSON.OK`. The same file and record
lifecycle as CSV export applies. Both handles stay open, the destination
must be empty and positioned at zero, and a successful export leaves a
nonempty table on its last stored record. Save pending edits first.
A failed export may leave a partial file. Close the output with
`FlatDir.Close` and check `FlatDrive.res`.

## JSON import

Build with `make dbf-import-json`.

```oberon
PROCEDURE Import*(VAR t: DBF.Table; VAR json: FlatFiles.File);
```

Open the destination table and source JSON file. Starting at the source's
current position, the importer reads one UTF-8 JSON array through EOF.
It appends each object as an active DBF record. Each object must name
every destination field exactly once. Names are case-insensitive and can
appear in any order. Both handles stay open.

| DBF field | Accepted JSON value |
| --- | --- |
| C, M | String or null. Quotes, backslashes, control escapes, and Unicode escapes are decoded. Embedded NUL cannot be represented by the DBF text API. |
| N | Number or null. Decimal and exponent notation are converted exactly to the destination width and precision. An unrepresentable number returns `DBF.Overflow`. |
| L | Boolean or null. |
| D | A valid YYYY-MM-DD string or null. |

Null produces a blank field. A fixed buffer holds up to 4,095 decoded
bytes per string and up to 4,095 mantissa digits per number. DBF field
widths also apply. A concurrent import returns `Busy`.

Check `DBFImportJSON.res` after the call. Success leaves the source at EOF.
The importer stops at the first error and rewinds unread buffered bytes
to the parsing position, provided the seek succeeds. Earlier records
remain appended. It validates each object before writing its memo blocks.
Save pending destination edits before importing, then use `DBF.Sync`
or close the table to flush storage.

## Value representation

C values are padded right with spaces; reads strip trailing spaces, preserving
leading spaces. String and memo outputs are NUL terminated and need a spare
character for the terminator. String inputs are 0X-terminated and end at that terminator. Oversize
C writes fail without truncation or alteration of the buffer.

N values are right-aligned decimal text. INTEGER reads accept an optional sign
and reject fractions and overflow. REAL uses a decimal point, never a locale
separator or exponent; writes round to the declared precision, half away from
zero subject to REAL precision. Width overflow fails without filling a field
with asterisks. Readers reject malformed numeric text.

L writes use T/F; reads also accept Y/N and lowercase variants. Blank or `?`
is unknown and returns Empty without assigning a BOOLEAN.

DateTime.Date has exported INTEGER fields `year`, `month`, `day`. The new
`DateTime.ValidDate`, `ParseDate` and `FormatDate` helpers validate Gregorian
calendar dates, including century leap rules. DBF stores exactly YYYYMMDD.
Blank D/N fields return Empty rather than inventing a date or numeric zero.
Use ClearField to represent an empty value. Typed scalar read outputs remain
unchanged on failure. A failed memo read can leave a NUL-terminated prefix.

M values contain a space-padded, right-aligned ten-character decimal block
pointer. Empty values use blanks; reading pointer zero also yields empty text.
DBT uses 512-byte blocks, a little-endian next-free-block header, version byte
03H at offset 16, and contiguous text terminated by **two 1AH bytes**, including
when the pair crosses a block boundary. The final block is zero padded.
Memo reads reject invalid pointers and missing terminators. BufferSmall is an
error, not silent truncation. Payloads containing 1AH 1AH or ending in 1AH are
rejected because they conflict with the format's terminator.

Updates always append fresh memo blocks and replace the pointer in the record
buffer only after writing the memo and allocation header. Old blocks are not
reclaimed. Writing a memo, then discarding its record buffer, leaves unused
blocks; there is no PACK operation. Sync or Close after WriteRecord when durable
storage is required. Multiple tables may be open; callers coordinate access
and avoid simultaneous modification of the same underlying file. FlatDir no
longer tracks per-name exclusive opens. Operations do not yield voluntarily;
serialize access to any Table shared between coroutines. The exported `res`
variable follows the package's shared-status convention.

## Persistent index

Index creation, lookup, traversal, rebuild and removal are provided by
[DBFIndex.Mod](../Lib/DBFIndex.Mod). See [DBFIndex.md](DBFIndex.md) for its API,
callback, on-disk format and migration table. DBF has no import of DBFIndex.
DBFIndex.Open/Create/Rebuild attach per-table hooks that make record
writes and table close maintain/close the index automatically. A table without
hooks performs ordinary DBF operations without index I/O. DBFIndex is not
linked into DBF-only programs.

## Results and limitations

DBF table/record/field operations are commands with no BOOLEAN result.
Call the operation, then check `DBF.res = DBF.OK` before continuing.
`ReadBoolean` writes the stored logical value to its VAR output; it does not
return a success BOOLEAN. `FieldIndex` retains its INTEGER result.
Init, SetResult and DetachHooks remain commands. Status codes and error
propagation are unchanged.
Index operations set DBFIndex.res; DBF.WriteRecord propagates automatic index
maintenance failures through DBF.res.
Codes: OK, IOError, BadArgument, Closed, Corrupt, Unsupported, WrongType,
NoRecord, Empty, Overflow, BufferSmall, NotFound, StaleIndex, NoIndex. Underlying I/O uses FlatDrive;
its status is available there immediately, but cleanup may change it.

This is a table reader/writer, not a transactional database. WriteRecord and
memo updates are not power-failure atomic, and an I/O error can leave partial
files. Stop and recover the volume/table after a failed write; no automatic
retry or crash recovery is promised. There is no locking
across machines, code-page conversion, automatic record skipping or memo
compaction. Text is stored as supplied single-byte characters. Other DBF/DBT
variants, including FoxPro FPT and dBase IV memo blocks, are unsupported.

Format reference: Borland's dBASE III PLUS Appendix C transcription,
https://blogs.embarcadero.com/dbase-dbf-file-structure/ . The DBT terminator and
block layout are also recorded in the xBase format reference included with
JavaDBF: https://github.com/albfernandez/javadbf/blob/main/doc/specs/xbase.txt .

## Toolchain checkout

The checkout was refreshed from https://github.com/pahihu/Oberon07-tools to
84094a353a7f1705fa1686d99d8cfe67f84b6e03 (also recorded in
oberon07-tools-revision.txt). ORP/ORL were rebuilt with `make numcase`. The ORTool0 source is unchanged
from the preceding checkout. No local source patches were needed. The upstream
TCPNet now uses System.INT32 counters and the matching LONGINT increment.
The obsolete oberon07-tools-build.patch has been removed. Testing used Linux
x86-64; no native 32-bit, macOS or Windows execution was performed.

## Status-command API migration

Replace success-BOOLEAN expressions with a call followed by a check of the
owning module's res. For example:

```oberon
DBF.ReadRecord(table, 0);
IF DBF.res = DBF.OK THEN
  DBFIndex.SeekKey(table, "Alice");
  IF DBFIndex.res = DBFIndex.OK THEN
    DBF.ReadString(table, 0, text)
  END
END
```

Check status immediately; another operation may overwrite it. In particular,
a failed index lookup need not change DBF.res, so inspect DBFIndex.res for
index calls. FieldIndex still returns an INTEGER; extension hooks still
return INTEGER status codes and KeyProc still fills its VAR key output.
The filesystem, DBF/DBT and IDX formats are unchanged.

## Shared array filling

`DBF.Fill(VAR data: ARRAY OF BYTE; value: BYTE)` fills the complete array,
using LEN(data) internally. DBFIndex uses it for header/entry zeroing and key
initialization. This memory utility leaves DBF.res unchanged and returns no
value. It allocates no storage.

DBF's private FillRange shares the fill loop while supporting start/count
ranges for descriptor headers, active record bytes, individual fields and
field-name suffixes. Fixed CHAR arrays use equal-size BYTE views checked by
SYSTEM.SIZE assertions. These views reference the original array without a
copy. Conversion loops and mixed memo payload/terminator encoding are retained.
