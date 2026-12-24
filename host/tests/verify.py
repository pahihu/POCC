#!/usr/bin/env python3
"""Build native executables and verify ComsTime, native files and sockets."""
import os
from pathlib import Path
import re
import socket
import struct
import subprocess
import sys
import tempfile
import time

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "orp/tests"))
from test_collatz import expected_rows, read_rows

FIXTURES = Path(__file__).resolve().parent
PAYLOAD = b"\x00\xff\x07"


def build(source, work):
    output = work / ("build-" + Path(source).stem)
    result = subprocess.run(
        ["sh", str(ROOT / "host/build.sh"), str(source), str(output)],
        cwd=ROOT, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=120,
    )
    assert result.returncode == 0, result.stdout
    name = Path(source).stem
    return output / (name + (".exe" if os.name == "nt" else ""))


def run(exe, cwd, env=None):
    result = subprocess.run(
        [exe], cwd=cwd, env=env, stdin=subprocess.DEVNULL, text=True,
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=30,
    )
    assert result.returncode == 0, result.stdout
    return result.stdout


def read_exact(sock, count):
    data = bytearray()
    while len(data) < count:
        part = sock.recv(count - len(data))
        assert part, bytes(data)
        data.extend(part)
    return bytes(data)


def connect(port, process):
    deadline = time.monotonic() + 4
    while process.poll() is None and time.monotonic() < deadline:
        try:
            return socket.create_connection(("127.0.0.1", port), timeout=1)
        except ConnectionRefusedError:
            time.sleep(0.01)
    raise AssertionError("Native TCP listener did not start")


def check_net(work):
    with socket.socket() as peer_tcp, socket.socket(type=socket.SOCK_DGRAM) as peer_udp:
        peer_tcp.bind(("127.0.0.1", 0))
        peer_tcp.listen(1)
        peer_tcp.settimeout(6)
        peer_udp.bind(("127.0.0.1", 0))
        peer_udp.settimeout(6)
        with socket.socket() as local_tcp, socket.socket(type=socket.SOCK_DGRAM) as local_udp:
            local_tcp.bind(("127.0.0.1", 0))
            local_udp.bind(("127.0.0.1", 0))
            ports = [s.getsockname()[1] for s in (peer_tcp, local_tcp, peer_udp, local_udp)]
        source = work / "HostNet.Mod"
        content = (FIXTURES / source.name).read_text()
        source.write_text(re.sub(r"4916[0-3]", lambda m: str(ports[int(m[0][-1])]), content))
        exe = build(source, work)
        process = subprocess.Popen([exe], cwd=work, stdin=subprocess.DEVNULL,
                                   stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        try:
            conn, _ = peer_tcp.accept()
            with conn:
                conn.settimeout(6)
                conn.sendall(PAYLOAD)
                assert read_exact(conn, len(PAYLOAD)) == PAYLOAD
            with connect(ports[1], process) as conn:
                conn.sendall(PAYLOAD)
                assert read_exact(conn, len(PAYLOAD)) == PAYLOAD
            packet, source = peer_udp.recvfrom(100)
            assert packet == PAYLOAD and source[1] == ports[3]
            peer_udp.sendto(PAYLOAD + bytes([9] * 9), source)
            output = process.communicate(timeout=8)[0]
            assert process.returncode == 0 and "HostNet PASS" in output, output
        finally:
            if process.poll() is None:
                process.kill()
                process.communicate()


def check_websocket(work):
    with socket.socket() as reserver:
        reserver.bind(("127.0.0.1", 0))
        port = reserver.getsockname()[1]
    source = work / "WebSocketDevice.Mod"
    source.write_text((ROOT / source.name).read_text().replace("Port = 80;", f"Port = {port};"))
    exe = build(source, work)
    process = subprocess.Popen([exe], cwd=work, stdin=subprocess.DEVNULL,
                               stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    try:
        with connect(port, process) as conn:
            conn.settimeout(3)
            conn.sendall(
                b"GET /ws HTTP/1.1\r\nHost: localhost\r\nUpgrade: websocket\r\n"
                b"Connection: Upgrade\r\nSec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\n"
                b"Sec-WebSocket-Version: 13\r\n\r\n"
            )
            headers = bytearray()
            while not headers.endswith(b"\r\n\r\n"):
                headers.extend(read_exact(conn, 1))
            assert b"101 Switching Protocols" in headers, headers
            assert b"Sec-WebSocket-Accept: s3pPLMBiTxaQ9kYGzzhZRbK+xOo=" in headers, headers
    finally:
        if process.poll() is None:
            process.kill()
        process.communicate()


def main():
    with tempfile.TemporaryDirectory() as directory:
        work = Path(directory)
        env = dict(os.environ)
        env.pop("FLATDIR", None)
        out = run(build("ComsTime", work), work, env)
        assert out.startswith("Communication Time benchmark\nNofTasks="), out
        assert "Channel comm + Context Switch" in out, out
        print("ComsTime benchmark passed", flush=True)

        out = run(build(FIXTURES / "HostCoroAlignment.Mod", work), work, env)
        assert "HostCoroAlignment PASS" in out, out
        print("Unaligned coroutine stack passed", flush=True)

        data = work / "native data"
        data.mkdir()
        out = run(build("CollatzBench", work), work, dict(env, FLATDIR=str(data)))
        assert "CollatzBench PASS" in out, out
        maximum = int(re.search(r"^starts (\d+)$", out, re.M)[1])
        rows = read_rows((data / "collatz.DBF").read_bytes())
        assert rows == expected_rows(maximum)
        print(f"Collatz DBF verified ({len(rows)} rows)", flush=True)

        out = run(build(FIXTURES / "HostNumericBuffers.Mod", work), work, dict(env, FLATDIR=str(data)))
        assert "HostNumericBuffers PASS" in out, out

        exe = build(FIXTURES / "HostFiles.Mod", work)
        for target, settings in ((work, env), (data, dict(env, FLATDIR=str(data)))):
            (target / "seed.bin").write_bytes(PAYLOAD)
            assert "HostFiles PASS" in run(exe, work, settings)
            assert not any(target.glob(".pocc-*.tmp"))
            assert not (target / "seed.bin").exists()
            assert (target / "renamed.bin").read_bytes() == (
                struct.pack("<if", -2, 1.5) + b"\x80\x80\x80\x80\x78\xff\xff\xff\xff\x07"
            )
        print("Native flat-file operations passed in the current directory and FLATDIR", flush=True)
        check_net(work)
        print("Native TCP and UDP loopback passed", flush=True)
        for name in ("SSHCryptoTest", "AESCTRTest"):
            exe = build(ROOT / "orp/tests/sshcrypto" / (name + ".Mod"), work)
            assert f"{name} PASS" in run(exe, work, env)
        print("SSH crypto and AES-CTR reference vectors passed", flush=True)
        check_websocket(work)
        print("WebSocket handshake passed", flush=True)


if __name__ == "__main__":
    main()
