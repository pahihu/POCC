# FlatFiles

A small flat file system over the supplied SDDrive interface. It has one
directory, case-sensitive names of 1..19 CHAR bytes, and seekable File handles.
Each file stores a byte size and the last successful write's WatchDog.Seconds
value. Creation also takes a timestamp; reading and closing do not change it.
The maximum file size is 2,147,483,647 bytes (the signed 32-bit, approximately
2 GiB limit). No directories, sparse files, rename, truncation, or journal.

## Three-module structure

| Module | Owns |
|---|---|
| FlatDrive | Volume header, Format/Mount/Sync/Unmount, cache, sector allocation/free list, raw cached access and shared status. |
| FlatDir | Names, directory pages, one reusable file/entry handle, index lists, open/create/close/delete, seek and raw Read/Write. |
| FlatFiles | Typed Byte/Char/Boolean/Integer/Real/Set I/O over FlatDir.File. |

Dependencies are one-way: FlatFiles imports FlatDir and FlatDrive; FlatDir
imports FlatDrive; only FlatDrive imports SDDrive. There are no callbacks or
cyclic imports. Volume operations and status constants/res have moved from
FlatFiles to FlatDrive. Raw file operations now belong to FlatDir; typed I/O
remains in FlatFiles. See the migration table below.

## Driver and building

The supplied SDDrive.def is included unchanged. Its logical SectorSize is
1024 bytes (two 512-byte blocks). Only FlatDrive calls GetSector/PutSector.
GetSector is assumed to fill the supplied sector buffer despite the absence
of VAR in that declaration; the test driver matches these exact signatures.

The package includes `SPI.Mod` and `SDCard.Mod` (with ROR byte packing),
plus a small `SDDrive.Mod` adapter. The adapter preserves the filesystem's
existing sector API and forwards directly to `SDCard.GetSector/PutSector`.
Call `SDDrive.Init` (or `SDCard.Init()`) before formatting or mounting.
Compile in order: SPI, SDCard, SDDrive, FlatDrive, FlatDir, FlatFiles.
`make filesystem` builds this production stack. The default `make` target
continues to build the benchmark.

`make test` compiles copies of all three filesystem modules against
`tests/SDDrive.Mod`. That in-memory/synthetic driver remains confined to tests.
`make test-sdcard` builds and tests the real SPI/SDCard stack with ORTool0 `/s`.
See [tests/sdcard/README.md](tests/sdcard/README.md) for coverage and results.

FlatDrive uses exactly four statically allocated 1024-byte sector buffers and
does not allocate heap records. FlatDir uses NEW only when its reusable handle
pool is empty. A file and its directory lease are the same record; there is no
second FlatFiles handle allocation. FlatFiles allocates no handles. In this standalone runtime, import Storage to install
the allocator for those handles, as COberon already does. There is one
mounted volume; callers must serialize file-system operations, including any
driver I/O. The module contains no scheduler dependency or internal locks.

## Example

```oberon
IMPORT Storage, SDDrive, FlatDrive, FlatDir, FlatFiles, Out;
VAR f: FlatDir.File;
    value: INTEGER;
    good: BOOLEAN;

(*Initialize the card, then mount with four cached sectors.*)
SDDrive.Init;
good := FlatDrive.Mount();
IF good THEN
  f := FlatDir.Create("example");
  IF f # NIL THEN
    good := FlatFiles.WriteInt(f, 12345);
    good := FlatDir.Seek(f, 0);
    good := FlatFiles.ReadInt(f, value);
    IF good THEN Out.Int(value, 0) END;
    FlatDir.Close(f)
  END;
  good := FlatDrive.Unmount()
END
```

`FlatDrive.Format(totalSectors)` initializes an empty mounted volume and
overwrites any existing filesystem metadata. It takes the capacity explicitly
because SDDrive supplies no capacity query. Use the actual card's logical
sector count, at least 3. The cache always contains four sectors. Do not call
Format on a card whose contents you want to retain. Formatting is explicit; a failed Mount
never formats the card.

## API

