# Latest runtime update — v47, 2026-11-17

Out.md documents callback-based output, RS232 scheduler fixes, COut removal,
and current validation. All DBF/filesystem, scheduler, SD-card and networking
suites were rerun successfully. DBF/DBFIndex production sources remain at v46.

# Latest: code-size reduction — 2026-11-17

See DBF-size.md for the same-toolchain baseline, exact instruction and loaded
size reductions, changes, and current validation results. This revision uses
upstream Oberon07-tools 00ffda58db63fd5fd70a0c4acca2a21902e6f462.
All runtime checks remain enabled. Earlier sections below describe prior revisions.

# DBF and index validation — 2026-11-17

Toolchain: Oberon07-tools 61512d6787b9dd6a78792ccba31a29ba9d91492b,
refreshed from upstream and rebuilt without local source patches. Numeric-case
ORP and ORTool0 built with o2c feature-64bit-port
8c8f1960fa11e2b8c0e41e4631bc1648efae1704 on Linux x86-64.

- `make filesystem`: production SPI / SDCard / SDDrive / FlatDrive / FlatDir /
  FlatFiles / DBFTypes / DBF compile PASS.
- `make dbf-index`: optional DBFIndex compile PASS.
- `make test`: 25 positive tests PASS; 7 assertion-precondition tests produce
  the expected TRAP #7.
- `make test-sdcard`: 9 simulator tests and 4 independent host checks PASS.
- `make test-tcpnet`: all 3 networking tests PASS.
- `python3 orp/tests/check_dbf.py`: independent dbfread 2.0.7 interoperability PASS.

The DBF index tests cover empty indexes/keys, maximum 100-character keys, rejected
unterminated callback output and oversized seek arguments, duplicates ordered by
record number, binary exact lookup, forward/backward traversal, updates,
deletion/recall, appends, close/reopen across remount, rebuild while an unsaved
record buffer is present, computed uppercase callback keys, changing the callback
by rebuild, detection of stale sidecars after detached writes, dirty headers, malformed
keys and out-of-range record pointers. The index algorithms use a fixed 4,000-byte temporary record buffer during
rebuild/open validation; per-program stack figures are recorded in the logs.

DBFIndexFullTest exhausts an eight-sector volume, verifies that a failed write
leaves the index stale, verifies refusal of indexed access/attached writes,
reopens across remount, and rebuilds the index from the saved DBF records.
It does not claim rollback of the failed record write.

DBFIndexSDWriteTest and DBFIndexSDReadTest run in separate ORTool0 processes
using the production SD/SPI drivers and the emulator's SD image. They test
persistence, duplicate traversal, deletion and recall. The Python runner then
independently extracts the index from the filesystem image and checks its
header, every key and every record number.

The existing DBFTest and DBFInteropTest continue to cover all supported DBF/DBT
field types, integer limits, numeric/date validation, memos, malformed input,
record operations and standard-format interoperability. Logs and rebuilt test
programs are under orp/tests/results, orp/tests/sdcard/results and orp/tests/tcpnet/results.
The large disposable SD test image is excluded from the archive; the runner
recreates it. No physical hardware, native 32-bit, macOS/Windows execution or
actual power-cut testing was performed. The custom IDX format is documented
in DBFIndex.md; it is not a dBase NDX/CDX file.

## Optional index hooks

DBF no longer imports DBFIndex. DBFIndex imports DBF and injects per-table
before-write, after-write, close and selection callbacks only when an index
is explicitly attached. Plain DBF initialization/opening installs no callbacks.
No heap allocation or IDX1/DBF/DBT format change was introduced.

DBFHooksTest verifies table isolation, before-write rejection, after-write error
propagation, selection notifications, failed-close retry, successful-close
cleanup, and reopening with no hooks. It imports no DBFIndex.
check_dbf_optional.py also compiles, links and executes this test in an isolated
directory containing no DBFIndex source, symbol or object files; the link map
contains no DBFIndex module.

DBFOptionalIndexTest verifies explicit attachment,
close/detach, ordinary DBF writes while detached, a clean but outdated sidecar
with unchanged record count, full Open key validation, preservation of
unsaved buffer edits on failed Open, and automatic maintenance after
reattaching, including computed uppercase keys and callback reader failures.
It also exercises Last/Next/Previous before attachment. DBFIndexIsolationTest
verifies that an attached index on one table is unaffected by unindexed writes
and close on another table. Large tests use local buffers in separate scenarios
to fit the emulator's 96 KiB code/data/stack area. check_dbf_memory.py rejects any
DBF test whose linked program plus measured stack exceeds that limit. DBF tests
terminate explicitly through Main.Abort to avoid fall-through teardown.
Index callbacks and all existing index tests continue to use DBFIndex.res;
DBF.WriteRecord reports automatic maintenance errors through DBF.res.

