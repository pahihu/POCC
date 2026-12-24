#!/usr/bin/env python3
"""Read and edit POCC Flat filesystem version 3 SD-card images."""

import argparse
from contextlib import contextmanager
from dataclasses import dataclass
from datetime import datetime, timedelta, timezone
import errno
from fnmatch import fnmatchcase
import os
from pathlib import Path
import re
import stat
from struct import Struct
import sys
import tempfile


SECTOR_SIZE = 1024
SD_BLOCK_SIZE = 512
BOOT_LIMIT = 112 * 1024
BOOT_HEADER = Struct("<8I")
BOOT_FINGERPRINT = 0x12345678
BOOT_MARKER = 0xB007
SUPER_MAGIC = 0x3153464F
DIRECTORY_MAGIC = 0x32524944
ROOT_MAGIC = 0x31584449
LEAF_MAGIC = 0x3146414C
FORMAT_VERSION = 3
MAX_INT = 0x7FFFFFFF
HEADER = Struct("<7i")
ENTRY = Struct("<20siii")
WORD = Struct("<i")
PAIR = Struct("<2i")
ROOT = Struct("<256i")
LEAF = Struct("<256i")
DIRECTORY_SLOTS = (SECTOR_SIZE - PAIR.size) // ENTRY.size
ROOT_POINTERS = 253
LEAF_POINTERS = 254
ZERO_SECTOR = bytes(SECTOR_SIZE)
HOST_CHUNK = 1024 * 1024
DEFAULT_SECTORS = 384 * 1024
EPOCH = datetime(1970, 1, 1, tzinfo=timezone.utc)


class FlatError(Exception):
    pass


def flat_name(value):
    try:
        name = value.encode("latin-1")
    except UnicodeEncodeError:
        raise FlatError("file names must use Latin-1 characters") from None
    if not 1 <= len(name) <= 19 or any(c < 32 or c in b"/\\" for c in name):
        raise FlatError(f"invalid Flat filename {value!r} (1–19 bytes, no controls or path separators)")
    return name


def slot_offset(slot):
    return PAIR.size + slot * ENTRY.size


@dataclass(frozen=True)
class Entry:
    sector: int
    slot: int
    size: int
    modified: int
    head: int


