# dBase III Plus tables

DBF.Mod layers standard DBF/DBT file contents on FlatFiles. It supports only
C, N, L, D and M fields (DBF versions 03H and 83H), with no indexes or heap
allocations in DBF itself. Each caller owns a fixed Table record, approximately
7.6 KB on RISC5. FlatFiles retains its existing reusable file handles.

Build with `make filesystem`; run `make test` for the scheduler, filesystem,
DBF and independent-format fixture tests. `python3 tests/check_dbf.py` additionally
checks the emitted DBF/DBT bytes using the independent `dbfread` Python package
(`python3 -m pip install dbfread`). The Python package is optional and is not
needed on the target.

## Definition and indices

Declare an ARRAY OF DBF.Field, in the desired on-disk field order. Each Field
has `name: ARRAY 11 OF CHAR`, `type: CHAR`, `length: INTEGER`, and
`precision: INTEGER`. Names contain 1–10 ASCII letters, digits or underscores,
start with a letter or underscore, and are unique ignoring ASCII case. Create
copies and uppercases the definition. Non-numeric precision must be zero.

| Type | Length | Access |
| --- | --- | --- |
| C | 1–254 | ReadString / WriteString, ARRAY OF CHAR |
| N, precision = 0 | 1–20 | ReadInteger / WriteInteger, signed 32-bit INTEGER |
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
`recordSize`, `recordNo`, `deleted`) is exported directly for read-only access.
Do not copy an active Table or reinitialize it while open.

## Lifecycle and record buffer

Call `Init(t)` once before first use; Oberon module variables are not assumed
to start zeroed. `Create(t, base, definition)` creates `base.DBF` and, when
needed, `base.DBT`. `Open(t, base)` reads the schema from disk. Pass a basename
without an extension, at most 27 bytes. The flat filesystem is case-sensitive;
this API uses uppercase `.DBF` and `.DBT` suffixes. Rename externally supplied
files accordingly. Existing files are never overwritten by Create.

`ReadRecord(t, number)` selects a zero-based existing record, including deleted
records. `Blank(t)` selects a blank append buffer at `recordNo = recordCount`.
Typed writes modify that buffer; `WriteRecord(t)` saves it and appends if needed,
updates the count and last-update date, and maintains the DBF EOF byte.
`SetDeleted(t, boolean)` changes the buffer's deletion flag; save with
WriteRecord. `ClearField(t, index)` sets a field to spaces.

`Sync(t)` flushes the shared volume cache; `Close(t)` closes both handles and
flushes through FlatFiles. Neither saves an edited record buffer automatically.
ReadRecord, Blank and Close discard unsaved buffer edits. Check every BOOLEAN
result and stop on failure. Reuse the initialized Table after a successful Close.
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
  ASSERT(DBF.Create(table, "contacts", definition));
  ASSERT(DBF.Blank(table));
  ASSERT(DBF.WriteString(table, 0, "Alice"));
  noteIndex := DBF.FieldIndex(table, "note");
  ASSERT(DBF.WriteMemo(table, noteIndex, "First contact"));
  ASSERT(DBF.WriteRecord(table));
  ASSERT(DBF.Close(table));
  ASSERT(DBF.Open(table, "contacts"));
  ASSERT(DBF.ReadRecord(table, 0));
  ASSERT(DBF.ReadMemo(table, noteIndex, text));
  ASSERT(DBF.Close(table))
```

Mount/format FlatDrive before opening a table. Set DateTime's epoch and
WatchDog.Seconds to the intended current time for DBF update dates; the default
epoch remains Unix time. DBF's one-byte year stores year minus 1900 and wraps
outside 1900–2155; date field values themselves support 0001–9999.

## Value representation

C values are padded right with spaces; reads strip trailing spaces, preserving
leading spaces. String and memo outputs are NUL terminated and need a spare
character for the terminator. Inputs end at NUL or the ARRAY boundary. Oversize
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
storage is required. Multiple tables may be open, but FlatFiles leases prevent
opening the same underlying file twice. Operations do not yield voluntarily;
serialize access to any Table shared between coroutines. The exported `res`
variable follows the package's shared-status convention.

## Results and limitations

Every operation except Init and FieldIndex returns BOOLEAN and sets DBF.res.
Codes: OK, IOError, BadArgument, Closed, Corrupt, Unsupported, WrongType,
NoRecord, Empty, Overflow, BufferSmall, NotFound. Underlying I/O uses FlatDrive;
its status is available there immediately, but cleanup may change it.

This is a table reader/writer, not a transactional database. WriteRecord and
memo updates are not power-failure atomic, and an I/O error can leave partial
files. Stop and recover the volume/table after a failed write; no automatic
retry or crash recovery is promised. There is no DBF index support, locking
across machines, code-page conversion, automatic record skipping or memo
compaction. Text is stored as supplied single-byte characters. Other DBF/DBT
variants, including FoxPro FPT and dBase IV memo blocks, are unsupported.

Format reference: Borland's dBASE III PLUS Appendix C transcription,
https://blogs.embarcadero.com/dbase-dbf-file-structure/ . The DBT terminator and
block layout are also recorded in the xBase format reference included with
JavaDBF: https://github.com/albfernandez/javadbf/blob/main/doc/specs/xbase.txt .

## Toolchain checkout

The local Oberon07-tools checkout was refreshed to the commit recorded in
oberon07-tools-revision.txt. oberon07-tools-build.patch contains the host TCPNet portability change.
Socket arguments and decimal parser outputs use C.int directly, allowing the
platform's CType module to select the appropriate Oberon type. C function
results are held in native LONGINT variables. No blanket SHORT casts are used
for socket IDs or ports: those would narrow a 32-bit port into a 16-bit INTEGER
on 32-bit o2c. The only SHORT conversion is the send result when incrementing
a C.int counter; that result is bounded to SendSize (1,460 bytes), fitting even
a 16-bit INTEGER.

Apply from the tools repository root with
`git apply /path/to/pkg/oberon07-tools-build.patch` to the unmodified recorded
revision. This patch replaces the earlier argument-narrowing patch. No guest
TCPNet behavior or UART interface was changed. The 64-bit build and the three
TCPNet regression tests pass; a native 32-bit toolchain run was not performed.
