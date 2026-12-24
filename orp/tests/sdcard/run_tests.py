#!/usr/bin/env python3
"""Compile and execute SD/SPI integration tests in a disposable image directory."""
import os
from pathlib import Path
import shutil
import struct
import subprocess
import sys

HERE = Path(__file__).resolve().parent
RESULTS = HERE / 'results'
MEDIA = RESULTS / 'media'
IMAGE = MEDIA / 'risk.img'
SECTOR = 1024
IMAGE_SIZE = 384 * 1024 * 1024
TEST_TIMEOUT = int(os.environ.get('SD_TEST_TIMEOUT', '600'))
TESTS = ('SDCardIOTest', 'FlatFilesSDTest', 'FlatFilesRecordSDTest',
         'FlatDirSDTest', 'SDPersistWriteTest', 'SDPersistReadTest', 'SDRootBoundaryTest',
         'DBFIndexSDWriteTest', 'DBFIndexSDReadTest', 'SDCardAutoInitTest')


def tool(name):
    found = shutil.which(os.environ.get(name, name))
    if not found:
        raise RuntimeError('Cannot find ' + name + '; set its environment variable')
    return str(Path(found).resolve())


def command(args, cwd, log):
    result = subprocess.run(args, cwd=cwd, stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT, text=True, timeout=TEST_TIMEOUT)
    (RESULTS / log).write_text(result.stdout)
    if result.returncode or any(word in result.stdout for word in
                              ('FAILED', 'Link error', 'TRAP', 'not found')):
        raise RuntimeError(f'{args[0]} failed; see {RESULTS / log}\n{result.stdout}')
    return result.stdout


def run(name):
    shutil.copy2(HERE / (name + '.bin'), MEDIA)
    output = command([tool('ORTOOL0'), 'Execute', name + '.bin/is'], MEDIA, name + '.log')
    if name + ' PASS' not in output:
        raise RuntimeError(name + ' did not report PASS')
    print(name + ' PASS', flush=True)


def word(data, offset):
    return struct.unpack_from('<i', data, offset)[0]


def sector(stream, number):
    stream.seek(number * SECTOR)
    data = stream.read(SECTOR)
    assert len(data) == SECTOR
    return data


def check_raw():
    assert IMAGE.stat().st_size == IMAGE_SIZE
    with IMAGE.open('rb') as stream:
        for number in range(3):
            values = struct.unpack('<256i', sector(stream, number))
            assert values == tuple(number * 100000 + i * 257 - 123456 for i in range(256))
        values = struct.unpack('<256i', sector(stream, 393215))
        assert values == tuple(-2147483648 + i for i in range(256))
    print('Host raw-sector layout PASS (both 512-byte blocks; first/last sectors)', flush=True)


def check_persistent():
    with IMAGE.open('rb') as stream:
        header = struct.unpack_from('<7i', sector(stream, 0))
        assert header[:5] == (0x3153464F, 3, 1024, 8192, 0)
        assert header[6] == 1
        entries, at, visited = {}, 1, set()
        while at:
            assert at not in visited
            visited.add(at)
            page = sector(stream, at)
            assert word(page, 0) == 0x32524944
            for slot in range(31):
                entry = page[8 + slot * 32: 8 + (slot + 1) * 32]
                name = entry[:20].split(b'\0')[0].decode('ascii')
                if name:
                    assert name not in entries
                    entries[name] = struct.unpack_from('<3i', entry, 20)
            at = word(page, 4)
        assert len(visited) == 2 and len(entries) == 41
        size, modified, rootno = entries['persistent']
        assert size == 260 * 1024 + 17 and modified >= 123456
        root = sector(stream, rootno)
        assert word(root, 0) == 0x31584449 and word(root, 4) == 0
        assert word(root, 8) == 0
        leafnos = [word(root, 12), word(root, 16)]
        actual = bytearray()
        for index, leafno in enumerate(leafnos):
            leaf = sector(stream, leafno)
            assert word(leaf, 0) == 0x3146414C
            assert word(leaf, 4) == (leafnos[1] if index == 0 else 0)
            for off in range(8, SECTOR, 4):
                data = word(leaf, off)
                if data:
                    actual.extend(sector(stream, data))
        expected = bytearray((j * 17 + i) % 251 for j in range(260) for i in range(1024))
        expected.extend(range(200, 217))
        expected[1023:1027] = struct.pack('<i', -1234567)
        assert actual[:size] == expected
    print('Host filesystem layout/content PASS (41 files, 2 directory pages, 2 leaves)', flush=True)