The complete scheduler/DBF/filesystem, SD-card and TCPNet suites are rerun for
this revision, including the independent index-layout and dbfread checks.

## Separate cache housekeeping and sector buffers

FlatDrive uses a four-entry housekeeping array (sector, dirty, idx) and a
separate static array of SDDrive.Sector buffers. All data access resolves idx;
SD transfers pass the sector arrays directly. The SectorBuffer wrapper was
removed. The filesystem format, four-entry round-robin eviction and dirty
write-back behavior are unchanged. The unit/filesystem/DBF suite, isolated
DBF-only build, memory-budget checks and production SD/SPI tests were rerun.
TCPNet was unchanged; its previous passing results are retained.

## ROR byte packing

Reviewed active production modules for INTEGER-to-BYTE splitting. FlatDrive
and FlatFiles Put32, DBF and DBFIndex PutLE now store the low byte directly
and rotate the word with ROR(value, 8). Their loops emit at most four bytes,
so this preserves the two's-complement byte pattern for every signed INTEGER.
The SDCard command builder selects big-endian bytes with ROR(arg, 24),
ROR(arg, 16) and ROR(arg, 8), relying on BYTE-store truncation. The test SDDrive
fixture writer uses the same byte-packing optimization. Decimal arithmetic,
address calculations and bit masks used as conditions are not byte serializers.

ORTool0 disassembly confirms the FlatDrive Put32 loop now emits ROR by eight
without the previous low-byte AND and arithmetic-right-shift pair. Existing
filesystem tests cover signed INTEGER minima/maxima, negative integers, REAL
bit patterns, record I/O and cross-sector storage. Production SD tests and
independent host layout checks verify the resulting on-disk bytes.

## File ownership and common codecs

FlatDir now owns open/create/close/delete, seek, raw read/write, and index-page
traversal/allocation. File is a caller-owned record with its own cursor;
FlatFiles retains typed I/O only, with raw-operation callers migrated to
FlatDir. Get32 and Put32 have one canonical implementation, exported by
FlatDrive and called by FlatFiles. File data and directory bytes are unchanged.

All 25 unit tests and seven expected assertion checks pass, as do the isolated
DBF-only build and all code/data/stack checks. The nine production SD tests and
four independent host checks pass; dbfread interoperability also passes. The
expanded FlatDirTest and FlatDirSDTest directly exercise create/open/close,
read/write/seek, record reuse rejection, and complete deletion without a
FlatFiles import. The focused final SD link map confirms FlatFiles is absent.
TCPNet was unchanged and was not rerun for this refactor.

## Compact 32-byte directory entries

Name is now 20 bytes (19 characters plus NUL). Native directory-entry records
are exactly 32 bytes, with 31 entries per 1024-byte page. Raw record tests and
synthetic/host-generated fixtures use the new size, metadata offsets and DIR2
magic. Format version 2 rejects old version-1 headers; both unit and SD native
record tests verify that rejection. DBF filename limits are derived from Name;
DBFTest checks a 15-character basename with DBF/DBT sidecars and rejects 16.
The host image checker verifies two directory pages for the 41-file fixture.
File data and DBF/DBT/IDX encodings are unchanged.

## Caller-owned File records

FlatDir.File is a caller-owned record passed by VAR, including through all
FlatFiles typed helpers and DBF/index byte-transfer helpers. Open/Create now
take (VAR f, name), return BOOLEAN and set f.open on success. FlatDir.Init
initializes a record before its first use. DBF.Table embeds three file records.
There are no Entry/FileDesc pointer aliases, lease routines, pointer lists,
handle pools or file-handle allocations. Only the volume user count remains.

The 25 positive unit tests, seven expected assertion cases, isolated DBF-only
build, memory-budget checks, nine production SD tests and four independent
host checks pass. dbfread interoperability passes. FlatDirTest and FlatDirSDTest
link and run without either Storage or FlatFiles. They cover independent
records opening the same name, rejection of reopening/creating into an already
open record, double-close without a user-count decrement, and active-record
Format/Unmount protection. No file-name exclusivity or delete-while-open
tracking remains; callers coordinate same-name access and close records before
deleting their files. The on-disk version-2 layout is unchanged.

## Open initializes its File

FlatDir.Open now calls Init(f) and does not inspect f.open before opening.
Calling Open on an active file is a caller precondition; there is no automatic
close or already-open rejection. Create retains its explicit-initialization
and already-open guard. Delete and the index-sidecar probe rely on Open's
initialization rather than initializing their temporary File twice.

FlatDirTest and FlatDirSDTest pass a fresh record directly to Open, verifying
initialized closed state on NotMounted and NotFound and successful open without
a prior Init. Existing already-open Open tests were removed; Create rejection
and double-close/user-count checks remain. Filesystem format is still version 2.

## FlatFiles export cleanup

