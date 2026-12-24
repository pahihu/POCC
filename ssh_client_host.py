#!/usr/bin/env python3
"""Use the POCC serial companion for an SSH terminal or a single SCP copy."""

import argparse
import base64
import binascii
import getpass
import os
from pathlib import Path
import select
import subprocess
import sys
import tempfile
import termios
import tty

from ssh_host import Provider, read_exact, respond, serial_fd


HOST_BLOB_PREFIX = b"\0\0\0\x0bssh-ed25519\0\0\0\x20"
ED25519_DER_PREFIX = bytes.fromhex("302a300506032b6570032100")
RESULTS = {
    1: "TCP connection or serial provider failed",
    2: "unsupported SSH profile or invalid protocol data",
    3: "host authentication or entropy provider failed",
    4: "password authentication failed",
    5: "server rejected the channel request or the remote command failed",
    6: "SSH client is busy",
    7: "invalid client configuration",
    8: "connection reached the per-key time or traffic limit",
    9: "SCP transfer failed or the peer sent an invalid SCP record",
    10: "local Flat filesystem operation failed",
}


def read_public_key(path):
    """Read the trusted ssh-ed25519 public key in OpenSSH .pub format."""
    fields = Path(path).read_bytes().split()
    if len(fields) < 2 or fields[0] != b"ssh-ed25519":
        raise ValueError("expected a trusted OpenSSH ssh-ed25519 public key")
    try:
        blob = base64.b64decode(fields[1], validate=True)
    except binascii.Error as error:
        raise ValueError("invalid public key encoding") from error
    if len(blob) != len(HOST_BLOB_PREFIX) + 32 or not blob.startswith(HOST_BLOB_PREFIX):
        raise ValueError("invalid Ed25519 public key blob")
    return blob[len(HOST_BLOB_PREFIX):]


def field(value, maximum):
    if not 0 < len(value) <= maximum or b"\0" in value:
        raise ValueError(f"expected 1 to {maximum} bytes without NUL")
    return bytes((len(value),)) + value


def config_packet(host, port, user, password, public):
    if not 0 < port <= 65535 or len(public) != 32:
        raise ValueError("invalid port or Ed25519 key")
    return (field(host.encode("ascii"), 200) + port.to_bytes(2, "big")
            + field(user.encode(), 64) + field(password.encode(), 128) + public)


def copy_packet(upload, local, remote):
    return bytes((1 if upload else 2,)) + field(local.encode(), 19) + field(remote.encode(), 120)


def verify_signature(public, digest, signature):
    with tempfile.TemporaryDirectory(prefix="pocc-ssh-verify-") as folder:
        public_path = Path(folder, "key.der")
        hash_path = Path(folder, "hash")
        signature_path = Path(folder, "sig")
        public_path.write_bytes(ED25519_DER_PREFIX + public)
        hash_path.write_bytes(digest)
        signature_path.write_bytes(signature)
        try:
            Provider.openssl(
                "pkeyutl", "-verify", "-rawin", "-pubin", "-keyform", "DER",
                "-inkey", str(public_path), "-in", str(hash_path),
                "-sigfile", str(signature_path),
            )
        except subprocess.CalledProcessError as error:
            if error.returncode == 1:
                return False
            raise
    return True


def serve(source, sink, terminal_in, terminal_out, config, verify=verify_signature, copy=None):
    """Relay terminal bytes and answer board-paced provider requests."""
    while True:
        ch = read_exact(source, 1)
        if ch != b"\xc7":
            terminal_out.write(ch)
            terminal_out.flush()
            continue
        cmd = read_exact(source, 1)
        if cmd == b"\0":
            terminal_out.write(ch)
            terminal_out.flush()
        elif cmd == b"C":
            respond(source, sink, b"\0" + config)
            config = b""
        elif cmd == b"S":
            respond(source, sink, copy if copy is not None else b"\0")
            copy = None
        elif cmd == b"R":
            respond(source, sink, b"\0" + os.urandom(32))
        elif cmd == b"V":
            public = read_exact(source, 32)
            digest = read_exact(source, 32)
            signature = read_exact(source, 64)
            valid = verify(public, digest, signature)
            respond(source, sink, bytes((0, int(valid))))
        elif cmd == b"I":
            if select.select([terminal_in], [], [], 0)[0]:
                key = os.read(terminal_in, 1)
                respond(source, sink, (b"\x01" + key) if key else b"\x02\0")
            else:
                respond(source, sink, b"\0\0")
        elif cmd == b"X":
            return read_exact(source, 1)[0]
        else:
            raise ValueError("invalid SSH client UART framing")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("device", help="trusted board serial device")
    parser.add_argument("host")
    parser.add_argument("user")
    parser.add_argument("--host-key", required=True, help="trusted server Ed25519 .pub file")
    parser.add_argument("--port", type=int, default=22)
    parser.add_argument("--baud", type=int, default=115200)
    operation = parser.add_mutually_exclusive_group()
    operation.add_argument("--put", nargs=2, metavar=("LOCAL", "REMOTE"), help="upload from the board's Flat card")
    operation.add_argument("--get", nargs=2, metavar=("REMOTE", "LOCAL"), help="download to the board's Flat card")
    args = parser.parse_args()
    terminal = sys.stdin.fileno()
    if not os.isatty(terminal) or not sys.stdout.isatty():
        parser.error("run from a POSIX terminal")
    try:
        copy = None
        if args.put:
            local, remote = args.put
            copy = copy_packet(True, local, remote)
        elif args.get:
            remote, local = args.get
            copy = copy_packet(False, local, remote)
        public = read_public_key(args.host_key)
        config = config_packet(args.host, args.port, args.user, getpass.getpass(), public)
        settings = termios.tcgetattr(terminal)
        with os.fdopen(serial_fd(args.device, args.baud), "rb+", buffering=0) as serial:
            try:
                if copy is None:
                    tty.setraw(terminal)
                status = serve(serial, serial, terminal, sys.stdout.buffer, config, copy=copy)
            finally:
                if copy is None:
                    termios.tcsetattr(terminal, termios.TCSADRAIN, settings)
                    sys.stdout.buffer.write(b"\x1b[0m\x1b[?7h\x1b[?25h\x1b[?1049l")
                    sys.stdout.buffer.flush()
    except (OSError, ValueError, EOFError, subprocess.SubprocessError) as error:
        print(f"SSH client: {error}", file=sys.stderr)
        return 1
    if status:
        print(f"SSH client: {RESULTS.get(status, status)}", file=sys.stderr)
    return status


if __name__ == "__main__":
    sys.exit(main())