class FlatImage:
    def __init__(self, stream):
        self.stream = stream
        magic, version, size, self.capacity, self.free, self.next_unused, directory = (
            HEADER.unpack_from(self.read_sector(0))
        )
        if (magic, version, size) != (SUPER_MAGIC, FORMAT_VERSION, SECTOR_SIZE):
            raise FlatError("expected a POCC Flat filesystem v3 at image offset zero")
        if not 2 <= self.next_unused <= self.capacity or self.capacity < 3 or directory != 1:
            raise FlatError("invalid volume header")
        if self.capacity * SECTOR_SIZE > os.fstat(stream.fileno()).st_size:
            raise FlatError("volume capacity exceeds the image size")
        self.entries = {}
        self.empty_slots = []
        self.last_dir = 0
        used = set()
        at = directory
        while at:
            self.claim(at, used, minimum=1)
            page = self.read_sector(at)
            magic, following = PAIR.unpack_from(page)
            if magic != DIRECTORY_MAGIC:
                raise FlatError(f"bad directory page at sector {at}")
            for slot in range(DIRECTORY_SLOTS):
                raw, size, modified, head = ENTRY.unpack_from(page, slot_offset(slot))
                name, zero, _ = raw.partition(b"\0")
                if not name:
                    self.empty_slots.append((at, slot))
                else:
                    if not zero or name in self.entries:
                        raise FlatError(f"invalid or duplicate directory entry at sector {at}, slot {slot}")
                    flat_name(name.decode("latin-1"))
                    self.entries[name] = Entry(at, slot, size, modified, head)
            self.last_dir, at = at, following
        for entry in self.entries.values():
            for _ in self.file_sectors(entry, used):
                pass
        at = self.free
        while at:
            self.claim(at, used)
            at, = WORD.unpack_from(self.read_sector(at))

    def claim(self, number, used, minimum=2):
        if not minimum <= number < self.next_unused or number in used:
            raise FlatError(f"invalid or multiply referenced sector {number}")
        used.add(number)

    def read_sector(self, number):
        self.stream.seek(number * SECTOR_SIZE)
        data = self.stream.read(SECTOR_SIZE)
        if len(data) != SECTOR_SIZE:
            raise FlatError(f"short read at sector {number}")
        return data

    def write_sector(self, number, data):
        self.stream.seek(number * SECTOR_SIZE)
        self.stream.write(data)

    def set_word(self, number, offset, value):
        self.stream.seek(number * SECTOR_SIZE + offset)
        self.stream.write(WORD.pack(value))

    def file_sectors(self, entry, used):
        """Yield (sector, is_payload) in index order, validating all links."""
        if entry.size < 0:
            raise FlatError("negative file size")
        remaining = (entry.size + SECTOR_SIZE - 1) // SECTOR_SIZE
        root, previous, next_leaf = entry.head, 0, None
        full_root = True
        while root:
            if not full_root:
                raise FlatError("extra root page after a partially filled root")
            self.claim(root, used)
            magic, following, back, *leaves = ROOT.unpack(self.read_sector(root))
            if magic != ROOT_MAGIC or back != previous:
                raise FlatError(f"bad root page at sector {root}")
            yield root, False

            full_root = True
            for leaf in leaves:
                if leaf == 0:
                    full_root = False
                    continue
                if not full_root or (next_leaf is not None and leaf != next_leaf):
                    raise FlatError(f"bad leaf pointer in root sector {root}")
                self.claim(leaf, used)
                magic, next_leaf, *blocks = LEAF.unpack(self.read_sector(leaf))
                if magic != LEAF_MAGIC:
                    raise FlatError(f"bad leaf page at sector {leaf}")
                yield leaf, False

                count = min(remaining, LEAF_POINTERS)
                if any(blocks[count:]):
                    raise FlatError(f"payload beyond file size in leaf sector {leaf}")
                for block in blocks[:count]:
                    self.claim(block, used)
                    yield block, True
                remaining -= count
            previous, root = root, following

        if remaining or next_leaf:
            raise FlatError("incomplete file index or unterminated leaf chain")

    def contents(self, entry):
        remaining = entry.size
        for number, payload in self.file_sectors(entry, set()):
            if payload:
                size = min(remaining, SECTOR_SIZE)
                yield self.read_sector(number)[:size]
                remaining -= size

    def find(self, name):
        try:
            return self.entries[name]
        except KeyError:
            raise FlatError(f"file not found: {name.decode('latin-1')!r}") from None

    def allocate(self):
        if self.free:
            number = self.free
            self.free, = WORD.unpack_from(self.read_sector(number))
        elif self.next_unused < self.capacity:
            number = self.next_unused
            self.next_unused += 1
        else:
            raise FlatError("no space on Flat volume")
        return number

    def write_entry(self, sector, slot, data):
        self.stream.seek(sector * SECTOR_SIZE + slot_offset(slot))
        self.stream.write(data)

    def remove(self, name):
        entry = self.find(name)
        for number, _ in self.file_sectors(entry, set()):
            self.set_word(number, 0, self.free)
            self.free = number
        self.write_entry(entry.sector, entry.slot, bytes(ENTRY.size))
        self.empty_slots.append((entry.sector, entry.slot))
        del self.entries[name]

    def rename(self, old, new, force):
        entry = self.find(old)
        if old == new:
            return
        self.replace_entry(new, force)
        self.write_entry(entry.sector, entry.slot, ENTRY.pack(new, entry.size, entry.modified, entry.head))
        self.entries[new] = self.entries.pop(old)

    def replace_entry(self, name, force):
        if name in self.entries:
            if not force:
                raise FlatError(f"file already exists: {name.decode('latin-1')!r} (use --force)")
            self.remove(name)

    def put(self, name, chunks, modified, force):
        self.replace_entry(name, force)
        if self.empty_slots:
            sector, slot = self.empty_slots.pop()
        else:
            sector, slot = self.allocate(), 0
            self.write_sector(sector, PAIR.pack(DIRECTORY_MAGIC, 0).ljust(SECTOR_SIZE, b"\0"))
            self.set_word(self.last_dir, WORD.size, sector)
            self.last_dir = sector
            self.empty_slots.extend((sector, i) for i in range(1, DIRECTORY_SLOTS))

        size, head, previous_root, previous_leaf = 0, 0, 0, 0
        chunk = next(chunks, b"")
        while chunk:
            root = self.allocate()
            if previous_root:
                self.set_word(previous_root, WORD.size, root)
            else:
                head = root
            leaves = []
            while chunk and len(leaves) < ROOT_POINTERS:
                leaf = self.allocate()
                if previous_leaf:
                    self.set_word(previous_leaf, WORD.size, leaf)
                blocks = []
                while chunk and len(blocks) < LEAF_POINTERS:
                    size += len(chunk)
                    if size > MAX_INT:
                        raise FlatError("file exceeds FlatDir's 2,147,483,647-byte limit")
                    number = self.allocate()
                    self.write_sector(number, chunk.ljust(SECTOR_SIZE, b"\0"))
                    blocks.append(number)
                    chunk = next(chunks, b"")
                page = LEAF.pack(LEAF_MAGIC, 0, *blocks, *([0] * (LEAF_POINTERS - len(blocks))))
                self.write_sector(leaf, page)
                leaves.append(leaf)
                previous_leaf = leaf
            page = ROOT.pack(ROOT_MAGIC, 0, previous_root, *leaves, *([0] * (ROOT_POINTERS - len(leaves))))
            self.write_sector(root, page)
            previous_root = root

        self.write_entry(sector, slot, ENTRY.pack(name, size, modified, head))
        self.entries[name] = Entry(sector, slot, size, modified, head)

    def sync_header(self):
        self.stream.seek(0)
        self.stream.write(HEADER.pack(SUPER_MAGIC, FORMAT_VERSION, SECTOR_SIZE,
                                      self.capacity, self.free, self.next_unused, 1))


