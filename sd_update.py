#!/usr/bin/env python3
"""Provision and manage paired SD boot and application images."""
import argparse
from dataclasses import dataclass
import hashlib
import hmac
import os
from pathlib import Path
import socket
import struct
import sys
import zlib

import flatsystem as flat

PORT = 1503
SECTOR = flat.SECTOR_SIZE
LIMIT = 110 * SECTOR
SLOT_SECTORS = LIMIT // SECTOR
RESERVED = 3 + 4 * SLOT_SECTORS
MARKER = 0x314D4241
CHUNK = 256
OPERATIONS = {"stage-boot": 1, "stage-app": 2, "trial": 3, "swap": 4, "reboot": 5}
PHASES = ("idle", "armed", "attempted", "healthy", "failed")


def read_binary(path):
    with path.open("rb") as stream:
        data = stream.read(LIMIT + 1)
    if not flat.BOOT_HEADER.size <= len(data) <= LIMIT or len(data) % 4:
        raise ValueError(f"{path}: expected a word-aligned binary of at most 110 KiB")
    branch, _, destination, _, length, _, _, fingerprint = flat.BOOT_HEADER.unpack_from(data)
    entry = ((branch & 0xFFFFFF) + 1) * 4
    if (fingerprint != flat.BOOT_FINGERPRINT or destination != 0 or length != len(data)
            or branch >> 24 != 0xE7 or not flat.BOOT_HEADER.size <= entry < length):
        raise ValueError(f"{path}: expected a complete ORL binary for address zero")
    return data


def read_key(path):
    with path.open("rb") as stream:
        key = stream.read(33)
    if len(key) != 32 or not any(key):
        raise ValueError("the key file must contain exactly 32 bytes and a nonzero key")
    return key


def with_crc(data):
    return (data + struct.pack("<I", zlib.crc32(data))).ljust(SECTOR, b"\0")


def provision(path, selector, boot, app, key, app_name="Application.bin"):
    name = app_name.encode("ascii")
    if not 1 <= len(name) <= 63 or any(byte < 32 or byte > 126 for byte in name):
        raise ValueError("application name must be 1–63 printable ASCII characters")
    with flat.edit_image(path) as stream:
        image = flat.FlatImage(stream)
        if flat.WORD.unpack_from(image.read_sector(0), 32)[0] == MARKER:
            raise ValueError("image is already provisioned for paired updates")
        base = image.capacity + flat.BOOT_LIMIT // SECTOR
        if base + RESERVED > 0x40000000:
            raise ValueError("the update slots exceed the SD block address range")
        flat.install_boot(image, selector)
        stream.truncate(max(os.fstat(stream.fileno()).st_size, (base + RESERVED) * SECTOR))
        fields = struct.pack("<9I", 0x314A4241, 1, 0, 0, 0, len(boot), len(app), 0, 0)
        digests = hashlib.sha256(boot).digest() + hashlib.sha256(app).digest() + bytes(64)
        image.write_sector(base, with_crc(fields + digests))
        image.write_sector(base + 1, bytes(SECTOR))
        image.write_sector(base + 2, with_crc(struct.pack("<I", 0x314B4241) + key + name.ljust(64, b"\0")))
        for slot, data in enumerate((boot, app)):
            image.write_sector(base + 3 + slot * SLOT_SECTORS, data.ljust(LIMIT, b"\0"))
        image.set_word(0, 32, MARKER)


@dataclass(frozen=True)
class Status:
    generation: int
    permanent: int
    phase: int
    staged: int
    name: str


def read_line(stream):
    line = stream.readline(256)
    if not line.endswith(b"\r\n"):
        raise ValueError("incomplete or invalid device reply")
    return line[:-2].decode("ascii")


def read_status(stream):
    version, generation, permanent, phase, staged, name = read_line(stream).split(" ", 5)
    status = Status(int(generation), int(permanent), int(phase), int(staged), name)
    if (version != "AB1" or not 0 < status.generation <= 0x7FFFFFFF
            or status.permanent not in (0, 1) or not 0 <= status.phase < len(PHASES)
            or not 0 <= status.staged <= 3 or not name):
        raise ValueError("invalid boot updater status")
    return status


def command_header(op, generation, payload, key):
    digest = hashlib.sha256(payload).digest() if payload else bytes(32)
    header = struct.pack("<4I", 0x31554241, op, generation, len(payload)) + digest
    return header + hmac.digest(key, struct.pack(">II", generation, len(header)) + header, "sha256")


def expect(stream, expected):
    reply = read_line(stream)
    if reply != expected:
        raise ValueError(f"device replied {reply!r}, expected {expected!r}")


def remote(host, port, timeout, operation, key=None, payload=b""):
    with socket.create_connection((host, port), timeout) as connection:
        with connection.makefile("rb") as stream:
            status = read_status(stream)
            if operation == "status":
                return status
            connection.sendall(command_header(OPERATIONS[operation], status.generation, payload, key))
            if payload:
                expect(stream, "READY")
                for offset in range(0, len(payload), CHUNK):
                    connection.sendall(payload[offset:offset + CHUNK])
                    if offset + CHUNK < len(payload):
                        expect(stream, "NEXT")
            expect(stream, "OK")
            return status


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    setup = commands.add_parser("provision", help="initialize the update areas on a Flat image")
    setup.add_argument("image", type=Path)
    for field in ("selector", "boot", "app", "key-file"):
        setup.add_argument(f"--{field}", type=Path, required=True)
    setup.add_argument("--app-name", default="Application.bin")
    for name in ("status", *OPERATIONS):
        command = commands.add_parser(name)
        command.add_argument("host")
        if name.startswith("stage-"):
            command.add_argument("binary", type=Path)
        if name != "status":
            command.add_argument("--key-file", type=Path, required=True)
        command.add_argument("--port", type=int, default=PORT)
        command.add_argument("--timeout", type=float, default=90)
    args = parser.parse_args()
    try:
        if args.command == "provision":
            provision(args.image, args.selector, read_binary(args.boot), read_binary(args.app),
                      read_key(args.key_file), args.app_name)
        else:
            key = read_key(args.key_file) if args.command != "status" else None
            payload = read_binary(args.binary) if args.command.startswith("stage-") else b""
            status = remote(args.host, args.port, args.timeout, args.command, key, payload)
            if args.command == "status":
                side = "AB"[status.permanent]
                print(f"generation={status.generation} permanent={side} phase={PHASES[status.phase]} "
                      f"staged={status.staged} application={status.name}")
            else:
                print("OK")
    except (flat.FlatError, OSError, ValueError) as error:
        parser.exit(1, f"{parser.prog}: {error}\n")


if __name__ == "__main__":
    main()
