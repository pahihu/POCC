# Project

POCC is an Oberon-07 package for RISC5, Cortex-M0/Thumbulator and native ORPC
host targets. It contains the coroutine scheduler in COberon, CSP channels,
a flat filesystem,
ESP8266 TCP/UDP networking, a serial console, a DS3234 RTC driver, an SSH
client, an SCP server, HTTP, WebSocket,
MQTT, JSON parsing, Modbus ASCII/RTU/TCP slaves and master, and DBF/DBT
database support
with optional DBFIndex. It also includes a combined serial and Flat SD
boot PROM and a host image tool. Keep `LICENSE.Project-Oberon.txt` and the
provenance notes in README.md with the package. The bundled v98 license
review describes that archive.
Put top-level applications in the package root. Edit reusable code in `Lib/`
and platform modules in `Lib/RISC5/`, `Lib/CortexM/` or `Lib/Host/`. RISC5 tests copy
selected reusable sources from `Lib/`, so edit the originals. The `orp/`
directory holds RISC5 tests, results, and simulator material. Cortex-M builds
and tests are documented in `cortexm/README.md`. Native builds and tests are
documented in `host/README.md`.

# Documentation

- Put current module descriptions and related notes in `doc/`. Keep the
  package overview and license material at the root. Keep platform setup
  readmes and historical snapshots alongside their sources.
- Update relative Markdown links when moving guides. `make docs` uses Python
  and Pandoc to regenerate the offline site at `doc/html/index.html`.
  Update the Markdown or Oberon source and regenerate the HTML after API
  changes.
- The reference covers top-level applications and `Lib/`, including
  platform variants. Keep cross-module guide mappings in `doc/build.py`
  when a guide covers more than its namesake module.

# Oberon-07 language and compiler usage

- Use whole-record assignment when the source and target have the same record
  type. DBF.Create accepts `Field` definitions and stores `FieldDesc` records
  in the table. Validate the INTEGER length and precision before storing bytes.
- Whole-array assignment is valid for the same array type, or arrays with the
  same length and base type. For ARRAY OF CHAR assignment, the target length
  must be at least the source length. An open-array parameter retains its
  actual length; do not assume that a short string has a short declared array.
- Keep a loop when copying only part of an array, converting base types, or
  copying elements from a shorter array into a longer non-CHAR array. DBF's
  definition is an open ARRAY OF Field and can be shorter than Table.fields.
- Arrays and records are passed by reference by this compiler. VAR parameters
  permit modification; non-VAR parameters are read-only. Respect the static
  and dynamic type restrictions of VAR record assignment; do not use it to
  slice an extended record into a base record.
- Exported variables and exported record fields are read-only to importing
  modules. Use owner-module procedures or appropriate VAR parameters for
  mutation. Export state directly for reading instead of adding trivial
  getters, e.g. FlatDrive.mounted rather than IsMounted().
- Preserve named type aliases where shared record/array identity matters.
  Similar-looking record declarations are not interchangeable record types.
- Every Oberon-07 string stored in an ARRAY OF CHAR must end in 0X.
  Procedures that scan valid strings can stop at 0X without checking LEN(s)
  on each iteration. Use LEN for destination capacity, reserve space for
  0X when truncating, and validate termination before treating external
  character buffers as strings.
- Reuse DBF.Fill(VAR data: ARRAY OF BYTE; value: BYTE) for complete constant
  fills in DBF/DBFIndex; it obtains the array length with LEN and preserves
  module status. Use DBF's private FillRange for partial BYTE spans, and
  fill CHAR arrays directly. Preserve the exact bounds of each partial fill.
- Keep SYSTEM in hardware drivers and code that needs platform-specific
  operations, such as memory views, register access, or bit representation.
  The DBF, DBT, IDX, and boot journal metadata use explicit byte codecs.
  Preserve their existing little-endian offsets and reserved bytes.
  Files and FlatFiles use representation conversions for REAL and SET I/O.
- Use logical RECORDs for structured metadata and explicit byte codecs
  for shared disk layouts. ORPC places a type tag in native records.
  Keep SDCard's BYTE-array buffer parameter conventions.
- SYSTEM.COPY's count is in 32-bit words in this RISC5 toolchain, not bytes.
  Do not substitute a byte count. Preserve alignment and exact object sizes.
- PROCEDURE* and interrupt declarations are compiler extensions used here.
  Keep them when editing existing low-level code. Inspect generated code or
  profile it instead of assuming that ORP caches repeated address calculations.

# Unused declarations

- `COberon.NofTasks` is the active task counter. The old `NofLoops` and
  `NofPauses` counters are present in historical profiling snapshots.
- When auditing a variable for writes, account for `VAR` parameters,
  `SYSTEM.GET`, `CLEAR`, and writes through pointers or addresses.
  Task descriptors, coroutine stacks and receive buffers are often filled
  by the procedures they are passed to.
- Check procedure values passed to callbacks, scheduler tasks and interrupt
  registration, along with direct calls. Assignments that discard function
  results can still carry side effects. ORP requires a result destination
  when calling a function for its side effects.
- Rebuild importing modules when removing an export. ORP records imported
  symbol keys in object files.

# Cooperative round-robin scheduler

- `COberonRR` provides the same exports as `COberon`. Use one scheduler
  throughout an application's import graph. Keep the idle task in the
  circular list. Self-removal switches immediately, scanning from the
  removed task's predecessor. The call returns if the task is reinstalled.
- Skip parked tasks. Run timed waiters on their turns so they can check
  their own deadlines. Keep watchdog servicing in Idle and use no slice
  budget in this scheduler.

# Channels

- Channels.Send and Channels.Receive rendezvous over equal-length INTEGER
  arrays. Each channel has one sending and one receiving endpoint. Keep
  both arrays live until the calls return. For AltReceive, consume the
  selected sender with Channels.Receive on the returned handle.
- All targets use `Lib/Channels.Mod`. Its `Message` aliases `RecordInfo.Base`.
  The RISC5 RecordInfo adapter captures the hidden type tag in R1 at entry.
  Compile RecordInfo and all RISC5 modules defining channel message types
  with ORP `/h`, so descriptors use the unrounded size plus
  `Machine.RecordOverhead`. The ORPC adapter reads the in-record tag and
  uses `Machine.WordSize` for the descriptor offset and copy length.
  Compare the two tags before copying the record.
- CollatzBench uses record rendezvous, per-worker channels and one DBF-owning task. Run
  make test-collatz to verify every persisted cache row in a disposable image.
