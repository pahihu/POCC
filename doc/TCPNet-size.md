# TCPNet code-size reduction — v48, 2026-11-17

Baseline: the v47 TCPNet.Mod. Both versions were rebuilt with numeric-case ORP
from Oberon07-tools 00ffda58db63fd5fd70a0c4acca2a21902e6f462, using Compile /as.
Runtime checks remain enabled. No PROCEDURE* conversion or compiler change was used.

| Metric | Before | After | Saved |
| --- | ---: | ---: | ---: |
| RISC5 instruction words | 2,628 | 2,478 | 150 |
| Instruction bytes | 10,512 | 9,912 | 600 (5.71%) |
| Compiler-reported static data/metadata bytes | 5,488 | 5,488 | 0 |
| TCPNet.rsc bytes | 11,098 | 10,494 | 604 |

Linked programs are 604 bytes smaller: 600 instruction bytes plus four bytes
of string/alignment storage. Static module RAM is unchanged (5,432 bytes in
link maps, 5,488 in compiler output including module overhead). Public exports
retain the same symbol key B6D41A46.

## Changes

- Share a checked string-length scan between Add, Number, Quote and Prepare.
- Retain current in a local Request pointer during Prepare and Line, and during
  the TX portion of Service. Cache link/reader pointers in Fail, Notify and Recover.
- Find returns the validated Link pointer directly. Close/Send/Receive no longer
  repeat the handle modulo, slot lookup and link address calculation after validation.
- Inline the private one-store Recycle helper at its five call sites.
- Remove explicit nil tests on permanent link pointers. All five pointers are
  bound to checked linkStore array slots at module initialization, and are never
  cleared. Connection reservation/generation validation and compiler-generated
  pointer/array checks remain in place.
- Append the fixed comma/quoted TCP/comma argument as one literal, instead of
  calling Add, Quote and Add separately. That literal is constant and always
  fits after the fixed CIPSTART prefix and single-digit link id. Host/credential
  escaping and length validation still use Quote unchanged.

TCPUART.Write is nonblocking and does not yield or parse replies. Consequently
current cannot change during the cached TX loop. If that UART contract changes,
this assumption must be revisited. RX and TX budgets (256 and 64), request/link
limits, deadlines, generations, buffers, status values and queue/wake behavior
are unchanged. No heap allocation was added.

## Validation

`make network test-tcpnet` passed for both the original and optimized modules,
using the same enhanced test source and mock UART:

- TCPNetTest: initialization/join/open/close, exact command bytes, invalid/stale
  handles and arguments, zero-length send, binary RX, chunked 3,000-byte TX,
  partial receive, timeouts, remote close, all five slots, overflow and repeated
  open/send/close without additional heap allocation.
- TCPNetFaultTest: transport timeout, fault propagation to a blocked reader,
  external-reset recovery, TX stalls, malformed IPD header and Wi-Fi disconnect.
- TCPNetQueueTest: all eight request slots, Busy on exhaustion, queued timeout
  completion and recovery.

The UART fixture exposes its existing command buffer as LastCommand. Assertions
verify the exact CWJAP, CIPSTART (including the quoted TCP argument) and final
CIPSEND command bytes. Added handle/argument cases pass unchanged against v47.
The production TCPNetExample was rebuilt against the real MMIO TCPUART driver.

| Same enhanced linked test | Baseline bytes | Optimized bytes | Saved |
| --- | ---: | ---: | ---: |
| TCPNetTest | 44,288 | 43,684 | 604 |
| TCPNetFaultTest | 38,936 | 38,332 | 604 |
| TCPNetQueueTest | 38,500 | 37,896 | 604 |

Logs are in orp/tests/tcpnet/results/tcp-size-baseline.log and tcp-size-final.log.
Other production modules are unchanged from v47; their previous regression
results are retained. Unrelated unit and SD-card suites were not rerun for this
TCPNet-only change. Validation ran in ORTool0 on Linux x86-64; no physical ESP8266
or FPGA-board test was performed, and no speed improvement is claimed.
