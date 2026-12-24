# FlatFiles

A small flat file system over the supplied SDCard interface. It has one
directory, case-sensitive names of 1..19 CHAR bytes, and seekable File handles.
Each file stores a byte size and the last successful write's WatchDog.Seconds
value. Creation also takes a timestamp; reading and closing do not change it.
The maximum file size is 2,147,483,647 bytes (the signed 32-bit, approximately
2 GiB limit). No directories, sparse files, rename, truncation, or journal.

## Three-module structure

| Module | Owns |
|---|---|
| FlatDrive | Volume header, Format/Mount/Sync/Unmount, cache, sector allocation/free list, raw cached access and shared status. |
| FlatDir | Names, directory pages, caller-owned File records, index lists, open/create/close/delete, seek and raw Read/Write. |
| FlatFiles | Typed Byte/Char/Boolean/Integer/Real/Set I/O over FlatDir.File. |

Dependencies are one-way: FlatFiles imports FlatDir and FlatDrive; FlatDir
imports FlatDrive; only FlatDrive imports SDCard. There are no callbacks or
cyclic imports. Volume operations and status constants/res have moved from
FlatFiles to FlatDrive. Raw file operations now belong to FlatDir; typed I/O
remains in FlatFiles. See the migration table below.

## Driver and building

The production and test SDCard drivers use VAR sector buffers. Logical
SectorSize is 1024 bytes (two 512-byte card blocks). SDCard initializes at
module load and uses SPI.Mod for register access. SDCard.Init is idempotent.
Compile in order: SPI, SDCard, FlatDrive, FlatDir, FlatFiles.
`make filesystem` builds this production stack. The default `make` target
continues to build the benchmark.

`make test` compiles copies of all three filesystem modules against
`orp/tests/SDCard.Mod`. That in-memory/synthetic driver remains confined to tests.
`make test-sdcard` builds and tests the production SDCard stack with ORTool0 `/s`.
See [orp/tests/sdcard/README.md](../orp/tests/sdcard/README.md) for coverage and results.

FlatDrive uses exactly four statically allocated 1024-byte sector buffers.
FlatDir.File is a caller-owned RECORD; FlatDir and FlatFiles do not allocate
file records or maintain lists, pools, leases or pointers to open files.
Only a volume user count is retained so Format/Unmount reject active files.
No allocator installation is needed for raw or typed file I/O. There is one
mounted volume; callers serialize filesystem and driver operations.

## Example

```oberon
IMPORT SDCard, FlatDrive, FlatDir, FlatFiles, Out;
VAR f: FlatDir.File;
    value: INTEGER;
    good: BOOLEAN;

FlatDir.Init(f);
SDCard.Init;
FlatDrive.Mount();
IF FlatDrive.res = FlatDrive.OK THEN
  FlatDir.Create(f, "example");
  IF FlatDrive.res = FlatDrive.OK THEN
    good := FlatFiles.WriteInt(f, 12345);
    IF good THEN
      FlatDir.Seek(f, 0);
      IF FlatDrive.res = FlatDrive.OK THEN
        good := FlatFiles.ReadInt(f, value);
        IF FlatFiles.res = FlatDrive.OK THEN Out.Int(value, 0) END
      END
    END;
    FlatDir.Close(f)
  END;
  FlatDrive.Unmount()
END
```

`FlatDrive.Format(totalSectors)` initializes an empty mounted volume and
overwrites any existing filesystem metadata. It takes the capacity explicitly
because SDCard supplies no capacity query. Use the actual card's logical
sector count, at least 3. The cache always contains four sectors. Do not call
Format on a card whose contents you want to retain. Formatting is explicit; a failed Mount
never formats the card.

## API

