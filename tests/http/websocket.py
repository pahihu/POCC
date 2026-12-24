#!/usr/bin/env python3
"""Exercise the WebSocket upgrade and frames over the ORTool0 TCP emulator."""
import base64
import hashlib
import os
from pathlib import Path
import shutil
import socket
import struct
import subprocess
import sys
import tempfile


GUID = b"258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
EXAMPLE = b"dGhlIHNhbXBsZSBub25jZQ=="


def request(key=EXAMPLE, version=b"13", path=b"/ws", extra=b""):
    return (
        b"GET " + path + b" HTTP/1.1\r\n"
        b"Host: localhost\r\nUpGrAdE: WebSocket\r\nConnection: keep-alive, uPgRaDe\r\n"
        b"Sec-WebSocket-Version: " + version + b"\r\n"
        b"Sec-WebSocket-Key: " + key + b"\r\n" + extra + b"\r\n"
    )


def headers(stream):
    line = stream.readline()
    assert line.endswith(b"\r\n"), line
    result = {}
    while True:
        field = stream.readline()
        if field == b"\r\n":
            return line, result
        name, sep, value = field.partition(b":")
        assert sep, field
        result[name.lower()] = value.strip()


def connect(peer, stream, key=EXAMPLE, early=b""):
    peer.sendall(request(key=key, extra=b"Sec-WebSocket-Extensions: permessage-deflate\r\n") + early)
    status, fields = headers(stream)
    assert status == b"HTTP/1.1 101 Switching Protocols\r\n", status
    accept = base64.b64encode(hashlib.sha1(key + GUID).digest())
    assert fields[b"sec-websocket-accept"] == accept, fields
    assert fields[b"upgrade"].lower() == b"websocket"
    assert fields[b"connection"].lower() == b"upgrade"
    assert b"sec-websocket-extensions" not in fields


def frame(op, data=b"", *, final=True):
    mask = b"\x0a\x21\xd7\x50"
    head = bytes([128 * final + op])
    if len(data) < 126:
        head += bytes([128 + len(data)])
    else:
        head += b"\xfe" + struct.pack("!H", len(data))
    return head + mask + bytes(byte ^ mask[i % 4] for i, byte in enumerate(data))


def read_frame(stream):
    a, b = stream.read(2)
    assert a & 0xf0 == 0x80 and b < 128, (a, b)
    length = struct.unpack("!H", stream.read(2))[0] if b == 126 else b
    payload = stream.read(length)
    assert len(payload) == length
    return a & 15, payload


def close(peer, stream):
    payload = struct.pack("!H", 1000) + b"bye"
    peer.sendall(frame(8, payload))
    assert read_frame(stream) == (8, payload)


def exchange(i, peer, stream):
    if i == 0:
        connect(peer, stream, early=frame(1, b"hello"))
        assert read_frame(stream) == (1, b"hello")
        data = bytes(range(256)) * 4
        peer.sendall(frame(2, data))
        assert read_frame(stream) == (2, data)
        peer.sendall(frame(1, b"\xe2", final=False) + frame(9, b"ping") + frame(0, b"\x82\xac"))
        assert read_frame(stream) == (10, b"ping")
        assert read_frame(stream) == (1, b"\xe2\x82\xac")
        text = b"zero\x00then \xf4\x8f\xbf\xbf"
        peer.sendall(frame(1, text))
        assert read_frame(stream) == (1, text)
        close(peer, stream)
    elif i == 1:
        connect(peer, stream, key=base64.b64encode(os.urandom(16)))
        peer.sendall(frame(8))
        assert read_frame(stream) == (8, b"")
    elif 2 <= i <= 8:
        connect(peer, stream)
        bad, code = [
            (b"\x81\x01x", 1002),
            (frame(1, b"\xed\xa0\x80"), 1007),
            (frame(2, bytes(1025)), 1009),
            (frame(1, bytes(800), final=False) + frame(0, bytes(300)), 1009),
            (frame(9, b"ping", final=False), 1002),
            (frame(8, b"\x03\xed"), 1002),
            (b"\x82\xff" + struct.pack("!Q", 65536), 1009),
        ][i - 2]
        peer.sendall(bad)
        assert read_frame(stream) == (8, struct.pack("!H", code))
    else:
        wire, code = [
            (request(version=b"12"), b"426"),
            (request(key=b"not-a-base64-key"), b"400"),
            (request(path=b"/missing"), b"404"),
            (b"GET /index.html HTTP/1.0\r\n\r\n", b"404"),
            (b"POST /health HTTP/1.0\r\nContent-Length: 0\r\n\r\n", b"501"),
            (b"HEAD /health HTTP/1.0\r\n\r\n", b"200"),
        ][i - 9]
        peer.sendall(wire)
        status, fields = headers(stream)
        assert status.split()[1] == code, status
        if wire.startswith(b"HEAD"):
            assert fields[b"content-length"] == b"5"
        if code == b"426":
            assert fields[b"sec-websocket-version"] == b"13"
    assert stream.read() == b""


def run(simulator):
    with tempfile.TemporaryDirectory() as temp, socket.socket() as listener:
        work = Path(temp)
        shutil.copyfile("WebSocketInterop.bin", work / "WebSocketInterop.bin")
        listener.bind(("127.0.0.1", 0))
        listener.listen()
        listener.settimeout(10)
        port = str(listener.getsockname()[1])
        with subprocess.Popen(
            [simulator, "Execute", "WebSocketInterop.bin/aimw", port],
            cwd=work, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
        ) as sim:
            try:
                for i in range(15):
                    peer, _ = listener.accept()
                    with peer, peer.makefile("rb") as stream:
                        peer.settimeout(10)
                        exchange(i, peer, stream)
                output, _ = sim.communicate(timeout=10)
                assert b"WebSocketInterop PASS" in output and b"TRAP" not in output, output
            except BaseException:
                sim.kill()
                output, _ = sim.communicate()
                print(output.decode(errors="replace"), file=sys.stderr)
                raise
    print("WebSocketInterop PASS (15 connections)")


if __name__ == "__main__":
    run(shutil.which(sys.argv[1]))
