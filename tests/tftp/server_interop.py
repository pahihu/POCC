#!/usr/bin/env python3
"""Drive the RISC5 TFTP server over UDP and verify its Flat SD image."""

from contextlib import closing, contextmanager
from pathlib import Path
import shutil
import socket
import subprocess
import tempfile
import time

from interop import (DATA, PACKAGE, TIMEOUT_MS, build, device, expect, filesystem,
                     packet, peer, tool, wait_output)

PREFIX = "tftp."
TRANSFER_FILE = "transfer.bin"


@contextmanager
def server(work, *, uploads=True):
    work.mkdir()
    filesystem(work, "mkfs", "--sectors", "96")
    for local, contents in ((PREFIX + TRANSFER_FILE, DATA[:512]), ("private.bin", b"private"),
                            ("tftp.empty", b"")):
        seed = work / "seed.bin"
        seed.write_bytes(contents)
        filesystem(work, "put", seed, local)

    for pattern in ("*.smb", "*.rsc"):
        for source in PACKAGE.glob(pattern):
            shutil.copyfile(source, work / source.name)
    with closing(peer()) as endpoint:
        port = endpoint.getsockname()[1]
    source = (PACKAGE / "TFTPServerDevice.Mod").read_text()
    source = source.replace("Port = TFTPServer.Port", f"Port = {port}")
    source = source.replace("Timeout = TFTPServer.DefaultTimeout", f"Timeout = {TIMEOUT_MS}")
    if not uploads:
        source = source.replace("AllowUploads = TRUE", "AllowUploads = FALSE")
    (work / "TFTPServerDevice.Mod").write_text(source)
    build(work, "ORP", "Compile", "TFTPServerDevice.Mod/as")
    build(work, "ORL", "Link", "TFTPServerDevice/i")

    with subprocess.Popen([tool("ORTOOL0", "ORTool0"), "Execute", "TFTPServerDevice.bin/ims"],
                          cwd=work, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                          stderr=subprocess.STDOUT) as proc:
        try:
            wait_output(proc, b"TFTP server starting\r\n")
            yield ("127.0.0.1", port)
            assert proc.poll() is None
        except Exception:
            if proc.poll() is None:
                proc.terminate()
            output, _ = proc.communicate(timeout=5)
            if output:
                print(output.decode(errors="replace")[-4000:])
            raise
        finally:
            if proc.poll() is None:
                proc.terminate()
            proc.wait(timeout=5)


def request(opcode, name, suffix=b"octet\x00"):
    return bytes((0, opcode)) + name.encode("ascii") + b"\x00" + suffix


def first_reply(client, target, message):
    deadline = time.monotonic() + 7
    previous = client.gettimeout()
    client.settimeout(0.12)
    try:
        while time.monotonic() < deadline:
            client.sendto(message, target)
            try:
                return client.recvfrom(2048)
            except socket.timeout:
                pass
        raise AssertionError(f"no reply from TFTP listener for {message!r}")
    finally:
        client.settimeout(previous)


def error(client, target, message, code):
    payload, sender = first_reply(client, target, message)
    assert sender == target and payload[:4] == packet(5, code) and payload[-1:] == b"\0"


def read_file(work, name):
    dest = work / ("read-" + name)
    filesystem(work, "get", name, dest)
    return dest.read_bytes()


def download(target):
    with closing(peer()) as client, closing(peer()) as stray:
        # Uppercase octet and ignored RFC 2347 options still use 512-byte DATA.
        options = b"OCTET\0blksize\0" b"1024\0"
        payload, transfer = first_reply(client, target, request(1, TRANSFER_FILE, options))
        assert transfer[0] == target[0] and transfer[1] != target[1]
        first = packet(3, 1, DATA[:512])
        assert payload == first
        stray.sendto(packet(4, 1), transfer)
        reply, sender = stray.recvfrom(2048)
        assert sender == transfer and reply[:4] == packet(5, 5)
        expect(client, transfer, first)  # Lost ACK triggers a timeout retransmission.
        client.sendto(packet(4, 1), transfer)
        expect(client, transfer, packet(3, 2))
        client.sendto(packet(4, 2), transfer)


def upload(target):
    with closing(peer()) as client:
        first, transfer = first_reply(client, target, request(2, "new.bin"))
        assert first == packet(4, 0) and transfer != target
        expect(client, transfer, packet(4, 0))  # Retry the lost initial ACK.
        data = packet(3, 1, DATA[:512])
        client.sendto(data, transfer)
        expect(client, transfer, packet(4, 1))
        client.sendto(data, transfer)
        expect(client, transfer, packet(4, 1))
        final = packet(3, 2, b"tail\r\n\0\xff")
        client.sendto(final, transfer)
        expect(client, transfer, packet(4, 2))
        client.sendto(final, transfer)
        expect(client, transfer, packet(4, 2))


def abort_upload(target):
    with closing(peer()) as client:
        first, transfer = first_reply(client, target, request(2, "partial.bin"))
        assert first == packet(4, 0)
        client.sendto(packet(3, 1, DATA[:512]), transfer)
        expect(client, transfer, packet(4, 1))
        for _ in range(3):
            expect(client, transfer, packet(4, 1))
    # Receiving a new request proves the expired transfer released the listener.
    with closing(peer()) as probe:
        error(probe, target, request(1, "partial.bin"), 1)


def main():
    with tempfile.TemporaryDirectory() as directory:
        root = Path(directory)
        work = root / "server"
        with server(work) as target:
            download(target)
            upload(target)
            with closing(peer()) as client:
                error(client, target, request(2, "new.bin"), 6)
                error(client, target, request(1, "private.bin"), 1)
                error(client, target, request(1, "../private.bin"), 2)
                error(client, target, request(1, TRANSFER_FILE, b"netascii\0"), 4)
                error(client, target, request(1, TRANSFER_FILE, b"octet"), 4)
                empty, transfer = first_reply(client, target, request(1, "empty"))
                assert empty == packet(3, 1)
                client.sendto(packet(4, 1), transfer)
            abort_upload(target)
            client_work = root / "client"
            with device(client_work, target[1]) as proc:
                wait_output(proc, b"TFTP PASS\r\n")
            assert read_file(client_work, TRANSFER_FILE) == DATA[:512]
            with device(root / "uploader", target[1], upload=True, initial=DATA, remote="paired.bin") as proc:
                wait_output(proc, b"TFTP PASS\r\n")

        assert read_file(work, PREFIX + "paired.bin") == DATA
        assert read_file(work, PREFIX + "new.bin") == DATA[:512] + b"tail\r\n\0\xff"
        assert read_file(work, "private.bin") == b"private"
        missing = filesystem(work, "get", PREFIX + "partial.bin", work / "partial.bin", check=False)
        assert missing.returncode != 0 and b"not found" in missing.stderr.lower()

        with server(root / "read-only", uploads=False) as target, closing(peer()) as client:
            error(client, target, request(2, "new.bin"), 2)
    print("TFTP server ORTool0 UDP and Flat SD interoperability PASS")


if __name__ == "__main__":
    main()