| Operation | Result/behavior |
|---|---|
| FlatDrive.res: INTEGER | Result of the most recent drive or directory operation. |
| FlatFiles.res: INTEGER | Drive status copied after the most recent typed operation. |
| FlatDrive.Format(sectors) | Initialize and mount an empty volume. |
| FlatDrive.Mount() | Load an existing volume; reject incompatible headers. |
| FlatDrive.mounted: BOOLEAN | Exported read-only mounted state. |
| FlatDrive.capacity: INTEGER | Exported read-only logical sector capacity. |
| FlatDrive.directory: INTEGER | Exported read-only directory head sector. |
| FlatDrive.Sync() | Flush allocator metadata and all dirty cached sectors. |
| FlatDrive.Unmount() | Sync and unmount; fail if handles are still open. |
| FlatDir.Init(VAR f) | Initialize a caller-owned File explicitly; required before first Create. |
| FlatDir.Create(VAR f, name) | Create an empty file and fill f; fail if the name exists or f is already open. |
| FlatDir.Open(VAR f, name) | Initialize f, then open the file at byte offset zero. |
| FlatDir.Close(VAR f) | Sync and set f.open to FALSE. |
| FlatDir.Delete(name) | Free file data and both index levels, then reuse its directory slot. |
| FlatDir.Seek(VAR f, position) | Walk the index list and set position, within 0..size inclusive. |
| FlatDir.Read(VAR f, VAR bytes, count): INTEGER | Read up to count bytes into an ARRAY OF BYTE; return bytes read. |
| FlatDir.ReadAt(VAR f, position, VAR bytes, count): INTEGER | Read from a byte offset without advancing the file cursor. |
| FlatDir.Write(VAR f, bytes, count): INTEGER | Write from an ARRAY OF BYTE; return bytes written. |

All open files are read/write. Open calls Init itself, so a fresh File record
can be passed directly to Open. It is the caller's responsibility not to call
Open on an already open record: Open does not check for or implicitly close
an existing file. Failed Open leaves an initialized, closed record, including
when the volume is not mounted or the name is absent.

Call Init explicitly before first Create. Create still rejects an already open
destination with Busy. Every raw and typed file operation takes the original
record by VAR. Do not copy an open File or reinitialize it; each successful
Open/Create must be matched by Close or Remove. Calling Close again returns
Closed without decrementing the user count.

There is no per-name open tracking or exclusive-open lock. Distinct records
can open the same name; callers must coordinate access and close all such
records before Delete/Remove. Concurrent modifications through separate
records can leave their cached size/head metadata inconsistent. Delete cannot
detect another caller's open record. The volume user count still blocks
Format/Unmount until every open record has been closed.

The exported handle fields `name`, `size`, `modified`, `pos`, and `open` report its
metadata and current byte position. Seek does not extend the file. Writes at
EOF append; writes inside the file overwrite and extend if necessary. There
are no holes. Counts must be nonnegative and no greater than LEN(bytes).

Short Read at EOF returns the available prefix and sets res to EndOfFile.
Short Write when the disk fills or the size limit is reached returns the
written prefix; size, position and timestamp reflect the bytes actually
written. A zero-length operation succeeds without changing the timestamp.
EOF ReadInt/ReadReal/ReadSet leave both the position and output value unchanged
if fewer than four bytes remain. An invalid stored Boolean consumes its byte,
reports Corrupt and leaves the output value unchanged.

### Typed I/O

`FlatFiles.FileView(VAR f: File): FilePtr` returns a pointer to the
caller-owned descriptor. Keep the descriptor alive while the pointer is in use.
`FlatFileRiders` uses this view and positional reads to share the descriptor
while maintaining an independent rider cursor.

Each FlatFiles Read procedure takes `(VAR f, VAR value)` and returns BOOLEAN. Each FlatFiles Write
procedure takes `(VAR f, value)` and returns BOOLEAN. TRUE means the entire value
was transferred. A failed typed write may have written a prefix, like Write.

