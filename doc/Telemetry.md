# Remote telemetry

`OTLPLogs`, `OTLPMetrics`, and `SysLogRemote` are available on native Host,
Cortex-M, and RISC5. Local `SysLog` writes to the operating system's log on Host.

## Embedded setup

Run exports from a scheduler task. Initialize the network and join the Wi-Fi
network if the ESP-AT device requires it. OTLP and TCP syslog use `TCPNet`.
For UDP syslog, initialize and bind `UDPNet` before sending. These two stacks
claim the same ESP-AT UART, so select one for a given UART.

Configure the device's UTC clock before sending OTLP metrics. The port uses
`DateTime` and `WatchDog.Seconds` on embedded targets, with one-second timestamp
resolution. Call `RTC.SetEpoch` during startup where the platform provides an
RTC, or set the UTC epoch through `DateTime`. Before an epoch is configured,
OTLP log records omit the event timestamp, syslog uses a nil timestamp,
and metrics export returns `Invalid`.

Use a dedicated task stack for exporting. The embedded regression uses
16 KiB for the task that sends OTLP logs, metrics, and TCP syslog. OTLP
payloads are bounded to 8 KiB and replies to 1 KiB.

## Remote syslog

`SysLogRemote.Send(transport, host, port, timeout, facility, severity, app, message)`
sends one RFC 5424 message over `SysLogRemote.UDP` or `SysLogRemote.TCP`.
UDP takes an IPv4 address. On Host it uses an independent ephemeral socket.
On embedded targets it sends through the caller's initialized and bound
`UDPNet` endpoint. TCP accepts a hostname or address, uses a `TCPNet` slot,
and frames the message with its byte count as described in RFC 6587.
Timeout is in milliseconds. The function returns `OK` when the network stack
accepts the message, or a status such as `Invalid`, `Failed`, or `Timeout`.
It does not confirm that the receiving daemon recorded the message. Both
transports are plaintext.

## OTLP/HTTP JSON logs

`OTLPLogs.Capture` stores an event in a caller-owned `OTLPLogs.Record`. It
can capture the wall-clock timestamp as decimal Unix nanoseconds. Supply
0X-terminated text. Syslog severities are mapped to OTLP severity numbers.

`OTLPLogs.SetEndpoint` initializes an endpoint with the collector host,
port, and timeout. Pass it to `OTLPLogs.Send` as the first argument.
The endpoint record keeps the parameter list within the RISC5 calling
convention. `Send` exports consecutive entries from a caller-owned ring
by HTTP/1.1 POST to `/v1/logs`. It tags the batch with `service.name` and
reports how many entries fit in its bounded payload. The caller keeps the
ring entries live until the call returns. `Reply` provides HTTP and network
status, a numeric retry delay in milliseconds, and the rejected-record
count when available. `Partial` is an acknowledgement and the caller must
retire that batch. `Retry` signals a transient transport or HTTP error.
Callers own scheduling, retry limits, and the queue. Use a background
coroutine when application requests must remain independent of the exporter.

The exporter uses POCC's TCP stack and plaintext HTTP.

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
On embedded targets, call `SetInt` or `SetReal` with the device's own metrics.
`AddProcess` adds samples on Host.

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

## Verification

```sh
make test-otlp-metrics
make test-telemetry TELEMETRY_TARGET=cortexm
make test-telemetry TELEMETRY_TARGET=risc5
```

Use the native ORPC toolchain for the first command and the simulator
toolchains for the other two. The embedded regression receives OTLP logs
and metrics and both syslog transports on loopback.
