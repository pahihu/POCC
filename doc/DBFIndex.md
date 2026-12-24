# DBF indexes

Each table has at most one `base.IDX` sidecar and one attached callback.
This is a package-specific sorted index, **not a dBase NDX/CDX format**.
DBF/DBT contents stay compatible with their documented formats. No heap records
or whole-table key array are added: keys and entries use fixed local buffers.
The index File record is embedded in the table; no heap handle is allocated.

The callback type is:

```oberon
DBFIndex.KeyProc = PROCEDURE(VAR table: DBF.Table; VAR key: ARRAY OF CHAR);
```

The table's current record is loaded before the call. Calculate the key using
typed DBF readers and return it through `key`, which has 101 character slots.
Terminate it with 0X: `DBFIndex.MaxKey = 100` excludes the terminator. Empty keys are
valid. Missing termination or an oversized result returns Overflow; DBF reader
errors in the callback propagate through DBFIndex.res. Stop after a failed reader,
check `DBF.res` after each reader, because a later reader can reset the shared status.
Callbacks must be module-level, deterministic and read-only: do not change the
table, yield, perform indexed navigation, or recursively write/rebuild it.
Use the same callback whenever reopening; rebuild when the key calculation
changes. The callback itself is not serialized or identified in the file.

```oberon
IMPORT DBF, DBFIndex;

PROCEDURE NameKey(VAR table: DBF.Table; VAR key: ARRAY OF CHAR);
BEGIN DBF.ReadString(table, 0, key)
END NameKey;

(*table must already be open*)
DBFIndex.Create(table, NameKey); ASSERT(DBFIndex.res = DBFIndex.OK);
DBFIndex.SeekKey(table, "Alice"); ASSERT(DBFIndex.res = DBFIndex.OK);
(*typed reads now access the matching record*)
DBF.Close(table); ASSERT(DBF.res = DBF.OK);
DBF.Open(table, "contacts"); ASSERT(DBF.res = DBF.OK);
DBFIndex.Open(table, NameKey); ASSERT(DBFIndex.res = DBFIndex.OK);
```

| Procedure | Behavior |
| --- | --- |
| Create(t, callback) | Build a new sidecar from saved, nondeleted records; reject an existing sidecar/index. |
| Open(t, callback) | Validate the header, entries and current DBF keys, then attach housekeeping hooks. Missing file returns NoIndex. |
| Rebuild(t, callback) | Replace or create the sidecar from saved records, including after StaleIndex. |
| Close(t) | Detach the index; keep its file. Closing an already detached index succeeds. |
| Drop(t) | Detach and delete the sidecar. Missing file returns NoIndex. |
| SeekKey(t, key) | Exact, case-sensitive lookup; select the lowest record number among duplicates. |
| Read(t, position) | Select a zero-based index position and load its DBF record. |
| First(t), Last(t) | Select the first/last nondeleted indexed record. |
| Next(t), Previous(t) | Move one index position forward/backward. |

Keys compare lexicographically by unsigned character byte, including case.
Duplicate keys sort by increasing zero-based DBF record number. For numeric,
date, case-insensitive or compound ordering, the callback must encode a
corresponding sortable string. Plain decimal strings use text ordering.
Seek arguments must be terminated and at most 100 characters; invalid arguments
return BadArgument. Missing keys, empty indexes and traversal boundaries return
NotFound without changing the selected record or cursor.

`indexCount` and `indexPos` are exported read-only table fields; use them only
while an index is attached. The cursor is -1
on attach, rebuild, direct ReadRecord/Blank and WriteRecord; Next from -1 selects
the first entry. Successful indexed navigation sets indexPos; Previous from -1
returns NotFound. A direct field edit does not save or change index order.
Open, creation and rebuild preserve the caller's record buffer, including unsaved edits,
while indexing only saved records. Close leaves the current DBF record.

While attached, WriteRecord removes any old entry for the record and inserts
its new calculated key. Appends and recalls add entries; saved deletion removes
an entry. All DBF records remain directly accessible by ReadRecord, including
deleted ones. Close removes the table's hooks, so subsequent DBF writes
perform ordinary DBF I/O without accessing the sidecar. On the next Open,
every saved nondeleted record's calculated key and record number must match an
entry; the live-record count must also match. A mismatch returns StaleIndex
until Rebuild. This detects same-count key changes, deletion/recall and
writes made by a DBF-only executable. Changes that leave all indexed keys and
membership unchanged may reuse the index. DBF.Close also removes the hooks.

Before modifying indexed data, WriteRecord persists a dirty index header.
It flushes DBF/index contents before publishing and syncing a clean header.
After an index update failure, indexed access and further attached writes
return StaleIndex; stop and inspect/recover the table, then rebuild. An invalid
callback key is rejected before any DBF write. This protocol detects unfinished
updates; it does not provide rollback or make DBF/DBT sector writes atomic.
Rebuild replaces the old index and may leave an incomplete dirty file on failure.
Open validates against saved DBF records even when record count and schema
are unchanged. Do not modify the underlying files externally while attached;
close and reopen/rebuild the index after such changes.

