#!/usr/bin/env python3
"""Connect the RISC5 client to a real SSH server on a disposable loopback port."""

import io
import os
from pathlib import Path
import shutil
import socket
import subprocess
import sys
import tempfile
import threading

import paramiko

sys.path.insert(0, str(Path(__file__).resolve().parents[2]))
from ssh_client_host import config_packet, read_public_key, serve, verify_signature


USER = "operator"
PASSWORD = "test:password"
INPUT = b"test\x1bOA\x1b[3~\x03\r"
SCREEN = b"\x1b[2J\x1b[2;4H\xc7" + b"x" * 5300
STDERR = b"\x1b[0mstderr"


class Server(paramiko.ServerInterface):
    def __init__(self):
        self.auth = []
        self.pty = None
        self.shell = threading.Event()

    def check_auth_password(self, username, password):
        self.auth.append((username, password))
        if (username, password) == (USER, PASSWORD):
            return paramiko.AUTH_SUCCESSFUL
        return paramiko.AUTH_FAILED

    def get_allowed_auths(self, username):
        return "password"

    def check_channel_request(self, kind, chanid):
        if kind == "session":
            return paramiko.OPEN_SUCCEEDED
        return paramiko.OPEN_FAILED_ADMINISTRATIVELY_PROHIBITED

    def check_channel_pty_request(self, channel, term, width, height, px, py, modes):
        self.pty = (term, width, height)
        return True

    def check_channel_shell_request(self, channel):
        self.shell.set()
        return True


def server_session(listener, host_key, server, scenario, errors):
    try:
        sock, _ = listener.accept()
        with sock, paramiko.Transport(sock) as transport:
            # Paramiko names the same Curve25519 protocol with the older alias.
            kex = "curve25519-sha256"
            transport._kex_info = dict(transport._kex_info)
            transport._kex_info[kex] = transport._kex_info[kex + "@libssh.org"]
            options = transport.get_security_options()
            options.kex = (kex,)
            options.ciphers = ("aes128-ctr",)
            options.digests = ("hmac-sha2-256-etm@openssh.com",)
            transport.add_server_key(host_key)
            if scenario == "wrong-pin":
                try:
                    transport.start_server(server=server)
                except (EOFError, OSError, paramiko.SSHException):
                    return
                raise AssertionError("key exchange succeeded with a mismatched pin")

            transport.start_server(server=server)
            channel = transport.accept(90)
            if scenario == "bad-password":
                assert channel is None
                return
            assert channel is not None
            with channel:
                assert server.shell.wait(30), "missing shell request"
                assert server.pty == (b"vt100", 80, 24), server.pty
                channel.settimeout(45)
                channel.sendall(SCREEN)
                keyboard = bytearray()
                while len(keyboard) < len(INPUT):
                    data = channel.recv(256)
                    assert data, keyboard
                    keyboard.extend(data)
                assert keyboard == INPUT, keyboard
                transport.renegotiate_keys()
                channel.send_stderr(STDERR)
                channel.send_exit_status(0)
                channel.shutdown_write()
                channel.close()
                # Keep the peer open until the client closes its TCP connection.
                while transport.is_active():
                    threading.Event().wait(0.05)
    except BaseException as error:
        errors.append(error)


def run(simulator, image, root, host_key, public, scenario):
    server = Server()
    errors = []
    verify_calls = []
    terminal = io.BytesIO()
    deadline = 160
    expected = {"terminal": 0, "wrong-pin": 3, "bad-password": 4}[scenario]

    def verify(key, digest, signature):
        verify_calls.append(key)
        result = verify_signature(key, digest, signature)
        if result and len(verify_calls) == 1:
            invalid = bytes((signature[0] ^ 1,)) + signature[1:]
            assert not verify_signature(key, digest, invalid)
        return result

    with socket.socket() as listener:
        listener.bind(("127.0.0.1", 0))
        listener.listen(1)
        listener.settimeout(deadline)
        thread = threading.Thread(
            target=server_session, args=(listener, host_key, server, scenario, errors), daemon=True
        )
        thread.start()
        port = listener.getsockname()[1]
        pin = public
        if scenario == "wrong-pin":
            pin = bytes((pin[0] ^ 1,)) + pin[1:]
        password = PASSWORD if scenario != "bad-password" else "wrong password"
        config = config_packet("localhost", port, USER, password, pin)
        keyboard_read, keyboard_write = os.pipe()
        try:
            if scenario == "terminal":
                os.write(keyboard_write, INPUT)
            with subprocess.Popen(
                [simulator, "Execute", f"{image.name}/aimu"], cwd=root,
                stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
            ) as sim:
                results = []
                failures = []

                def guest():
                    try:
                        results.append(serve(sim.stdout, sim.stdin, keyboard_read,
                                             terminal, config, verify))
                    except BaseException as error:
                        failures.append(error)

                provider = threading.Thread(target=guest, daemon=True)
                provider.start()
                provider.join(deadline)
                sim.kill()
                provider.join(5)
                assert results == [expected], (scenario, results, failures, errors,
                                               terminal.getvalue()[-512:])
            thread.join(5)
        finally:
            os.close(keyboard_read)
            os.close(keyboard_write)
        assert not errors, errors
        if scenario == "terminal":
            assert verify_calls == [public, public], verify_calls
            assert server.auth == [(USER, PASSWORD)], server.auth
            assert SCREEN + STDERR in terminal.getvalue(), terminal.getvalue()[-512:]
        elif scenario == "wrong-pin":
            assert not verify_calls and not server.auth
        else:
            assert verify_calls == [public] and server.auth == [(USER, password)]
        print(f"SSH client {scenario} PASS", flush=True)


def main():
    simulator, built_image = sys.argv[1:]
    with tempfile.TemporaryDirectory(prefix="comstime-sshclient-") as tmp:
        root = Path(tmp)
        image = root / "SSHClientDevice.bin"
        shutil.copy2(built_image, image)
        key_path = root / "host"
        subprocess.run(["ssh-keygen", "-q", "-t", "ed25519", "-N", "", "-f", key_path],
                       check=True, timeout=10)
        key = paramiko.Ed25519Key.from_private_key_file(key_path)
        public = read_public_key(key_path.with_suffix(".pub"))
        for scenario in ("terminal", "wrong-pin", "bad-password"):
            run(simulator, image, root, key, public, scenario)


if __name__ == "__main__":
    main()
