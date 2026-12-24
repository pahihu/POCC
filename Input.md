# Portable Input — v49, 2026-11-17

Input.Mod has no imports and contains no UART register accesses or scheduler
calls. Applications supply both character-reading and readiness callbacks:

```oberon
TYPE
  Reader* = PROCEDURE(): CHAR;
  Ready* = PROCEDURE(): BOOLEAN;
PROCEDURE Init*(get: Reader; ready: Ready);
PROCEDURE Available*(): INTEGER;
PROCEDURE Read*(VAR ch: CHAR);
```

| Initialization | Behavior |
| --- | --- |
| `Input.Init(RS232.GetCh, RS232.Available)` | Coroutine-aware input from COberon tasks |
| `Input.Init(UART.GetCh, UART.Available)` | Blocking UART input |
| `Input.Init(MyGetCh, MyAvailable)` | Another device or injected input |

Call Init with both non-NIL callbacks before using Input. Reinitialization
switches both callbacks. Available preserves the uploaded module's 0/1 INTEGER
result; it does not return the RS232 ring's byte count. Read preserves the VAR
CHAR interface and obtains exactly one character by calling the configured
reader. Both routines use ordinary procedures because they invoke callbacks.

UART.GetCh is a new CHAR-returning wrapper around the existing blocking
UART.Receive BYTE routine. Existing UART byte and output APIs are unchanged.
RS232 itself is unchanged; its GetCh requires a current COberon task. No pre-Loop
RS232 input fallback was added. Input has no implicit/default device selection.

## Validation

Toolchain: numeric-case ORP and ORTool0, Oberon07-tools 00ffda58, Compile /as.

- Production runtime/filesystem/DBF build PASS.
- Full unit suite PASS: 28 ordinary programs and 7 expected assertion traps,
  plus separate interactive UART input and RS232 tests, DBF memory checks and
  the isolated DBF-only build.
- InputSourceTest verifies empty/ready 0/1 values, byte 0, byte 255, callback
  replacement, and preservation of the Read(VAR ch) calling convention.
- InputUARTTest selects UART.GetCh/UART.Available and validates delayed input
  containing all byte values from 0 through 255 in order.
- RS232Test now reads through Input initialized with RS232.GetCh/Available,
  validating the same 256-byte stream while lower-priority tasks make progress.
  Its existing transmit/reset/wake/flush checks also pass.
- Networking tests and independent dbfread interoperability PASS.
- SD-image integration PASS: 10 simulator programs and 4 independent host checks.

The package includes updated Input.Mod, UART.Mod, compile order, test sources,
and regenerated symbols/objects/binaries. No physical hardware test was run.