def binary_chunks(stream):
    while True:
        chunk = stream.read(HOST_CHUNK)
        if not chunk:
            return
        yield chunk


def text_chunks(chunks):
    pending = b""
    for chunk in chunks:
        chunk = pending + chunk
        pending = b""
        if chunk.endswith(b"\r"):
            chunk, pending = chunk[:-1], b"\r"
        yield chunk.replace(b"\r\n", b"\n").replace(b"\r", b"\n")
    if pending:
        yield b"\n"


def sector_chunks(chunks):
    tail = b""
    for chunk in chunks:
        data = tail + chunk
        end = len(data) // SECTOR_SIZE * SECTOR_SIZE
        for offset in range(0, end, SECTOR_SIZE):
            yield data[offset:offset + SECTOR_SIZE]
        tail = data[end:]
    if tail:
        yield tail


def copy_extents(source, target, size):
    if not hasattr(os, "SEEK_DATA") or not hasattr(os, "SEEK_HOLE"):
        return False
    pos = 0
    while pos < size:
        try:
            start = os.lseek(source.fileno(), pos, os.SEEK_DATA)
            end = min(os.lseek(source.fileno(), start, os.SEEK_HOLE), size)
        except OSError as error:
            if error.errno == errno.ENXIO:
                break
            if error.errno in (errno.EINVAL, errno.ENOTSUP):
                return False
            raise
        source.seek(start)
        target.seek(start)
        left = end - start
        while left:
            chunk = source.read(min(left, HOST_CHUNK))
            if not chunk:
                raise FlatError("image size changed while copying")
            target.write(chunk)
            left -= len(chunk)
        pos = end
    target.truncate(size)
    return True


def copy_image(source, target):
    size = os.fstat(source.fileno()).st_size
    if copy_extents(source, target, size):
        return
    source.seek(0)
    target.seek(0)
    target.truncate(0)
    # Keep zero-filled regions sparse when extent discovery is unavailable.
    zeros = bytes(HOST_CHUNK)
    for chunk in binary_chunks(source):
        if chunk == zeros[:len(chunk)]:
            target.seek(len(chunk), os.SEEK_CUR)
        else:
            target.write(chunk)
    target.truncate(target.tell())


def regular_file(path):
    info = path.stat()
    if not stat.S_ISREG(info.st_mode):
        raise FlatError(f"expected a regular file: {path}")
    return info


def different_files(image, host):
    if host.resolve() == image or (host.exists() and image.samefile(host)):
        raise FlatError("host path and SD image refer to the same file")


def put_sources(image_path, host, name):
    if not host.is_dir():
        return [(flat_name(host.name if name is None else name), host)]
    if name is not None:
        raise FlatError("a Flat filename can only be supplied for a single host file")

    def raise_walk_error(error):
        raise error

    sources = {}
    for root, dirs, files in os.walk(host.resolve(), onerror=raise_walk_error):
        dirs.sort()
        for filename in sorted(files):
            source = Path(root) / filename
            if source == image_path or not stat.S_ISREG(source.lstat().st_mode):
                continue
            flat = flat_name(filename)
            if flat in sources:
                raise FlatError(f"duplicate Flat filename {filename!r}: {sources[flat]} and {source}")
            sources[flat] = source
    return list(sources.items())


def import_file(image, image_path, name, host, text, force):
    different_files(image_path, host)
    regular_file(host)
    with host.open("rb") as source:
        modified = int(os.fstat(source.fileno()).st_mtime)
        if not -MAX_INT - 1 <= modified <= MAX_INT:
            raise FlatError(f"host modification time is outside the signed 32-bit timestamp range: {host}")
        chunks = binary_chunks(source)
        if text:
            chunks = text_chunks(chunks)
        image.put(name, sector_chunks(chunks), modified, force)