- TCPChannel uses one TCPNet listener on port 1978 for four logical channels.
  Keep one inbox and waiter per channel ID. Release the TCP connection after
  queuing a message so other channels can progress. A token query reports
  completion only after the local receive, preserving rendezvous semantics.
  Use the explicit byte payload in TCPChannel.Message for application records.
  Run `make test-tcp-channel` with `TCP_CHANNEL_TARGET` set to `risc5`,
  `cortexm`, or `host`.
- UDPChannel uses UDPNet's single socket for four incoming IDs. Preserve
  acknowledgment after consumption and deduplication per channel. Run
  `make test-udp-channel` with `UDP_CHANNEL_TARGET` set to the test target.
- MemShareChannel is a native host module. Keep one shared mailbox per
  destination node and channel, hold the node ID lock for the process lifetime,
  and acknowledge only after a receive consumes the mailbox. Native lock attempts
  must stay nonblocking so waiting tasks can yield. Run `make test-memshare-channel`.

# REAL math

- `Lib/Math.Mod` implements the software functions on all targets. Keep the
  exported names in `Lib/MathConst.Mod` and `Lib/Host/MathConst.Mod` aligned.
  The former provides binary32 constants. The latter provides binary64 limits
  and range-reduction splits. Keep the RISC5 split constants in exact
  hexadecimal REAL notation since ORP's decimal conversion can round them.
- The C-backed math modules expose the same lowercase function names and
  constants as `Math`. Existing import aliases can select an implementation.
- On the host, `MathLib` must call the C float routines through REAL ABI
  adapters. `MathLibL` calls the double routines. On a 64-bit host the
  single-precision constants must be exact binary32 values widened to REAL.
- Run `make test-math` and `make test-reals` for RISC5. `make cortexm-test`
  and `make host-test` also run both checks at native REAL precision. The
  tests compare Math and OutReals outputs with decimal reference values.
  See doc/Math.md for domains and accuracy.

# JSON

- UTF8.Feed takes one byte and returns a scalar or the more/invalid status.
  UTF8.Init accepts NUL. MQTT selects UTF8.rejectNul with InitOptions and
  WebSocket uses the default. Keep JSON escape and DBF invalid-byte policies
  in their callers.
- JSONParser owns the shared JSON token routines. DBFImportJSON uses these
  routines incrementally with a FlatFileRiders.Rider. Keep DBF type checks,
  numeric conversion and the memo validation pass in the importer.
- Keep JSON.Mod heap-free. The scanner uses one bit per open container in
  a RISC5 SET, with a limit of 32 nested arrays or objects. Opening a 33rd
  returns JSON.maxDepth. The scanner uses constant stack space with respect
  to nesting depth.
- JSON accepts a VAR Riders.Rider for the document. A single positional
  read callback supports both forward scans and revisiting spans. Search and
  Validate start at rider.pos. JSON operations leave rider.pos in place.
  StringRiders borrows a caller's ARRAY OF CHAR. FlatFileRiders borrows
  the file descriptor through FlatFiles.FileView and uses FlatDir.ReadAt
  with a 256-byte buffer and an independent rider cursor. Keep both sources
  alive and their contents unchanged while the rider is in use.
- Search and Iterate return zero-based byte positions and lengths into the
  rider's source, including for UTF-8. Keep the source bytes valid while
  using the spans. Value spans cover the complete token and exclude
  surrounding whitespace. Object key spans omit the quotes. Array items
  report keyPos = -1 and keyLen = 0. Extract copies raw bytes, preserves
  escapes and appends 0X. A short destination returns partial without writing.
- Call Validate successfully before Search. Reuse validation for the same
  contents and start offset. Bracket indices are one-based, an empty path
  selects the root, and object segments compare decoded keys. Use Iterate for empty keys or keys with path separators.
- Start Iterate at the opening brace or bracket of a validated container.
  Reuse its updated cursor, which points to the next comma or closing
  delimiter. Check JSON.res after each call. The next JSON operation
  overwrites it.
- Run make test-json after parser changes. The tests cover 32- and 33-level
  nesting, incomplete and illegal input, UTF-8 and escaped keys, span
  boundaries, iteration and extraction. They also exercise file buffering
  and a custom reader's errors. See doc/JSON.md for the caller API.

# Toolchain and build

- ORP, ORL and ORX are in the Oberon07 directory of Oberon07-tools. ORTool0
  is in Oberon0. See `oberon07-tools-revision.txt` for the tested revision.
  https://github.com/pahihu/Oberon07-tools
- ORP's `(*$K+*)` stack checks read the active stack bottom at address 8
  and raise trap 10. Main initializes that word for its startup stack.
  COberon uses private coroutine stacks and does not switch the limit word.
  Keep the option disabled for procedures that run on those stacks.
- ORPC supports `(*$K+*)` with `cortexm/toolchain/orpc-stack-check.patch`
  applied to the pinned tools. The C check reads the active stack bounds
  after the C prologue. Run `make test-orpc-stack` on Cortex-M or with
  `STACK_TARGET=host` after changing the compiler or stack adapters.
- Apply `cortexm/toolchain/orpc-check-options.patch` after the stack-check
  patch. Uppercase ORPC options in the source suffix set defaults per
  input and its import graph. `A`, `C`, `P`, `T`, and `X` disable checks,
  `K` and `V` enable checks, and `C` controls only `P`, `T`, and `X`.
- Apply `host/orpc-armv5te.patch` after the check-options patch for
  `/v5`. Keep ARMv5TE on the 32-bit Linux host ABI and use the soft-float
  Linux toolchain for C objects and linking. Build POCC applications with
  `make host HOST_TARGET=armv5te`.
- Build ORP with `make numcase`. Use upstream commit
  `84094a353a7f1705fa1686d99d8cfe67f84b6e03` or a revision containing its fix.
  It fixes the false-positive type test on record-array-element assignment in
  ORP.AP.Mod and ORP.NW.Mod. Direct Field record assignment is supported;
  do not reintroduce the removed CopyField workaround or disable runtime checks.
  A generic "cannot assign entire extensible record" warning can still appear;
  it is not evidence that the old false type-guard trap remains.
- The compiler/simulator are written in Oberon-2. Build them using
  https://github.com/pahihu/o2c/tree/feature-64bit-port.
- Oberon-2 tool build prerequisites: Git, GNU Make, GCC, and Boehm GC development files.
  Debian/Ubuntu: `sudo apt-get install build-essential git libgc-dev`.
  The GC runtime library alone is insufficient for linking with `-lgc`.
