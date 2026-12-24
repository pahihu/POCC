#!/usr/bin/env python3
"""Serve the SSHDevice entropy and Ed25519 signing protocol on a trusted UART."""
import argparse
import os
import subprocess
import sys
import tempfile


def read_exact(source, count):
    data = bytearray()
    while len(data) < count:
        part = source.read(count - len(data))
        if not part:
            raise EOFError
        data.extend(part)
    return bytes(data)


class Provider:
    def __init__(self, key):
        self.key = os.path.abspath(key)
        public = self.openssl("pkey", "-in", self.key, "-pubout", "-outform", "DER")
        prefix = bytes.fromhex("302a300506032b6570032100")
        if len(public) != 44 or not public.startswith(prefix):
            raise ValueError("an Ed25519 private key is required")
        self.public = public[len(prefix):]

    @staticmethod
    def openssl(*args):
        return subprocess.run(
            ["openssl", *args], stdin=subprocess.DEVNULL, capture_output=True,
            timeout=4, check=True
        ).stdout

    def reply(self, operation, source):
        if operation == b"K":
            return self.public
        if operation == b"R":
            return os.urandom(32)
        if operation == b"S":
            with tempfile.NamedTemporaryFile() as digest:
                digest.write(read_exact(source, 32))
                digest.flush()
                signature = self.openssl(
                    "pkeyutl", "-sign", "-rawin", "-inkey", self.key, "-in", digest.name
                )
            if len(signature) == 64:
                return signature
        raise ValueError("invalid signing request")


def respond(source, sink, payload):
    for value in payload:
        if read_exact(source, 1) != b"\x06":
            raise ValueError("missing trusted UART acknowledgement")
        if sink.write(bytes((value,))) != 1:
            raise OSError("short trusted UART write")
        sink.flush()


def serve(source, sink, provider):
    while True:
        magic = source.read(1)
        if not magic:
            return
        if magic != b"\xc7":
            raise ValueError("invalid trusted UART framing")
        operation = read_exact(source, 1)
        try:
            answer = provider.reply(operation, source)
        except (subprocess.SubprocessError, ValueError):
            respond(source, sink, b"\x01")
            raise
        respond(source, sink, b"\x00" + answer)


def serial_fd(path, baud):
    import termios
    import tty

    fd = os.open(path, os.O_RDWR | os.O_NOCTTY)
    try:
        tty.setraw(fd)
        attrs = termios.tcgetattr(fd)
        attrs[2] |= termios.CLOCAL | termios.CREAD
        attrs[4] = attrs[5] = getattr(termios, f"B{baud}")
        termios.tcsetattr(fd, termios.TCSANOW, attrs)
        return fd
    except BaseException:
        os.close(fd)
        raise


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("key", help="PEM Ed25519 host key for this board")
    parser.add_argument("--device", help="dedicated POSIX serial device (default stdin/stdout)")
    parser.add_argument("--baud", type=int, default=115200)
    args = parser.parse_args()
    provider = Provider(args.key)
    if args.device:
        with os.fdopen(serial_fd(args.device, args.baud), "rb+", buffering=0) as stream:
            serve(stream, stream, provider)
    else:
        serve(sys.stdin.buffer, sys.stdout.buffer, provider)


if __name__ == "__main__":
    main()
