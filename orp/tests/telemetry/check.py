#!/usr/bin/env python3
"""Export telemetry from the RISC5 or Cortex-M simulator to loopback peers."""
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, HTTPServer
import json
import os
from pathlib import Path
import re
import socket
import subprocess
import sys
import tempfile
import threading

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
START = int(datetime(2090, 1, 1, tzinfo=timezone.utc).timestamp()) * 10**9


def call(args, **options):
    done = subprocess.run(args, capture_output=True, text=True, **options)
    output = done.stdout + done.stderr
    assert done.returncode == 0, output
    return output


def tool(name, default):
    value = os.environ.get(name, default)
    return str(Path(value).resolve()) if "/" in value else value


def build(target, name, work, ports):
    source = work / (name + ".Mod")
    pattern = r"\b4916[01]\b"
    source.write_text(re.sub(pattern, lambda match: str(ports[int(match[0][-1])]),
                             (HERE / source.name).read_text()))
    if target == "cortexm":
        call([ROOT / "cortexm/build.sh", source, work])
        return [ROOT / "cortexm/run.sh", work / (name + ".bin")]
    redir = work / "orp.red"
    redir.write_text(f"*.Mod = .; {ROOT}/Lib/RISC5; {ROOT}/Lib\n*.rsc, *.smb, *.pos = .\n")
    env = dict(os.environ, ORPRED=str(redir))
    modules = "Main Machine UART Out MainDebug Timers WatchDog Coroutines FilePrefix COberon Calendar DateTime TCPUART TCPNet UDPNet SysLogWire SysLogRemote"
    if name == "TelemetryTCPTest":
        modules += " UTF8 Reals Riders StringRiders JSONParser JSON OTLPPlatform OTLPHTTP OTLPJSON OTLPLogs OTLPMetrics"
    output = call([tool("ORP", "ORP"), "Compile", *(m + ".Mod/as" for m in modules.split()),
                   source.name + "/as"], cwd=work, env=env)
    assert not re.search(r"FAILED|error|not found", output, re.I), output
    output = call([tool("ORL", "ORL"), "Link", name + "/i"], cwd=work, env=env)
    assert "Link error" not in output and (work / (name + ".bin")).is_file(), output
    return [tool("ORTOOL0", "ORTool0"), "Execute", name + ".bin/aim"]


class Collector(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *_):
        pass

    def do_POST(self):
        payload = self.rfile.read(int(self.headers["Content-Length"]))
        self.server.exports[self.path] = json.loads(payload)
        reply = b'{"partialSuccess":{}}'
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(reply)))
        self.send_header("Connection", "close")
        self.end_headers()
        self.wfile.write(reply)
        self.close_connection = True


def run(command, name, work):
    output = call(command, timeout=40, cwd=work, stdin=subprocess.DEVNULL)
    assert name + " PASS" in output and not re.search(r"TRAP|invalid instruction", output, re.I), output


def check_tcp(target, work):
    with HTTPServer(("127.0.0.1", 0), Collector) as collector, socket.socket() as syslog:
        collector.exports = {}
        syslog.bind(("127.0.0.1", 0))
        syslog.listen(1)
        syslog.settimeout(5)
        command = build(target, "TelemetryTCPTest", work,
                        (collector.server_port, syslog.getsockname()[1]))
        threading.Thread(target=collector.serve_forever, daemon=True).start()
        try:
            run(command, "TelemetryTCPTest", work)
            with syslog.accept()[0] as connection, connection.makefile("rb") as stream:
                connection.settimeout(5)
                length, packet = stream.read().split(b" ", 1)
                assert int(length) == len(packet), packet
                assert re.fullmatch(rb"<14>1 2090-01-01T00:00:[0-9]{2}Z - Telemetry_Test - - - line end", packet), packet
            entry = collector.exports["/v1/logs"]["resourceLogs"][0]["scopeLogs"][0]["logRecords"][0]
            assert entry["body"]["stringValue"] == "embedded log" and entry["severityNumber"] == 13
            assert START <= int(entry["timeUnixNano"]) < START + 60 * 10**9
            metrics = collector.exports["/v1/metrics"]["resourceMetrics"][0]["scopeMetrics"][0]["metrics"]
            point = metrics[0]["sum"]["dataPoints"][0]
            assert point["asInt"] == "17" and int(point["startTimeUnixNano"]) >= START
            assert START <= int(point["timeUnixNano"]) < START + 60 * 10**9
            assert [m["gauge"]["dataPoints"][0]["asDouble"] for m in metrics[1:]] == [0.375, -3.75]
        finally:
            collector.shutdown()


def check_udp(target, work):
    with socket.socket(type=socket.SOCK_DGRAM) as peer, socket.socket(type=socket.SOCK_DGRAM) as reserve:
        peer.bind(("127.0.0.1", 0))
        reserve.bind(("127.0.0.1", 0))
        local = reserve.getsockname()[1]
        peer.settimeout(5)
        command = build(target, "TelemetryUDPTest", work, (peer.getsockname()[1], local))
        reserve.close()
        run(command, "TelemetryUDPTest", work)
        data, address = peer.recvfrom(2048)
        assert address == ("127.0.0.1", local)
        assert data == b"<12>1 - - TelemetryTest - - - datagram", data


if __name__ == "__main__":
    target = sys.argv[1]
    assert target in ("cortexm", "risc5")
    for test in (check_tcp, check_udp):
        with tempfile.TemporaryDirectory() as directory:
            test(target, Path(directory))
    print(f"Telemetry PASS ({target}, OTLP logs and metrics, TCP and UDP syslog)")