Removed MaxName, MaxFileSize and Name re-exports from FlatFiles. DBF uses
FlatDir.Name directly, and the full-size filesystem test reads MaxFileSize
from FlatDir. FlatFiles retains only the File alias needed by its typed API.

Validation: the Open-init change passed the complete unit and SD suites.
After the export cleanup, the complete unit suite and DBF-only build passed
again; all SD programs were rebuilt, and FlatDirSDTest plus both DBF index SD
tests and the independent index-layout check passed. dbfread also passed.

## Restored FlatFiles re-exports

FlatFiles again re-exports MaxName and MaxFileSize as constants from FlatDir,
and Name as a type alias for FlatDir.Name. These retain the same definitions
and require no duplicate storage. Existing direct FlatDir references remain
valid. File operations and on-disk formats are unchanged.

Restoration validation: production modules compile, all 25 unit tests and
seven expected assertion checks pass, DBF-only linkage and memory checks
pass, and all SD test programs were recompiled/relinked.

## String scans use 0X termination

Reviewed LEN usages in active production modules. Removed array-length guards
from FlatDir name validation/comparison/copying; DBF case-insensitive string
comparison, basename and text-length scans; DBFIndex seek-key scans; TCPNet
quoted input strings; and DateTime's input-date length precheck. String inputs
follow the Oberon-07 0X-termination contract. Filename/key maximums are still
validated. Raw on-disk fields and callback output retain their bounded checks.

Remaining LEN uses enforce output-buffer capacity, raw byte-transfer counts,
array dimensions or stack/channel-array limits. DateTimeTest adds empty and
short terminated date inputs, verifying failure without changing its output,
plus a valid leap-day string. Existing oversize filename/key, memo-buffer,
malformed disk data and TCP command-buffer tests exercise the retained limits.

String-scan validation: all 25 positive unit tests, seven expected assertion
cases, memory checks, DBF-only linkage, nine SD simulator tests, four host
checks and all three TCPNet tests pass. The expanded DateTimeTest was compiled,
linked and executed separately after adding the short-string cases; it passes.
Independent dbfread interoperability passes.

## Checked directory-entry pointers

FlatDir defines DirectoryEntryPtr and binds it through
SYSTEM.ADR(p.entries[slot]) in Find, EmptySlot, LoadFile and Create, and through
p.entries[e.slot] in Update. Repeated field accesses use that pointer. Scan
loops advance slot and rebind it each iteration; no pointer arithmetic walks
the entries array. A single Remove assignment remains directly indexed.

The ORP position map and ORTool0 disassembly confirm a bounds-trap instruction
on every pointer-binding expression, before the stride/address calculation.
The generated module is 25 instruction words (100 bytes) smaller. Entry views
are not kept across cache fetches; there are no new heap allocations or file
format changes.

Pointer optimization validation: all 25 unit tests and seven expected
assertion cases pass, as do memory checks, isolated DBF-only linkage, all nine
SD tests, four host checks and independent dbfread interoperability. TCPNet
was unchanged and was not rerun for this directory-only change.

## DBFIndex procedure names

The public index procedures are now Create, Open, Close, Rebuild, Drop and
Read. Redundant Index tags were also removed from private helper names. All
callers and current API documentation use the shorter names; there are no
compatibility wrappers. Callback integration and file formats are unchanged.

Validation: all 25 positive unit tests and seven expected assertion cases
pass, along with memory checks and isolated DBF-only linkage. All nine SD
programs compile and link; the two index SD tests and host index layout check
pass. Independent dbfread interoperability also passes.

## Whole-record and whole-array assignment review

Reviewed the active package modules for fieldwise record copies and elementwise
array copies. DBF.Create now copies each definition Field as a whole record.
The loop over fields remains: its source is an open ARRAY OF Field and may
contain fewer entries than Table.fields, so assigning the entire definition
array would violate the equal-length requirement.

The record assignment is now direct: t.fields[i] := definition[i]. The local
Oberon07-tools checkout was updated from 61512d6 to upstream commit
84094a353a7f1705fa1686d99d8cfe67f84b6e03, which fixes the false-positive
record-array-element type test in both ORP.AP.Mod and ORP.NW.Mod. ORP was
rebuilt using make numcase without local source patches. The CopyField helper
was removed. Runtime checks remain enabled; the standard /as flags are used.
The compiler still emits its generic "cannot assign entire extensible record"
warning, but no longer generates the erroneous type guard for this array
element assignment.

DBFIndex.Build and ValidateRecords now use saved := t.data and t.data := saved.
Both operands have length MaxRecord and base type BYTE. These four assignments
save and restore the complete existing 4000-byte buffer, including the unused
tail, with no additional buffer or heap allocation.

