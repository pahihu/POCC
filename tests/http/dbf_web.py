#!/usr/bin/env python3
"""Exercise DBF CRUD over HTTP against an ORTool0 SD-card image."""
import shutil
import socket
import subprocess
import sys
import tempfile
from pathlib import Path
from urllib.parse import urlencode


def check(simulator):
    here = Path.cwd()
    table = "/dbf/people.DBF"
    add = {"f0": "New & <row>", "f1": "-1234.5678", "f2": "20250102", "f3": "F", "f4": "line one\r\nline two"}
    cases = [
        ("GET", "/dbf/", None, 200, [b"people.DBF", b"indexed.DBF"]),
        ("GET", table, None, 200, [b"&lt;A &amp; &#39;B&gt;", b"1234567890123.1234", b"20240229"]),
        ("GET", table + "?row=new", None, 200, [b"?op=add", b"<textarea"]),
        ("POST", table + "?op=add", add, 303, []),
        ("GET", table + "?row=1", None, 200, [b"New &amp; &lt;row&gt;", b"-1234.5678", b"line two"]),
        ("POST", table + "?op=update&row=1", {"f0": "bad", "f2": "20250229"}, 400, [b"Invalid form"]),
        ("GET", table + "?row=1", None, 200, [b"New &amp;"]),
        ("POST", table + "?op=update&row=1", {"f0": "changed", "f4": "changed memo"}, 303, []),
        ("GET", table + "?row=1", None, 200, [b"changed memo", b"-1234.5678"]),
        ("POST", table + "?op=delete&row=1", {}, 303, []),
        ("GET", table + "?row=1", None, 404, [b"Row not found"]),
        ("POST", table + "?op=update&row=1", {"f0": "x"}, 404, []),
        ("GET", "/dbf/pub.hidden.DBF", None, 404, []),
        ("GET", "/dbf/pub.tables.dbf", None, 404, []),
        ("GET", "/tables.dbf", None, 404, []),
        ("POST", "/dbf/indexed.DBF?op=add", {"f0": "x"}, 409, []),
        ("HEAD", table, None, 200, []),
        ("GET", "/index.html", None, 200, [b"OK"]),
    ]
    with tempfile.TemporaryDirectory() as temp, socket.socket() as listener:
        work = Path(temp)
        for name in ("DBFWebFixtures.bin", "DBFWebInterop.bin"):
            shutil.copyfile(here / name, work / name)
        with (work / "risk.img").open("wb") as media:
            media.truncate(384 * 1024 * 1024)
        output = subprocess.check_output([simulator, "Execute", "DBFWebFixtures.bin/ims"], cwd=work, timeout=30)
        assert b"DBFWebFixtures PASS" in output, output
        listener.bind(("127.0.0.1", 0))
        listener.listen()
        listener.settimeout(10)
        port = str(listener.getsockname()[1])
        with subprocess.Popen(
            [simulator, "Execute", "DBFWebInterop.bin/aimsw", port],
            cwd=work, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
        ) as sim:
            try:
                for method, path, data, expected, fragments in cases:
                    header = f"{method} {path} HTTP/1.1\r\nHost: localhost\r\n".encode()
                    body = b"" if data is None else urlencode(data).encode()
                    if data is not None:
                        header += b"Content-Type: application/x-www-form-urlencoded\r\n"
                        header += f"Content-Length: {len(body)}\r\n".encode()
                    peer, _ = listener.accept()
                    with peer:
                        peer.settimeout(10)
                        peer.sendall(header + b"\r\n" + body)
                        with peer.makefile("rb") as stream:
                            response = stream.read()
                    headers, _, payload = response.partition(b"\r\n\r\n")
                    assert headers.startswith(f"HTTP/1.0 {expected} ".encode()), (path, response[:300])
                    for fragment in fragments:
                        assert fragment in payload, (path, fragment, payload)
                    if method == "HEAD":
                        assert not payload
                    if path == "/dbf/":
                        assert b"pub.hidden.DBF" not in payload and b"pub.tables.dbf" not in payload
                    if expected == 303:
                        assert f"Location: {table}".encode() in headers
                output, _ = sim.communicate(timeout=10)
                assert b"LEDs=O.O.O.O." in output and b"TRAP" not in output, output
            except BaseException:
                sim.kill()
                output, _ = sim.communicate()
                print(output.decode(errors="replace"), file=sys.stderr)
                raise
    print(f"DBFWebInterop PASS ({len(cases)} requests)")


if __name__ == "__main__":
    check(shutil.which(sys.argv[1]))
