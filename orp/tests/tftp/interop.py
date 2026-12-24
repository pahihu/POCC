#!/usr/bin/env python3
"""Exercise the standalone RISC5 TFTP client and Flat filesystem over UDP."""

from contextlib import closing, contextmanager
from pathlib import Path
import shutil
import socket
import struct
import subprocess
import sys
import tempfile

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from udpnet.interop import build, peer, tool, wait_output

PACKAGE = Path(__file__).resolve().parents[3]
DATA = bytes(range(256)) * 4
FILENAME = "transfer.bin"
TIMEOUT_MS = 220


def packet(opcode, block, data=b""):
    return struct.pack("!HH", opcode, block) + data


def filesystem(work, *args, check=True):
    return subprocess.run([sys.executable, str(PACKAGE / "flatsystem.py"), *args],
                          cwd=work, check=check, capture_output=True, timeout=15)


@contextmanager
def device(work, server_port, upload=False, initial=None, remote=FILENAME):
    work.mkdir()
    for pattern in ("*.smb", "*.rsc"):
        for source in PACKAGE.glob(pattern):
            shutil.copyfile(source, work / source.name)
    source = (PACKAGE / "TFTPDevice.Mod").read_text()
    source = source.replace('Host = "192.168.1.10"', 'Host = "127.0.0.1"')
    source = source.replace("Port = TFTPClient.ServerPort", f"Port = {server_port}")
    source = source.replace(f'RemoteName = "{FILENAME}"', f'RemoteName = "{remote}"')
    source = source.replace("Timeout = TFTPClient.DefaultTimeout", f"Timeout = {TIMEOUT_MS}")
    if upload:
        source = source.replace("Upload = FALSE", "Upload = TRUE")
    (work / "TFTPDevice.Mod").write_text(source)
    build(work, "ORP", "Compile", "TFTPDevice.Mod/as")
    build(work, "ORL", "Link", "TFTPDevice/i")
    filesystem(work, "mkfs", "--sectors", "96")
    if initial is not None:
        source_path = work / "source.bin"
        source_path.write_bytes(initial)
        filesystem(work, "put", source_path, FILENAME)

    with subprocess.Popen([tool("ORTOOL0", "ORTool0"), "Execute", "TFTPDevice.bin/ims"],
                          cwd=work, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                          stderr=subprocess.STDOUT) as proc:
        try:
            yield proc
        except Exception:
            if proc.poll() is None:
                proc.terminate()
            output, _ = proc.communicate(timeout=5)
            if output:
                print(output.decode(errors="replace")[-4000:], file=sys.stderr)
            raise
        finally:
            if proc.poll() is None:
                proc.terminate()
            proc.wait(timeout=5)


def request(listener, opcode):
    msg, client = listener.recvfrom(2048)
    assert msg == struct.pack("!H", opcode) + b"transfer.bin\x00octet\x00", msg
    assert client[0] == "127.0.0.1" and client[1] >= 49152
    return client


def expect(sock, client, expected):
    received, sender = sock.recvfrom(2048)
    assert sender == client and received == expected, (received[:20], expected[:20])


def saved(work):
    output = work / "download.bin"
    filesystem(work, "get", FILENAME, output)
    return output.read_bytes()


def download(work):
    with closing(peer()) as listener, closing(peer()) as transfer, closing(peer()) as stray:
        with device(work, listener.getsockname()[1]) as proc:
            client = request(listener, 1)
            assert request(listener, 1) == client  # Lost RRQ response triggers a retry.
            first = packet(3, 1, DATA[:512])
            transfer.sendto(first, client)
            expect(transfer, client, packet(4, 1))

            stray.sendto(packet(3, 2, b"must not get written"), client)
            error, sender = stray.recvfrom(2048)
            assert sender == client and error[:4] == packet(5, 5) and error[-1:] == b"\0"
            transfer.sendto(first, client)  # Lost ACK must not cause a second disk write.
            expect(transfer, client, packet(4, 1))

            transfer.sendto(packet(3, 2, DATA[512:]), client)
            expect(transfer, client, packet(4, 2))
            final = packet(3, 3)
            transfer.sendto(final, client)
            expect(transfer, client, packet(4, 3))
            transfer.sendto(final, client)  # Final ACK was lost.
            expect(transfer, client, packet(4, 3))
            wait_output(proc, b"TFTP PASS\r\n")
    assert saved(work) == DATA


def upload(work):
    payload = DATA[:512]
    with closing(peer()) as listener, closing(peer()) as transfer:
        with device(work, listener.getsockname()[1], upload=True, initial=payload) as proc:
            client = request(listener, 2)
            assert request(listener, 2) == client
            transfer.sendto(packet(4, 0), client)
            first = packet(3, 1, payload)
            expect(transfer, client, first)
            transfer.sendto(packet(4, 0), client)  # Duplicate ACK must not trigger immediate DATA.
            transfer.settimeout(TIMEOUT_MS / 3000)
            try:
                unexpected = transfer.recvfrom(2048)
            except socket.timeout:
                pass
            else:
                raise AssertionError(f"duplicate ACK triggered DATA: {unexpected[0][:4]!r}")
            transfer.settimeout(10)
            expect(transfer, client, first)  # Timeout retransmits the cached block.
            transfer.sendto(packet(4, 1), client)
            expect(transfer, client, packet(3, 2))
            expect(transfer, client, packet(3, 2))  # Drop ACK for the final block.
            transfer.sendto(packet(4, 2), client)
            wait_output(proc, b"TFTP PASS\r\n")


def short_transfer(work, sending):
    content = b"short\x00\xff\r\n"
    with closing(peer()) as listener, closing(peer()) as transfer:
        with device(work, listener.getsockname()[1], upload=sending,
                    initial=content if sending else None) as proc:
            if sending:
                client = request(listener, 2)
                transfer.sendto(packet(4, 0), client)
                expect(transfer, client, packet(3, 1, content))
                transfer.sendto(packet(4, 1), client)
            else:
                client = request(listener, 1)
                transfer.sendto(packet(3, 1, content), client)
                expect(transfer, client, packet(4, 1))
            wait_output(proc, b"TFTP PASS\r\n")
    if not sending:
        assert saved(work) == content


def failed_download(work, *, timeout=False, initial=None):
    with closing(peer()) as listener, closing(peer()) as transfer:
        with device(work, listener.getsockname()[1], initial=initial) as proc:
            if initial is not None:
                wait_output(proc, b"TFTP error 6 file 3\r\n")
            else:
                client = request(listener, 1)
                transfer.sendto(packet(3, 1, DATA[:512]), client)
                expect(transfer, client, packet(4, 1))
                if timeout:
                    for _ in range(3):
                        expect(transfer, client, packet(4, 1))
                    wait_output(proc, b"TFTP error 3\r\n")
                else:
                    transfer.sendto(packet(5, 1, b"missing\x00"), client)
                    wait_output(proc, b"TFTP error 5 server 1 missing\r\n")
    if initial is not None:
        assert saved(work) == initial
    else:
        result = filesystem(work, "get", FILENAME, work / "partial.bin", check=False)
        assert result.returncode != 0 and b"not found" in result.stderr.lower(), result.stderr


def main():
    with tempfile.TemporaryDirectory() as directory:
        root = Path(directory)
        download(root / "download")
        upload(root / "upload")
        short_transfer(root / "short_download", False)
        short_transfer(root / "short_upload", True)
        failed_download(root / "remote_error")
        failed_download(root / "timeout", timeout=True)
        failed_download(root / "exists", initial=b"old content")
    print("TFTP ORTool0 UDP and Flat SD interoperability PASS")


if __name__ == "__main__":
    main()