| Procedures | On-disk representation |
|---|---|
| ReadByte / WriteByte | 1 byte |
| ReadChar / WriteChar | 1 CHAR byte |
| ReadBoolean / WriteBoolean | 1 byte, 0 or 1 |
| ReadInt / WriteInt | Signed 32-bit, little endian |
| ReadReal / WriteReal | 32-bit IEEE-754 bits, little endian |
| ReadSet / WriteSet | 32-bit SET bits, little endian |

RECORDs and other ARRAYs go through FlatDir.Read/Write byte buffers. They are opaque
bytes; this module does not inspect record fields or add type information.
For a native-layout record, copy its initialized storage to/from an ARRAY OF
BYTE with SYSTEM.COPY. On this RISC5 compiler COPY counts 32-bit words, so its
count is SIZE(record) DIV 4, not the byte size. Native record padding and layout
are application responsibilities. The test includes an initialized 8-byte
record round trip. Explicit field-by-field typed I/O avoids native layout
dependencies when a portable application format is needed.

### Status

`FlatDrive.res` reports the most recent drive/directory operation's status.
Inspect it before another call overwrites it. Format, Mount, Sync, Unmount,
Create, Open, Remove, Seek and Delete are commands with no return value;
check `FlatDrive.res = FlatDrive.OK` after the call. Open/Create fill a VAR File.
The predicates Valid/CheckPage and internal predicate helpers retain BOOLEAN
results, and raw Read/Write retain their byte counts.

`FlatFiles.res` copies `FlatDrive.res` when each typed Read/Write completes,
including delegated operations and errors such as an invalid BOOLEAN byte.
It is initialized from the drive status at module initialization. Direct
FlatDrive/FlatDir calls do not refresh this snapshot: inspect FlatDrive.res
for those calls. Typed Read/Write still return BOOLEAN for complete-value
transfers. Codes: OK, NotMounted, NotFound, Exists, BadName,
Busy, NoSpace, BadArgument, EndOfFile, Corrupt, Closed, TooLarge.
Names are 0X-terminated strings. Other control characters, slash and backslash
are rejected. Input string scans stop at 0X rather than the ARRAY boundary.

## Directory-layer API

FlatDir can be used independently of FlatFiles for complete raw file I/O.
FlatDirTest and FlatDirSDTest exercise it without importing FlatFiles or Storage.
File is a record with name, size, modified, head, pos and open metadata.

| FlatDir operation | Meaning |
|---|---|
| Init(VAR f) | Initialize a record explicitly before Create; called automatically by Open. |
| Create(VAR f, name) | Create an empty file in f. |
| Open(VAR f, name) | Call Init(f), then read file metadata into f. |
| Update(VAR f, size, modified, head) | Update the directory and caller record metadata. |
| Valid(VAR f): BOOLEAN | Check the mounted volume and f.open. |
| Close(VAR f) | Sync, mark f closed and decrement the volume user count. |
| Remove(VAR f) | Erase an empty entry and mark f closed. |

Remove rejects a nonzero size or index head. Use FlatDir.Delete(name) for
complete file deletion; it frees sectors and clears the directory entry.
Close flushes before marking the record closed. Remove/Delete keep their
directory/allocator updates buffered until Sync, Close or Unmount.

FlatDir.Update does not clear an existing error when it commits a short
write's metadata. Other application-level operations begin a new status.
The shared status and error constants are always read from FlatDrive.

FlatDrive's Address/Dirty, ReadBytes/WriteBytes, Word/SetWord, Allocate/Free,
Valid/CheckPage and Retain/Release procedures are implementation interfaces
for the upper layers. Cache views returned through Address are valid only
until another cache fetch. Callers validate sector numbers and buffer bounds;
Retain/Release must be balanced. Applications normally use the volume and
file APIs instead of manipulating raw allocated sectors.

## Native metadata records

