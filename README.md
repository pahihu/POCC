# POCC

POCC stands for Project Oberon, Coroutines, and CSP. The package was formerly
called ComsTime. Its coroutine scheduler lives in `COberon.Mod`. Channels
implement timed ALT by registering, suspending, and cleaning up.

## Source layout

Top-level `.Mod` files are applications. `ComsTime.Mod` is the default
application on all three targets. It prints the title “Communication Time
benchmark” before reporting channel and context-switch timings in nanoseconds.
The RISC5 and Cortex-M builds produce `ComsTime.bin`. `Lib/` contains reusable Oberon-07
modules. `Lib/RISC5/`, `Lib/CortexM/` and `Lib/Host/` supply platform-specific modules.
The RISC5 tools, tests, measurements, and archives are grouped under `orp/`.
Module guides are in [`doc/`](doc/README.md). Open the
[HTML documentation](doc/html/index.html) for the guides and searchable API
reference. Rebuild it with `make docs`.
See [Cortex-M0 and Thumbulator](cortexm/README.md) for setup and verification.
The root Makefile builds RISC5 by default using `orp.red`. Use `make host-run`
with ORPC for a [native host build](host/README.md).
The POCC C bindings use the `pocc_` prefix. Rebuild ORPC with the
[POCC command-table patch](cortexm/toolchain/orpc-pocc-exports.patch) if
your compiler still generates the old command-table bindings.

## RayTest benchmark

[RayTest](doc/RayTest.md) renders the original 33-sphere scene to
`sphere.pgm` and reports elapsed milliseconds. Build with `make raytest`
for RISC5 or select `RayTest` as the native host or Cortex-M application.

## SIGMA dashboard

The dashboard is available in the separate `sigma-gui-sources.zip` archive.

## Simulator speed

Run `make sim-speed` to build and execute the standalone `SimSpeed` benchmark.
If the image is already built, run `ORTool0 Execute SimSpeed.bin/a`. The
`/a` flag makes the millisecond counter use host time. The microsecond
counter still advances by one tick per 12 simulated clock cycles.

The benchmark starts both windows together and records the iteration count
at 1000 simulated milliseconds and at 1000 host milliseconds. A smaller
host count means the simulation ran slower than a 12 MHz clock. A larger
host count means it ran faster. Equal counts mean both windows ended on the
same iteration. The result measures the timer-polling loop on the current
host, with millisecond granularity on the host side.

## Project Oberon origins and compatibility

