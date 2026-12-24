# FlatDir page index update

The File record now holds four private INTEGERs: current root sector/index
and current leaf sector/global index. DataSector resumes at that root and
walks its next or previous links. The leaf sector is reused within its range.
Init/Open and Update with a changed head invalidate the indices. The additional
state costs 16 bytes per handle; no heap allocation or sector buffers are added.

RootPage overlays a sector as magic, next, previous and 253 leaf addresses.
LeafPage overlays it as magic, next and 254 data addresses. FlatDir uses typed
fields/arrays throughout mapping, allocation and deletion, with no Word or
SetWord calls. Record views are reacquired after cache-fetching operations.
Allocation initializes both root links, and traversal verifies reciprocal links.

The root-header change requires FlatDrive.FormatVersion 3. Mount rejects
versions 1 and 2; export their files with the previous implementation and
import into a newly formatted volume. No automatic migration is included.
Directory entries and leaf pages retain their previous binary layouts.

Validation on 2026-11-17 using ORP numeric-case compiler and ORTool0:

- Production filesystem and DBFIndex compilation passed.
- All 26 normal unit tests passed; all 7 expected-trap tests behaved correctly.
- All 7 DBF code/data/stack checks fit within 96 KiB; DBF-only isolated build passed.
- FlatDirIndexTest passed after forced cache eviction at root 30. Nearby seeks
  use at most 4 physical sector reads; adjacent-root seeks use at most 5.
  Forward/backward traversal, return to the start, EOF seeks and malformed
  links in both directions passed. These bounds measure sector reads, not CPU cycles.
- Native-record tests reject both older format versions and remount version 3.
- All 9 SD/SPI simulator tests and 4 independent host checks passed, including
  the 64,262-sector root boundary, cross-root leaf linking, remount persistence,
  and DBF index contents.

Run make test and make test-sdcard with ORP, ORL and ORTOOL0 set to your tools.

# Status API update

FlatDrive.Sync/Format/Mount/Unmount and FlatDir.Create/Open/Remove/Seek/Delete
now have no return value. Callers inspect FlatDrive.res immediately after the
command. Format and Unmount also dropped their indirect Sync BOOLEANs.
Predicate results (including Valid, CheckPage, Ready, Find and page checks)
and raw Read/Write byte counts remain in place.

FlatFiles exports res and copies FlatDrive.res after each typed operation.
Delegated typed operations use the result copied by ReadByte/WriteByte or
ReadInt/WriteInt. ReadBoolean copies the final status after validating the
stored byte. FlatFiles.res starts at FlatDrive.res during initialization and
represents the last typed operation; direct drive/directory calls use the
original FlatDrive.res. Typed transfer BOOLEANs are retained.

DBF, DBFIndex, unit tests, SD-card tests and documentation were migrated to
the command API. No filesystem format change accompanies this API update.

Validation: production compilation, all 26 normal unit tests, 7 expected-trap
tests, 7 DBF memory checks and the isolated DBF-only build passed. All 9 SD/SPI
tests and 4 host layout/content checks passed. FlatFilesTest and FlatFilesSDTest
check exported status equality after all twelve typed operations, covering
successful transfers, NotMounted, Closed, EndOfFile and invalid BOOLEAN bytes.
FlatFilesTest also verifies NoSpace after a typed integer write transfers only
one byte before allocation fails. Results are included in orp/tests/results under
status-api-unit.log and status-api-sd.log.
