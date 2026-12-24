#!/usr/bin/env python3
"""Drive the Modbus UART on ORTool0 with independently encoded requests."""

import os
from pathlib import Path
import selectors
import shutil
import struct
import subprocess
import tempfile
import time


PACKAGE = Path(__file__).resolve().parents[3]
SOURCES = ("UART.Mod", "Timers.Mod", "ModbusWire.Mod", "Modbus.Mod", "ModbusDemoMap.Mod", "ModbusDevice.Mod")


def tool(name, default=None):
    path = shutil.which(os.environ.get(name, default or name))
    assert path, f"missing {name}"
    return str(Path(path).resolve())


def build(work, command, *args):
    run = subprocess.run([tool(command), *args], cwd=work, capture_output=True,
                         text=True, timeout=30)
    assert run.returncode == 0, run.stdout + run.stderr
    assert not any(word in run.stdout for word in ("FAILED", "Link error", "not found")), run.stdout


def frame(mode, data):
    if mode == "ASCII":
        data += bytes([-sum(data) & 0xff])
        return b":" + data.hex().upper().encode() + b"\r\n"
    crc = 0xffff
    for byte in data:
        crc ^= byte
        for _ in range(8):
            crc = (crc >> 1) ^ (0xa001 if crc & 1 else 0)
    return data + struct.pack("<H", crc)


class Serial:
    def __init__(self, work):
        self.proc = subprocess.Popen([tool("ORTOOL0", "ORTool0"), "Execute", "ModbusDevice.bin"],
                                     cwd=work, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                     stderr=subprocess.STDOUT)
        self.selector = selectors.DefaultSelector()
        self.selector.register(self.proc.stdout, selectors.EVENT_READ)
        self.pending = bytearray()

    def __enter__(self):
        assert self.read(len(b" 00.00.00 00:00:00\n")).endswith(b"\n")
        assert self.read(len(b"load ModbusDevice.bin\n")) == b"load ModbusDevice.bin\n"
        return self

    def __exit__(self, *_):
        self.selector.close()
        if self.proc.poll() is None:
            self.proc.terminate()
        self.proc.wait(timeout=5)
        self.proc.stdin.close()
        self.proc.stdout.close()

    def write(self, data):
        self.proc.stdin.write(data)
        self.proc.stdin.flush()

    def receive(self, timeout):
        if not self.selector.select(timeout):
            return False
        data = os.read(self.proc.stdout.fileno(), 65536)
        assert data, f"simulator exited ({self.proc.poll()}), output {self.pending!r}"
        self.pending.extend(data)
        return True

    def read(self, count):
        deadline = time.monotonic() + 3
        while len(self.pending) < count and self.receive(max(0, deadline - time.monotonic())):
            pass
        assert len(self.pending) >= count, self.pending.hex()
        result = bytes(self.pending[:count])
        del self.pending[:count]
        return result


def exercise(work, mode):
    with Serial(work) as serial:
        def exchange(request, response, wire=None):
            request = bytes.fromhex(request)
            serial.write(frame(mode, request) if wire is None else wire)
            expected = frame(mode, bytes.fromhex(response))
            assert serial.read(len(expected)) == expected, (mode, request.hex(), expected.hex())

        def ignore(data):
            serial.write(data)
            assert not serial.pending and not serial.receive(0.08), serial.pending.hex()

        exchange("01 01 0000 0010", "01 01 02 0000")
        exchange("01 02 0001 0009", "01 02 02 5501")
        exchange("01 03 0000 0002", "01 03 04 0000 0000")
        exchange("01 04 000B 0002", "01 04 04 100B 100C")
        exchange("01 05 0002 FF00", "01 05 0002 FF00")
        exchange("01 01 0000 0008", "01 01 01 04")
        exchange("01 05 0002 0000", "01 05 0002 0000")
        exchange("01 06 0002 ABCD", "01 06 0002 ABCD")
        exchange("01 0F 0001 0009 02 55 FF", "01 0F 0001 0009")
        exchange("01 01 0000 000B", "01 01 02 AA02")
        exchange("01 10 0003 0002 04 8000 FFFF", "01 10 0003 0002")
        exchange("01 03 0002 0003", "01 03 06 ABCD 8000 FFFF")

        for request in ("00 06 0002 1234", "00 05 0000 FF00", "00 03 0000 0001",
                        "02 06 0002 9999", "00 10 0002 0001 04 00FF"):
            ignore(frame(mode, bytes.fromhex(request)))
        exchange("01 03 0002 0001", "01 03 02 1234")
        exchange("01 01 0000 0001", "01 01 01 01")
        for request, response in (
            ("01 03 0000 0000", "01 83 03"),
            ("01 04 0000 007E", "01 84 03"),
            ("01 01 0000 07D1", "01 81 03"),
            ("01 03 FFFF 0002", "01 83 02"),
            ("01 03 000F 0002", "01 83 02"),
            ("01 05 0000 0100", "01 85 03"),
            ("01 06 0002 9999 00", "01 86 03"),
            ("01 10 0002 0002 02 9999", "01 90 03"),
            ("01 0F 0000 0009 01 00", "01 8F 03"),
            ("01 07", "01 87 01"),
        ):
            exchange(request, response)
        exchange("01 03 0002 0001", "01 03 02 1234")

        data = bytes.fromhex("01 06 0002 9999")
        exchange("01 10 0000 007B F6" + "00" * 246, "01 90 02")
        exchange("01 0F 0000 07B0 F6" + "FF" * 246, "01 8F 02")
        if mode == "RTU":
            good = frame(mode, data)
            ignore(good[:-1] + bytes([good[-1] ^ 1]))
            ignore(good[:3])
            ignore(good[3:])
        else:
            good = frame(mode, data)
            ignore(good[:-4] + b"00\r\n")
            ignore(good[:-1] + b"X")
            ignore(b":" + b"A" * 511 + b"\r\n")
            read = frame(mode, bytes.fromhex("01 04 000B 0002"))
            exchange("01 04 000B 0002", "01 04 04 100B 100C", wire=b":01Z" + read.lower())
        exchange("01 03 0002 0001", "01 03 02 1234")
    print(f"Modbus {mode} UART interop PASS")


def main():
    with tempfile.TemporaryDirectory() as temp:
        work = Path(temp)
        for source in SOURCES:
            shutil.copyfile((PACKAGE / "Lib" / source if (PACKAGE / "Lib" / source).is_file() else PACKAGE / "Lib/RISC5" / source), work / source)
        for mode in ("RTU", "ASCII"):
            device = (PACKAGE / "ModbusDevice.Mod").read_text()
            (work / "ModbusDevice.Mod").write_text(device.replace("Mode = MB.RTU;", f"Mode = MB.{mode};"))
            build(work, "ORP", "Compile", *(f"{source}/as" for source in SOURCES))
            build(work, "ORL", "Link", "ModbusDevice/i")
            exercise(work, mode)

        timing = Path(__file__).with_name("ModbusTiming.Mod")
        shutil.copyfile(timing, work / timing.name)
        build(work, "ORP", "Compile", f"{timing.name}/as")
        build(work, "ORL", "Link", "ModbusTiming/i")
        run = subprocess.run([tool("ORTOOL0", "ORTool0"), "Execute", "ModbusTiming.bin"],
                             cwd=work, capture_output=True, text=True, timeout=10)
        assert run.returncode == 0 and "PASS" in run.stdout and "TRAP" not in run.stdout, run.stdout
        print("Modbus RTU timing, ASCII timeout and maximum read sizes PASS")


if __name__ == "__main__":
    main()
