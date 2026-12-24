#!/usr/bin/env python3
"""Exercise the Flat host CLI and exchange one image with ORTool0."""

import os
from pathlib import Path
import shutil
import struct
import subprocess
import sys
import tempfile

HERE = Path(__file__).resolve().parent
PACKAGE = HERE.parents[2]
SECTOR = 1024
BOUNDARY = 253 * 254 * SECTOR


def command(args, cwd, expected=0):
    result = subprocess.run(args, cwd=cwd, text=True, stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT, timeout=120)
    assert result.returncode == expected, (args, result.stdout)
    assert not any(s in result.stdout for s in ("TRAP", "FAILED", "Link error", "usage: OR")), result.stdout
    return result.stdout


def host(work, *args, expected=0):
    return command([sys.executable, str(PACKAGE / "flatsystem.py"),
                    "--image", str(work / "risk.img"), *map(str, args)], work, expected)


def tool(name, default=None):
    path = shutil.which(os.environ.get(name, default or name))
    assert path, f"missing {name}"
    return str(Path(path).resolve())


def directory_put_tests(work):
    image = work / "risk.img"
    source = work / "tree"
    nested = source / "nested"
    nested.mkdir(parents=True)
    (source / "a.bin").write_bytes(b"\x00\xff")
    lines = nested / "lines.txt"
    lines.write_bytes(b"a\r\nb\rc")
    os.utime(lines, (1700000000, 1700000000))
    (nested / "empty").touch()
    (nested / "loop").symlink_to(source, target_is_directory=True)
    (source / "alias").symlink_to(lines)

    host(work, "mkfs", "--sectors", 32)
    host(work, "put", "--text", source)
    assert host(work, "ls").splitlines() == ["a.bin", "empty", "lines.txt"]
    assert "2023-11-14T22:13:20Z  lines.txt" in host(work, "ls", "-l")
    host(work, "get", "a.bin", work / "binary")
    host(work, "get", "lines.txt", work / "text")
    assert (work / "binary").read_bytes() == b"\x00\xff"
    assert (work / "text").read_bytes() == b"a\nb\nc"

    (source / "0-new").write_bytes(b"new")
    before = image.read_bytes()
    assert "already exists" in host(work, "put", source, expected=1)
    assert image.read_bytes() == before
    assert "single host file" in host(work, "put", source, "name", expected=1)
    duplicate = nested / "a.bin"
    duplicate.touch()
    assert "duplicate Flat filename" in host(work, "put", "-f", source, expected=1)
    assert image.read_bytes() == before
    duplicate.unlink()
    host(work, "put", "-f", source)
    host(work, "get", "lines.txt", work / "text", "-f")
    assert (work / "text").read_bytes() == lines.read_bytes()

    host(work, "mkfs", "--sectors", 7, "-f")
    before = image.read_bytes()
    assert "no space" in host(work, "put", source, expected=1)
    assert image.read_bytes() == before

    host(work, "mkfs", "--sectors", 64, "-f")
    host(work, "put", work)
    assert host(work, "ls").splitlines() == ["0-new", "a.bin", "binary", "empty", "lines.txt", "text"]