Open validates all entries and record keys, O(n log n) entry reads in the
worst case, using a fixed temporary record buffer. Lookup uses binary search,
O(log n) entry reads. Insert/update/delete shift or
scan entries on disk, O(n), and a full rebuild is O(n²) in the worst case. This
favors small-memory embedded tables over large update-heavy datasets. Deleted
trailing entries are ignored by the header count; rebuilding reclaims that space.
Index operations and synchronization are synchronous; serialize shared-table
access between coroutines as for the existing DBF API.

The 32-byte index header is `IDX1` at bytes 0–3; byte 4 is zero for clean and
one for dirty. Little-endian 32-bit words at offsets 8, 12, 16 and 20 contain
entry count, DBF record count, record size and DBF header size. Other bytes are
reserved zero. Each 108-byte entry has a zero-terminated key in bytes 0–100,
zero padding through 103, and a little-endian record number in bytes 104–107.
Positions and byte offsets must fit a nonnegative 32-bit INTEGER. The filesystem
and DBF size limits still apply.

## Module boundary and migration

Import DBF for table/record/field operations and DBFIndex for the index API.
The same `VAR table: DBF.Table` is passed to both modules; no separate index
object or heap allocation is required. The callback signature stays unchanged.
Use `DBFIndex.Key` and `DBFIndex.KeyProc` for index key declarations.

| Previous name | Current name |
| --- | --- |
| DBFIndex.CreateIndex | DBFIndex.Create |
| DBFIndex.OpenIndex | DBFIndex.Open |
| DBFIndex.CloseIndex | DBFIndex.Close |
| DBFIndex.RebuildIndex | DBFIndex.Rebuild |
| DBFIndex.DropIndex | DBFIndex.Drop |
| DBFIndex.ReadIndex | DBFIndex.Read |


All public index operations are commands with no BOOLEAN result. Call the
operation, then check `DBFIndex.res = DBFIndex.OK` before continuing.
Check the status of the module whose operation failed. Index procedures set
`DBFIndex.res`; DBF operations set `DBF.res`. Status code values are shared.
`DBF.WriteRecord` propagates failures from automatic index maintenance to
`DBF.res`; `DBF.Close` similarly propagates index-close failures. A callback
reader error is copied from DBF into DBFIndex without requiring the callback
to return an additional result parameter. A simple failed index lookup does
not change DBF.res; an index call that reads DBF records or invokes a callback
may also update DBF.res as part of that work.

DBF imports DBFTypes and the base filesystem/date modules; it does not import
DBFIndex. DBFIndex imports DBF, DBFTypes and the flat filesystem. Merely importing
DBFIndex in an application installs no hooks. Successful Open, Create
or Rebuild attaches callbacks to that specific table. Close, Drop
and a successful DBF.Close remove them; reopening DBF alone leaves them NIL.
Failed Open validation leaves the table unhooked and preserves its buffer.
A failed rebuild that has created a dirty index retains its hooks so attached
writes fail with StaleIndex and closing still releases its handle.

DBFTypes holds the shared fixed table layout and status constants, including
storage reserved for optional index state. DBF core never reads that index
state. It checks only generic hook fields, which DBF.Init initializes to NIL.
There are no module-global index callbacks and no new heap allocations.
Keep using DBF.Init once per table; do not copy active tables or edit their
internal handles, buffers or hook fields. Compile DBFTypes, DBF, and optionally
DBFIndex. `make filesystem` builds core DBF; `make dbf-index` additionally builds
the optional index module. The IDX1 and DBF/DBT file formats are unchanged.

## Hook interface

DBF exposes these generic extension types:

```oberon
Hook = PROCEDURE(VAR table: DBF.Table): INTEGER;
Notification = PROCEDURE(VAR table: DBF.Table);
```

`DBF.AttachHooks(t, beforeWrite, afterWrite, onClose, onSelect)` attaches one
extension to an open table, rejecting an already occupied hook set with
BadArgument. A NIL hook is allowed. `DBF.DetachHooks(t)` clears the set; the
extension owner must release its resources before detaching. AttachHooks reports its result through DBF.res and has no return value.
These operations are used internally by DBFIndex; index applications simply call Open or
Create/Rebuild.

| Hook | DBF invocation |
| --- | --- |
| beforeWrite | After record/size checks, before any DBF write; a non-OK result prevents the write. DBFIndex calculates the pending key and persists a dirty marker. |
| afterWrite | After record data, EOF and header writes succeed; DBFIndex updates the sidecar and publishes its clean header. |
| onClose | Before closing DBF/DBT handles. A non-OK result leaves them open so cleanup can be retried. DBFIndex closes its handle and detaches itself. |
| onSelect | After successful ReadRecord or Blank. DBFIndex resets its traversal cursor. |

Hooks return a result code that DBF copies into DBF.res, except onSelect,
which is a notification without a return value. Hooks must not yield or
reenter the same DBF operation. DBFIndex keeps the pending key in fixed
per-table storage between the before/after hooks. If a DBF write fails, the
after hook is skipped and the previously persisted dirty index remains stale.
`DBF.SetResult(code)` lets the key adapter reset the shared DBF status before
invoking the user callback; DBFIndex then captures any reader error directly.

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