def make_large():
    #Valid 65,804,288-byte file, physically materialized in the SD image.
    data_count = 253 * 254
    leaves = 253
    data_start = 3 + leaves
    image_end = data_start + data_count
    def put(stream, number, fields):
        page = bytearray(SECTOR)
        for offset, value in fields.items():
            struct.pack_into('<i', page, offset, value)
        stream.seek(number * SECTOR)
        stream.write(page)
    with IMAGE.open('r+b') as stream:
        put(stream, 0, {0: 0x3153464F, 4: 3, 8: SECTOR, 12: 81920,
                        16: 0, 20: image_end, 24: 1})
        page = bytearray(SECTOR)
        struct.pack_into('<2i', page, 0, 0x32524944, 0)
        page[8:14] = b'large\0'
        struct.pack_into('<3i', page, 28, data_count * SECTOR, 123, 2)
        stream.seek(SECTOR)
        stream.write(page)
        put(stream, 2, {0: 0x31584449, **{12 + 4 * i: 3 + i for i in range(leaves)}})
        for i in range(leaves):
            put(stream, 3 + i, {0: 0x3146414C, 4: 4 + i if i + 1 < leaves else 0,
                               **{8 + 4 * j: data_start + i * 254 + j for j in range(254)}})
        stream.seek(data_start * SECTOR)
        for i in range(data_count):
            stream.write(bytes([i % 251]) * SECTOR)
    print('Host large-file fixture ready (64,262 data sectors)', flush=True)


def check_large():
    with IMAGE.open('rb') as stream:
        directory = sector(stream, 1)
        assert word(directory, 28) == 64262 * SECTOR + 3
        root = sector(stream, 2)
        next_root = word(root, 4)
        assert next_root > 2
        new = sector(stream, next_root)
        assert word(new, 0) == 0x31584449 and word(new, 4) == 0
        assert word(new, 8) == 2
        leafno = word(new, 12)
        old_leaf = sector(stream, 255)
        assert word(old_leaf, 4) == leafno
        leaf = sector(stream, leafno)
        assert word(leaf, 0) == 0x3146414C and word(leaf, 4) == 0
        data = sector(stream, word(leaf, 8))
        assert data[:3] == b'MNO' and data[3:] == bytes(SECTOR - 3)
    print('Host linked-root/leaf append layout PASS', flush=True)


def check_index():
    # Decode the sidecar independently from the filesystem image.
    with IMAGE.open('rb') as stream:
        directory = sector(stream, 1)
        entries = {}
        for slot in range(31):
            entry = directory[8+slot*32:8+(slot+1)*32]
            name = entry[:20].split(b'\0')[0].decode('ascii')
            if name:
                entries[name] = struct.unpack_from('<3i', entry, 20)
        size, _, rootno = entries['sdindex.IDX']
        root = sector(stream, rootno)
        leaf = sector(stream, word(root, 12))
        data = b''.join(sector(stream, word(leaf, off))
                        for off in range(8, SECTOR, 4) if word(leaf, off))[:size]
    assert data[:5] == b'IDX1\0'
    count, records, record_size, header_size = struct.unpack_from('<4i', data, 8)
    assert (count, records, record_size, header_size) == (24, 24, 101, 65)
    actual = [(data[32+i*108:32+i*108+101].split(b'\0')[0],
               word(data, 32+i*108+104)) for i in range(count)]
    expected = sorted((b'Zulu' if i % 2 == 0 else b'Alpha', i) for i in range(24))
    assert actual == expected
    print('Host DBF index header/key/record layout PASS', flush=True)


def main():
    RESULTS.mkdir(exist_ok=True)
    MEDIA.mkdir(exist_ok=True)
    #Only this dedicated test image is discarded; never use an application image.
    IMAGE.unlink(missing_ok=True)
    for extension in ('*.smb', '*.rsc'):
        for source in HERE.parent.parent.parent.glob(extension):
            shutil.copy2(source, HERE)
    sources = [name + '.Mod/as' for name in TESTS]
    command([tool('ORP'), 'Compile', *sources], HERE, 'compile.log')
    for name in TESTS:
        (HERE / (name + '.bin')).unlink(missing_ok=True)
        command([tool('ORL'), 'Link', name + '/i'], HERE, name + '-link.log')
        assert (HERE / (name + '.bin')).stat().st_size > 0
    run('SDCardIOTest')  #Lets ORTool0 create risk.img itself.
    check_raw()
    for name in TESTS[1:5]:
        run(name)
    check_persistent()
    run('SDPersistReadTest')  #New process and fresh filesystem/cache state.
    make_large()
    run('SDRootBoundaryTest')
    check_large()
    run('DBFIndexSDWriteTest')
    run('DBFIndexSDReadTest')
    check_index()
    run('SDCardAutoInitTest')
    print('SD card integration: 10 simulator tests + 4 host checks PASS', flush=True)


if __name__ == '__main__':
    try:
        main()
    except (AssertionError, RuntimeError, subprocess.TimeoutExpired) as error:
        print('FAIL:', error, file=sys.stderr)
        raise