- Distinguish target Oberon-07 integers from host o2c types. Under o2c, INTEGER
  is 4 bytes and LONGINT 8 bytes on a 64-bit host; they are 2 and 4 bytes on a
  32-bit host. C.int results require the compatible host type (LONGINT in the
  existing wrappers). LONGINT increments require a LONGINT increment operand.
- Do not hard-code a previous assistant session's absolute toolchain paths.
  Pass ORP, ORL, ORX and ORTOOL0 to make as needed.

| Command | Purpose |
| --- | --- |
| `make all` | Compile and link `ComsTime.bin`. |
| `make host-run` / `make host HOST_APP=POShellConsole` | Run native ComsTime or build a selected host application. |
| `make host-test` | Check native scheduling, persisted DBF data, filesystem modes, TCP/UDP, WebSocket and crypto vectors. |
| `make cortexm-run` / `make cortexm-test` | Build and run a Cortex-M0 application or run the Thumbulator tests. |
| `make prom` | Compile BootLoad.Mod with ORP, convert it with ORX and enforce the 512-word PROM limit. |
| `make shell` | Build the standalone serial console, ShellConsole.bin. |
| `make poshell` | Build the Project Oberon-style serial console, POShellConsole.bin. |
| `make dynamic-shell` | Build DynamicConsole.bin, SEditor.rsc and VT100.rsc. |
| `make test-seditor` | Exercise the editor and workspace in direct and PROM-booted consoles. |
| `make test-poshell` | Verify command arguments, dispatch, and log backings in ORTool0. |
| `make test-texts` | Verify text streams, scanning, and append behavior in ORTool0. |
| `make test-reals` | Compare REAL formatting with a host decimal reference and check field padding. |
| `make dbf-index` | Build production filesystem, DBF and optional DBFIndex. |
| `make test` | Run unit tests, expected-trap tests, DBF memory checks and the isolated DBF-only build. |
| `make collatz-bench` / `make test-collatz` | Build the Collatz workload or verify its saved DBF on a disposable image. |
| `make test-json` | Exercise JSON validation, depth limits, search, iteration and extraction in ORTool0. |
| `make test-rtc` | Verify the RTC against host UTC and interleave SD traffic. |
| `make test-sdcard` | Run real SD/SPI driver integration in ORTool0 and host image checks. |
| `make test-flat-host` | Verify flatsystem.py commands and host/guest I/O across the second FlatDir index root. |
| `make test-tcpnet` | Build TCPNet and test stream I/O, the listener, and receive-ring ownership. |
| `make udpnet` | Build the standalone UDPNet module and its ESP-AT UART dependency. |
| `make test-udpnet` | Test datagram I/O across real host IPv4 sockets using ORTool0. |
| `make test-sntp` | Build the SNTP example and test reply matching, rollover, timeout and UTC sync over ORTool0 UDP. |
| `make ssh-server` | Build SSHDevice.bin and enforce its 112 KiB image limit. |
| `make test-ssh-crypto` | Run AES-CTR and SSH crypto vectors in ORTool0. |
| `make ssh-client` | Build SSHClientDevice.bin and enforce its 108 KiB image limit. |
| `make test-ssh-client` | Check SSH terminal traffic, rekey, host-key mismatch and failed authentication. |
| `make scp-client` | Build SCPClientDevice.bin for large-memory RISC5. |
| `make test-scp-client` | Check legacy SCP in both directions on RISC5, Cortex-M0, or native Host. |
| `make test-ssh-server` | Run OpenSSH SCP interop against the RISC5 endpoint. |
| `make test-http-server` | Build HTTPDevice.bin and run HTTP and DBF web form tests. |
| `make test-websocket-server` | Build WebSocketDevice.bin and exercise the HTTP upgrade and frame handling. |
| `make test-mqtt-client` | Build MQTTDevice.bin and exercise the MQTT wire protocol. |
| `make modbus-slave` | Build the standalone UART example, ModbusDevice.bin. |
| `make test-modbus` | Exercise Modbus ASCII/RTU UART traffic and deterministic framing boundaries in ORTool0. |
| `make modbus-tcp-slave` | Build the standalone TCP slave on port 502. |
| `make test-modbus-tcp` | Build the TCP slave and test MBAP framing and callbacks over ORTool0 TCP streams. |
| `make modbus-master` | Build ModbusMasterDevice.bin, whose default controller listens on TCP port 1502. |
| `make test-modbus-master` | Exercise both command interfaces and all downstream transports with the ORTool0 listener patch. |
| `make modbus-relay` | Build the Modbus relay device, with per-node configuration in ModbusRelayDevice.Mod. |
| `make test-modbus-relay` | Exercise a three-master TCP tree, child restart and an indexed UART link. |
| `make boot-update` | Build the SD selector, TCP boot manager and confirming example application. |
| `make test-boot-update` | Boot the real PROM in ORTool0 and exercise TCP staging, promotion and rollback. |

For code changes, run the relevant build and tests. ORP/ORL output must also be
checked for FAILED, compilation/link errors and unexpected traps; do not rely
only on the process exit code. Some tests deliberately expect TRAP #7. Keep
runtime checks enabled for validation (the package uses Compile /as). Do not
claim a test passed unless it was run against the resulting sources/binaries.
Documentation-only changes do not require rebuilding or rerunning simulators.

# Native ORPC host

- Set `OCG_RUNTIME_DIR` to the Oberon07-tools `ORPC/` directory and override
  `ORPC` when the compiler executable lives elsewhere. `host/build.sh`
  stages the selected sources under `build/host/<module>/sources/` before
  translating. ORPC searches beside the importing source first, so preserve
  the staging step when shared modules need host overrides. ORPC emits the
  static tables in the main module's C when the application imports
  `ModuleInfo` with the two table bindings. Keep command selection in the
  compiler's declaration pass and use the generated makefile to refresh
  the tables after dependency edits. See `host/README.md` and `orpc.host.red`.
- Host shared builds use ORPC `/bd` for the application and `/d` for
  add-ons. Link each Oberon module as its own library. Reuse the shared
  scheduler, native adapters, globals and record tags across imports.
  Keep `Modules.Load` and the generated `ocg_shared.h` entry ABI in sync.
  The libraries live beside the executable and stay resident after a
  successful load. Run `python3 -B host/tests/shared_modules.py` after
  changing this path.