Remaining loops handle serialization, CHAR/BYTE conversions, subranges,
ring-buffer movement, transformations, or validation. FlatDir.Create retains
its character loop because a valid short filename may be supplied in an array
whose declared length exceeds NameSize; whole-array assignment could fail the
source-length check. Other existing compatible record/array assignments are
already expressed directly.

Validation: production DBF/DBFIndex compilation; all 26 normal unit tests and
7 expected-trap tests; all 7 DBF memory checks; and the isolated DBF-only build
passed. With the updated compiler and direct assignment, code/data fell by 180 bytes
for DBFTest and 356 bytes for DBFIndexTest relative to v39; measured stack
requirements stayed unchanged.
Full results are in orp/tests/results/toolchain-unit.log. SD-card integration
results are in orp/tests/results/toolchain-sd.log.
All 9 SD/SPI simulator tests and 4 independent host checks also passed,
including DBF index persistence after remount.

## Upstream toolchain update and direct record assignment

Commit: 84094a353a7f1705fa1686d99d8cfe67f84b6e03
Subject: ORP: fixed false-positive type test on record-array-element assignment

The previous false-positive type-guard trap in DBF.Create no longer occurs.
CopyField was removed and all production/test copies use direct Field record
assignment. The production package was rebuilt with the updated numeric-case
compiler. All 26 normal tests, 7 expected-trap tests, 7 memory checks and the
isolated DBF-only build passed with runtime checks enabled. Results are in
orp/tests/results/toolchain-unit.log; package/toolchain build logs are alongside it.
All 9 SD/SPI tests and 4 host layout/content checks also passed.

## DBF and DBFIndex status-command API

Removed redundant success BOOLEANs from all 22 exported DBF operations and
11 exported DBFIndex operations, including typed DBF field I/O and index
navigation/forwarding wrappers. Their private status helpers now use the same
command convention. Clients call the operation, then inspect DBF.res or
DBFIndex.res before another operation can overwrite that status.

DBF.Same remains a genuine internal BOOLEAN predicate. FieldIndex still
returns its INTEGER index; conversion/comparison/search helpers retain their
numeric values. Hook procedures still return INTEGER status codes and KeyProc
still fills its VAR key output. FlatFiles typed transfer BOOLEANs are unchanged.

Updated all affected unit/SD-card callers, key callbacks, examples, and
AGENTS.md. Success-only good temporaries were removed; the disk-full test loops
directly on DBF.res. Conditional sequencing and ELSIF paths execute the command
only when that branch is reached, then check status. Error cleanup preserves
the original status across Close, and DBFIndex still captures DBF reader and
key-callback status through its own exported res. Existing status codes,
hook propagation, failure behavior and file formats are unchanged.

Validation used upstream ORP 84094a3 with runtime checks enabled:

- Production filesystem/DBF/DBFIndex compilation passed.
- All 26 normal unit tests and 7 expected-trap tests passed.
- All 7 DBF code/data/stack checks stayed within 96 KiB.
- The isolated DBF-only compile/link/run passed with DBFIndex absent.
- Existing tests cover malformed DBF input, invalid schema/type/value errors,
  failed key callbacks, hooks failing before/after writes and during close,
  duplicate keys, stale/missing indexes, disk-full writes, rebuild recovery,
  preservation of unsaved record buffers and cross-table hook isolation.

Full current logs: orp/tests/results/dbf-status-build.log, dbf-status-unit.log and
dbf-status-sd.log. This is an API change only; filesystem version remains 3.
All 9 SD/SPI simulator tests and 4 independent host layout/content checks also
passed, including DBF index persistence and remount checks.

## Shared constant array fill

Nine constant-fill FOR loops in DBF and DBFIndex now use a shared implementation.
DBF exports Fill(VAR data: ARRAY OF BYTE; value: BYTE), which obtains LEN(data)
and invokes its private FillRange. Whole arrays no longer repeat their lengths
at the call sites. Partial spans retain start/count bounds: the 32-byte field
descriptor prefix in a 512-byte buffer, the active record prefix, a single
field and a field-name suffix. Fill and FillRange leave module statuses intact.

The two fixed CHAR-array sites use equal-size BYTE views: FieldNameBytes over
the 11-byte field name and KeyBytes over the 101-byte key. Initialization
asserts their size equality; no heap allocation, extra buffer or serialized
layout change is introduced. ORP emits its existing non-scalar VAL warning
for these array views; they remain writable references to the original arrays.
Numeric byte encoding, CHAR/BYTE conversions and the mixed memo payload,
terminator and padding loop remain distinct from constant filling.

Current validation logs are orp/tests/results/fill-build.log, fill-unit.log and
fill-sd.log. Filesystem version remains 3 and DBF/DBT/IDX layouts are unchanged.
Validation passed: production compilation; all 26 normal unit tests and
7 expected-trap tests; all 7 DBF memory checks; the isolated DBF-only build;
and all 9 SD/SPI tests plus 4 independent host layout/content checks.
