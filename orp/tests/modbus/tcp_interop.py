#!/usr/bin/env python3
"""Exercise a real Modbus TCP byte stream through ORTool0's outbound link."""
from pathlib import Path
import os
import select
import shutil
import socket
import struct
import subprocess
import tempfile
import time

from interop import PACKAGE, build, tool


def packet(tid, pdu, unit=1):
    return struct.pack(">HHHB", tid, 0, len(pdu) + 1, unit) + pdu


def receive(peer, count):
    data = bytearray()
    while len(data) < count:
        part = peer.recv(count - len(data))
        assert part, data
        data.extend(part)
    return bytes(data)


def response(peer, tid, payload, unit=1):
    expected = packet(tid, bytes.fromhex(payload), unit)
    assert receive(peer, len(expected)) == expected, expected.hex()


def read_write(peer):
    wire = packet(0x9ABC, bytes.fromhex("0300000002"), 0xff)
    for part in (wire[:1], wire[1:5], wire[5:7], wire[7:]):
        peer.sendall(part)
        time.sleep(0.008)
    response(peer, 0x9ABC, "03 04 0000 0000", 0xff)

    cases = (
        ("05 0002 FF00", "05 0002 FF00", 0),
        ("01 0000 0008", "01 01 04", 1),
        ("02 0001 0009", "02 02 5501", 2),
        ("06 0002 ABCD", "06 0002 ABCD", 1),
        ("0F 0001 0009 02 55 FF", "0F 0001 0009", 1),
        ("01 0000 000B", "01 02 AA02", 1),
        ("10 0003 0002 04 8000 FFFF", "10 0003 0002", 1),
        ("03 0002 0003", "03 06 ABCD 8000 FFFF", 1),
        ("10 0002 0002 02 9999", "90 03", 1),
        ("03 0002 0001", "03 02 ABCD", 1),
        ("01 FFFF 0002", "81 02", 1),
        ("07", "87 01", 1),
    )
    peer.sendall(b"".join(packet(i, bytes.fromhex(req), unit)
                         for i, (req, _, unit) in enumerate(cases)))
    for i, (_, reply, unit) in enumerate(cases):
        response(peer, i, reply, unit)

    registers = struct.pack(">125H", *range(0x10, 0x10 + 125))
    # Maximum write size, followed by two 259-byte responses.
    write = bytes.fromhex("10 0000 007B F6") + bytes(246)
    peer.sendall(packet(80, write) + packet(81, bytes.fromhex("04 0010 007D"))
                + packet(0xffff, bytes.fromhex("04 0010 007D"), 0))
    response(peer, 80, "90 02")
    response(peer, 81, "04 FA " + registers.hex())
    response(peer, 0xffff, "04 FA " + registers.hex(), 0)


def wait_pass(proc):
    output = bytearray()
    deadline = time.monotonic() + 8
    while b"Modbus TCP PASS" not in output:
        ready, _, _ = select.select([proc.stdout], [], [], max(0, deadline - time.monotonic()))
        assert ready, output
        data = os.read(proc.stdout.fileno(), 4096)
        assert data, output
        output.extend(data)
        assert b"TRAP" not in output, output


def exercise(work):
    with socket.socket() as listener:
        listener.bind(("127.0.0.1", 0))
        listener.listen(1)
        listener.settimeout(10)
        port = listener.getsockname()[1]
        proc = subprocess.Popen([tool("ORTOOL0", "ORTool0"), "Execute", "ModbusTCPInterop.bin/iaw", str(port)],
                                cwd=work, stdout=subprocess.PIPE, stdin=subprocess.DEVNULL,
                                stderr=subprocess.STDOUT)
        try:
            for i in range(7):
                peer, _ = listener.accept()
                with peer:
                    peer.settimeout(6)
                    if i == 0:
                        read_write(peer)
                        peer.shutdown(socket.SHUT_WR)
                    elif i in (1, 2, 3):
                        pid, length = ((1, 6), (0, 1), (0, 255))[i - 1]
                        peer.sendall(struct.pack(">HHH", 1, pid, length))
                    elif i in (4, 5):
                        peer.sendall(packet(90, bytes.fromhex("06 0000 1234"))[:-1])
                        if i == 4:
                            peer.shutdown(socket.SHUT_WR)
                    else:
                        peer.sendall(packet(1, bytes.fromhex("06 0000 1234"), 2)
                                     + packet(2, bytes.fromhex("03 0000 0001")))
                        response(peer, 2, "03 02 0000")
                        peer.shutdown(socket.SHUT_WR)
                    try:
                        assert peer.recv(1) == b"", i
                    except (TimeoutError, ConnectionResetError) as error:
                        raise AssertionError(f"session {i + 1} did not close cleanly") from error
            wait_pass(proc)
        except BaseException:
            if proc.poll() is None:
                proc.terminate()
                proc.wait(timeout=5)
            print(proc.stdout.read().decode(errors="replace"))
            raise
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
        source = Path(__file__).with_name("ModbusTCPInterop.Mod")
        shutil.copyfile(source, work / source.name)
        build(work, "ORP", "Compile", "ModbusTCPInterop.Mod/as")
        build(work, "ORL", "Link", "ModbusTCPInterop/i")
        exercise(work)
        print("Modbus TCP ORTool0 interoperability PASS")

        source = Path(__file__).with_name("ModbusTCPListen.Mod")
        shutil.copyfile(source, work / source.name)
        shutil.copyfile(PACKAGE / "orp/tests/tcpnet/TCPUART.Mod", work / "TCPUART.Mod")
        shutil.copyfile(PACKAGE / "Lib/TCPNet.Mod", work / "TCPNet.Mod")
        build(work, "ORP", "Compile", "TCPUART.Mod/as", "TCPNet.Mod/as", "ModbusTCPListen.Mod/as")
        build(work, "ORL", "Link", "ModbusTCPListen/i")
        run = subprocess.run([tool("ORTOOL0", "ORTool0"), "Execute", "ModbusTCPListen.bin/ia"],
                             cwd=work, capture_output=True, text=True, timeout=10)
        assert run.returncode == 0 and "Modbus TCP listener PASS" in run.stdout and "TRAP" not in run.stdout, run.stdout
        print("Modbus TCP listener PASS (mock ESP-AT UART)")


if __name__ == "__main__":
    main()
