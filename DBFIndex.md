# DBF indexes

Each table has at most one `base.IDX` sidecar and one attached callback.
This is a package-specific sorted index, **not a dBase NDX/CDX format**.
DBF/DBT contents stay compatible with their documented formats. No heap records
or whole-table key array are added: keys and entries use fixed local buffers.
The third FlatFiles handle uses the filesystem's existing handle allocation.

The callback type is:

```oberon
DBFIndex.KeyProc = PROCEDURE(VAR table: DBF.Table; VAR key: ARRAY OF CHAR);
```

The table's current record is loaded before the call. Calculate the key using
typed DBF readers and return it through `key`, which has 101 character slots.
Terminate it with 0X: `DBFIndex.MaxKey = 100` excludes the terminator. Empty keys are
valid. Missing termination or an oversized result returns Overflow; DBF reader
errors in the callback propagate through DBFIndex.res. Stop after a failed reader,
because a later successful reader resets the shared status.
Callbacks must be module-level, deterministic and read-only: do not change the
table, yield, perform indexed navigation, or recursively write/rebuild it.
Use the same callback whenever reopening; rebuild when the key calculation
changes. The callback itself is not serialized or identified in the file.

```oberon
IMPORT DBF, DBFIndex;

PROCEDURE NameKey(VAR table: DBF.Table; VAR key: ARRAY OF CHAR);
  VAR good: BOOLEAN;
BEGIN good := DBF.ReadString(table, 0, key)
END NameKey;

(*table must already be open*)
ASSERT(DBFIndex.CreateIndex(table, NameKey));
ASSERT(DBFIndex.SeekKey(table, "Alice"));
(*typed reads now access the matching record*)
ASSERT(DBF.Close(table));
ASSERT(DBF.Open(table, "contacts"));
ASSERT(DBFIndex.OpenIndex(table, NameKey));
```

| Procedure | Behavior |
| --- | --- |
| CreateIndex(t, callback) | Build a new sidecar from saved, nondeleted records; reject an existing sidecar/index. |
| OpenIndex(t, callback) | Attach an existing clean index; validate header, entry bounds and sorted order. Missing file returns NoIndex. |
| RebuildIndex(t, callback) | Replace or create the sidecar from saved records, including after StaleIndex. |
| CloseIndex(t) | Detach the index; keep its file. Closing an already detached index succeeds. |
| DropIndex(t) | Detach and delete the sidecar. Missing file returns NoIndex. |
| SeekKey(t, key) | Exact, case-sensitive lookup; select the lowest record number among duplicates. |
| ReadIndex(t, position) | Select a zero-based index position and load its DBF record. |
| First(t), Last(t) | Select the first/last nondeleted indexed record. |
| Next(t), Previous(t) | Move one index position forward/backward. |

Keys compare lexicographically by unsigned character byte, including case.
Duplicate keys sort by increasing zero-based DBF record number. For numeric,
date, case-insensitive or compound ordering, the callback must encode a
corresponding sortable string. Plain decimal strings use text ordering.
Seek arguments must be terminated and at most 100 characters; invalid arguments
return BadArgument. Missing keys, empty indexes and traversal boundaries return
NotFound without changing the selected record or cursor.

`indexCount` and `indexPos` are exported read-only table fields. The cursor is -1
on attach, rebuild, direct ReadRecord/Blank and WriteRecord; Next from -1 selects
the first entry. Successful indexed navigation sets indexPos; Previous from -1
returns NotFound. A direct field edit does not save or change index order.
Creation/rebuild preserve the caller's record buffer, including unsaved edits,
while indexing only saved records. CloseIndex leaves the current DBF record.

While attached, WriteRecord removes any old entry for the record and inserts
its new calculated key. Appends and recalls add entries; saved deletion removes
an entry. All DBF records remain directly accessible by ReadRecord, including
deleted ones. While detached, a DBF write marks an existing sidecar stale;
OpenIndex then returns StaleIndex until RebuildIndex. A table without a sidecar
continues to work without an index. Close also detaches the callback.

Before modifying indexed data, WriteRecord persists a dirty index header.
It flushes DBF/index contents before publishing and syncing a clean header.
After an index update failure, indexed access and further attached writes
return StaleIndex; stop and inspect/recover the table, then rebuild. An invalid
callback key is rejected before any DBF write. This protocol detects unfinished
updates; it does not provide rollback or make DBF/DBT sector writes atomic.
Rebuild replaces the old index and may leave an incomplete dirty file on failure.
External DBF modifications with unchanged record count/schema are not detected;
rebuild after changing DBF contents outside this module.

Lookup uses binary search, O(log n) entry reads. Insert/update/delete shift or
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

| Previous name | New name |
| --- | --- |
| DBF.MaxKey, DBF.Key, DBF.KeyProc | DBFIndex.MaxKey, DBFIndex.Key, DBFIndex.KeyProc |
| DBF.CreateIndex / OpenIndex / RebuildIndex | DBFIndex.CreateIndex / OpenIndex / RebuildIndex |
| DBF.CloseIndex / DropIndex | DBFIndex.CloseIndex / DropIndex |
| DBF.SeekKey / ReadIndex | DBFIndex.SeekKey / ReadIndex |
| DBF.First / Last / Next / Previous | DBFIndex.First / Last / Next / Previous |
| DBF.res after an index call | DBFIndex.res |

Check the status of the module whose operation failed. Index procedures set
`DBFIndex.res`; DBF operations set `DBF.res`. Status code values are shared.
`DBF.WriteRecord` propagates failures from automatic index maintenance to
`DBF.res`; `DBF.Close` similarly propagates index-close failures. A callback
reader error is copied from DBF into DBFIndex without requiring the callback
to return an additional result parameter. A simple failed index lookup does
not change DBF.res; an index call that reads DBF records or invokes a callback
may also update DBF.res as part of that work.

DBFTypes holds only shared static types and status constants. DBFIndex depends
on DBFTypes and the flat filesystem; DBF depends on DBFIndex and DBFTypes.
Typed procedure fields, initialized by DBF.Init, let DBFIndex load records and
invoke callbacks without importing DBF. Keep using DBF.Init once per table.
Applications should treat the shared layout's handle/buffer/bridge fields as
implementation details and use the public operations. Compile DBFTypes,
DBFIndex, then DBF (the Makefiles already use that order).

DBF calls DBFIndex.Init, SetName, PrepareWrite, FinishWrite and CloseIndex for
lifecycle/write integration. Those exported integration procedures are not
application entry points. The IDX1 on-disk format and all index ordering,
maintenance and recovery behavior are unchanged by this module split.
