#!/usr/bin/env python3
"""Exercise SNTP over ORTool0's ESP-AT UART and real loopback UDP sockets."""

from contextlib import closing
from pathlib import Path
import shutil
import struct
import subprocess
import sys
import tempfile
import time

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from udpnet.interop import PACKAGE, build, peer, tool, wait_output


def reply(request, seconds, flags=0x24, stratum=2):
    wire_seconds = (seconds + 2208988800) & 0xFFFFFFFF
    packet = bytearray(48)
    packet[0:2] = bytes([flags, stratum])
    packet[24:32] = request[40:48]
    struct.pack_into(">II", packet, 40, wire_seconds, 0x80000000)
    return packet


def exercise(work, server, other, local_port):
    target = ("127.0.0.1", local_port)
    proc = subprocess.Popen([tool("ORTOOL0", "ORTool0"), "Execute", "SNTPInterop.bin/i"],
                            cwd=work, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT)
    tokens = set()

    def request():
        packet, source = server.recvfrom(256)
        assert source == target
        assert len(packet) == 48 and packet[0] == 0x23 and packet[1:40] == bytes(39)
        token = packet[40:48]
        assert token != bytes(8) and token not in tokens
        tokens.add(token)
        return packet

    try:
        first = request()
        wrong = reply(first, 1760000001)
        other.sendto(wrong, target)
        time.sleep(0.02)
        stale = wrong.copy()
        stale[31] ^= 1
        for bad in (stale, wrong[:47], reply(first, 1760000001, flags=0xE4),
                    reply(first, 1760000001, flags=0x23),
                    reply(first, 1760000001, flags=0x2C),
                    reply(first, 1760000001, stratum=16), wrong[:40] + bytes(8)):
            server.sendto(bad, target)
            time.sleep(0.02)
        server.sendto(reply(first, 1760000000) + bytes(16), target)
        server.sendto(reply(request(), 2085978496, flags=0x1C), target)
        server.sendto(reply(request(), 2147483647), target)
        server.sendto(reply(request(), 2147483648), target)
        kod = reply(request(), 1760000000, flags=0xE4, stratum=0)
        kod[12:16] = b"RATE"
        server.sendto(kod, target)
        request()  # Deliberately let this request time out.
        server.sendto(reply(request(), 2085978497), target)
        wait_output(proc, b"SNTP PASS\r\n")
    finally:
        if proc.poll() is None:
            proc.terminate()
        proc.wait(timeout=5)
        proc.stdout.close()


def main():
    with tempfile.TemporaryDirectory() as directory, closing(peer()) as server, closing(peer()) as other:
        work = Path(directory)
        with closing(peer()) as reserve:
            local_port = reserve.getsockname()[1]
        for pattern in ("*.smb", "*.rsc"):
            for source in PACKAGE.glob(pattern):
                shutil.copyfile(source, work / source.name)
        source = Path(__file__).with_name("SNTPInterop.Mod").read_text()
        source = source.replace("LocalPort = 30123", f"LocalPort = {local_port}")
        source = source.replace("Port = 30124", f"Port = {server.getsockname()[1]}")
        (work / "SNTPInterop.Mod").write_text(source)
        build(work, "ORP", "Compile", "SNTPInterop.Mod/as")
        build(work, "ORL", "Link", "SNTPInterop/i")
        exercise(work, server, other, local_port)
    print("SNTP client ORTool0 UDP interoperability PASS")


if __name__ == "__main__":
    main()
