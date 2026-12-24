# DBF validation — 2026-11-16

- Production SPI / SDCard / SDDrive / FlatDrive / FlatDir / FlatFiles / DBF compile: PASS.
- make test: 20 positive tests PASS, 7 assertion-precondition tests produced the expected TRAP #7.
- make test-tcpnet: all 3 tests PASS using the refreshed and patched ORTool0.
- python3 tests/check_dbf.py: independent dbfread 2.0.7 interoperability PASS.
- DBFTest: all field types, field lookup, integer extrema and zero crossings,
  blank fields, date validation, record append/update/delete/recall, closing and
  reopening across volume remount, memo replacement and cross-block terminators,
  buffer/width/type errors, invalid schemas, non-memo tables, sidecar collision
  cleanup, raw header and record bytes.
- DBFInteropTest: independently constructed DBF/DBT fixture, lowercase logical,
  explicitly signed decimal, leap date, external memo, invalid memo pointer,
  malformed header terminator and handle cleanup.

The individual compile/link/run logs are under tests/results and tests/tcpnet/results.
DBFTest.log includes a reversible A–P hexadecimal dump for the independent reader.
No hardware run or power-failure recovery test was performed.

## Host TCPNet portability follow-up

Socket arguments now use C.int and C function results use native LONGINT.
The previous ID/port SHORT casts were removed. The only remaining SHORT is
the bounded send-count increment (at most 1,460). The 64-bit ORTool0 rebuild
and all three TCPNet regressions pass. Native 32-bit execution was not tested.
