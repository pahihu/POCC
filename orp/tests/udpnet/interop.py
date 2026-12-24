#!/usr/bin/env python3
"""Exercise RISC5 UDPNet across the emulated ESP UART and host UDP stack."""

from contextlib import closing
import os
from pathlib import Path
import select
import shutil
import socket
import subprocess
import tempfile
import time


PACKAGE = Path(__file__).resolve().parents[3]


def tool(name, default=None):
    path = shutil.which(os.environ.get(name, default or name))
    assert path, f"missing {name}"
    return str(Path(path).resolve())


def build(work, name, *args):
    result = subprocess.run([tool(name), *args], cwd=work, capture_output=True,
                            text=True, timeout=30)
    assert result.returncode == 0, result.stdout + result.stderr
    assert not any(x in result.stdout for x in ("FAILED", "Link error", "not found")), result.stdout


def wait_output(proc, marker):
    deadline = time.monotonic() + 10
    output = bytearray()
    while marker not in output:
        ready, _, _ = select.select([proc.stdout], [], [], max(0, deadline - time.monotonic()))
        assert ready, output
        chunk = os.read(proc.stdout.fileno(), 65536)
        assert chunk, output
        output.extend(chunk)
        assert b"TRAP" not in output, output


def peer():
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.bind(("127.0.0.1", 0))
    sock.settimeout(10)
    return sock


def exercise(work, port):
    target = ("127.0.0.1", port)
    proc = subprocess.Popen([tool("ORTOOL0", "ORTool0"), "Execute", "UDPInterop.bin/i"],
                            cwd=work, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT)
    try:
        with closing(peer()) as first, closing(peer()) as second:
            wait_output(proc, b"UDP READY\n")
            one = b"\x00+IPD,0,4:\r\n\xff"
            two = b"second peer"
            first.sendto(one, target)
            second.sendto(two, target)
            first.sendto(b"drop this datagram when the queue is full", target)
            assert first.recvfrom(2048) == (one, target)
            assert second.recvfrom(2048) == (two, target)
            wait_output(proc, b"UDP SECOND\n")
            first.sendto(b"", target)
            second.sendto(b"abcdef", target)
            assert second.recvfrom(2048) == (b"abc", target)
            wait_output(proc, b"UDP REBOUND\n")
            full = bytes(range(256)) * 5 + bytes(range(180))
            second.sendto(full, target)
            assert second.recvfrom(2048) == (full, target)
            wait_output(proc, b"UDP PASS\n")
    finally:
        if proc.poll() is None:
            proc.terminate()
        proc.wait(timeout=5)
        proc.stdout.close()


def main():
    with tempfile.TemporaryDirectory() as directory:
        work = Path(directory)
        for pattern in ("*.smb", "*.rsc"):
            for source in PACKAGE.glob(pattern):
                shutil.copyfile(source, work / source.name)
        for name in ("TCPUART.Mod", "TCPNet.Mod", "UDPNet.Mod"):
            shutil.copyfile((PACKAGE / "Lib" / name if (PACKAGE / "Lib" / name).is_file() else PACKAGE / "Lib/RISC5" / name), work / name)
        with closing(peer()) as reserve:
            port = reserve.getsockname()[1]
        source = Path(__file__).with_name("UDPInterop.Mod").read_text()
        (work / "UDPInterop.Mod").write_text(source.replace("Port = 30123", f"Port = {port}"))
        build(work, "ORP", "Compile", "TCPUART.Mod/as", "TCPNet.Mod/as", "UDPNet.Mod/as", "UDPInterop.Mod/as")
        build(work, "ORL", "Link", "UDPInterop/i")
        exercise(work, port)
    print("UDPNet ORTool0 UDP interoperability PASS")


if __name__ == "__main__":
    main()
