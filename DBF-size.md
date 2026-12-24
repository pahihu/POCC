# DBF / DBFIndex code-size reduction — 2026-11-17

Both versions were rebuilt with numeric-case ORP from upstream Oberon07-tools
`00ffda58db63fd5fd70a0c4acca2a21902e6f462`, using `Compile /as`.
The host compiler is o2c feature-64bit-port
`8c8f1960fa11e2b8c0e41e4631bc1648efae1704`, Linux x86-64.
The baseline is the attached v45 package. All figures compare the same updated
toolchain and compiler options. Code means RISC5 instruction bytes (4 per word),
not the compressed object-file length.

| Module | Before words | After words | Before code bytes | After code bytes | Saved bytes | Reduction |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| DBF | 3,845 | 3,743 | 15,380 | 14,972 | 408 | 2.65% |
| DBFIndex | 1,997 | 1,853 | 7,988 | 7,412 | 576 | 7.21% |
| Total | 5,842 | 5,596 | 23,368 | 22,384 | 984 | 4.21% |

Private record type descriptors add 40 bytes per module. Including those,
DBF's loaded code/data shrinks by 368 bytes and DBFIndex's by 536 bytes:
904 bytes combined. The .rsc files change from 15,666 to 15,298 bytes for DBF,
and 8,189 to 7,653 bytes for DBFIndex. These include object metadata.

## Changes

- DBF shares checked CHAR/BYTE copying for field descriptors, strings, dates
  and numeric text. Each call retains its exact span and null-termination rules.
- Schema validation binds a private FieldPtr from the checked
  `SYSTEM.ADR(t.fields[i])` expression once per iteration.
- DBF uses a typed 32-byte header and a typed four-byte DBT allocation prefix.
  Aligned INTEGER loads/stores replace generic little-endian packing loops;
  DBF's 16-bit lengths still use explicit low/high bytes.
- DBFIndex uses typed 32-byte headers and 108-byte entries, with direct INTEGER
  fields and named Key arrays. Whole-array assignment replaces key-copy loops.
  Only byte 4 is the dirty flag; reserved bytes 5..7 remain ignored on reads.
- SYSTEM.SIZE assertions check disk-record sizes. The layout uses the existing
  RISC5 32-bit little-endian convention and compiler alignment. No format version,
  public signature, Table layout or heap allocation changes were made.

All final procedures are ordinary checked procedures. Experimental PROCEDURE*
conversions were discarded: this compiler disables runtime checks inside leaf
procedures, and some record/string conversions also failed regressions.

## Validation

- Production `make dbf-index` PASS.
- Full `make test` PASS: 26 positive programs, 7 expected assertion traps,
  DBF code/data/stack budget checks, and isolated DBF-only compile/link/run.
- `make test-sdcard` PASS: 10 simulator programs and 4 independent host checks,
  including persistent index header/key/record layout.
- `orp/tests/check_dbf.py` with dbfread 2.0.7 PASS.
- DBFTest's exported people.DBF and people.DBT dumps are byte-identical between
  rebuilt baseline and optimized versions.
- Baseline `make dbf-index test` also PASS with the same toolchain.

| Linked test | Before program bytes | After program bytes | Before peak stack | After peak stack | After free bytes within 96 KiB |
| --- | ---: | ---: | ---: | ---: | ---: |
| DBFTest | 86,484 | 86,116 | 1,916 | 1,896 | 10,292 |
| DBFInteropTest | 79,864 | 79,496 | 1,348 | 1,352 | 17,456 |
| DBFIndexTest | 90,284 | 89,380 | 5,944 | 5,940 | 2,984 |
| DBFIndexFullTest | 85,708 | 84,804 | 5,772 | 5,768 | 7,732 |
| DBFHooksTest | 86,476 | 86,108 | 1,900 | 1,896 | 10,300 |
| DBFOptionalIndexTest | 87,612 | 86,708 | 5,944 | 5,940 | 5,656 |
| DBFIndexIsolationTest | 85,592 | 84,688 | 9,856 | 9,852 | 3,764 |

The updated upstream simulator already includes the R7/OCR fixes; no local
source patch was needed. Networking sources were unchanged, and TCPNet tests
were not rerun for this revision. No physical-board test or speed claim is made.
Rebuilt sources, objects, symbols, test binaries and results are included;
disposable risk.img files are excluded.