- Keep the `pocc_` C runtime names synchronized with their Oberon external
  bindings. ORPC recognizes `pocc_module_root` and `pocc_module_command`.
  Use the compiler patch at `host/orpc-shared-modules.patch` for the Host
  `ModuleInfo.InstallCatalog` startup hook.
- Keep host-specific Oberon modules in `Lib/Host/` and native adapters in
  `host/`. ORPC uses pointer-width `INTEGER` for this target and binary64
  `REAL` on 64-bit hosts. Preserve binary32 REAL, little-endian 32-bit
  integers and sets, and signed 32-bit compressed numbers at file boundaries.
  Use `Float32` for disk REAL conversion and `Word32` where a hash needs a
  32-bit rotate or load.
- Host `FlatDrive.Mount` resolves an existing directory from `FLATDIR` or
  the current directory. `FlatDir` opens regular native files by a single
  name. Preserve caller-owned file records, positional reads, native file
  identity for alias checks, and mount lifetime until all files close.
  `Files.Register` publishes a staged file by a same-directory rename.
- Host `TCPNet` and `UDPNet` can run concurrently. The OS owns the receive
  queues. TCP is nonblocking with background DNS, five generation-stamped
  links and one accepted connection at a time. The listener binds all IPv4
  interfaces. UDP has one IPv4 endpoint and returns the sender address and
  port. Use the native loopback regression when changing either backend.
- Keep the caller's task descriptor and stack storage alive through
  suspensions and reinstalls. The host runtime uses POSIX contexts on
  Linux/macOS and OS-managed fibers on Windows. Host watchdog deadlines are
  checked at cooperative scheduler checkpoints.
- COberon checks the stack's minimum size. RISC5 Coroutines.New checks word
  alignment for the buffer address and length. The Cortex-M and host
  runtimes align their own data within the caller's byte array.
- The v135 host suite passed on Linux with Oberon07-tools `f328d83ee4a2`.
  It checked both filesystem modes, all 251 Collatz DBF rows, TCP/UDP
  loopback, a WebSocket handshake, and the SSH crypto and AES-CTR vectors.
  RISC5 Collatz and crypto regressions passed with the same tools checkout.
  Windows and macOS still need runtime verification.

# Cortex-M0 and Thumbulator

- Use the upstream Oberon07-tools and Thumbulator revisions listed in
  `cortexm/README.md`. Those revisions include the POCC command-table
  bindings and the Thumbulator UART and instruction changes.
  Build guest firmware with `arm-none-eabi-gcc` and Thumbulator with
  `cosmocc` or a native POSIX C compiler.
- Use Thumbulator's block-based IDE image interface for storage. The second
  UART uses TX at `0xE0000040`, RX at `0xE0000044`, and status at
  `0xE0000048`. Status bit 0 is RX-ready and bit 1 is TX-ready.

# Memory and filesystem conventions

- GateMateA1 RISC5 builds use 112 KiB of BRAM or 8 MiB of PSRAM. The PROM
  hands the detected limit to Main. For ORTool0 direct bin loads, `l` selects
  8 MiB with a 128 KiB static region, a 64 KiB stack and an 8,000 KiB heap.
  `n` and `m` both select no heap. See orp/simulator/README.md.
  Keep filesystem caches, file handles and network state in fixed or caller-owned storage.
- COberon.NewTask takes a caller-owned TaskDesc and returns a Task pointer.
  Pass a dedicated, word-aligned byte array to Install, InstallHi or InstallLo.
  Keep both objects alive across Remove and reinstall; a removed task can
  resume on the original stack.
- A borrowed VAR parameter or storage view remains owned by the caller.
  Keep the backing storage accessible and at a stable address for the
  borrower's entire use, including coroutine suspensions. A stack local
  is valid while its owning procedure activation stays live. Release
  every borrowed view before that activation returns or the owner
  reuses the storage.
- The RISC5 and Cortex-M sector backend sizes its static cache from
  FlatDriveConfig.MaxCache (four by default, at least one). D.Address returns
  a temporary view valid until the next cache fetch. Store sector numbers
  and indices in File records. Let FlatDrive track dirty sectors.
- FlatDrive owns volume allocation/cache; FlatDir owns directory and raw file
  operations; FlatFiles owns typed I/O. DBFIndex is optional: DBF must build and
  work without importing or linking DBFIndex. Its public names omit a redundant
  Index suffix, e.g. DBFIndex.Open.
- FlatDir decodes directory entries into DirectoryEntry records using the
  existing 32-byte disk encoding. Root and leaf links are read and written
  one word at a time through FlatDrive. Preserve reciprocal root links,
  cross-root leaf links, and invalidation when the file's head changes.
- Current disk format is version 3: 1024-byte sectors; 20-byte Name (at most
  19 characters plus 0X); 32-byte directory entries; 253 leaf addresses per root
  and 254 data addresses per leaf. On-disk INTEGERs are 32-bit little endian.
  A root covers 253 * 254 data sectors. Change the format version and tests
  whenever an incompatible on-disk layout change is necessary.
- FlatDir.File is a caller-owned RECORD. Init before the first Create; Open
  initializes it internally. Close an active file before reusing its record.
- FlatDrive.Sync/Format/Mount/Unmount and FlatDir.Create/Open/Remove/Seek/Delete
  are commands with no BOOLEAN return. Check FlatDrive.res immediately after
  calling them. Predicates retain BOOLEAN results; raw Read/Write return counts.
- DBF and DBFIndex procedures whose success was `res = OK` are commands too,
  including table/record/field I/O, index navigation, forwarding wrappers and
  private status helpers. Call first, then check DBF.res or DBFIndex.res as
  appropriate. Do not reintroduce redundant success BOOLEANs or success-only
  local variables. DBF.ReadBoolean uses a VAR value output, not a return value.
  FieldIndex retains its INTEGER result; extension hooks retain INTEGER status
  results, and KeyProc fills its VAR key. Preserve genuine predicates.
- FlatFiles typed Read/Write procedures retain BOOLEAN transfer results and
  copy FlatDrive.res to exported FlatFiles.res after each typed operation.
  FlatFiles.res is the last typed-operation snapshot; direct drive/directory
  calls must inspect FlatDrive.res. Preserve partial-write errors when committing
  metadata and leave typed output values unchanged on failed reads.
