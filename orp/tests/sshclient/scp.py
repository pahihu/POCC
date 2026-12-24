#!/usr/bin/env python3
"""Exercise the POCC SCP client against OpenSSH's legacy scp executable."""

import io
import os
from pathlib import Path
import shlex
import shutil
import socket
import subprocess
import sys
import tempfile
import threading
import traceback

from interop import PASSWORD, USER, Server, paramiko
from ssh_client_host import config_packet, copy_packet, read_public_key, serve

ROOT = Path(__file__).resolve().parents[3]
PAYLOAD = bytes(range(256)) * 39 + b"\0\n\xff"
LOCAL = "local.bin"
REMOTE = "remote 'quote';.bin"
OLD = b"preserve this file"


class CopyServer(Server):
    def __init__(self, options):
        super().__init__()
        self.options = options
        self.exec = threading.Event()
        self.command = None

    def check_channel_exec_request(self, channel, command):
        if shlex.split(command.decode()) != self.options:
            return False
        self.command = command
        self.exec.set()
        return True


def copy_from_channel(channel, stdin):
    try:
        with stdin:
            while data := channel.recv(1024):
                stdin.write(data)
    except (EOFError, OSError):
        pass


def openssh_scp(channel, folder, command):
    # Use the remote shell's parsing with an already checked test command.
    with subprocess.Popen(["/bin/sh", "-c", command], cwd=folder, stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE, stderr=subprocess.PIPE, bufsize=0) as scp:
        receiver = threading.Thread(target=copy_from_channel, args=(channel, scp.stdin), daemon=True)
        receiver.start()
        try:
            while data := scp.stdout.read(1024):
                channel.sendall(data)
            status = scp.wait(timeout=15)
            errors = scp.stderr.read()
            if errors:
                channel.sendall_stderr(errors)
        finally:
            if scp.poll() is None:
                scp.kill()
    return status


def bad_source(channel, scenario, remote):
    assert channel.recv(1) == b"\0"
    name = b"unexpected.bin" if scenario == "wrong-name" else remote.encode()
    size = len(PAYLOAD) if scenario != "nonzero-exit" else 0
    # Fragment the record and coalesce the transfer status with the body.
    for part in (b"C0644 ", str(size).encode(), b" " + name + b"\n"):
        channel.sendall(part)
    if scenario == "wrong-name":
        assert channel.recv(1) == b""
    else:
        assert channel.recv(1) == b"\0"
        if scenario == "nonzero-exit":
            channel.sendall(b"\0")
            assert channel.recv(1) == b"\0"
        else:
            channel.sendall(PAYLOAD[:2300])
    return 1


def peer(listener, key, server, folder, scenario, remote, errors):
    try:
        conn, _ = listener.accept()
        with conn, paramiko.Transport(conn) as transport:
            kex = "curve25519-sha256"
            transport._kex_info = dict(transport._kex_info)
            transport._kex_info[kex] = transport._kex_info[kex + "@libssh.org"]
            transport.get_security_options().kex = (kex,)
            transport.get_security_options().ciphers = ("aes128-ctr",)
            transport.get_security_options().digests = ("hmac-sha2-256-etm@openssh.com",)
            transport.add_server_key(key)
            transport.start_server(server=server)
            channel = transport.accept(60)
            assert channel is not None
            with channel:
                assert server.exec.wait(30) and server.pty is None, (server.command, server.pty)
                channel.settimeout(40)
                traps = ("wrong-name", "truncated", "nonzero-exit")
                if scenario in traps:
                    status = bad_source(channel, scenario, remote)
                else:
                    status = openssh_scp(channel, folder, server.command)
                    assert status == 0, (status, server.command)
                if not channel.closed:
                    channel.send_exit_status(status)
                    channel.shutdown_write()
                    channel.close()
                while transport.is_active():
                    threading.Event().wait(0.05)
    except BaseException:
        errors.append(traceback.format_exc())


def flat(card, *args):
    subprocess.run([sys.executable, ROOT / "flatsystem.py", "-i", card, *args],
                   check=True, timeout=10)


