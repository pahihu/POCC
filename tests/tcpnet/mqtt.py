#!/usr/bin/env python3
"""Drive the RISC5 client over TCP using a small MQTT 3.1.1 broker fixture."""
from pathlib import Path
import shutil
import socket
import struct
import subprocess
import sys
import tempfile
import time


def string(value):
    return struct.pack("!H", len(value)) + value


def packet(flags, body=b""):
    length = len(body)
    size = bytearray()
    while length >= 128:
        size.append(length % 128 + 128)
        length //= 128
    size.append(length)
    return bytes([flags]) + size + body


def read_packet(stream):
    flags = stream.read(1)
    assert flags, "client disconnected before sending a complete packet"
    size = 0
    for i in range(4):
        raw = stream.read(1)
        assert raw
        digit = raw[0]
        size += (digit & 127) << (7 * i)
        if digit < 128:
            body = stream.read(size)
            assert len(body) == size
            return flags[0], body
    raise AssertionError("invalid Remaining Length")


def expect_connect(stream, keepalive, credentials=False):
    fields = string(b"MQTT") + bytes([4, 0xC2 if credentials else 2])
    fields += struct.pack("!H", keepalive) + string(b"risc5test")
    if credentials:
        fields += string(b"guest") + string(b"secret")
    actual = read_packet(stream)
    assert actual == (0x10, fields), actual


def conversation(peer, stream):
    expect_connect(stream, 2, credentials=True)
    peer.sendall(b"\x20")
    time.sleep(0.05)
    peer.sendall(b"\x02\x00\x00")
    assert read_packet(stream) == (0x82, b"\x00\x01" + string(b"sensors/+") + b"\x00")
    retained = packet(0x31, string(b"sensors/boot") + b"\x00\xff")
    peer.sendall(retained + packet(0x90, b"\x00\x01\x00"))

    expected = bytes(reversed(range(256))) * 4
    assert read_packet(stream) == (0x31, string(b"sensors/test") + expected)
    inbound = packet(0x30, string(b"sensors/binary") + bytes(range(256)) * 4)
    peer.sendall(inbound[:17])
    time.sleep(0.25)
    peer.sendall(inbound[17:])

    assert read_packet(stream) == (0xC0, b"")
    peer.sendall(packet(0xD0))
    assert read_packet(stream) == (0xA2, b"\x00\x02" + string(b"sensors/+"))
    peer.sendall(packet(0xB0, b"\x00\x02"))
    assert read_packet(stream) == (0x82, b"\x00\x03" + string(b"blocked") + b"\x00")
    peer.sendall(packet(0x90, b"\x00\x03\x80"))
    assert read_packet(stream) == (0xE0, b"")
    assert not stream.read(1)


def refused(peer, stream):
    expect_connect(stream, 0)
    peer.sendall(packet(0x20, b"\x00\x05"))
    assert not stream.read(1)


def malformed(peer, stream):
    expect_connect(stream, 0)
    peer.sendall(packet(0x20, b"\x00\x00") + b"\xd0\x80\x00")
    assert not stream.read(1)


def wrong_ack(peer, stream):
    expect_connect(stream, 0)
    peer.sendall(packet(0x20, b"\x00\x00"))
    assert read_packet(stream) == (0x82, b"\x00\x01" + string(b"sensors/+") + b"\x00")
    peer.sendall(packet(0x90, b"\x00\x02\x00"))
    assert not stream.read(1)


def oversize(peer, stream):
    expect_connect(stream, 0)
    peer.sendall(packet(0x20, b"\x00\x00") + b"\x30\x84\x09")
    assert not stream.read(1)


def missing_pong(peer, stream):
    expect_connect(stream, 1)
    peer.sendall(packet(0x20, b"\x00\x00"))
    assert read_packet(stream) == (0xC0, b"")
    assert not stream.read(1)


def closed(peer, stream):
    expect_connect(stream, 0)
    peer.sendall(packet(0x20, b"\x00\x00"))
    peer.shutdown(socket.SHUT_WR)
    assert not stream.read(1)


def connack(peer, stream):
    expect_connect(stream, 0)
    peer.sendall(packet(0x20, b"\x00\x00"))