- FlatDrive imports SDCard directly. The unit suite substitutes orp/tests/SDCard.Mod.
  The production SDCard initializes at module load and keeps SectorLength,
  SectorSize, Init, SetVerify and VAR-buffer GetSector/PutSector. SPI word mode
  is used only for reading payload words. Commands, CRC and status use bytes.
- SPI.Mod is shared by SDCard and the optional read-only RTC. Bit 0 selects SD,
  bit 1 selects RTC, bit 3 is FAST and bit 4 is WORD. Keep the standalone boot
  PROM and simulator aligned with this mapping. RTC selects slow byte mode,
  deselects after each transaction and reads the calendar in one burst. Both
  drivers run synchronously. Keep SPI access out of interrupt handlers.
- RTC.Clock packs the low six bits of the two-digit year at bits 31–26.
  A valid packed time can be negative. Use zero to detect an unavailable
  reading. A missing device, invalid calendar or reported oscillator stop
  also zeroes the individual getters. Older ORTool0 builds return FF for the
  unimplemented status register. Accept that value only with a valid calendar.
- ComsTime calls RTC.SetEpoch during startup while WatchDog.Seconds is zero.
  The clock represents UTC. A failed read preserves the configured DateTime
  epoch. Filesystem timestamps still come from WatchDog.Seconds. See doc/RTC.md.
- Standard ORTool0 supports the shared SPI map. Use TZ=UTC on POSIX. The
  optional orp/simulator/ORTool0-spi-rtc.patch adds status emulation and the `r`
  flag for absent hardware. With that patch, RTC_TEST_ABSENT=1 make test-rtc
  exercises the absent-device fallback. See orp/simulator/README.md.
- SD-card tests own their disposable risk.img. Never format, replace or delete
  an application/user image to run a test. ORTool0's /s option enables SD emulation.

# Boot PROM and host images

- The active loader is `MODULE* BootLoad` in `BootLoad.Mod`. Build with
  `make prom` and regenerate the packaged `BootLoad.rsc` and `prom.mem` after
  changing it. The RAM-sizing build is 498 code words with the recorded toolchain.
  The PROM holds 512 words, including any padding in `prom.mem`.
- The loader advertises the `upload.py` serial protocol at 115200 baud for
  10 seconds. Preserve the cumulative byte checksum, ACKs, and zero-length
  terminator for images whose length is a multiple of 255. A completed upload
  starts automatically. An expired window leads to SDHC/SDXC boot, and a
  failed SD boot returns to serial listening.
- Both paths size RAM just before entering the ORL-linked, address-zero image.
  The stackless probe at `7FFFFCH` selects the detected limit (112 KiB or 8 MiB)
  for SP and the header fields at byte offsets 12 and 24. The image length at
  offset 16 remains limited to 112 KiB. Leave space below SP for startup and
  runtime stack frames.
- Keep the UART upload and final SD block copy stackless. They can overwrite
  the temporary boot stack. Inspect emitted instructions after changes to
  leaf code. In the tested ORP, a leaf `SYSTEM.GET` with a register-held
  MMIO address can overwrite that register. The serial chunk-end test uses
  `left <= 0` to force a comparison after branches that set the byte count
  or decrement it. Verify that the generated branch uses the count flags.
- `python3 flatsystem.py mkfs [SIZE]` accepts whole-number sizes such as
  `512m` and `1g` in MiB and GiB. The default image and volume are 384 MiB.
  `--sectors` sets the Flat volume capacity in 1,024-byte sectors.
  `--image-sectors` is the sector-count alternative to the positional size.
- `flatsystem.py boot PROGRAM.bin` puts the raw image at SD block
  `capacity * 2`, directly after the Flat v3 volume. It may extend the image
  to fit the 112 KiB boot area. Preserve the boot marker `0B007H` at byte 28
  in the reserved superblock when syncing volume metadata. An unmarked
  volume has no boot area for the PROM to read.
- Validate PROM changes with a disposable `risk.img` and
  `ORTool0 Execute prom.mem/s`. Add `i` for timer interrupts if the
  application needs them. Exercise serial checksums and a zero-length final
  chunk, the 112 KiB boundary on both paths, and serial fallback on an
  unmarked volume. See `doc/FlatSystem.md` for the host workflow.

# Paired SD updates

- Build `BootSelector.bin`, `BootManager.bin` and `BootAppExample.bin` with
  `make boot-update`. The existing PROM loads the fixed selector. The selector
  copies the chosen boot image to address zero through a relocated, stackless
  leaf that passes the detected RAM and stack limit to the new image. The
  manager uses the same handoff for a slot binary. With an `.rsc` application
  name, it loads the module from the Flat volume through `Modules.Load`.
  The module body runs in the boot manager task and can install scheduler
  tasks that continue after it returns.
- Keep slot binaries at or below 110 KiB. The loader runs in the top 2 KiB of
  112 KiB RAM. The two CRC-checked journal sectors, configuration sector
  and four image slots sit beyond the fixed 112 KiB PROM load area, outside
  the Flat volume. Keep the layout and application name in sync across
  BootSlots.Mod, BootManager.Mod, `sd_update.py` and `doc/BootUpdate.md`.
- Invalidate the temporary slot in the journal before writing its bytes.
  Publish it after verifying the ORL header and SHA-256 digest from SD.
  Select the newest valid journal generation and verify the alternate record
  after writing it. Arming a one-image update copies the unchanged image from
  the permanent side so the trial always boots a complete pair.
- Persist `Attempted` before handing off a trial. A reset in that state marks
  it failed and boots the permanent pair. Applications call
  `BootSlots.Confirm()` after startup checks to record `Healthy`. A reset
  before promotion still boots the permanent pair. Only `swap` promotes
  a healthy pair, changing both selections in a single journal update.
  A hung trial requires a reset from outside the application.
- Keep updater operations serialized. In COberon tasks, use the BootSlots
  checkpoint to yield during SD hashing and copying so the scheduler can
  service the watchdog. The fixed selector runs without a scheduler.
- Keep the generation check and HMAC coverage consistent between
  BootUpdate.Mod and `sd_update.py`. Close the command connection and stop the
  ESP-AT listener before the software jump back to the PROM. Applications
  that need remote promotion during normal operation can run
  `BootUpdate.Window` in a dedicated low-priority task.
- Use `make test-boot-update` with a TCP-capable ORTool0 and its disposable
  Flat v3 image. Preserve coverage for invalid credentials, interrupted
  uploads, reboot after promotion and rollback after an unconfirmed trial.
  Physical FPGA and watchdog behavior still need verification.

# Profiling