FlatDrive owns the sector-sized VolumeHeader and a separate static array of
SDCard.Sector buffers; FlatDir owns DirectoryPage and DirectoryEntry. The header and directory page
are padded to exactly SDCard.SectorSize; an entry is exactly 32 bytes.
Initialization checks their sizes and requires 32-bit INTEGERs.

FlatDrive passes SDCard.Sector buffers directly to SDCard.GetSector/PutSector.
VolumeHeader is a typed view over the selected buffer. FlatDir overlays the cached storage with its
typed directory, root and leaf RECORDs and accesses named fields; it never issues physical
I/O. This keeps all caching/I/O in FlatDrive without copying or serializing
sector contents between layers. There are no additional sector buffers for directory
views. The RISC5 32-bit little-endian layout is version 3 with compact directory entries and doubly linked root pages.

FlatDir binds a DirectoryEntryPtr from
`SYSTEM.ADR(p.entries[slot])` before repeated access to an entry. This keeps
ORP's slot index check while avoiding recalculation for every name character
or metadata field. Scan loops increment slot and rebind the pointer for each
entry; they do not advance the pointer through the entries array. Update uses
the same checked expression with the File's stored slot. Single whole-entry
removal still uses direct indexed assignment.

All views are used only until the next possible cache fetch, preserving
cache-view correctness even when the next fetch evicts the current view.
Directory entries are initialized/deleted with RECORD assignment. RootPage and LeafPage provide named fields and checked arrays for all index
access. Only free-list words retain the FlatDrive word API. Application FlatDir.Read/Write still use open BYTE
buffers.

## Sector layout (version 3)

Every integer below is a 4-byte little-endian word. Sector address zero is a
null link except for the superblock itself; directory sector 1 is reserved.
The current driver has 1024-byte sectors. File data sectors have no header.

| Sector | Offsets in bytes |
|---|---|
| Superblock, sector 0 | 0: OFS1 magic (3153464FH), 4: version 3, 8: sector size, 12: capacity, 16: free-list head, 20: next unused sector, 24: directory head (1). |
| Directory page | 0: DIR2 magic (32524944H), 4: next directory page, 8 onward: 31 entries of 32 bytes; 24 trailing bytes reserved. |
| Directory entry | 0: name[20], 20: byte size, 24: modification seconds, 28: first root index page; no entry padding. Name[0]=0 marks a reusable slot. |
| Root index page | 0: IDX1 magic (31584449H), 4: next root page, 8: previous root page, 12 onward: 253 leaf-page addresses. |
| Leaf index page | 0: LAF1 magic (3146414CH), 4: next leaf page, 8 onward: 254 data-sector addresses. Leaf links continue across root boundaries. |
| Free sector | 0: next free sector. The rest is unspecified until allocation clears it. |

For data sector number n within a file, the root index is
`n DIV (253*254)`, the leaf slot is `(n DIV 254) MOD 253`, and the
data slot is `n MOD 254`. Each open File caches a root sector and its index,
and a leaf sector and its global leaf index (four INTEGERs, 16 bytes).
DataSector starts at that root and follows next/previous links to the target;
within the cached leaf it reuses the leaf sector directly. Both directions
check reciprocal root links. Init, Open and a changed head in Update reset
the cached indices. No heap allocation or persistent cache-buffer pointers
are used. Views are reacquired after every operation that may fetch a sector.

One root page covers 65,804,288 data bytes. The maximum file uses 33 root pages
and 8,257 leaf pages. Root and leaf pointers are appended as the file grows;
seeking within a file never allocates space. Newly allocated roots set their
previous link before being linked from the preceding root. Leaf links continue
across root boundaries. Delete uses typed records for both index levels.

Version 3 rejects older volumes at Mount. Recreate them, or export their files
with the previous version and import into a newly formatted volume. There is
no in-place conversion. Directory entries, leaf pages and application file
contents retain their previous layouts; root pages have changed.

