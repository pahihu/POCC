#!/usr/bin/env python3
"""Exercise SNMPDevice through ORTool0's real host UDP sockets."""

from contextlib import closing
from pathlib import Path
import os
import shutil
import socket
import subprocess
import sys
import tempfile
import time

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from udpnet.interop import build, peer, tool, wait_output

PACKAGE = Path(__file__).resolve().parents[2]
COMMUNITY = b"risc5-monitor"
WRITE_COMMUNITY = b"test-write-community"
SYSTEM = (1, 3, 6, 1, 2, 1, 1)
DESC = SYSTEM + (1, 0)
UPTIME = SYSTEM + (3, 0)
NAME = SYSTEM + (5, 0)
DESCRIPTION = (4, b"RISC5 ComsTime")
DEVICE_NAME = (4, b"risc5")
NULL = (5, b"")
TARGET = "127.0.0.1"


def tlv(tag, value):
    size = len(value)
    if size < 128:
        length = bytes([size])
    else:
        width = (size.bit_length() + 7) // 8
        length = bytes([0x80 + width]) + size.to_bytes(width, "big")
    return bytes([tag]) + length + value


def integer(value):
    width = ((value if value >= 0 else ~value).bit_length() + 8) // 8
    return tlv(2, value.to_bytes(width, "big", signed=True))


def base128(value):
    groups = [value & 127]
    while value >= 128:
        value >>= 7
        groups.append(0x80 | (value & 127))
    return bytes(reversed(groups))


def oid(arcs):
    return b"".join(base128(arc) for arc in (40 * arcs[0] + arcs[1], *arcs[2:]))


def varbind(arcs, value):
    return tlv(0x30, tlv(6, oid(arcs)) + tlv(*value))


def request(pdu, bindings, *, req_id=-2147483648, nonrepeaters=0, repetitions=0,
            version=1, community=COMMUNITY):
    body = integer(req_id) + integer(nonrepeaters) + integer(repetitions)
    return tlv(0x30, integer(version) + tlv(4, community) +
               tlv(pdu, body + tlv(0x30, b"".join(bindings))))


def split(data):
    """Yield each definite-length BER field, checking bounds."""
    pos = 0
    while pos < len(data):
        assert len(data) - pos >= 2
        tag, size = data[pos:pos+2]
        pos += 2
        if size >= 128:
            width = size - 128
            assert 0 < width <= len(data) - pos
            size = int.from_bytes(data[pos:pos+width], "big")
            pos += width
        assert size <= len(data) - pos
        yield tag, data[pos:pos+size]
        pos += size


def number(field):
    tag, raw = field
    assert tag == 2 and raw
    return int.from_bytes(raw, "big", signed=True)


def decode(data, req_id, expected_community):
    [(tag, message)] = split(data)
    assert tag == 0x30
    version, community, pdu = split(message)
    assert number(version) == 1 and community == (4, expected_community)
    assert pdu[0] == 0xA2
    identifier, status, index, bindings = split(pdu[1])
    assert number(identifier) == req_id and bindings[0] == 0x30
    result = []
    for seq, payload in split(bindings[1]):
        assert seq == 0x30
        name, value = split(payload)
        assert name[0] == 6
        result.append((name[1], value))
    return number(status), number(index), result


