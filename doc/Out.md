# Portable Out and coroutine-aware RS232 — v47, 2026-11-17

Out.Mod imports only Machine. It has no UART, RS232 or scheduler dependency.
Every formatting routine ultimately invokes the configured character callback.

```oberon
TYPE Writer* = PROCEDURE(ch: CHAR);
PROCEDURE Init*(put: Writer);
```

Call Init with a non-NIL callback before using Out. Init may be called again to
select another sink. It changes only the writer, preserving formatting behavior.

`Out.Field(text, width, align)` pads to a minimum width using `Out.Left`,
`Out.Right`, or `Out.Center`. Centered fields put an odd extra space on the
right. Use `Out.DefaultWidth` (80 columns) for a full-width field. A width
of zero writes the value without padding, as does `Out.String(text)`.
Integer output pads on the left of the entire number, including its sign.
`Out.IntB(n, width, base)` formats signed integers in bases 2 through 36.

| Initialization | Character writer | Use |
| --- | --- | --- |
| `Out.Init(RS232.PutCh)` | Buffered coroutine-aware UART | COberon tasks |
| `Out.Init(UART.PutCh)` | Blocking UART | Standalone programs or explicit blocking output |
| `Out.Init(MyWriter)` | Caller procedure taking CHAR | Another device or captured output |

UART.PutCh adapts the existing blocking UART.Send BYTE interface to CHAR.
ComsTime and SequenceTest explicitly select RS232.PutCh and perform their output
from Consume. Configuring the writer at module initialization does not perform
output. ComsTime prints the benchmark title at the beginning of Consume.
RS232 output requires a current task; there is no pre-Loop fallback.

Out is a global console, so applications should configure it once during setup.
MainDebug installs UART.PutCh as its default and selects blocking UART output
for fatal diagnostics, which cannot depend on scheduling a transmitter task.
Applications can select RS232.PutCh after MainDebug initialization.

## RS232 review and fixes

- Retains the static 80-byte transmit ring and one transmitter task, explicitly
  installed at LoPri. No additional receive task or task stack is allocated.
- Enqueues a character before waking a sleeping transmitter. Queue mutations
  and each ready-byte UART write contain no coroutine scheduling points.
- The old transmitter advanced head, then could suspend inside Send before
  decrementing count. ResetTx could invalidate that in-flight state. PollTx
  now writes/dequeues a ready byte as one operation, retaining no suspended
  local byte outside the ring.
- A full-buffer sender can service TX itself. RS232.Flush also drains in the
  caller, so progress does not depend exclusively on the background worker.
- LoPri hardware waits use Pause and respect COberon's current time-slice
  policy. HiPri waits use Delay(1), allowing LoPri workers to run while UART
  readiness or input is pending. Polling HiPri tasks no longer starve LoPri.
- The original RxProc was never installed, leaving Available permanently false
  and GetCh waiting forever. Available and GetCh now poll UART RX into the
  existing 80-byte receive ring. GetCh waits cooperatively when empty.
- RX is polled by those APIs, without autonomous background capture. Call them
  often enough for the hardware's receive buffering and expected input rate.
- ResetTx discards queued bytes, but cannot retract a byte accepted by hardware.
  ResetRx clears the software ring and leaves unread UART input available.

RS232.Flush drains the software queue into the UART. It does not claim to wait
for the physical serial line's final stop bit; this UART interface exposes
transmit readiness rather than a separate shift-register-empty flag. ComsTime
and SequenceTest explicitly Flush before Main.Abort. Out.Ln remains portable
and has no device-specific flushing policy.

No changes were made to COberon, its default stack size, or its public API.
No output serialization was added: concurrent tasks can interleave formatted
messages when PutCh waits. Applications needing message-level serialization
can use the existing COberon resource mechanism.

## COut removal

Removed all 12 COut.Mod copies and COut-named compiled artifacts from the
package, replaced every COut import with Out, and removed COut from Makefiles.
The active runtime uses the portable Out.Mod. Historical/experimental source
variants retain their own Out implementations; their imports/build lists were
migrated, but those historical variants were not rebuilt for this revision.

## Validation

Toolchain remains Oberon07-tools 00ffda58db63fd5fd70a0c4acca2a21902e6f462,
numeric-case ORP, with runtime checks enabled and ORTool0 on Linux x86-64.

- `make all dbf-index` PASS.
- `make test` PASS: 27 normal test programs, the separate interactive RS232
  regression, 7 expected assertion traps, DBF memory checks and DBF-only build.
- OutSinkTest captures formatting output in a CHAR callback, checks exact
  strings/CRLF/decimal minima/hexadecimal, switches callbacks, then selects UART.
- RS232Test checks full-buffer/reset, exact 240-character TX sequences at both
  priorities, wake after sleeping, ring wrap, explicit Flush, and delayed input
  containing every byte from 0 through 255. A LoPri ticker advances while a
  HiPri reader waits; no bytes are dropped, duplicated or reordered in the test.
- `make test-sdcard` PASS: 10 simulator programs and 4 independent host checks.
- `make test-tcpnet` PASS: all 3 programs.
- Independent dbfread 2.0.7 interoperability PASS.
- DBF linked-program/stack budget checks remain within 96 KiB. The production
  DBF/DBFIndex sources and v46 code-size reductions are unchanged.

Standalone regression programs explicitly select UART.PutCh and keep their
original execution model. Existing scheduler tests keep their original stacks.
No physical-board or native macOS/Windows execution was run.
