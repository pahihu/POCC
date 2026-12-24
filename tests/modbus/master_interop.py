#!/usr/bin/env python3
"""Test command interfaces, serial frames, and simultaneous TCP links in ORTool0."""
from contextlib import contextmanager
import os
from pathlib import Path
import select
import shutil
import socket
import struct
import subprocess
import tempfile
import time

from interop import PACKAGE, build, frame, tool
from tcp_interop import packet, receive


def serial_output(proc, length):
    result = bytearray()
    deadline = time.monotonic() + 8
    while len(result) < length:
        ready, _, _ = select.select([proc.stdout], [], [], max(0, deadline - time.monotonic()))
        assert ready, result
        data = os.read(proc.stdout.fileno(), length - len(result))
        assert data, result
        result.extend(data)
    return bytes(result)


def serial_input(proc, data):
    proc.stdin.write(data)
    proc.stdin.flush()


@contextmanager
def device(root, name, port, tcp_control):
    work = root / name
    work.mkdir()
    for pattern in ("*.smb", "*.rsc"):
        for source in PACKAGE.glob(pattern):
            shutil.copyfile(source, work / source.name)
    source = (PACKAGE / "ModbusMasterDevice.Mod").read_text()
    source = source.replace("ControlPort = 1502", f"ControlPort = {port}")
    if not tcp_control:
        source = source.replace("TCPControl = TRUE", "TCPControl = FALSE")
    (work / "ModbusMasterDevice.Mod").write_text(source)
    build(work, "ORP", "Compile", "ModbusMasterDevice.Mod/as")
    build(work, "ORL", "Link", "ModbusMasterDevice/i")
    proc = subprocess.Popen([tool("ORTOOL0", "ORTool0"), "Execute", "ModbusMasterDevice.bin/ia"],
                            cwd=work, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT, bufsize=0)
    try:
        assert serial_output(proc, len(b" 00.00.00 00:00:00\n")).endswith(b"\n")
        banner = b"load ModbusMasterDevice.bin\n"
        assert serial_output(proc, len(banner)) == banner
        yield proc
    finally:
        if proc.poll() is None:
            proc.terminate()
        proc.wait(timeout=5)
        proc.stdin.close()
        proc.stdout.close()


def connect(port):
    deadline = time.monotonic() + 8
    while True:
        try:
            peer = socket.create_connection(("127.0.0.1", port), timeout=6)
            return peer
        except ConnectionRefusedError:
            if time.monotonic() >= deadline:
                raise
            time.sleep(0.02)


def use_tcp_slave(listener, expected, reply, unit, bad_id=False):
    peer, _ = listener.accept()
    with peer:
        peer.settimeout(6)
        tid, pid, length, dest = struct.unpack(">HHHB", receive(peer, 7))
        assert (pid, length, dest) == (0, len(expected) + 1, unit)
        assert receive(peer, len(expected)) == expected
        wire = packet((tid + int(bad_id)) & 0xFFFF, reply, unit)
        peer.sendall(wire[:5])
        time.sleep(0.01)
        peer.sendall(wire[5:])
        assert peer.recv(1) == b""


def test_tcp_control(root, listener):
    with socket.socket() as temporary:
        temporary.bind(("127.0.0.1", 0))
        port = temporary.getsockname()[1]
    with device(root, "tcp", port, True) as proc, connect(port) as peer, peer.makefile("rb") as stream:
        # Exercise TCP fragmentation and two independent serial routes.
        peer.sendall(b"RTU ")
        peer.sendall(b"7 0300000001\r\n")
        request = frame("RTU", bytes.fromhex("07 0300000001"))
        assert serial_output(proc, len(request)) == request
        serial_input(proc, frame("RTU", bytes.fromhex("07 03021234")))
        assert stream.readline() == b"OK 03021234\r\n"

        peer.sendall(b"ASCII 8 0100000001\n")
        request = frame("ASCII", bytes.fromhex("08 0100000001"))
        assert serial_output(proc, len(request)) == request
        serial_input(proc, frame("ASCII", bytes.fromhex("08 010101")))
        assert stream.readline() == b"OK 010101\r\n"

        peer.sendall(b"RTU 0 060000002A\n")
        request = frame("RTU", bytes.fromhex("00 060000002A"))
        assert serial_output(proc, len(request)) == request
        assert stream.readline() == b"OK\r\n"

        remote = listener.getsockname()[1]
        commands = f"TCP 127.0.0.1 {remote} 255 0400000001\n".encode()
        peer.sendall(commands)
        use_tcp_slave(listener, bytes.fromhex("0400000001"), b"\x84\x02", 255)
        assert stream.readline() == b"OK 8402\r\n"
        peer.sendall(commands)
        use_tcp_slave(listener, bytes.fromhex("0400000001"), b"\x04\x02\x12\x34", 255, bad_id=True)
        assert stream.readline() == b"ERR 9\r\n"

        peer.sendall(b"A" * 700 + b"\nRTU 1 1\nRTU 0 0300000001\n")
        for _ in range(3):
            assert stream.readline() == b"ERR 1\r\n"
        peer.sendall(b"RTU 7 0300000001\n")
        request = frame("RTU", bytes.fromhex("07 0300000001"))
        assert serial_output(proc, len(request)) == request
        corrupt = frame("RTU", bytes.fromhex("07 03021234"))
        serial_input(proc, corrupt[:-1] + bytes([corrupt[-1] ^ 1]))
        assert stream.readline() == b"ERR 9\r\n"
        peer.sendall(b"RTU 7 0300000001\n")
        assert serial_output(proc, len(request)) == request
        assert stream.readline() == b"ERR 5\r\n"


def test_serial_control(root, listener):
    with device(root, "serial", 0, False) as proc:
        remote = listener.getsockname()[1]
        serial_input(proc, f"TCP 127.0.0.1 {remote} 17 060000002A\n".encode())
        message = bytes.fromhex("060000002A")
        use_tcp_slave(listener, message, message, 17)
        expected = b"OK 060000002A\r\n"
        assert serial_output(proc, len(expected)) == expected


def main():
    with tempfile.TemporaryDirectory() as temp, socket.socket() as listener:
        listener.bind(("127.0.0.1", 0))
        listener.listen(1)
        listener.settimeout(8)
        test_tcp_control(Path(temp), listener)
        test_serial_control(Path(temp), listener)
    print("Modbus master ASCII/RTU/TCP and serial/TCP control PASS")


if __name__ == "__main__":
    main()