def qos(peer, stream):
    connack(peer, stream)
    topic = string(b"sensors/qos")
    remote_qos1 = b"\x00\x11"
    assert read_packet(stream) == (0x82, b"\x00\x01" + topic + b"\x01")
    peer.sendall(packet(0x33, topic + remote_qos1 + b"1"))
    assert read_packet(stream) == (0x40, remote_qos1)
    peer.sendall(packet(0x90, b"\x00\x01\x01"))

    assert read_packet(stream) == (0x82, b"\x00\x02" + string(b"sensors/#") + b"\x02")
    peer.sendall(packet(0x90, b"\x00\x02\x02"))
    assert read_packet(stream) == (0x82, b"\x00\x03" + string(b"downgraded") + b"\x02")
    peer.sendall(packet(0x90, b"\x00\x03\x01"))

    assert read_packet(stream) == (0x33, topic + b"\x00\x04")
    peer.sendall(packet(0x3A, topic + remote_qos1 + b"2"))
    assert read_packet(stream) == (0x40, remote_qos1)
    peer.sendall(packet(0x40, b"\x00\x04"))

    outgoing_id = b"\x00\x05"
    expected = bytes(reversed(range(256))) * 4
    assert read_packet(stream) == (0x34, string(b"x" * 127) + outgoing_id + expected)
    # Same numeric ID as the outgoing publication is legal in the other direction.
    peer.sendall(packet(0x34, topic + outgoing_id + b"3"))
    assert read_packet(stream) == (0x50, outgoing_id)
    peer.sendall(packet(0x3C, topic + outgoing_id + b"3"))
    assert read_packet(stream) == (0x50, outgoing_id)

    for _ in range(2):
        peer.sendall(packet(0x50, outgoing_id))
        assert read_packet(stream) == (0x62, outgoing_id)
    for _ in range(2):
        peer.sendall(packet(0x62, outgoing_id))
        assert read_packet(stream) == (0x70, outgoing_id)

    # After completion a reused ID represents a fresh publication.
    peer.sendall(packet(0x34, string(b"x" * 127) + outgoing_id + bytes(range(256)) * 4))
    assert read_packet(stream) == (0x50, outgoing_id)
    peer.sendall(packet(0x70, outgoing_id) + packet(0x62, outgoing_id))
    assert read_packet(stream) == (0x70, outgoing_id)
    assert read_packet(stream) == (0xE0, b"")
    assert not stream.read(1)


def wrong_puback(peer, stream):
    connack(peer, stream)
    assert read_packet(stream) == (0x32, string(b"sensors/qos") + b"\x00\x01")
    peer.sendall(packet(0x40, b"\x00\x02"))
    assert not stream.read(1)


def missing_pubcomp(peer, stream):
    connack(peer, stream)
    assert read_packet(stream) == (0x34, string(b"sensors/qos") + b"\x00\x01")
    peer.sendall(packet(0x50, b"\x00\x01"))
    assert read_packet(stream) == (0x62, b"\x00\x01")
    assert not stream.read(1)


def qos2_slots(peer, stream):
    connack(peer, stream)
    topic = string(b"sensors/qos")
    for packet_id in range(1, 5):
        token = struct.pack("!H", packet_id)
        peer.sendall(packet(0x34, topic + token))
        assert read_packet(stream) == (0x50, token)
    peer.sendall(packet(0x34, topic + b"\x00\x05"))
    assert not stream.read(1)


def run(simulator):
    with tempfile.TemporaryDirectory() as temp, socket.socket() as listener:
        work = Path(temp)
        shutil.copyfile("MQTTInterop.bin", work / "MQTTInterop.bin")
        listener.bind(("127.0.0.1", 0))
        listener.listen()
        listener.settimeout(10)
        port = str(listener.getsockname()[1])
        with subprocess.Popen(
            [simulator, "Execute", "MQTTInterop.bin/aiw", port],
            cwd=work, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
        ) as sim:
            try:
                for case in (conversation, refused, malformed, wrong_ack, oversize, missing_pong, closed,
                             qos, wrong_puback, missing_pubcomp, qos2_slots):
                    peer, _ = listener.accept()
                    with peer, peer.makefile("rb") as stream:
                        peer.settimeout(10)
                        case(peer, stream)
                output, _ = sim.communicate(timeout=10)
                assert b"MQTTInterop PASS" in output and b"TRAP" not in output, output
            except BaseException:
                sim.kill()
                output, _ = sim.communicate()
                print(output.decode(errors="replace"), file=sys.stderr)
                raise
    print("MQTTInterop PASS (11 broker sessions)")


if __name__ == "__main__":
    run(shutil.which(sys.argv[1]))