@contextmanager
def image_lock(path):
    lock = path.with_name(path.name + ".flatsystem.lock")
    try:
        with lock.open("x"):
            pass
    except FileExistsError:
        raise FlatError(f"image is locked: {lock}") from None
    try:
        yield
    finally:
        lock.unlink()


@contextmanager
def staged_file(path):
    with tempfile.NamedTemporaryFile(mode="w+b", dir=path.parent, prefix=".flatsystem-",
                                     delete=False) as stream:
        temp = Path(stream.name)
        try:
            yield stream, temp
        except BaseException:
            stream.close()
            temp.unlink()
            raise


def snapshot(info):
    return info.st_dev, info.st_ino, info.st_size, info.st_mtime_ns, info.st_ctime_ns


@contextmanager
def edit_image(path, create=False, force=False):
    with image_lock(path):
        original = regular_file(path) if path.exists() else None
        if create and original is not None and not force:
            raise FlatError(f"image already exists: {path} (use --force)")
        if not create and original is None:
            raise FlatError(f"image does not exist: {path}")
        with staged_file(path) as (target, temp):
            if not create:
                with path.open("rb", buffering=0) as source:
                    copy_image(source, target)
            yield target
            target.flush()
            if original is not None:
                os.chmod(temp, stat.S_IMODE(original.st_mode))
            os.fsync(target.fileno())
            target.close()
            current = regular_file(path) if path.exists() else None
            if (current is None) != (original is None) or (
                current is not None and snapshot(current) != snapshot(original)
            ):
                raise FlatError("image changed during the operation")
            os.replace(temp, path)


def image_size_sectors(value):
    match = re.fullmatch(r"([0-9]+)([mg])", value, re.IGNORECASE)
    if not match:
        raise argparse.ArgumentTypeError("expected a whole-number size such as 512m or 1g")
    count, suffix = match.groups()
    bytes_per_unit = 1024 ** (2 if suffix.lower() == "m" else 3)
    return int(count) * bytes_per_unit // SECTOR_SIZE


def format_image(path, sectors, image_sectors, force):
    if image_sectors is None:
        image_sectors = sectors
    if not 3 <= sectors <= image_sectors <= 0x40000000:
        raise FlatError("expected 3 <= volume sectors <= image sectors <= 1073741824")
    with edit_image(path, create=True, force=force) as target:
        target.write(HEADER.pack(SUPER_MAGIC, FORMAT_VERSION, SECTOR_SIZE, sectors, 0, 2, 1))
        target.seek(SECTOR_SIZE)
        target.write(PAIR.pack(DIRECTORY_MAGIC, 0))
        target.truncate(image_sectors * SECTOR_SIZE)


def install_boot(image, host):
    regular_file(host)
    with host.open("rb") as source:
        data = source.read(BOOT_LIMIT + 1)
    if not BOOT_HEADER.size <= len(data) <= BOOT_LIMIT or len(data) % 4:
        raise FlatError("boot program must be word-aligned and at most 112 KiB")
    branch, _, destination, _, length, _, _, fingerprint = BOOT_HEADER.unpack_from(data)
    entry = ((branch & 0xFFFFFF) + 1) * 4
    if (fingerprint != BOOT_FINGERPRINT or destination != 0 or length != len(data)
            or branch >> 24 != 0xE7 or not BOOT_HEADER.size <= entry < length):
        raise FlatError("expected a complete ORL-linked RISC5 .bin for address zero")
    if image.capacity > 0x40000000 - BOOT_LIMIT // SECTOR_SIZE:
        raise FlatError("boot area exceeds the supported SD block address range")
    offset = image.capacity * SECTOR_SIZE
    padded = (len(data) + SD_BLOCK_SIZE - 1) // SD_BLOCK_SIZE * SD_BLOCK_SIZE
    image.stream.seek(offset)
    image.stream.write(data.ljust(padded, b"\0"))
    image.stream.flush()
    if os.fstat(image.stream.fileno()).st_size < offset + BOOT_LIMIT:
        image.stream.truncate(offset + BOOT_LIMIT)
    image.set_word(0, HEADER.size, BOOT_MARKER)


def list_files(image, pattern, long):
    for name, entry in sorted(image.entries.items()):
        display = name.decode("latin-1")
        if fnmatchcase(display, pattern):
            if long:
                modified = EPOCH + timedelta(seconds=entry.modified)
                print(f"{entry.size:10d}  {modified:%Y-%m-%dT%H:%M:%SZ}  {display}")
            else:
                print(display)


