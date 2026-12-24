#!/usr/bin/env python3
"""Drive the HTTP server through ORTool0's outbound-only socket emulator."""
import shutil
import socket
import subprocess
import sys
import tempfile
from pathlib import Path


def run(simulator, image):
    file_data = bytes(ord("a") + i % 26 for i in range(1500))
    target = b"/api/" + b"x" * (2048 - 1024 - 1 - 5) + b"?" + b"q" * 1024
    command = b"/HTTPInterop/%43ommand;lang=en?na%2bme=matched+value+%26+x&empty"
    cases = [
        (b"GET", b"/api/test", 200, b"first", None),
        (b"GET", command, 200, b"command", None),
        (b"GET", b"/HTTPInterop/WithArg", 404, b"", None),
        (b"GET", b"/HTTPInterop/Command/extra", 404, b"", None),
        (b"GET", b"/index.html?x=1", 200, file_data, None),
        (b"HEAD", b"/index.html", 200, b"", len(file_data)),
        (b"GET", b"/private.txt", 404, b"", None),
        (b"GET", b"/bad.txt", 415, b"", None),
        (b"GET", b"/empty.txt", 200, b"", None),
        (b"GET", target, 200, b"first", None),
        (b"GET", b"/api?x=" + b"x" * 1023, 414, b"", None),
        (b"GET", b"/api/" + b"x" * 2044, 414, b"", None),
        (b"GET", b"/api/%ff", 400, b"", None),
        (b"GET", b"/api/\xff", 400, b"", None),
        (b"GET", b"/api?q=%00", 400, b"", None),
        (b"GET", b"/api%2ftest", 400, b"", None),
        (b"POST", b"/api", 501, b"", None),
    ]
    with tempfile.TemporaryDirectory() as temp, socket.socket() as listener:
        work = Path(temp)
        shutil.copyfile(image, work / "HTTPInterop.bin")
        with (work / "risk.img").open("wb") as media:
            media.truncate(384 * 1024 * 1024)
        listener.bind(("127.0.0.1", 0))
        listener.listen()
        listener.settimeout(10)
        port = str(listener.getsockname()[1])
        with subprocess.Popen(
            [simulator, "Execute", "HTTPInterop.bin/aisw", port],
            cwd=work, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
        ) as sim:
            try:
                for method, target, status, body, length in cases:
                    peer, _ = listener.accept()
                    with peer:
                        peer.settimeout(10)
                        peer.sendall(method + b" " + target + b" HTTP/1.0\r\nHost: localhost\r\n\r\n")
                        response = bytearray()
                        while True:
                            chunk = peer.recv(4096)
                            if not chunk:
                                break
                            response.extend(chunk)
                    head, _, payload = response.partition(b"\r\n\r\n")
                    assert head.startswith(f"HTTP/1.0 {status} ".encode()), (target[:60], response[:256])
                    assert b"charset=US-ASCII" in head
                    assert f"Content-Length: {len(body) if length is None else length}".encode() in head.split(b"\r\n")
                    assert payload == body, (target[:60], payload)
                output, _ = sim.communicate(timeout=10)
                assert b"HTTPInterop PASS" in output and b"TRAP" not in output, output
            except BaseException:
                sim.kill()
                output, _ = sim.communicate()
                print(output.decode(errors="replace"), file=sys.stderr)
                raise
    print(f"HTTPInterop PASS ({len(cases)} requests)")


if __name__ == "__main__":
    run(shutil.which(sys.argv[1]), Path(sys.argv[2]).resolve())