- Run `make sim-speed` for a standalone comparison with the 12 MHz simulation
  clock. ORTool0's `/a` option makes Timers.Time read host milliseconds while
  Timers.UTime still reads simulated microseconds. See the README for usage.
- `ORTool0 Execute ComsTime.bin/ip` produces profiling data; /i enables interrupts.
- `o7prof.sh ComsTime` produces an annotated address/module listing.
- `o7disasm.sh <modulename>` interleaves source and disassembly with cycle data
  from profiling. Validate performance claims with the actual generated code
  and relevant benchmark; do not infer speed from source-code brevity alone.

# Code-size measurements

- doc/DBF-size.md records the v46 same-toolchain baseline and reductions. Count
  instruction words from ORP output separately from loaded descriptor data.
- Keep the DBF/DBT/IDX typed disk records at their asserted sizes. RISC5 uses
  32-bit little-endian INTEGERs; compiler alignment supplies reserved padding.
- Retain runtime checks in these high-level modules. PROCEDURE* implicitly
  disables checks in the current compiler; do not use it solely to shrink code.

# Output and console UART

- COut has been removed. Use portable Out and configure it with
  Out.Init(RS232.PutCh) for task output or Out.Init(UART.PutCh) for blocking
  output. Out imports only Machine; do not add device/scheduler dependencies.
- Out.Field supports Left, Right, and Center alignment. DefaultWidth is 80
  columns. Put padding before the sign for right-aligned numeric output,
  including Machine.MostNeg. OutReals formats through Reals and writes
  through the configured Out callback.
- RS232.PutCh/GetCh/Flush require a current COberon task. Do not add a
  pre-Loop output fallback. Configure before Loop, then output from tasks.
- RS232 queue mutations must not yield. Dequeue only when a byte is accepted
  by the UART; never retain an in-flight byte across a coroutine suspension.
- HiPri UART waits must permit LoPri progress. Keep the static buffers and
  single LoPri transmitter; RX is serviced by Available/GetCh.
- Flush RS232 explicitly when queued output must drain before termination.
  Out formatting routines have no device-specific flush policy.
- make test includes callback capture and interactive UART RX/TX regressions.
  See doc/Out.md for the v47 review, behavior and validation results.

# ESP-AT TCPNet size and invariants

- doc/TCPNet-size.md records the v48 code-size measurements and networking tests.
- TCPNet link pointers always refer to their statically allocated linkStore
  entries; reservation and generation identify whether a public handle is valid.
  Never clear those internal pointers when closing/recovering a connection.
- The ESP-AT listener accepts one peer. Keep the TCPNet results and
  generation checks valid when a remote close races CIPCLOSE or the ESP
  reuses a link ID. Bytes received before Accept belong to that same peer.
- Bind queued sends and closes to the original generation-stamped handle.
  The ESP can reuse a link ID after a request completes and before its
  coroutine resumes. Keep stale cleanup and subsequent send chunks from
  touching the replacement peer. Exercise rapid reconnects with
  `make test-boot-update` alongside the TCPNet and Modbus relay tests.
- A buffered listener permits outgoing `Open` only while its accepted peer
  owns the receive ring. Preserve the peer's generation-stamped handle on
  each queued open and recheck it when the command starts. If that peer
  closes during the AT open, the driver reports a protocol fault to avoid
  assigning an incoming link to the outbound request.
- `OpenRelay` opens persistent child links without an accepted upstream peer.
  If an incoming peer takes the selected link ID during the open, preserve
  the incoming peer for Accept and return Busy to the child opener.
- `TCPNet.Send` counts only chunks acknowledged by `SEND OK`. Keep partial
  counts correct across failures. Recheck the full images after TCPNet changes.
  The v78 relay build measured `HTTPDevice.bin` at 114,536 bytes against the
  114,688-byte RAM limit with a 1,536-byte coroutine stack. The DBF web
  fixture uses a 1,472-byte stack and checks its guard before reporting success.
  The v93 build measured `HTTPDevice.bin` at 113,696 bytes. Test the BRAM
  image with the initial SP at the RAM limit (ORTool0 `/m` for direct boot).
- Queued Join and Open/OpenRelay commands borrow snapshots on the calling
  task's stack until completion. Allow the 256-byte formatter array in
  caller stack budgets. The worker formats fixed commands into one 32-byte
  buffer. Preserve the eight request slots and the receive-buffer capacities.
- AttachReceiveBuffer can lend one larger ring to a validated connection.
  Preserve unread bytes when changing rings. The caller owns the storage
  until Close succeeds, the handle is retired on link-ID reuse, or Recover
  succeeds. The SSH server lends a static 3 KiB ring.
- TCPUART.Read/Write must remain nonblocking and must not yield or parse replies.
  The TX service loop caches its current request on that basis.
- TCPNet and UDPNet share the ESP-AT UART. Preserve the lifetime ownership
  check in TCPUART. UDPNet is an optional module with one IPv4 bound port
  and a two-datagram queue. Preserve per-packet source addresses and ports
  and pass the intended destination explicitly on each send.
- The tested upstream ORTool0 includes UDP and the TCP listener. For the
  legacy patches and their base revision, see `orp/simulator/README.md`.
- SNTPClient uses the caller's bound UDPNet endpoint exclusively during a
  query. `Query` reports whole Unix seconds and `Sync` sets the DateTime
  epoch and WatchDog.Seconds. See `doc/SNTPClient.md` before syncing an application
  that stores timestamps as offsets from a custom epoch.
- Preserve quoted argument escaping/length checks, protocol state, request
  deadlines and wake behavior when sharing command-construction helpers.

# Portable input

- Input has no device/scheduler dependencies. Initialize both callbacks with
  Input.Init(RS232.GetCh, RS232.Available) or
  Input.Init(UART.GetCh, UART.Available).
- Preserve Available(): INTEGER as 0/1 and Read(VAR ch: CHAR). Callback-based
  Input routines must remain ordinary procedures, not PROCEDURE* leaf routines.
- Set up Out.Init before Input.ReadLine(VAR s: ARRAY OF CHAR). ReadLine owns
  echo, CR/LF/CRLF handling and Backspace/Delete. Reserve space for the 0X
  terminator. If input exceeds capacity, consume the rest of the line, keep the
  terminated prefix and set Input.res to Input.overflow. Successful reads
  set Input.res to Input.done. Input.Init resets CRLF state and result.
