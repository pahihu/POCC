# DBF and index validation — 2026-11-17

Toolchain: Oberon07-tools 61512d6787b9dd6a78792ccba31a29ba9d91492b,
refreshed from upstream and rebuilt without local source patches. Numeric-case
ORP and ORTool0 built with o2c feature-64bit-port
8c8f1960fa11e2b8c0e41e4631bc1648efae1704 on Linux x86-64.

- `make filesystem`: production SPI / SDCard / SDDrive / FlatDrive / FlatDir /
  FlatFiles / DBFTypes / DBFIndex / DBF compile PASS.
- `make test`: 22 positive tests PASS; 7 assertion-precondition tests produce
  the expected TRAP #7.
- `make test-sdcard`: 9 simulator tests and 4 independent host checks PASS.
- `make test-tcpnet`: all 3 networking tests PASS.
- `python3 tests/check_dbf.py`: independent dbfread 2.0.7 interoperability PASS.

DBFIndexTest covers empty indexes/keys, maximum 100-character keys, rejected
unterminated callback output and oversized seek arguments, duplicates ordered by
record number, binary exact lookup, forward/backward traversal, updates,
deletion/recall, appends, close/reopen across remount, rebuild while an unsaved
record buffer is present, computed uppercase callback keys, changing the callback
by rebuild, detached writes invalidating the sidecar, dirty headers, malformed
keys and out-of-range record pointers. Its emulator maximum stack is 5,692 bytes
(including the 4,000-byte temporary record buffer for rebuild).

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
programs are under tests/results, tests/sdcard/results and tests/tcpnet/results.
The large disposable SD test image is excluded from the archive; the runner
recreates it. No physical hardware, native 32-bit, macOS/Windows execution or
actual power-cut testing was performed. The custom IDX format is documented
in DBFIndex.md; it is not a dBase NDX/CDX file.

## DBFIndex module split

Index procedures and key types now reside in DBFIndex. DBFTypes supplies the
shared static layout to avoid circular imports. DBF retains the write/close
integration and typed callback/record-reader bridges; no heap allocation or
IDX1 format change was introduced. Test clients import DBFIndex explicitly
and check DBFIndex.res for index operations. DBF.WriteRecord continues to
report automatic maintenance errors through DBF.res.

The complete regression suite passed after the split. Final unit checks also
verify that an index lookup miss leaves DBF.res unchanged and that a field-reader
BufferSmall failure propagates through the callback bridge to DBFIndex.res,
preserving the caller's record buffer. The production index write/read tests
and independent image layout check were repeated with the final compiled modules.