| Operation | Result/behavior |
|---|---|
| FlatDrive.Format(sectors): BOOLEAN | Initialize and mount an empty volume. |
| FlatDrive.Mount(): BOOLEAN | Load an existing volume; reject incompatible headers. |
| FlatDrive.mounted: BOOLEAN | Exported read-only mounted state. |
| FlatDrive.capacity: INTEGER | Exported read-only logical sector capacity. |
| FlatDrive.directory: INTEGER | Exported read-only directory head sector. |
| FlatDrive.Sync(): BOOLEAN | Flush allocator metadata and all dirty cached sectors. |
| FlatDrive.Unmount(): BOOLEAN | Sync and unmount; fail if handles are still open. |
| FlatDir.Create(name): File | Create and open an empty file; fail if name already exists. |
| FlatDir.Open(name): File | Open an existing file at byte offset zero. |
| FlatDir.Close(VAR f) | Sync, release the handle, and set f to NIL. |
| FlatDir.Delete(name): BOOLEAN | Free file data and both index levels, then reuse its directory slot. |
| FlatDir.Seek(f, position): BOOLEAN | Walk the index list and set position, within 0..size inclusive. |
| FlatDir.Read(f, VAR bytes, count): INTEGER | Read up to count bytes into an ARRAY OF BYTE; return bytes read. |
| FlatDir.Write(f, bytes, count): INTEGER | Write from an ARRAY OF BYTE; return bytes written. |

All open handles are read/write. A file can have only one open handle, and
cannot be deleted while open. Close invalidates the handle and all aliases;
do not retain or use aliases after closing. Handle objects are pooled for
reuse, bounded by the greatest simultaneous open-handle count so far.
Directory entry count does not impose a corresponding RAM allocation.

The exported handle fields `name`, `size`, `modified`, and `pos` report its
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

Each FlatFiles Read procedure takes `(f, VAR value)` and returns BOOLEAN. Each FlatFiles Write
procedure takes `(f, value)` and returns BOOLEAN. TRUE means the entire value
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

`FlatDrive.res` reports the most recent operation's status. Inspect it before
another call overwrites it. Pointer-returning calls return NIL on failure;
BOOLEAN calls return FALSE. Codes: OK, NotMounted, NotFound, Exists, BadName,
Busy, NoSpace, BadArgument, EndOfFile, Corrupt, Closed, TooLarge.
A NUL terminates a name. Other control characters, slash and backslash are
rejected; a 19-byte array without a terminator is also accepted.

## Directory-layer API

FlatDir can be used independently of FlatFiles for complete raw file I/O;
FlatDirTest and FlatDirSDTest exercise this without importing FlatFiles.
File and Entry are aliases for one exclusive, pooled handle. It contains name,
size, modified, head and pos metadata and counts as a volume user, preventing
Format/Unmount while active.

| FlatDir operation | Meaning |
|---|---|
| FlatDir.Create(name): Entry | Create an empty entry and acquire its lease. |
| FlatDir.Open(name): Entry | Look up a name and acquire its lease; fail if already leased. |
| Update(entry, size, modified, head) | Update the record and lease metadata. |
| Valid(entry): BOOLEAN | Check active lease and mounted volume. |
| FlatDir.Close(VAR entry) | Sync the volume, release the handle and set it to NIL. |
| Remove(VAR entry): BOOLEAN | Erase an empty entry and release it. |

Remove rejects entries that still own a nonzero size or index head. Use
FlatDir.Delete for complete file deletion; it frees file sectors, clears
metadata and removes the entry. Close/Remove invalidate all aliases.
FlatDir.Close flushes before releasing its handle; Remove/Delete retain their
buffered directory/allocator updates until Sync, Close or Unmount.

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
SDDrive.Sector buffers; FlatDir owns DirectoryPage and DirectoryEntry. The header and directory page
are padded to exactly SDDrive.SectorSize; an entry is exactly 32 bytes.
Initialization checks their sizes and requires 32-bit INTEGERs.

FlatDrive passes SDDrive.Sector buffers directly to SDDrive.GetSector/PutSector.
VolumeHeader is a typed view over the selected buffer. FlatDir overlays the cached storage with its
typed directory RECORD and accesses named fields; it never issues physical
I/O. This keeps all caching/I/O in FlatDrive without copying or serializing
sector contents between layers. There are no additional sector buffers for directory
views. The RISC5 32-bit little-endian layout remains version 2 with compact directory entries.

All views are used only until the next possible cache fetch, preserving
cache-view correctness even when the next fetch evicts the current view.
Directory entries are initialized/deleted with RECORD assignment. Index/free-list words and typed application I/O
retain their existing encodings. Application FlatDir.Read/Write still use open BYTE
buffers.

## Sector layout (version 2)

Every integer below is a 4-byte little-endian word. Sector address zero is a
null link except for the superblock itself; directory sector 1 is reserved.
The current driver has 1024-byte sectors. File data sectors have no header.