- make test covers injected callbacks, line editing and overflow, and delayed
  256-byte input through the blocking UART and coroutine-aware RS232. See doc/Input.md.

# Linked module metadata

- ModuleInfo owns the 80-byte ORL descriptor ABI and serves metadata-only
  consumers. Modules.Load adds the SD-backed loader. Keep the 55-entry
  module table at byte 32 and the descriptor head at byte 20 synchronized.
- Stage and validate all dependencies before publication. Initialize in module
  number order. Storage.Collect sees initializer globals through the header
  even before the module becomes visible to command discovery.
- Command names are zero-terminated and padded to four bytes, followed by
  a code-relative 32-bit offset. An empty name terminates the table.
- Storage keeps the block header used by NEW, uses a conservative mark phase
  for stack and interior pointers, and coalesces free blocks in sweep. Keep
  collection synchronous with respect to coroutine transfers.
- DynamicConsole uses a 6 KiB coroutine stack and opts into a below-stack
  heap after PROM handoff. On 112 KiB systems it reserves 4 KiB for the main
  stack and caps this heap at 3840 bytes so the loader can fit SEditor and
  VT100. Recheck both direct and PROM boot with make test-seditor when their
  memory footprint changes. ShellConsole uses metadata only.
- Run `make test-dynamic` for RSC loading, heap collection and Files
  compatibility on disposable SD media. See doc/Modules.md for the memory layout
  and use of ORTool0 `/u` during collection.

# Text streams and shells

- `Texts.Text` points to `Texts.TextDesc`. `Texts.Buffer` aliases `Text`.
  For heap-free callers, declare a descriptor, obtain its handle with
  `Texts.TextView(desc)`, then initialize it with Open or OpenArray. Keep
  the descriptor and its backing alive while any handle, reader, or writer
  uses it. Assigning a handle shares the descriptor.
- Keep OpenArray's VAR array argument. It borrows writable capacity by
  address. Bounds for SYSTEM.GET and SYSTEM.PUT come from the logical length
  and the original array capacity. A zero array address routes access
  through the Files.Rider. Readers snapshot the array length when opened.
- OpenWriter binds W.buf directly to the text handle. Append consumes bytes
  successfully copied from a distinct array-backed source, compacts any
  unwritten suffix, and preserves file-backed sources. Appending to the
  same text preserves the appended result. A reused array writer clamps
  its cursor to the shortened length on the next write.
- Shell resolves parameterless commands in linked module tables. Unqualified
  names resolve in the session's home module. The standalone serial console
  uses Shell.Run with Shell as its home module.
- RunSession reads through Input.ReadLine and executes only on Input.done.
  Invoke handles ShowCommands and Load through the command table. Each checks
  for exactly one module name, and Load calls the configured loader. POShell
  and DynamicConsole forward these commands so their short forms still work.
- A NIL parameters callback rejects arguments to ordinary commands. Use
  RunWithArguments for consumers of Shell.GetArgument and the POShell callback
  for consumers of Par.text and Par.pos. The argument view lasts through the
  synchronous command call.
- POShell shares Shell's parser and dispatcher. Unqualified commands resolve
  in POShell. Before dispatch, Par.text holds the entire command line and
  Par.pos points to the first argument or the end of the line. Keep plain
  Shell's strict trailing-input checks when changing POShell argument handling.
- POShell.SetLog shares the supplied text handle. POShell.Init installs
  an Out callback that appends to Log and forwards output to the chosen
  sink. `Texts.Append(POShell.Log, W.buf)` writes to the backing text
  directly. The Out callback resynchronizes to the new end before writing.
  Run `make test-texts` and `make test-poshell` for changes here.

# SSH client

- SSHClient uses TCPNet for one session and passes terminal bytes through
  Input and Out. Its VT100 terminal profile is 80 by 24. Keep the raw byte
  path for terminal escape sequences.
- Preserve host-key pinning and signature verification before password
  authentication. SSHClientDevice uses ssh_client_host.py over a trusted UART
  for configuration, entropy and signature verification. TCPUART handles
  ESP-AT traffic. See doc/SSHClient.md for host setup and the simulator workflow.
- make test-ssh-client uses Paramiko and disposable loopback credentials.
  Check the 108 KiB image limit after changing buffers, dependencies or stacks.

# SCP

- SSHClientSCP uses the SSHClient exec channel without a PTY. Quote the entire
  remote pathname where shell quoting is needed and protect leading dashes.
  Use the supplied local Flat filename and validate the peer's filename.
  Publish the staged download only after the SCP exchange and successful exit.
- SCPClientDevice uses the same trusted serial companion as SSHClientDevice.
  Keep its RISC5 image within the 128 KiB large-memory static region. Test the
  transfer with `make test-scp-client` and the terminal with `make test-ssh-client`.
- SSHServer accepts only SCP upload and download exec requests. Use explicit
  flat filenames and a fixed transfer buffer. Exclude ssh.users, reject
  overwrites, and clean up incomplete uploads after the session.
- The standalone SSHDevice image uses UART for the trusted entropy and
  Ed25519 signing provider and TCPUART for ESP-AT traffic. Keep the two byte
  streams independent. Preserve the per-byte acknowledgement in SSHUART
  and ssh_host.py for hardware with a single-byte UART receive register.
  Use disposable keys and credentials for tests.
- SSHPasswd reads the FlatDrive file `ssh.users` for each attempt. Preserve
  byte-exact `user:password` records, splitting only at the first colon.
  Missing or unreadable credential data denies access. See doc/SSHServer.md
  for the plaintext format and provisioning.
- SSHServer negotiates one suite with strict KEX and supports peer-initiated
  rekey. Keep directional keys and sequence counters separate. Reset each
  sequence counter at its NEWKEYS transition and verify the inbound EtM tag
  over the ciphertext before decrypting. Preserve the coroutine checkpoints
  in long cryptographic operations.
- The SSH image uses an 8 KiB transport packet cap, one session channel and
  a caller-owned 2 KiB coroutine stack via COberon.InstallLo.
  Keep that stack word-aligned and alive for the task. Recheck the linked
  footprint after changing packet, ring, transfer buffer or stack storage.
- Validate with OpenSSH and OpenSSL 3 using `make test-ssh-server`. It
  uses only scp -O, disposable media, a test host key and a loopback relay
  over a guest outbound TCP connection. `make test-tcpnet` covers listener
  behavior with the mock UART. The Modbus master test uses real host sockets
  through the patched simulator listener. Report simulator and hardware
  results according to the paths actually exercised.

