#!/usr/bin/env python3
"""Drive the RISC5 server with OpenSSH and a real OpenSSL host key."""
import base64
import os
import shutil
import socket
import struct
import subprocess
import sys
import tempfile
import threading
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
sys.path.insert(0, str(ROOT))
from ssh_host import Provider, read_exact, respond


def bind():
    sock = socket.socket()
    sock.bind(("127.0.0.1", 0))
    sock.listen(1)
    sock.settimeout(60)
    return sock


def connect_guest(listener, sim):
    listener.settimeout(0.5)
    for _ in range(120):
        try:
            return listener.accept()
        except TimeoutError:
            if sim.poll() is not None:
                break
    raise RuntimeError("simulated guest did not connect")


def relay(source, target):
    try:
        with source.makefile("rb", buffering=0) as stream:
            while True:
                chunk = stream.read(128)
                if not chunk:
                    break
                target.sendall(chunk)
    except OSError:
        pass
    finally:
        try:
            target.shutdown(socket.SHUT_WR)
        except OSError:
            pass


def provider_loop(sim, provider, logs, errors):
    try:
        while True:
            line = sim.stdout.readline()
            if not line:
                return
            logs.extend(line)
            if b"load SSHInterop.bin" in line:
                break
        while True:
            first = sim.stdout.read(1)
            if first != b"\xc7":
                logs.extend(first + sim.stdout.read())
                return
            response = provider.reply(read_exact(sim.stdout, 1), sim.stdout)
            respond(sim.stdout, sim.stdin, b"\x00" + response)
    except (OSError, EOFError, ValueError, subprocess.SubprocessError) as exc:
        errors.append(exc)


def run(image, simulator, directory, password, command, expected):
    rekey = "-tt" in command
    with bind() as guest_listener, bind() as ssh_listener, tempfile.TemporaryDirectory(dir=directory) as workdir:
        work = Path(workdir)
        shutil.copyfile(image, work / "SSHInterop.bin")
        with (work / "risk.img").open("wb") as image_file:
            image_file.truncate(384 * 1024 * 1024)
        askpass = work / "askpass"
        askpass.write_text('#!/bin/sh\nprintf "%s\\n" "$TEST_PASSWORD"\n')
        askpass.chmod(0o700)

        provider = Provider(directory / "hostkey.pem")
        port = ssh_listener.getsockname()[1]
        algorithm = b"ssh-ed25519"
        blob = struct.pack("!I", len(algorithm)) + algorithm + struct.pack("!I", 32) + provider.public
        known = work / "known_hosts"
        known.write_bytes(f"[127.0.0.1]:{port} ssh-ed25519 ".encode() + base64.b64encode(blob) + b"\n")

        logs, errors = bytearray(), []
        with subprocess.Popen(
            [simulator, "Execute", "SSHInterop.bin/aisw", str(guest_listener.getsockname()[1])],
            cwd=work, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT
        ) as sim:
            crypto = threading.Thread(target=provider_loop, args=(sim, provider, logs, errors), daemon=True)
            crypto.start()
            try:
                guest, _ = connect_guest(guest_listener, sim)
                with guest, subprocess.Popen(
                    ["ssh", *(["-v"] if rekey or os.environ.get("SSH_VERBOSE") else []), "-F", "/dev/null", "-p", str(port),
                     "-o", f"UserKnownHostsFile={known}", "-o", "StrictHostKeyChecking=yes",
                     "-o", "PreferredAuthentications=password", "-o", "NumberOfPasswordPrompts=1",
                     *command],
                    env={**os.environ, "DISPLAY": "ssh-test", "SSH_ASKPASS_REQUIRE": "force",
                         "SSH_ASKPASS": str(askpass), "TEST_PASSWORD": password},
                    stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE
                ) as client:
                    incoming, _ = ssh_listener.accept()
                    with incoming:
                        streams = [threading.Thread(target=relay, args=pair, daemon=True)
                                   for pair in ((guest, incoming), (incoming, guest))]
                        for stream in streams:
                            stream.start()
                        output, error = client.communicate(
                            b"ShowModules\nexit\n" if rekey else b"", timeout=150)
                        if os.environ.get("SSH_VERBOSE") or (expected and client.returncode != 0):
                            print(output.decode(errors="replace"), error.decode(errors="replace"), flush=True)
                        assert client.returncode == (0 if expected else 255), (output, error, logs, errors)
                        if expected:
                            assert b"SSHInterop" in output and b"SSHServer" in output, output
                            if rekey:
                                assert error.count(b"SSH2_MSG_NEWKEYS received") >= 2, error
                        else:
                            assert b"Permission denied" in error and b"SSHServer" not in output, (output, error)
                sim.wait(timeout=10)
            finally:
                if sim.poll() is None:
                    sim.kill()
                crypto.join(timeout=3)
                (directory / ("sim-" + ("ok" if expected else "denied") + ".log")).write_bytes(logs)
                print(logs.decode(errors="replace"), flush=True)
        assert not errors and b"TRAP" not in logs, (errors, logs)
        assert b"SSH result 0" in logs or not expected, logs
        if rekey:
            print("OpenSSH interactive shell and rekey PASS")
        elif expected:
            print("OpenSSH password login and exec PASS")
        else:
            print("OpenSSH wrong password rejected PASS")


def main():
    simulator, image = sys.argv[1:]
    simulator = shutil.which(simulator)
    assert simulator, "ORTool0 was not found"
    with tempfile.TemporaryDirectory() as temp:
        directory = Path(temp)
        subprocess.run(["openssl", "genpkey", "-algorithm", "ED25519", "-out", str(directory / "hostkey.pem")],
                       check=True, timeout=10)
        run(Path(image).resolve(), simulator, directory, "secret:pass",
            ["alice@127.0.0.1", "ShowModules"], True)
        run(Path(image).resolve(), simulator, directory, "wrong",
            ["alice@127.0.0.1", "ShowModules"], False)
        run(Path(image).resolve(), simulator, directory, "secret:pass",
            ["-tt", "-o", "RekeyLimit=1K", "alice@127.0.0.1"], True)
    print("SSHInterop PASS")


if __name__ == "__main__":
    main()