def exercise(work, port, writes_enabled=False):
    target = (TARGET, port)
    with subprocess.Popen([tool("ORTOOL0", "ORTool0"), "Execute", "SNMPDevice.bin/im"],
                          cwd=work, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                          stderr=subprocess.STDOUT) as proc:
        try:
            wait_output(proc, b"SNMP READY\r\n")
            with closing(peer()) as manager, closing(peer()) as second:
                def reply(pdu, arcs, *, sock=manager, values=None, community=COMMUNITY, **kwargs):
                    if values is None:
                        values = [NULL] * len(arcs)
                    bindings = [varbind(a, v) for a, v in zip(arcs, values)]
                    packet = request(pdu, bindings, community=community, **kwargs)
                    sock.sendto(packet, target)
                    try:
                        data, source = sock.recvfrom(2048)
                    except socket.timeout as error:
                        os.set_blocking(proc.stdout.fileno(), False)
                        raise AssertionError((len(packet), proc.stdout.read())) from error
                    assert source == target and len(data) <= 512
                    return decode(data, kwargs.get("req_id", -2147483648), community)

                absent = SYSTEM + (99, 0)
                assert reply(0xA0, [DESC, NAME, DESC[:-1], DESC[:-1] + (1,), absent]) == (0, 0, [
                    (oid(DESC), DESCRIPTION), (oid(NAME), DEVICE_NAME),
                    (oid(DESC[:-1]), (0x81, b"")), (oid(DESC[:-1] + (1,)), (0x81, b"")),
                    (oid(absent), (0x80, b""))])
                assert reply(0xA0, [NAME], sock=second, req_id=2147483647) == (
                    0, 0, [(oid(NAME), DEVICE_NAME)])

                status, index, output = reply(0xA1, [SYSTEM, DESC, UPTIME, NAME])
                assert (status, index) == (0, 0)
                assert output[0] == (oid(DESC), DESCRIPTION)
                assert output[1][0] == oid(UPTIME) and output[1][1][0] == 0x43
                assert output[2:] == [(oid(NAME), DEVICE_NAME), (oid(NAME), (0x82, b""))]
                time.sleep(0.08)
                _, _, after = reply(0xA0, [UPTIME])
                assert int.from_bytes(after[0][1][1], "big") > int.from_bytes(output[1][1][1], "big")

                status, index, output = reply(0xA5, [SYSTEM, SYSTEM, UPTIME],
                                              nonrepeaters=1, repetitions=20)
                assert (status, index) == (0, 0)
                assert [name for name, _ in output] == list(map(oid, (
                    DESC, DESC, NAME, UPTIME, NAME, NAME, NAME, NAME, NAME)))
                assert [value[0] for _, value in output] == [4, 4, 4, 0x43, 0x82, 4, 0x82, 0x82, 0x82]
                assert reply(0xA5, [SYSTEM], nonrepeaters=-1, repetitions=-1) == (0, 0, [])
                status, index, output = reply(0xA5, [SYSTEM] * 30, repetitions=2147483647)
                assert (status, index) == (0, 0) and 0 < len(output) < 30
                assert all(item == (oid(DESC), DESCRIPTION) for item in output)
                assert reply(0xA0, [DESC] * 30) == (1, 0, [])

                override = (4, b"new name")
                denied = 6 if writes_enabled else 17
                assert reply(0xA3, [NAME], values=[override]) == (denied, 1, [(oid(NAME), override)])
                assert reply(0xA0, [NAME]) == (0, 0, [(oid(NAME), DEVICE_NAME)])

                # Legal long OID and boundary-size request. Its response uses long BER lengths.
                for n in (120, 250, 440):
                    long_oid = (2, 4294967295) + (4294967295,) * (n // 5)
                    assert reply(0xA0, [long_oid]) == (0, 0, [(oid(long_oid), (0x80, b""))])
                boundary = next(a for a in (long_oid + (1,) * i for i in range(60))
                                if len(request(0xA0, [varbind(a, NULL)])) == 512)
                status, index, output = reply(0xA0, [boundary])
                assert (status, index, output) in (
                    (0, 0, [(oid(boundary), (0x80, b""))]), (1, 0, []))

                good = request(0xA0, [varbind(DESC, NULL)])
                invalid_arc = tlv(0x30, tlv(6, b"\x2b\x80") + tlv(*NULL))
                malformed = [
                    request(0xA0, [varbind(DESC, NULL)], community=b"wrong"),
                    request(0xA3, [varbind(NAME, override)], community=b"wrong"),
                    request(0xA0, [varbind(DESC, NULL)], version=0),
                    request(0xA0, [invalid_arc]),
                    good[:-1], good + b"\x00", b"\x30\x82\xff\xff" + good,
                    request(0xA0, [varbind(boundary + (1,), NULL)]),
                ]
                if not writes_enabled:
                    malformed.append(request(0xA3, [varbind(NAME, override)], community=WRITE_COMMUNITY))
                manager.settimeout(0.12)
                for invalid in malformed:
                    manager.sendto(invalid, target)
                    try:
                        unexpected = manager.recvfrom(2048)
                    except socket.timeout:
                        continue
                    raise AssertionError(f"unexpected reply {unexpected!r}")
                manager.settimeout(10)
                assert reply(0xA0, [DESC]) == (0, 0, [(oid(DESC), DESCRIPTION)])
                if writes_enabled:
                    def set_values(arcs, *values):
                        return reply(0xA3, arcs, values=values, community=WRITE_COMMUNITY)

                    assert set_values([DESC], override)[:2] == (17, 1)
                    assert set_values([absent], override)[:2] == (11, 1)
                    assert set_values([NAME], (2, b"\x01"))[:2] == (7, 1)
                    assert set_values([NAME], (4, b"x" * 97))[:2] == (8, 1)
                    assert set_values([NAME], (4, b"invalid\r"))[:2] == (10, 1)
                    assert set_values([NAME], (4, b"\xff"))[:2] == (10, 1)
                    assert set_values([NAME, DESC], override, override)[:2] == (17, 2)
                    assert set_values([NAME, NAME], override, (2, b"\x01"))[:2] == (7, 2)
                    assert reply(0xA0, [NAME]) == (0, 0, [(oid(NAME), DEVICE_NAME)])

                    # A successful SET echoes its inputs. Duplicate valid assignments
                    # are applied in request order.
                    full_name = (4, b"x" * 96)
                    assert set_values([NAME, NAME], override, full_name) == (
                        0, 0, [(oid(NAME), override), (oid(NAME), full_name)])
                    assert reply(0xA0, [NAME]) == (0, 0, [(oid(NAME), full_name)])
                    assert reply(0xA0, [NAME], community=WRITE_COMMUNITY) == (
                        0, 0, [(oid(NAME), full_name)])
                    empty_name = (4, b"")
                    assert set_values([NAME], empty_name) == (0, 0, [(oid(NAME), empty_name)])
                    assert reply(0xA0, [NAME]) == (0, 0, [(oid(NAME), empty_name)])
            assert proc.poll() is None, proc.stdout.read()
        finally:
            if proc.poll() is None:
                proc.terminate()
            proc.wait(timeout=5)


def main():
    with tempfile.TemporaryDirectory() as directory:
        work = Path(directory)
        for pattern in ("*.smb", "*.rsc"):
            for source in PACKAGE.glob(pattern):
                shutil.copyfile(source, work / source.name)
        with closing(peer()) as reserve:
            port = reserve.getsockname()[1]
        source = (PACKAGE / "SNMPDevice.Mod").read_text()
        source = source.replace("Port = 161;", f"Port = {port};")
        for writes_enabled in (False, True):
            config = f'WriteCommunity = "{WRITE_COMMUNITY.decode("ascii")}";'
            configured = source.replace('WriteCommunity = "";', config) if writes_enabled else source
            (work / "SNMPDevice.Mod").write_text(configured)
            build(work, "ORP", "Compile", "SNMPDevice.Mod/as")
            build(work, "ORL", "Link", "SNMPDevice/i")
            exercise(work, port, writes_enabled)
    print("SNMPv2c ORTool0 UDP interoperability PASS")


if __name__ == "__main__":
    main()