# HTTP, WebSocket and MQTT

- Keep `HTTP.Mod` independent of the filesystem. Applications opt into
  static files through `HTTPServeFiles.Register` and POST bodies through
  `HTTPPost.Register`. Mount FlatDrive before using either handler. Preserve
  the shared buffer and temporary POST-file cleanup.
- HTTPDevice registers `DBFWeb` under `/dbf/` and uses its static-file
  filter. Preserve the `pub.tables.dbf` allowlist and the HTML escaping of
  DBF values. See `doc/HTTP.md` and `doc/DBFWeb.md`.
- `WebSocket.Register` installs the HTTP upgrade handler. Keep the standalone
  WebSocket image buildable without the file and POST handlers or an SD image.
  Recheck the HTTP and WebSocket linked sizes after changing shared code.
- MQTT uses one statically allocated MQTT 3.1.1 connection over TCPNet.
  Call it from a COberon task and service keepalive with `Poll`. Handlers
  run synchronously inside an active MQTT operation and must copy any data
  they keep after returning. Keep `Publish` and `Subscribe` at QoS 0 and use
  the explicit QoS calls for levels 1 and 2. Keep outgoing IDs separate from
  the incoming QoS 2 IDs that suppress duplicate callbacks until PUBREL.
  Reuse the receive buffer and clear in-flight state on each clean session.
  Run `make test-mqtt-client` for all three QoS levels. See `doc/MQTT.md`.

# XML-RPC

- `Lib/XmlRpc.Mod` parses both `HTTPXmlRpc` requests and `XmlRpcClient`
  replies. It compacts decoded text in place and uses a shared cursor.
  Keep parsing synchronous and free of scheduler transfers. Preserve the
  default limits of 2,048 body bytes and 48 value nodes for the server
  and `XmlRpcClient.Call`. For parameterless getters, `CallBuffered` accepts
  caller-owned reply arrays and can use up to 255 nodes. Both paths keep
  the eight-level nesting limit. Index zero is reserved.
- Preserve the exported server request fields and value indices. Rebuild
  dynamically loaded commands against the current server symbol files.
  Keep command lookup restricted to allowed modules. Resolve linked
  modules first, then use the optional loader. Cache the descriptor after
  a module is found and share it across aliases.
- On embedded targets, initialize TCPNet and call the client from a
  COberon task. Initialize the caller-owned endpoint with `SetEndpoint`.
  An empty path selects `/rpc2`. Keep the endpoint and request strings
  stable until `Call` returns. Supply zero-terminated serialized
  `<param>` elements, or use `StringParam` with distinct input and output
  arrays. Each call replaces the caller-owned reply tree.
- The client opens and closes one TCP connection per call. Preserve the
  connect/send/receive deadline and the separate close timeout. Replies
  use one `Content-Length` header and an uncompressed body. Keep XML-RPC
  faults distinct from HTTP, framing, parsing, and TCPNet failures.
- Run `make test-xmlrpc-client` with `XMLRPC_TARGET` set to `host`, `risc5`,
  and `cortexm`. The v166 build passed all ten interoperability cases on
  each target. Run `make test-xmlrpc-static` on host and Cortex-M to verify
  linked command discovery. Run `make test-xmlrpc-server` on RISC5 for
  dynamic loading and the 37-request server suite.
- `XmlRpcDevice.bin` measured 108,392 bytes on the v166 RISC5 toolchain.
  The example reserves 2 KiB for its coroutine stack and 4 KiB for the
  main stack. When changing image size or stack use, recheck that the
  example still loads and runs `RpcEcho` in ORTool0 with 112 KiB, the stack
  at the RAM limit (`/m`), and a Flat SD image (`/s`). The dynamic
  loading suite runs in large-RAM mode. Keep the parser on `Calendar`
  so the server image needs only the Gregorian validation routines.

# Modbus

- `Modbus.Mod` owns no UART or scheduler. Feed byte-completion timestamps
  in microseconds. The UART example gets them from `Timers.UTime()`, which
  reads the counter at byte address `-12` on RISC5 and in ORTool0.
- Keep the frame buffers in the caller's `Slave` record. Each writer
  receives a whole validated request range. Preserve silent broadcast writes
  and the distinction between bad frames and exception replies.
- The UART example owns the console UART while running. Use
  `make test-modbus` for both serial modes and the RTU timing boundaries.
  See `doc/Modbus.md` for callback data layout and RS-485 integration.
- Keep TCP and serial request dispatch in `Modbus.Mod` so the function
  codes and callback exception handling stay consistent. Modbus TCP echoes
  the MBAP transaction and unit identifiers. Unit 0 on TCP has no serial
  broadcast semantics. Use `make test-modbus-tcp` for the stream tests.
- `ModbusWire.Mod` shares the ASCII and RTU encoders, CRC and LRC between
  the slave and master. Keep serial checksums and TCP MBAP validation in
  their respective framing paths. The master correlates unit and function
  codes and the TCP transaction ID. It forwards slave exception PDUs
  unchanged and never retries a request automatically.
- `ModbusMaster.Mod` owns a single transaction per caller-owned master
  record. `ModbusControl.Mod` parses the same LF or CRLF command lines for
  both transports. Commands select `ASCII`, `RTU`, or `TCP` and carry
  a hex PDU. Preserve the `OK <hex PDU>` and `ERR <number>` replies,
  including a bare `OK` after the serial write-broadcast turnaround.
  See `doc/ModbusMaster.md` for the protocol and API.
- The default master example uses the ESP-AT UART at `-24/-20` for the
  TCP controller and downstream TCP connections. The console UART at
  `-56/-52` carries downstream serial Modbus. With serial control on the
  console UART, ASCII/RTU downstream traffic requires a separate UART
  supplied through `SetSerial`. The receive callback must be nonblocking,
  and the send callback handles transmitter drain and any RS-485 direction
  control.
- `make test-modbus-master` covers both controller transports and all
  three downstream protocols. It tests the listener and outgoing link
  together, serial broadcast completion, exception forwarding, transaction
  ID and checksum failures, and timeouts. Physical ESP8266EX and RS-485
  behavior still needs hardware verification.
- `ModbusRelay` routes the remaining dotted path to the next configured
  child. Keep the PONG identity check, separate ping and connect deadlines,
  and persistent child handles independent of the upstream caller. Preserve
  `TREE` path prefixes and its `!` and `@` markers. See `doc/ModbusRelay.md`
  for configuration and the tree protocol.
