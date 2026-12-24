"""Exercise the native ORPC metrics exporter with controlled HTTP replies."""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import threading
from http.server import BaseHTTPRequestHandler, HTTPServer

ROOT = Path(__file__).resolve().parents[2]
SOURCE = Path(__file__).with_name("OTLPMetricsTest.Mod")


class Receiver(BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def do_POST(self):
        code, body = self.server.responses.pop(0)
        raw = self.rfile.read(int(self.headers["Content-Length"]))
        self.server.requests.append((self.path, self.headers["Content-Type"], json.loads(raw)))
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        if code == 503:
            self.send_header("Retry-After", "1")
        self.end_headers()
        self.wfile.write(body)


def check_payload(record, count):
    path, media, payload = record
    assert (path, media) == ("/v1/metrics", "application/json"), record
    resource, = payload["resourceMetrics"]
    assert resource["resource"]["attributes"] == [
        {"key": "service.name", "value": {"stringValue": "POCCMetrics"}}
    ]
    scope, = resource["scopeMetrics"]
    assert scope["scope"]["name"] == "POCC"
    metrics = {sample["name"]: sample for sample in scope["metrics"]}
    assert len(metrics) == count
    counter = metrics["pocc_requests"]["sum"]
    assert counter["aggregationTemporality"] == 2 and counter["isMonotonic"]
    point, = counter["dataPoints"]
    assert point["asInt"] == "12"
    assert 0 < int(point["startTimeUnixNano"]) <= int(point["timeUnixNano"])
    time = point["timeUnixNano"]
    point, = metrics["pocc_temperature"]["gauge"]["dataPoints"]
    assert point == {"timeUnixNano": time, "asDouble": -3.75}
    cpu = metrics["process_cpu_seconds"]["sum"]["dataPoints"][0]
    assert cpu["asDouble"] >= 0 and cpu["timeUnixNano"] == time
    if sys.platform.startswith("linux"):
        for name in ("process_resident_memory_bytes", "process_virtual_memory_bytes"):
            assert int(metrics[name]["gauge"]["dataPoints"][0]["asInt"]) > 0


def main():
    with tempfile.TemporaryDirectory() as work, HTTPServer(("127.0.0.1", 0), Receiver) as server:
        work = Path(work)
        build = subprocess.run([ROOT / "host/build.sh", SOURCE, work], capture_output=True, text=True)
        assert build.returncode == 0, build.stdout + build.stderr
        app = work / "OTLPMetricsTest"
        if not app.exists():
            app = app.with_suffix(".exe")
        server.responses = [
            (200, b"{}"),
            (200, b'{"partialSuccess":{}}'),
            (200, b'{"partialSuccess":{"errorMessage":"warning"}}'),
            (200, b'{"partialSuccess":{"rejectedDataPoints":"1"}}'),
            (503, b"{}"),
        ]
        server.requests = []
        threading.Thread(target=server.serve_forever, daemon=True).start()
        try:
            env = dict(os.environ, METRICS_TEST_PORT=str(server.server_port))
            for expected in ((0, 0, 0), (0, 0, 0), (1, 0, 0), (1, 1, 0), (2, 0, 1000)):
                output = subprocess.check_output([app], env=env, text=True, timeout=5)
                status, rejected, delay, count = map(int, output.split())
                assert (status, rejected, delay) == expected, output
                check_payload(server.requests[-1], count)
            assert len(server.requests) == 5
        finally:
            server.shutdown()
    print("OTLPMetrics PASS (counters, gauges, process metrics, partial success and retry status)")


if __name__ == "__main__":
    main()