def extract(image, entry, host, text, force):
    chunks = image.contents(entry)
    if text:
        chunks = text_chunks(chunks)
    if force:
        if host.exists():
            regular_file(host)
        with staged_file(host) as (target, temp):
            for chunk in chunks:
                target.write(chunk)
            target.close()
            os.replace(temp, host)
    else:
        # Exclusive creation also works on host filesystems without hard links.
        with host.open("xb") as target:
            try:
                for chunk in chunks:
                    target.write(chunk)
                target.flush()
            except BaseException:
                target.close()
                host.unlink()
                raise


def parser():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("-i", "--image", type=Path, default=Path("risk.img"),
                    help="raw SD-card image (default: risk.img)")
    commands = ap.add_subparsers(dest="action", required=True)

    ls = commands.add_parser("ls", help="list names, optionally matching a shell glob")
    ls.add_argument("pattern", nargs="?", default="*")
    ls.add_argument("-l", "--long", action="store_true", help="show size and UTC modification time")

    put = commands.add_parser("put", help="copy a host file or directory tree into the image")
    put.add_argument("host", type=Path, help="source file or directory")
    put.add_argument("name", nargs="?", help="Flat filename for a single file (default: host basename)")

    boot = commands.add_parser("boot", help="install a linked .bin immediately after the Flat volume")
    boot.add_argument("host", type=Path, help="ORL-linked .bin (up to 112 KiB)")

    get = commands.add_parser("get", help="copy a Flat file out of the image")
    get.add_argument("name")
    get.add_argument("host", type=Path, help="destination host path")

    for command in (put, get):
        command.add_argument("-t", "--text", action="store_true",
                             help="normalize CRLF and CR newline sequences to LF")
        command.add_argument("-f", "--force", action="store_true", help="replace the destination")

    rm = commands.add_parser("rm", help="delete exact Flat filenames and free their sectors")
    rm.add_argument("names", nargs="+")

    cp = commands.add_parser("cp", help="copy a file within the image")
    mv = commands.add_parser("mv", help="rename a file within the image")
    for command in (cp, mv):
        command.add_argument("source")
        command.add_argument("destination")
        command.add_argument("-f", "--force", action="store_true", help="replace the destination")

    mkfs = commands.add_parser("mkfs", help="create an empty Flat image")
    physical_size = mkfs.add_mutually_exclusive_group()
    physical_size.add_argument("size", nargs="?", type=image_size_sectors,
                               help="image size in MiB (512m) or GiB (1g)")
    physical_size.add_argument("--image-sectors", type=int,
                               help="physical image sectors (default: volume size)")
    mkfs.add_argument("--sectors", type=int,
                      help="1024-byte volume sectors (default: SIZE or 393216)")
    mkfs.add_argument("-f", "--force", action="store_true", help="replace an existing image")
    return ap


def run(args):
    path = args.image.resolve()
    if args.action == "mkfs":
        sectors = args.sectors
        if sectors is None:
            sectors = args.size if args.size is not None else DEFAULT_SECTORS
        image_sectors = args.size if args.size is not None else args.image_sectors
        format_image(path, sectors, image_sectors, args.force)
        return

    if args.action in ("ls", "get"):
        regular_file(path)
        with path.open("rb") as stream:
            image = FlatImage(stream)
            if args.action == "ls":
                list_files(image, args.pattern, args.long)
            else:
                different_files(path, args.host)
                extract(image, image.find(flat_name(args.name)), args.host, args.text, args.force)
        return

    # Enumerate before the image lock and staging file appear in the source tree.
    sources = put_sources(path, args.host, args.name) if args.action == "put" else ()
    with edit_image(path) as stream:
        image = FlatImage(stream)
        if args.action == "boot":
            different_files(path, args.host)
            install_boot(image, args.host)
            return
        if args.action == "rm":
            for name in args.names:
                image.remove(flat_name(name))
        elif args.action == "put":
            for name, source in sources:
                import_file(image, path, name, source, args.text, args.force)
        else:
            source, destination = flat_name(args.source), flat_name(args.destination)
            if args.action == "mv":
                image.rename(source, destination, args.force)
            else:
                if source == destination:
                    raise FlatError("source and destination names must differ")
                entry = image.find(source)
                image.put(destination, image.contents(entry), entry.modified, args.force)
        image.sync_header()


def main():
    args = parser().parse_args()
    try:
        run(args)
    except (FlatError, OSError, OverflowError) as error:
        print(f"flatsystem: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