POCC aims for compatibility with Project Oberon where practical. Individual
module interfaces may differ. The scheduler in `COberon.Mod` is based on
Project Oberon’s `Oberon.Mod`. The published copyright, permission notice,
and disclaimer are included with this package.
[Project Oberon sources](https://people.inf.ethz.ch/wirth/ProjectOberon/) ·
[Project Oberon notice](LICENSE.Project-Oberon.txt)

In Oberon07-tools, the ORP compiler descends directly from Project Oberon.
The ORL linker and ORX descend from Andreas Pirklbauer’s Oberon building
tools, which are derived from Project Oberon.
[Oberon07-tools](https://github.com/pahihu/Oberon07-tools) ·
[Oberon building tools](https://github.com/andreaspirklbauer/Oberon-building-tools)

ORTool0’s simulator core is based on Niklaus Wirth’s RISC emulator from
*Compiler Construction* and has been extensively expanded and modified.
[Compiler Construction sources](https://people.inf.ethz.ch/wirth/CompilerConstruction/)

The [v98 license review](ComsTime_v98_license_review.md) records the findings
for the previous archive. This release includes the Project Oberon notice
identified in that review.

## Serial shell

Build the interactive console with `make shell`. Run
`ORTool0 Execute ShellConsole.bin/i` or load `ShellConsole.bin` onto the board
and connect to its console UART. At the `> ` prompt, enter:

| Input | Action |
| --- | --- |
| `ShowModules` or `Shell.ShowModules` | List all modules linked into the running image. |
| `ShowCommands RS232` or `Shell.ShowCommands RS232` | List the exported parameterless procedures in `RS232`. |
| `RS232.Flush` | Call the named command. |

Unqualified command names resolve in `Shell`. Names are case-sensitive. The
shell accepts CR, LF and CRLF line endings and supports Backspace and Delete.
Commands run synchronously in the shell task.

To add the shell to another application, import `Shell` and start `Shell.Run`
after configuring `Input` and `Out`. `ShellConsole.Mod` shows how to run it in
a low-priority task with the package's `RS232` driver. For a standalone
blocking console, configure `Input.Init(UART.GetCh, UART.Available)` and
`Out.Init(UART.PutCh)` before calling `Shell.Run`.

### Project Oberon-style command parameters and log

Build `POShellConsole.bin` with `make poshell`. Run
`ORTool0 Execute POShellConsole.bin/is` with a Flat SD image named `risk.img`.
The console accepts `Module.Command arg1 arg2 arg3/opt`, `ShowModules`, and
`ShowCommands Module`. Embedded applications can install a loader with
`POShell.SetLoader` and dispatch a command string with `POShell.ExecuteLine`.
With a loader installed, `Load Module` or `Shell.Load Module` calls it.

A parameterless command can read its arguments with
`Texts.OpenScanner(s, POShell.Par.text, POShell.Par.pos)`. The text contains the
command line. The zero-based position points to the first argument, or to the
end of the text when there are no arguments. The next dispatched command
replaces this context.

`POShell.Log` is a `Texts.Text`. Call `POShell.Init(put)` to log `Out` output
and forward it to a console or viewer callback. `POShell.SetLog(text)` attaches
a file-backed or array-backed text and starts at its current end. Keep its
descriptor and backing alive while attached. `POShell.ResetLog` returns to the empty built-in
2 KiB log. A full array log stops accumulating bytes while console output
continues.

Commands can also write to their own `Texts.Writer` and call
`Texts.Append(POShell.Log, W.buf)` to append the buffer to the log backing.
Subsequent `Out` output resumes at the new end. Run `make test-poshell` for
the argument, dispatch, and log tests.

## Task priorities

`COberon` now has `HiPri` and `LoPri` tasks with independent runnable and timer
queues. `InstallHi` and `InstallLo` choose a priority; `Install` inherits the
running task's priority, defaulting to low before scheduling starts. Both
priorities use private coroutine stacks. High tasks can block on channels,
and resume when communication completes. High `AltReceive` requires a
positive timeout; channels may connect different priorities.
LoPri Pause calls retain execution for up to two millisecond ticks before
rotating on the next Pause; blocking and ready HiPri work still schedule
immediately. See [Priorities.md](doc/Priorities.md) for dispatch, timers and
blocking rules.

For a single cooperative circular scheduler, select
[`COberonRR`](doc/RoundRobin.md) in the application's imports and rebuild
its libraries with the same alias. Every `Pause` advances the round and
the watchdog is serviced by Idle.

Run the round-robin ComsTime benchmark with one of these commands:

```sh
make comstime-rr-run                     # RISC5 with ORTool0
make cortexm-run CORTEXM_APP=ComsTimeRR   # Cortex-M with Thumbulator
make host-run HOST_APP=ComsTimeRR         # Native Host
```

The build stages the `COberonRR` imports of Channels and RS232 for this
benchmark. See [Performance.md](doc/Performance.md) for the comparison
with the original ComsTime.

## WatchDog timekeeping

`WatchDog.Seconds` starts at zero and increments every 1,000 millisecond
interrupts. `WatchDog.Milliseconds` exposes the fractional count, from 0 to
999, and resets to zero at each second rollover. Both counters continue while
the watchdog is disabled; watchdog resets and task slices do not set the clock.

Use `WatchDog.SetSeconds(value)` to set the seconds counter. This performs one
atomic integer store, preserves the millisecond fraction, and leaves interrupt
state unchanged. The value can also be moved backwards.

```oberon
WatchDog.SetSeconds(12345);
now := WatchDog.Seconds
```

`orp/tests/WatchDogTimeTest.Mod` checks rollover, fractional counting against the
hardware timer, setting seconds mid-second and backwards, and independence
from watchdog/slice control.

## UTC date and time

`DateTime.Now(text)` defaults to interpreting WatchDog.Seconds as Unix time
and produces the UTC ISO 8601 string `YYYY-MM-DDTHH:MM:SSZ`.
`DateTime.SetEpoch(year, month, day, hour, minute, second)` selects another
UTC base, without changing the WatchDog counter. Allocate `ARRAY DateTime.ISOSize OF CHAR`
(21 characters including the terminator). `DateTime.Format(unix, text)` formats
an explicit seconds offset relative to the selected base. See [DateTime.md](doc/DateTime.md) for examples, the signed
32-bit range, and tests.

## Flat SD-card filesystem

Use [flatsystem.py](doc/FlatSystem.md) to list, import, extract, rename, copy, or
delete files in a raw Flat filesystem image from the host.
For paired SD boot and application updates over TCP, see [BootUpdate.md](doc/BootUpdate.md).

The single-directory filesystem is split into `FlatDrive.Mod` (volume and
cache and common Get32/Put32 codecs), `FlatDir.Mod` (directory, caller-owned File records,
index lists and raw file I/O), and `FlatFiles.Mod` (typed I/O). FlatDrive calls SDCard directly.
The filesystem supports 19-character names in 20-byte name fields, byte sizes, WatchDog timestamps,
seekable File records, basic typed I/O, opaque byte buffers, linked directory
and two-level linked index pages, a reusable free-sector list, and four statically
allocated cached sectors. Cache housekeeping (sector, dirty, idx) is separate
from the SDCard.Sector buffer array; idx selects each buffer. FlatDrive exports mounted, capacity and directory
directly as read-only module variables. Volume headers and directories use native RECORDs in the shared
cache, without metadata serialization. Volume operations and shared status
are accessed through FlatDrive; raw file I/O uses FlatDir and typed I/O uses
FlatFiles. Files are
limited to 2,147,483,647 bytes. Directory entries are 32 bytes (31 per sector),
using filesystem format version 2; old version-1 volumes are rejected. See
[FlatFiles.md](doc/FlatFiles.md) for the API, format and integration instructions.
SDCard initializes automatically. `make filesystem` builds the production stack.
`make test` uses the matching in-memory/synthetic driver in orp/tests/.
`make test-sdcard` exercises the real driver in ORTool0 with `/s`; see
[SD-card integration tests](orp/tests/sdcard/README.md).

`Texts.Mod` provides raw character streams with readers, token scanners, and
formatted writers over `Files.File` or caller-owned character arrays. See
[Texts.md](doc/Texts.md) for the API and `make test-texts` for the ORTool0 tests.

## LZ77 file compression

Build the optional compressor with `make lz77`. See [LZ77.md](doc/LZ77.md)
for the file interface and stream format.

## Channels

[Channels.md](doc/Channels.md) describes the record rendezvous API and the
required ORP `/h` option for modules that define message record types.

```oberon
selected := Channels.AltReceive(inputs, 100);
IF selected # NIL THEN value := Channels.ReceiveInt(selected) END
```

Use the actual array entries as channel variables: each sender sends through
its corresponding inputs[i]. Channels are unidirectional, connect exactly one
sender and one receiver, and there is at most one channel per direction
between each pair of tasks. NIL means an empty channel, not a disabled input.
For low tasks, timeout 0 waits indefinitely when no sender is ready. High
tasks must supply a positive timeout, even when a sender is already ready.
With a positive timeout in milliseconds, it enters WaitQ in state waiting.
Expiry returns NIL if adr still contains AltWait when the receiver resumes.
A sender changes the marker to AltReady; Wake removes a receiver that is still
waiting from WaitQ before enqueueing it. Multiple arriving senders do not
wake an already-runnable receiver again. Negative timeouts assert.
A sender that arrives after expiry but before receiver resumption wins if it
changes the marker; this follows the requested adr-based rule. The selected sender is detached
from its slot, so ReceiveInt(selected) completes without suspension and other
ready senders remain available. See Channels.md and orp/tests/AltReceiveTest.Mod for the
full contract and example. The returned value is a one-shot selected sender,
not a persistent shared handle.

## Build and run

Build the Oberon-2 compiler from the feature-64bit-port branch of
https://github.com/pahihu/o2c. Build the numeric-case RISC5 compiler using
`make numcase` in Oberon07-tools/Oberon07, and the simulator using
`make ORTool0` in Oberon07-tools/Oberon0.
On Linux, pass `DYNEXPORT="--ldflags -Wl,--export-dynamic"` to these host-tool
builds and configure the host compiler's source/symbol redirection.

From this package directory:

```sh
make ORP=/path/to/Oberon07/ORP ORL=/path/to/Oberon07/ORL
ORTool0 Execute ComsTime.bin/i
make test ORP=/path/to/Oberon07/ORP ORL=/path/to/Oberon07/ORL \
  ORTOOL0=/path/to/Oberon0/ORTool0
```

Compilation uses /as, linking uses /i to initialize modules, and execution
uses /i to enable timer interrupts. `make run` uses that exact simulator
command. orp/tests/AltReceiveTest.bin is an additional standalone ALT example.


## Task field access and the two markers

Channels only reads exported Task fields. The current receiver's AltWait
marker is set through COberon.Submit(AltWait). A sender calls
COberon.WakeWithAdr(receiver, AltReady), which updates Task.adr inside its
owning module and conditionally wakes a sleeping/waiting task. It also permits
an already-runnable receiver, updating its marker without enqueueing it twice.

The receiver and sender are different Task records. After notifying the
receiver, SendInt assigns C := COberon.CurTask and then calls Suspend(dataAdr).
That Suspend writes the SENDER's adr. The RECEIVER's adr remains AltReady.
AltReceive tests that receiver marker on resumption to distinguish sender
arrival from unchanged AltWait after timer expiry. Other registered input
slots also still point to the receiver and must recognize AltReady when more
senders arrive before it resumes. The second marker implements this
adr-based timeout decision; it is not a data address.

## Validation

`make test` builds the runtime in the package directory and runs the suite in
`orp/tests/`. All current test sources live there; historical copies remain in
their existing orp/history/ and orp/experiments/ subdirectories.

AltSkipTest checks repeated empty polls without receiver registration or
scheduling, a ready final entry, selection in array order despite reverse
arrival order, preservation of unselected senders, channel reuse, a detached
sender remaining asleep until ReceiveInt, received values, and a one-element
array. A probe task checks that polling and immediate receives do not yield.

All current tests pass: SchedulerTest, SequenceTest (4,000 checked values),
WatchDogTest, AltReceiveTest (unlimited ALT), AltTimeoutTest, and AltSkipTest. The priority-specific tests are described in Priorities.md.
AltTimeoutInvalidTest deliberately produces trap #7 for a negative timeout.
Timed tests cover expiry and cleanup, observed waiting state, timer queue
removal at its head/middle/tail, no later duplicate timer wake-up, two arriving
senders, and sender arrival after timer expiry has queued the receiver. WakePreconditionTest must deliberately
produce assertion trap #7. The former AltInvalidTest, which rejected an
all-NIL input array, is removed because that is a valid waiting ALT here.

The ALT test verifies immediate readiness in the last entry; cleanup of empty
entries before it; actual receiver suspension; two senders arriving before
receiver resumption without double Wake; selection and detachment; retention
of the other ready sender; repeated channel use; timer-delayed arrival; and
non-suspending consumption, including after one deliberate receiver yield.

## ComsTime baseline before LoPri time slicing

The pre-slicing runtime measured **122.105 us per iteration**, approximately
30.526 us per channel communication plus context switch. Moving the TimerCheck
queue guard to its call sites and reversing AltReceive's selection condition
produced the same iteration mean as the immediately preceding version.
See [Performance.md](doc/Performance.md) for that comparison, settings and raw logs.
Those measurements predate LoPri time slicing; this revision has not been
benchmarked again.

## Historical ComsTime measurement (before task priorities)

The original benchmark source is unchanged: ten runs of 20,000 iterations.
All optimized runs use the same compiler/settings and simulated 12 MHz clock,
with cache disabled and timer interrupts enabled. Times are simulated CPU
times, not host wall time. This measures ordinary SendInt/ReceiveInt traffic;
ComsTime does not itself execute ALT.

| Version | Mean iteration |
|---|---:|
| Original uploaded runtime | 113.955 us |
| Optimized runtime before ALT | 91.225 us |
| Previous polling ALT with shared descriptors | 102.920 us |
| Supplied suspending ALT before timeout extension | 91.975 us |
| Current timeout-capable ALT | 95.070 us |

The pre-priority version was 7.63% less time than the prior
polling/shared-descriptor version and 3.37% more than the
untimed suspending ALT version. The ordinary message path now checks both
ALT markers, and Wake supports waiting-task cancellation. ComsTime itself
still does not execute ALT. This is not an ALT latency measurement.

Pre-priority timed total: 19,014 ms over 200,000 iterations; mean 95.070 us.
Whole-program clocks: 240,216,267; instructions: 148,713,310.
Counters include startup, output and the final one-second wait. Means are
computed from ten millisecond measurements, not the benchmark's truncated
integer-microsecond display. All runs enable timer interrupts.

Current test sources, build outputs and logs are in orp/tests/ (logs in orp/tests/results/).
Archived benchmark output remains in orp/results/. orp/tests/AltTimeoutTest.bin is built
as a standalone timed-ALT example. orp/history/untimed-alt/ preserves the previous
API and sources. orp/history/polling-alt/ and orp/history/before-alt/ preserve older
variants. Their measurements apply to their own sources, not this default.
channels.patch shows the Channels change from the upload; scheduler.patch
contains all three modified runtime modules.

## Toolchain revisions

* Oberon07-tools: 58f934c8abb47ac525abbc02eeda66e026fab10f
* o2c feature-64bit-port: 8c8f1960fa11e2b8c0e41e4631bc1648efae1704

No compiler/simulator code was modified for measurement. The uploaded
baseline used /ip for interrupts and profiling; profiling does not change
simulated clock accounting. The current run used exactly /i.

Pre-priority ComsTime.bin SHA-256:
`57ab112f5182cc62ad6da58c523c018ed286df1f02dedd87eaccf2cb7a1ba958`

## ESP8266 TCP networking

See [TCPNet.md](doc/TCPNet.md) for the static-memory cooperative TCP client, UART
requirements, task API, example, and `make network` / `make test-tcpnet`.

## dBase III Plus DBF/DBT

[DBF.Mod](Lib/DBF.Mod) supports C, N, L, D and M fields over FlatFiles, with
caller-owned static table buffers, zero-based field access, and linear
case-insensitive field-name lookup. Numeric fields use INTEGER or REAL according
to precision; dates use DateTime.Date; memo text uses standard 512-byte DBT
blocks. See [DBF.md](doc/DBF.md) for the complete API, limits and examples.
[DBFIndex.Mod](Lib/DBFIndex.Mod) provides one optional `.IDX` sidecar with callback-calculated keys up to 100 characters,
exact lookup, ordered traversal and automatic updates on record writes.
See [DBFIndex.md](doc/DBFIndex.md) for the API and module migration.
`make filesystem` builds core DBF without DBFIndex; `make dbf-index` adds the
optional index module. DBFIndex.Open/Create inject housekeeping hooks into the
specific table; DBFIndex.Close removes them. `make test` includes DBFTest, DBFInteropTest and
DBFIndexTest, generic-hook and optional-index tests, plus an isolated DBF-only
compile/link/run with all DBFIndex files absent. `make test-sdcard` also tests index persistence across emulator
processes and independently checks the index bytes from the SD image.

DBF index build tools: Oberon07-tools `61512d6787b9dd6a78792ccba31a29ba9d91492b`,
refreshed from upstream with no local source patches. See [DBF-validation.md](doc/DBF-validation.md).

File I/O uses caller-owned FlatDir.File records passed by VAR. Open calls Init
internally; first Create requires explicit FlatDir.Init. Open/Create fill the supplied record and report status in FlatDrive.res;
f.open replaces NIL checks. Close an active record before calling Open.
FlatDir has no file-handle allocation, pointer lists, pools or lease tracking.

### FlatDir seek index and filesystem version 3

Open files retain the current root/leaf sector and page indices. Seek resumes
from the cached root using its next/previous links. RootPage and LeafPage
records overlay cached sectors; no heap allocation is added. Root pages now
contain 253 leaf pointers and a previous link, so FlatDrive.FormatVersion is 3.
Older volumes must be recreated or migrated using the previous implementation.
See FlatFiles.md for the layout and FlatDirIndexTest for cache-eviction and
bidirectional-seek regression checks.

### Filesystem status commands

FlatDrive.Sync/Format/Mount/Unmount and FlatDir.Create/Open/Remove/Seek/Delete
are commands; check FlatDrive.res after each call. Predicate BOOLEANs and
raw byte counts are retained. FlatFiles exports res, copied from FlatDrive.res
after every typed read/write; typed transfer BOOLEAN results are retained.
All DBF/index callers and filesystem tests use the new command API. The disk
format remains version 3.

### Record and array assignments

DBF.Create copies whole Field records directly using
`t.fields[i] := definition[i]`. Use Oberon07-tools commit 84094a3 or later,
which fixes ORP's record-array-element type-test bug. The CopyField workaround
has been removed. DBFIndex saves/restores its record buffers with whole-array
assignment. See DBF-validation.md for the assignment audit and validation.

### DBF and DBFIndex status commands

Table, record, field, index and navigation operations are commands. Check
DBF.res or DBFIndex.res immediately after the call. Their private status
helpers and forwarding wrappers follow the same convention. FieldIndex still
returns an INTEGER, hooks return INTEGER status codes, and key callbacks fill
their VAR output. Examples and tests use explicit module-status checks. The
disk formats are unchanged; see DBF.md and DBFIndex.md for migration examples.

### Shared SPI and optional RTC

`SPI.Mod` drives the shared SD/DS3234 bus. `RTC.Mod` exposes `GetHMS`,
`GetDMY`, and the packed `Clock` value. `ComsTime` calls `RTC.SetEpoch` at
startup. See [RTC.md](doc/RTC.md) for time conventions, absent-device behavior,
and the ORTool0 patch.

## TCP listener and SCP server

`TCPNet.Listen` and `TCPNet.Accept` provide one inbound TCP connection
at a time. See [TCPNet.md](doc/TCPNet.md) for listener lifecycle and timeout
semantics. [SSHCrypto.md](doc/SSHCrypto.md) covers the Curve25519 exchange,
HMAC-SHA-256 packet MAC, footprint, and simulator tests. 


Build the SCP endpoint with `make ssh-server`. It authenticates passwords
from `ssh.users` on FlatDrive and transfers one file per connection using
legacy SCP (`scp -O`). See [SSHServer.md](doc/SSHServer.md) for provisioning and tests.

Build the interactive SSH client with `make ssh-client`. It opens a VT100
shell over TCPNet using a pinned Ed25519 host key and password
authentication. Build the SCP client with `make scp-client` for large-memory
RISC5 or `make cortexm CORTEXM_APP=SCPClientDevice` for Cortex-M0. It uploads
and downloads single files between a Flat card and a remote SSH server.
See [SSHClient.md](doc/SSHClient.md) for the serial companion and module APIs.

### HTTP daemon

`make http-server` builds `HTTPDevice.bin`. The HTTP/1.0 endpoint supports
registered path prefixes, linked Oberon commands, and US-ASCII static files
with the `pub` prefix. POST bodies are streamed to temporary FlatDir files with
a configurable 12 KiB default limit. Applications can enable files and POST
independently. See [HTTP.md](doc/HTTP.md) for registration, sizes and tests.

[HTTPXmlRpc](doc/HTTPXmlRpc.md) exposes allowed Oberon commands at
`/rpc2`. [XmlRpcClient](doc/XmlRpcClient.md) calls remote XML-RPC endpoints
through TCPNet. Both use the shared `XmlRpc` value parser.

The [DBF web handler](doc/DBFWeb.md) browses and edits catalog-listed tables at
`/dbf/`, using the exact FlatDir catalog filename `pub.tables.dbf`.

The [WebSocket build](doc/WebSocket.md) provides a version 13 echo endpoint at
`/ws` and omits the static-file and POST handlers.
Build it with `make websocket-server` and test it with
`make test-websocket-server`. The guide includes a TLS proxy configuration.

The [MQTT client](doc/MQTT.md) supports QoS 0, 1 and 2 over TCPNet. Build its example with
`make mqtt-client` and run the wire tests with `make test-mqtt-client`.

## Modbus slaves

[Modbus.md](doc/Modbus.md) documents the common callbacks and the ASCII, RTU,
and TCP transports. Build the examples with `make modbus-slave` and
`make modbus-tcp-slave`. Validate them with `make test-modbus` and
`make test-modbus-tcp`.

## UDP over ESP-AT

[UDPNet.md](doc/UDPNet.md) describes the standalone UDP driver, its datagram
API, and the ORTool0 patch for host UDP sockets. Build with `make udpnet`
and test with `make test-udpnet` against the rebuilt simulator.

[SNTPClient.md](doc/SNTPClient.md) covers the optional SNTP client and one-shot UTC
clock sync over UDPNet. Build the example with `make sntp-device` and exercise
it over loopback UDP with `make test-sntp`.

### Modbus master

[ModbusMaster.md](doc/ModbusMaster.md) documents the serial and TCP command
interfaces and ASCII, RTU, and TCP downstream routing. Build the example
with `make modbus-master` and test it with `make test-modbus-master`.

### Modbus relay network

[ModbusRelay.md](doc/ModbusRelay.md) documents dotted slave addresses, the
`RELAY` and `TREE` commands, TCP and indexed UART child links, and heartbeat
reconnection. Build the example with `make modbus-relay`.

## Dynamic modules and heap collection

Run `make dynamic-shell` for the SD-backed console. Use `Load Module` to
load an ORP object, then `Module.Command` to invoke an exported command.
Applications can call `Modules.Load` directly. [Modules.md](doc/Modules.md)
covers media setup, memory limits, and collection. Run `make test-dynamic`
for the loader, collector, and Files wrapper regression tests.

DynamicConsole also accepts `Edit <filename>`. It loads the VT100 terminal
interface and SEditor from SD on the first use. See [SEditor.md](doc/SEditor.md)
for setup and key bindings.


## JSON

[JSON.Mod](Lib/JSON.Mod) validates JSON and returns byte spans for values and
object keys. See [JSON.md](doc/JSON.md) for path syntax and iteration.
Run `make test-json` for the ORTool0 tests.

## REAL math

Import `Math` for the shared Oberon implementation of `sqrt`, `exp`, `ln`,
`sin`, `cos`, and `arctan`. `MathConst` supplies the function parameters
and exported constants in binary32 or binary64. Select `IMPORT Math := MathLib`
for single-precision C math on Cortex-M or the host, or
`IMPORT Math := MathLibL` for double-precision C math on the host.
Trigonometric arguments and the result of `arctan` use radians.
See [Math.md](doc/Math.md) for supported domains and precision measurements.
Run `make test-math` to reproduce the ORTool0 check.

### REAL formatting

`Reals.RealToStrF(x, digits, s)` writes fixed-point text.
`Reals.RealToStrE(x, digits, s)` writes engineering notation with an exponent
that is a multiple of three. For example, `12500.0` with two fractional digits
formats as `+12500.00` or `+12.50E+03`, respectively.

`digits` is the number of fractional places, clamped to 0–149 for binary32
and 0–1074 for binary64. RISC5 and Cortex-M use binary32. The 64-bit ORPC host
uses binary64. Both routines round the exact native REAL value to the nearest
result, with ties away from zero. Engineering exponents have at least two
digits. A buffer of `Machine.RealTextSize` characters holds any result,
including the sign and `0X` terminator. A shorter buffer receives an empty
string when the complete result will not fit and the buffer has room for
the terminator. Special values format as `+Inf`, `-Inf`, or `NaN`.

`OutReals.Fixed(x, digits, width)` and `OutReals.Real(x, digits, width)` format
through `Reals` and print through the configured `Out` callback. `width` is a
minimum field width with padding on the left. The formatting tests compare
both `OutReals` outputs against exact decimal reference strings. They cover
rounding, signed zero, subnormals, infinities, NaN, and fields narrower
than, equal to, or wider than the output. Run `make test-reals` for ORTool0,
`make cortexm-test` for Thumbulator, or `make host-test` for the native host.