def host_tests(work):
    with tempfile.TemporaryDirectory() as temp:
        directory_put_tests(Path(temp))
    image = work / "risk.img"
    for size, sectors in (("512m", 512 * 1024), ("1g", 1024 * 1024)):
        host(work, "mkfs", size, "--force")
        assert image.stat().st_size == sectors * SECTOR
        with image.open("rb") as stream:
            assert struct.unpack_from("<i", stream.read(16), 12) == (sectors,)
    host(work, "mkfs", "512m", "--sectors", 128, "--force")
    assert image.stat().st_size == 512 * 1024 * SECTOR
    assert "not allowed" in host(work, "mkfs", "1g", "--image-sectors", 256, expected=2)
    assert "whole-number size" in host(work, "mkfs", "1.5g", expected=2)
    host(work, "mkfs", "--sectors", 128, "--image-sectors", 256, "--force")
    assert image.stat().st_size == 256 * SECTOR
    empty = work / "empty"
    empty.touch()
    for i in range(32):
        host(work, "put", empty, f"empty{i:02}")
    assert len(host(work, "ls", "empty*").splitlines()) == 32

    text = work / "input"
    raw = b"x" * (1024 * 1024 - 1) + b"\r\ny\rz\r"
    text.write_bytes(raw)
    host(work, "mkfs", "--sectors", 2200, "--force")
    host(work, "put", text, "lines")
    host(work, "get", "lines", work / "exact")
    assert (work / "exact").read_bytes() == raw
    host(work, "get", "--text", "lines", work / "normalized")
    normalized = b"x" * (1024 * 1024 - 1) + b"\ny\nz\n"
    assert (work / "normalized").read_bytes() == normalized
    host(work, "put", "--text", text, "téxt")
    host(work, "mv", "téxt", "renamed")
    host(work, "rm", "lines")
    host(work, "cp", "renamed", "copy")
    host(work, "get", "copy", work / "exact", "--force")
    assert (work / "exact").read_bytes() == normalized
    assert len(host(work, "ls", "-l").splitlines()) == 2

    host(work, "mkfs", "--sectors", 7, "--force")
    text.write_bytes(b"original")
    host(work, "put", text, "keep")
    before = image.read_bytes()
    text.write_bytes(bytes(range(256)) * 16)
    assert "no space" in host(work, "put", "-f", text, "keep", expected=1)
    assert image.read_bytes() == before
    host(work, "rm", "keep", "missing", expected=1)
    assert image.read_bytes() == before
    host(work, "put", empty, "bad/name", expected=1)
    assert image.read_bytes() == before
    host(work, "rm", "keep")
    text.write_bytes(b"reused")
    host(work, "put", text, "again")
    assert struct.unpack_from("<i", image.read_bytes(), 20) == (5,)

    volume = bytearray(image.read_bytes())
    boot = work / "boot.bin"
    limit = 112 * 1024
    data = struct.pack("<8I", 0xE7000007, 0, 0, 0, limit, 0, 0, 0x12345678)
    data = data.ljust(limit - 4, b"\0") + b"tail"
    boot.write_bytes(data)
    host(work, "boot", boot)
    struct.pack_into("<I", volume, 28, 0xB007)
    assert image.read_bytes() == volume + data
    boot.write_bytes(data + bytes(4))
    host(work, "boot", boot, expected=1)
    assert image.read_bytes() == volume + data

    with image.open("r+b") as stream:
        stream.seek(SECTOR + 4)
        stream.write(struct.pack("<i", 1))
    before = image.read_bytes()
    assert "multiply referenced sector" in host(work, "rm", "again", expected=1)
    assert image.read_bytes() == before
    print("Flat host CLI PASS", flush=True)


def guest_test(work):
    fixture = "FlatHostInterop"
    for glob in ("*.smb", "*.rsc"):
        for built in PACKAGE.glob(glob):
            shutil.copyfile(built, work / built.name)
    shutil.copyfile(HERE / f"{fixture}.Mod", work / f"{fixture}.Mod")
    command([tool("ORP"), "Compile", f"{fixture}.Mod/as"], work)
    command([tool("ORL"), "Link", f"{fixture}/i"], work)

    host(work, "mkfs", "--sectors", 67000)
    binary = work / "upload"
    with binary.open("wb") as output:
        output.write(bytes([123]))
        output.seek(BOUNDARY - 1)
        output.write(bytes([201, 17, 33, 49]))
    host(work, "put", binary, "large.bin")
    (work / "delete").write_bytes(b"delete")
    host(work, "put", work / "delete", "remove.me")

    output = command([tool("ORTOOL0", "ORTool0"), "Execute", f"{fixture}.bin/is"], work)
    assert "FlatHostInterop PASS" in output, output
    assert host(work, "ls").splitlines() == ["guest.bin", "large.bin"]
    host(work, "get", "guest.bin", work / "guest")
    assert (work / "guest").read_bytes() == b"\0\xff\r\n"
    host(work, "get", "large.bin", work / "download")
    with (work / "download").open("rb") as download, binary.open("rb") as upload:
        while block := upload.read(1024 * 1024):
            assert download.read(len(block)) == block
        assert download.read() == b"X"
    host(work, "rm", "large.bin")
    host(work, "put", binary, "roundtrip.bin")
    assert "roundtrip.bin" in host(work, "ls")
    print("Flat host ↔ ORTool0 PASS (second root, append, delete and reuse)", flush=True)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as temp:
        work = Path(temp)
        (work / "host").mkdir()
        (work / "guest").mkdir()
        host_tests(work / "host")
        guest_test(work / "guest")
