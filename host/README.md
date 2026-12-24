# Native POCC with ORPC

Use a built ORPC from [Oberon07-tools](https://github.com/pahihu/Oberon07-tools),
a native C11 compiler, make, Python 3, and a POSIX shell. On Windows, use a
MinGW-w64 compiler and a shell such as MSYS2. The build uses the ORPC host ABI
and links directly to the system C and socket libraries. Build ORPC with
static command-table support and the `pocc_` bindings, included in
Oberon07-tools `ec246f86e631`. For the older `3640930` checkout, apply the [POCC export patch](../cortexm/toolchain/orpc-pocc-exports.patch)
and rebuild ORPC. The [Cortex-M toolchain instructions](../cortexm/README.md#toolchains)
also cover the older compiler checkout.

```sh
export OCG_RUNTIME_DIR=/path/to/Oberon07-tools/ORPC
make host-run
make host HOST_APP=POShellConsole
make host-test
```

The default application is the ComsTime benchmark. Set `ORPC` if the
compiler executable is elsewhere. The output is under
`build/host/<module>/`, with an `.exe` suffix on Windows. Use
`HOST_APP=path/to/Module.Mod` for an application outside the package root.
`host/build.sh` also accepts a module and an output directory directly.

`Lib/Host/` provides the native platform modules. The build selects host
variants before shared modules and gives ORPC the resulting source view using
`ORPRED`. This matters because ORPC also resolves imports beside the importing
source. `orpc.host.red` shows the directory order for manual builds.
The script adds the native adapter objects. ORPC generates the static shell
command tables for applications that import `ModuleInfo`.

## ARMv5TE Linux

Apply the ARMv5TE patch on top of the pinned compiler and the
[stack-check and check-options patches](../cortexm/README.md#orpc-stack-checks),
then rebuild ORPC:

```sh
git apply /path/to/POCC/host/orpc-armv5te.patch
make -C ORPC -f Makefile.ocg
```

`ORPC Compile Main.Mod/bv5` generates C for the 32-bit Linux host ABI
and a Makefile that defaults to `arm-linux-gnueabi-gcc`. It applies
`-march=armv5te -marm -mfloat-abi=soft` to C compilation and linking.
Use `CC` or `CROSS_COMPILE` to select a compatible soft-float GCC toolchain
with a sysroot for the destination Linux system.

Build POCC host applications with `make host HOST_TARGET=armv5te`.
The binaries go under `build/host-armv5te/<module>/`. Run them on ARM
Linux or with a user-mode emulator and its matching sysroot.

## Syslog

Native ORPC applications can call
`SysLog.Write(facility, severity, app, message)` to write to the Unix syslog
daemon or the Windows Application event log. Windows falls back to standard
error if the event log write fails. Facilities are unshifted values from 0 to
23, and severities range from 0 to 7. The module supplies named severities and
the `User` and `Local0` facilities. Use 0X-terminated text. Tags are limited
to 48 bytes and messages to 768 bytes. The native adapter normalizes line
breaks and other control characters.

`SysLogRemote.Send(transport, host, port, timeout, facility, severity, app, message)`
sends one RFC 5424 message over `SysLogRemote.UDP` or `SysLogRemote.TCP`.
UDP takes an IPv4 address and uses an independent ephemeral socket. TCP
accepts a hostname or address, uses a native TCP slot for the send, and
frames the message with its byte count as described in RFC 6587. Timeout
is in milliseconds. The function returns `OK` when the network stack
accepts the message, or a status such as `Invalid`, `Failed`, or `Timeout`.
It does not confirm that the receiving daemon recorded the message. Both
transports are plaintext.

## OTLP/HTTP JSON logs

`OTLPLogs.Capture` stores an event in a caller-owned `OTLPLogs.Record`. It
can capture the wall-clock timestamp as decimal Unix nanoseconds. Supply
0X-terminated text. Syslog severities are mapped to OTLP severity numbers.

`OTLPLogs.Send` exports consecutive entries from a caller-owned ring by
HTTP/1.1 POST to `/v1/logs`. It tags the batch with `service.name` and
reports how many entries fit in its bounded payload. The caller keeps the
ring entries live until the call returns. `Reply` provides HTTP and network
status, a numeric retry delay in milliseconds, and the rejected-record
count when available. `Partial` is an acknowledgement and the caller must
retire that batch. `Retry` signals a transient transport or HTTP error.
Callers own scheduling, retry limits, and the queue. Use a background
coroutine when application requests must remain independent of the exporter.

The exporter uses POCC's TCP stack and adds no external library dependency
on Host. It uses plaintext HTTP.

## OTLP/HTTP JSON metrics

Use `OTLPMetrics` to submit a snapshot of up to 16 named metrics to
`/v1/metrics`. The default Collector port is 4318. A counter is an OTLP
cumulative monotonic sum. Supply the current total on each send. A gauge
holds its current value. `SetInt` encodes an Oberon INTEGER as a decimal
string, and `SetReal` encodes a finite REAL as a JSON number. Use
`Now` and `SetStart` to attach a known series start to a counter, and
retain that timestamp across subsequent samples until the counter resets.

`AddProcess` appends whichever process samples the host can provide. It
takes the current count by reference and stops when the output is full.

| OTLP name | Typical Prometheus name | Kind |
| --- | --- | --- |
| `process_cpu_seconds` | `process_cpu_seconds_total` | CPU time counter including user and kernel time |
| `process_resident_memory_bytes` | `process_resident_memory_bytes` | Current resident-memory gauge |
| `process_virtual_memory_bytes` | `process_virtual_memory_bytes` | Virtual address-space gauge on Linux and macOS |

The following example appends process metrics to an application counter
and sends them. Capture `started` once when the counter begins.

```oberon
IMPORT M := OTLPMetrics;

VAR samples: ARRAY M.MaxSamples OF M.Sample;
    started: M.Timestamp;
    reply: M.Reply;
    count, status, requests: INTEGER;

(*At counter initialization*)
M.Now(started);

(*On each export*)
ASSERT(M.SetInt(samples[0], M.Counter, "pocc_requests", "1", requests));
M.SetStart(samples[0], started);
count := 1;
M.AddProcess(samples, count);
status := M.Send("127.0.0.1", M.DefaultPort, 1000, "POCC", samples, count, reply)
```

Scheduling and retries belong to the caller. The result and reply fields
follow the same conventions as `OTLPLogs`. Enable the Collector's OTLP HTTP
receiver in a metrics pipeline. Add its Prometheus exporter to expose that
pipeline for scraping:

```yaml
receivers:
  otlp:
    protocols:
      http:
        endpoint: 127.0.0.1:4318
exporters:
  prometheus:
    endpoint: 127.0.0.1:9464
service:
  pipelines:
    metrics:
      receivers: [otlp]
      exporters: [prometheus]
```

Run `make test-otlp-metrics` with the native ORPC toolchain to verify the
request and acknowledgement handling.

## Files

`FlatDrive.Mount` opens the directory named by `FLATDIR`, or the current
directory when the variable is empty or unset. Mount requires an existing
directory. Relative paths resolve at mount time. The shared `FlatFiles`,
`Files`, DBF and other library modules use ordinary native files there.

```sh
mkdir -p data
FLATDIR="$PWD/data" make host-run HOST_APP=CollatzBench
```

The Flat API keeps its 19-byte filename limit and 2 GiB minus one file-size
limit. It opens regular files by a single name. Directory components, symlink
entries, and Windows device names on Windows are rejected. Name case follows
the native filesystem. `Files.Register` publishes the staged file via a
same-directory rename. Native modification times are returned as Unix seconds.
Integer, set, real, and compressed number riders keep their 32-bit disk
encodings when ORPC uses 64-bit `INTEGER` and `REAL` in memory.

## Sockets and scheduling

`TCPNet` uses native nonblocking sockets with asynchronous DNS for outgoing
TCP. The IPv4 listener binds all local interfaces with `Listen` or only
loopback with `ListenLocal`. It supports one accepted
connection at a time, with five TCP connection slots in total. The listener
queues up to eight pending connections for bursts such as browser asset loads.
`UDPNet` provides one native IPv4 datagram endpoint with sender address and
port. The two modules can run at the same time. `Join` succeeds after
initialization for compatibility with applications that configure Wi-Fi.
The OS owns the receive buffers and queues.

[MemShareChannel](../doc/MemShareChannel.md) provides shared-memory rendezvous
between native POCC processes under the same user account.

The scheduler uses POSIX contexts on Linux/macOS and Windows fibers on Windows.
The host runtime aligns its coroutine data within the caller's byte array.
Preserve caller-owned task descriptor and stack storage for the task's lifetime.
A Windows fiber has its own OS-managed stack. Host time is monotonic and the
watchdog checks its deadline at scheduler checkpoints. The hardware boot and
flash applications continue to target their respective platforms.

Host applications can call `COberon.SetIdleWait(Timers.MSecDelay)` before
starting the scheduler. When neither priority has a
runnable task, the idle coroutine waits until the next timer deadline or
for up to 10 ms, whichever is sooner. The OS can round the wait to its
timer resolution.