| Sector | Offsets in bytes |
|---|---|
| Superblock, sector 0 | 0: OFS1 magic (3153464FH), 4: version 2, 8: sector size, 12: capacity, 16: free-list head, 20: next unused sector, 24: directory head (1). |
| Directory page | 0: DIR2 magic (32524944H), 4: next directory page, 8 onward: 31 entries of 32 bytes; 24 trailing bytes reserved. |
| Directory entry | 0: name[20], 20: byte size, 24: modification seconds, 28: first root index page; no entry padding. Name[0]=0 marks a reusable slot. |
| Root index page | 0: IDX1 magic (31584449H), 4: next root page, 8 onward: 254 leaf-page addresses. |
| Leaf index page | 0: LAF1 magic (3146414CH), 4: next leaf page, 8 onward: 254 data-sector addresses. Leaf links continue across root boundaries. |
| Free sector | 0: next free sector. The rest is unspecified until allocation clears it. |

For data sector number n within a file, walk `n DIV (254*254)` root links,
select leaf pointer `(n DIV 254) MOD 254`, then data pointer `n MOD 254`.
Seek uses this walk; no full in-memory FAT or per-file sector map is kept.
One root page covers 66,064,384 data bytes. The maximum file uses 33 root pages
and 8,257 leaf pages. Root and leaf pointers are appended as the file grows;
seeking within a file never allocates space.

The directory is an unbounded linked chain subject only to card capacity.
Empty directory pages are retained for reuse. Deleted file pages join a
linked free-sector list. Allocation pops that list or advances nextUnused;
there is no bitmap or full-card scan. Partially failed file growth may leave
empty index pages owned by the file; Delete releases these too.

## Cache, persistence and limits

The cache uses a linear hit lookup and round-robin eviction, with dirty
write-back. Housekeeping is a static four-entry array of
`RECORD sector: INTEGER; dirty: BOOLEAN; idx: INTEGER END`. Sector contents
occupy a separate `ARRAY MaxCache OF SDDrive.Sector`; idx selects the buffer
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

FlatFilesTest runs against tests/SDDrive.Mod. It covers:

* Invalid names and volume capacity, 19-byte names, case sensitivity,
  duplicate creation, exclusive opens, independent simultaneous handles and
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
records, reads a freshly created volume directly with SDDrive.GetSector,
checks the fields, changes a name and timestamp, writes those records back
with PutSector, and verifies that FlatFiles sees the changes after remount.
The existing synthetic images still test compatibility with the byte-defined
version-2 layout.

FlatDirTest additionally uses directory and volume functionality without
importing FlatFiles: entry leases, busy protection at the drive layer,
metadata updates, remount persistence, removal, and allocator/free-list reuse.

## File-layer migration

| Previous API | Current owner |
| --- | --- |
| FlatFiles.Create / Open / Close / Delete | FlatDir.Create / Open / Close / Delete |
| FlatFiles.Seek / Read / Write | FlatDir.Seek / Read / Write |
| FlatFiles.ReadByte / ReadInt / ReadReal and other typed operations | FlatFiles (unchanged) |
| FlatFiles.File / FileDesc / Name | Type aliases for FlatDir.File / FileDesc / Name |
| Private duplicate Get32 / Put32 in FlatFiles | FlatDrive.Get32 / Put32 |

There are no raw-operation forwarding wrappers in FlatFiles. Import FlatDir
before FlatFiles when using both: the typed module re-exports the raw handle
types. Supplied DBF/index code, examples and tests use the current owners.
FlatDrive.Get32(data, off) decodes a signed 32-bit little-endian value;
FlatDrive.Put32(VAR data, off, value) stores its four bytes using ROR.
File handles and directory leases share one pool, including the cursor pos,
so metadata is no longer mirrored in a second descriptor. FlatDir.Close now
provides the same sync-before-release guarantee as the former FlatFiles.Close.
The file-layer refactor preserves public error codes and file-data encodings.
The compact directory change below uses a new filesystem version.

## Compact directory format (version 2)

FlatDir.Name is ARRAY 20 OF CHAR: up to 19 name characters followed by NUL.
The entry is exactly 32 bytes: 20 name bytes and three 32-bit words (size,
modified and head). A 1024-byte directory page holds 31 entries after its
8-byte header, with 24 reserved bytes at the end. The in-memory name and
pooled handles use the same smaller Name type. DBF basenames are limited to
15 characters to leave room for the four-character suffix and terminator.

The superblock version is now 2 and directory-page magic is DIR2. Mount
rejects version-1 volumes before interpreting their 64-byte entries. Existing
volumes must be recreated or migrated with the previous version; there is no
in-place conversion. File data, root/leaf index pages and DBF/DBT/IDX contents
retain their previous encodings.
