# Linked module metadata — v50, 2026-11-17

Modules.Mod exposes the descriptor list already embedded by ORL. It imports
only SYSTEM, uses no heap storage and adds no lookup or loader API.

The public declarations match the requested Module, Command, ModuleName and
ModDesc types. root is initialized by SYSTEM.GET(20, root), reading ORL's
RootAdr header word. SYSTEM.SIZE(ModDesc) is asserted to be 80 bytes, matching
ORL's DescSize. Target INTEGER, addresses and pointers are 32 bits.

## Descriptor layout

| Byte offset | Field |
| ---: | --- |
| 0 | name: 32 CHARs |
| 32 | next: Module |
| 36 | key |
| 40 | num |
| 44 | size |
| 48 | refcnt |
| 52 | data |
| 56 | code |
| 60 | imp |
| 64 | cmd |
| 68 | ent |
| 72 | ptr |
| 76 | unused (private) |

Follow root and next to enumerate modules in reverse link order. The highest
module number is at root. As with other exported records in this compiler,
importing modules can read the exported metadata fields.

ORL currently links the image at address zero. Its descriptor pointers and
address fields are usable directly by this runtime; Modules does not perform
relocation or load additional modules. Import Modules where metadata is needed;
an otherwise unused module need not be linked into an application.

## Commands

The command table occupies [m.cmd, m.ent). Each entry contains:

1. A zero-terminated command name.
2. Zero padding through the next four-byte boundary.
3. A 32-bit code offset relative to m.code.

An empty zero-terminated name ends the table, padded to four bytes. Add the
stored offset to m.code and convert that address to Modules.Command to call it.
The command offset is not itself an absolute procedure address.

ORG exports commands only for exported procedures with no parameters and no
result. Functions and procedures with arguments remain outside this table.
No additional type tags or heap objects precede the linked ModDesc records.

## Validation

Checked against Oberon07-tools 00ffda58, especially ORL.Mod's descriptor
allocation, command copying and final header writes, and ORG.AP.Mod's command
selection/output. Numeric-case ORP, Compile /as, ORTool0 on Linux x86-64.

- Production `make all dbf-index` PASS.
- Full `make test` PASS: 29 normal programs, 7 expected assertion traps,
  interactive RS232/Input tests, memory checks and isolated DBF-only build.
- ModulesTest follows the actual header pointer, checks the linked list's
  descending numbers, descriptor/data addresses, size/alignment and table bounds.
- It decodes one- and four-character command names (both padding cases), checks
  their computed procedure addresses against A and Four, and calls them through
  Modules.Command. The command count and side effects verify successful calls.
- Its exported WithArgs procedure and Value function, and private Hidden
  procedure, are excluded. Modules' own command table is empty.

ModulesTest is compiled/linked with the production ORP/ORL and reads metadata
from its executing .bin image. No synthetic descriptor fixture is substituted.
The current run is retained in tests/results/modules-v50-unit.log.
Other production modules are unchanged; SD-card and networking suites were not
rerun for this metadata-only runtime addition. No physical-board test was run.