def check(root, command, key, public, scenario, target):
    folder = root / scenario
    folder.mkdir()
    card = folder / "risk.img"
    native = target == "host"
    if native:
        card.mkdir()
    else:
        flat(card, "mkfs", "--sectors", "64")
    outgoing = scenario in ("put", "put-empty")
    content = b"" if scenario in ("put-empty", "get-empty") else PAYLOAD
    remote = "-empty" if scenario in ("put-empty", "get-empty") else REMOTE
    remote_path = folder / remote
    init = folder / "seed"
    init.write_bytes(content if outgoing else OLD)
    if native:
        shutil.copyfile(init, card / LOCAL)
    else:
        flat(card, "put", init, LOCAL)
    if not outgoing:
        remote_path.write_bytes(content)
    expected = {"wrong-name": 9, "truncated": 9, "nonzero-exit": 5}.get(scenario, 0)
    command_options = ["scp", "-t" if outgoing else "-f",
                       "./" + remote if remote.startswith("-") else remote]
    server = CopyServer(command_options)
    errors = []
    console = io.BytesIO()
    with socket.socket() as listener:
        listener.bind(("127.0.0.1", 0))
        listener.listen(1)
        listener.settimeout(120)
        thread = threading.Thread(target=peer, args=(listener, key, server, folder, scenario, remote, errors),
                                  daemon=True)
        thread.start()
        config = config_packet("localhost", listener.getsockname()[1], USER, PASSWORD, public)
        copy = copy_packet(outgoing, LOCAL, remote)
        with subprocess.Popen(command(card), cwd=folder, stdin=subprocess.PIPE,
                              stdout=subprocess.PIPE, stderr=subprocess.STDOUT) as sim:
            results = []
            failures = []

            def guest():
                try:
                    results.append(serve(sim.stdout, sim.stdin, -1, console, config, copy=copy))
                except BaseException as error:
                    failures.append(error)

            provider = threading.Thread(target=guest, daemon=True)
            provider.start()
            provider.join(120)
            sim.kill()
            provider.join(5)
            thread.join(5)
            assert results == [expected] and not errors and not thread.is_alive(), (
                scenario, results, failures, errors, server.auth, server.command, console.getvalue()[-1500:]
            )
    assert server.auth == [(USER, PASSWORD)], server.auth
    assert b"TRAP" not in console.getvalue(), console.getvalue()
    local = folder / "actual"
    if native:
        local = card / LOCAL
    else:
        flat(card, "get", LOCAL, local)
    if outgoing:
        assert remote_path.read_bytes() == content == local.read_bytes()
    else:
        assert local.read_bytes() == (OLD if expected else content)
    print(f"SCP client {scenario} PASS", flush=True)


def main():
    target, simulator, firmware = sys.argv[1:]
    simulator = shutil.which(simulator)
    firmware = Path(firmware).resolve()
    with tempfile.TemporaryDirectory(prefix="pocc-scpclient-") as tmp:
        root = Path(tmp)
        if target == "risc5":
            image = root / firmware.name
            shutil.copy2(firmware, image)

            def command(card):
                os.link(image, card.parent / image.name)
                return [simulator, "Execute", f"{image.name}/ailmsu"]
        elif target == "cortexm":
            def command(card):
                return [ROOT / "cortexm/run.sh", firmware, "-h", card]
        else:
            def command(card):
                return ["env", f"FLATDIR={card}", firmware]

        key_path = root / "host"
        subprocess.run(["ssh-keygen", "-q", "-t", "ed25519", "-N", "", "-f", key_path],
                       check=True, timeout=10)
        key = paramiko.Ed25519Key.from_private_key_file(key_path)
        public = read_public_key(key_path.with_suffix(".pub"))
        for scenario in ("put", "get", "put-empty", "get-empty", "wrong-name", "truncated", "nonzero-exit"):
            check(root, command, key, public, scenario, target)


if __name__ == "__main__":
    main()