The directory is an unbounded linked chain subject only to card capacity.
Empty directory pages are retained for reuse. Deleted file pages join a
linked free-sector list. Allocation pops that list or advances nextUnused;
there is no bitmap or full-card scan. Partially failed file growth may leave
empty index pages owned by the file; Delete releases these too.

## Cache, persistence and limits

The cache uses a linear hit lookup and round-robin eviction, with dirty
write-back. Housekeeping is a static four-entry array of
`RECORD sector: INTEGER; dirty: BOOLEAN; idx: INTEGER END`. Sector contents
occupy a separate `ARRAY MaxCache OF SDCard.Sector`; idx selects the buffer
owned by each metadata entry. Configure initializes idx to the entry number.
Every cache data access, typed view and SD transfer uses this indirection.
There is no SectorBuffer wrapper. On RISC5 the 4096 bytes of sector data plus
48 bytes of housekeeping occupy 4144 bytes, excluding compiler type descriptors,
with no cache heap use.
INTEGER byte writers store the low byte directly and rotate right by eight bits
for the next byte, preserving all 32 bits, including negative values.
Format(sectors) and Mount() reset all four entries. They no longer take a cache
size argument. File handle metadata remains separate from the sector cache. No
sector-sized local buffers are used by FlatFiles itself.

The exported variables `mounted`, `capacity` and `directory` replace the former
IsMounted(), Capacity() and DirectoryHead() getters. Oberon-07 importers can read
these exports directly but cannot assign them. SetResult remains a procedure
because other modules must ask FlatDrive to update its read-only exported `res`.

Writes and deletion are buffered. Sync, successful Close and Unmount flush
all dirty sectors. Dirty eviction also writes its victim. There is no journal
or guarantee for interrupted multi-sector updates. The supplied driver has no
error result, so hardware read/write failures cannot be translated into a
FlatFiles status; the implementation assumes the driver completes the I/O.
Magic values and pointer bounds catch basic invalid metadata; this is not a
filesystem repair tool.

## Tests

FlatFilesTest runs against orp/tests/SDCard.Mod. It covers:

* Invalid names and volume capacity, 19-byte names, case sensitivity,
  duplicate creation, already-open Create rejection, independent file records and
  deletion/unmount while open.
* All basic typed values, endian representation, an opaque record, short EOF
  reads, unchanged output on typed EOF, sector-boundary reads/writes,
  overwrite, append, timestamps and reopening after unmount/remount.
* Growth beyond two directory pages and reuse of a deleted entry.
* Fixed four-sector cache reuse and repeated format/remount cycles.
* FlatDriveTest separately checks the four-entry eviction boundary, dirty
  write-back, exported state and zero heap allocation across format/mount/sync.
* Disk-full partial writes, failure during either index-level allocation, and
  deletion/free-list reuse of data/index pages.
* Generated valid large-card images: append into a new root page and leaf
  chain across a 66 MB boundary, seeking through 33 root pages at the maximum
  file size, and short/rejected growth at 2,147,483,647 bytes.

The large images synthesize unchanged sectors and retain small overlays for
modified sectors. They exercise the real FlatFiles mapping code without
allocating a 2 GiB card image in the simulator's small RAM. No real SD card is
formatted or accessed by these tests. Run with the package's `make test`.

FlatFilesRecordTest independently declares sector-sized header/directory
records, reads a freshly created volume directly with SDCard.GetSector,
checks the fields, changes a name and timestamp, writes those records back
with PutSector, and verifies that FlatFiles sees the changes after remount.
The existing synthetic images still test compatibility with the byte-defined
version-3 layout.

FlatDirTest additionally uses directory and volume functionality without
importing FlatFiles: caller-owned records, active-file protection at the drive layer,
metadata updates, remount persistence, removal, and allocator/free-list reuse.

## File-layer migration

