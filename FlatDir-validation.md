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