| Previous API | Current owner |
| --- | --- |
| FlatFiles.Create / Open / Close / Delete | FlatDir.Create / Open / Close / Delete |
| FlatFiles.Seek / Read / Write | FlatDir.Seek / Read / Write |
| FlatFiles.ReadByte / ReadInt / ReadReal and other typed operations | FlatFiles (unchanged) |
| FlatFiles.File / Name | Aliases for the FlatDir.File record / Name |
| FlatFiles.MaxName / MaxFileSize | Re-export FlatDir.MaxName / MaxFileSize |
| FlatDir.Entry / FileDesc | Removed; declare FlatDir.File records |
| Private duplicate Get32 / Put32 in FlatFiles | FlatDrive.Get32 / Put32 |

There are no raw-operation forwarding wrappers in FlatFiles. Import FlatDir
before FlatFiles when using both: the typed module re-exports the raw handle
types. Supplied DBF/index code, examples and tests use the current owners.
FlatDrive.Get32(data, off) decodes a signed 32-bit little-endian value;
FlatDrive.Put32(VAR data, off, value) stores its four bytes using ROR.
File records include their cursor pos and are supplied by the caller. There
are no file-pointer lists, leases, handle pools or per-file heap allocation.
FlatDir.Close retains the sync-before-close guarantee.
The file-layer refactor preserves public error codes and file-data encodings.
The compact directory change below uses a new filesystem version.

## Compact directory format (version 2)

FlatDir.Name is ARRAY 20 OF CHAR: up to 19 name characters followed by NUL.
The entry is exactly 32 bytes: 20 name bytes and three 32-bit words (size,
modified and head). A 1024-byte directory page holds 31 entries after its
8-byte header, with 24 reserved bytes at the end. The in-memory name and
file records use the same smaller Name type. DBF basenames are limited to
15 characters to leave room for the four-character suffix and terminator.

Version 2 introduced the compact directory and DIR2 page magic. Version 3
retains that directory layout and adds the previous-root link described above.
Mount rejects both version-1 and version-2 volumes. File data, leaf pages and
DBF/DBT/IDX contents retain their previous encodings.

## Record File API

Replace `f := FlatDir.Open(name)` with `FlatDir.Open(f, name)` followed by
a check of `FlatDrive.res`, and likewise for Create. Open initializes f internally; call FlatDir.Init explicitly
before first Create. The caller must close an active record before calling Open.
Replace `f # NIL` with `f.open`, and `f = NIL` with `~f.open`. All procedures
accepting File now require VAR, including FlatFiles typed helpers. FileDesc
and Entry pointer aliases no longer exist. The directory-entry layout is
unchanged; only the in-memory API and ownership model changed.

## Cached seek validation (version 3)

FlatDirIndexTest uses a generated maximum-size file to test nearby seeks at
root 30 after forced eviction, movement in both directions across roots,
return to the beginning, EOF seeks, and rejection of a broken previous link.
Nearby seeks require at most four physical sector reads; adjacent-root seeks
require at most five, independent of the root index. Existing unit tests and
the SD-card fixtures use the new 253-by-254 root boundary. Host checks decode
the new root header and verify its back link and cross-root leaf chain.

## Status command migration

The status-only commands no longer produce a redundant BOOLEAN result:

```oberon
FlatDrive.Mount();
IF FlatDrive.res = FlatDrive.OK THEN
  FlatDir.Open(f, "example");
  IF FlatDrive.res = FlatDrive.OK THEN
    FlatDir.Seek(f, 0);
    IF FlatDrive.res = FlatDrive.OK THEN
      good := FlatFiles.ReadInt(f, value);
      IF FlatFiles.res = FlatDrive.OK THEN Out.Int(value, 0) END
    END;
    FlatDir.Close(f)
  END;
  FlatDrive.Unmount()
END
```

DBF and DBFIndex callers use the command API and test drive status before
continuing. DBF and DBFIndex status operations also use commands; check their respective
exported res variables. FlatFiles typed transfer BOOLEANs remain unchanged. This API change
keeps filesystem format version 3 and requires no additional on-disk changes.
