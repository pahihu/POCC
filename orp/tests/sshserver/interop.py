#!/usr/bin/env python3
"""Exercise only the RISC5 legacy SCP endpoint with OpenSSH."""
import base64
import os
import shutil
import signal
import socket
import struct
import subprocess
import sys
import tempfile
import threading
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent.parent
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


def run(image, simulator, directory, label, command, *, password="secret:pass", failure=None, rekey=False):
    with bind() as guest_listener, bind() as ssh_listener, tempfile.TemporaryDirectory(dir=directory) as workdir:
        work = Path(workdir)
        shutil.copyfile(image, work / "SSHInterop.bin")
        os.link(directory / "risk.img", work / "risk.img")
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
        # The linked fixture needs the board's 112 KiB memory layout.
        with subprocess.Popen(
            [simulator, "Execute", "SSHInterop.bin/aimsw", str(guest_listener.getsockname()[1])],
            cwd=work, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT
        ) as sim:
            crypto = threading.Thread(target=provider_loop, args=(sim, provider, logs, errors), daemon=True)
            crypto.start()
            try:
                guest, _ = connect_guest(guest_listener, sim)
                with guest, subprocess.Popen(
                    ["scp", "-O", "-F", "/dev/null", "-P", str(port),
                     *(["-o", "RekeyLimit=32K", "-o", "LogLevel=DEBUG"] if rekey else []),
                     "-o", f"UserKnownHostsFile={known}", "-o", "StrictHostKeyChecking=yes",
                     "-o", "PreferredAuthentications=password", "-o", "NumberOfPasswordPrompts=1",
                     *command],
                    env={**os.environ, "DISPLAY": "ssh-test", "SSH_ASKPASS_REQUIRE": "force",
                         "SSH_ASKPASS": str(askpass), "TEST_PASSWORD": password},
                    start_new_session=True, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE
                ) as client:
                    incoming, _ = ssh_listener.accept()
                    with incoming:
                        streams = [threading.Thread(target=relay, args=pair, daemon=True)
                                   for pair in ((guest, incoming), (incoming, guest))]
                        for stream in streams:
                            stream.start()
                        try:
                            output, error = client.communicate(timeout=240)
                        except subprocess.TimeoutExpired as exc:
                            os.killpg(client.pid, signal.SIGKILL)
                            _, error = client.communicate()
                            raise RuntimeError(label, error, bytes(logs)) from exc
                        if os.environ.get("SSH_VERBOSE"):
                            print(output.decode(errors="replace"), error.decode(errors="replace"), flush=True)
                        if failure is None:
                            assert client.returncode == 0, (label, output, error, logs, errors)
                            if rekey:
                                assert error.count(b"SSH2_MSG_NEWKEYS received") >= 2, error
                        else:
                            assert client.returncode != 0 and failure in error, (label, output, error)
                sim.wait(timeout=10)
            finally:
                if sim.poll() is None:
                    sim.kill()
                crypto.join(timeout=3)
                (directory / f"sim-{label}.log").write_bytes(logs)
                if os.environ.get("SSH_VERBOSE"):
                    print(logs.decode(errors="replace"), flush=True)
        assert not errors and b"TRAP" not in logs, (errors, logs)
        if failure is None:
            assert b"SSH result 0" in logs, logs
        print(f"SCP {label} PASS", flush=True)


def main():
    simulator, image = sys.argv[1:]
    simulator = shutil.which(simulator)
    assert simulator, "ORTool0 was not found"
    with tempfile.TemporaryDirectory() as temp:
        directory = Path(temp)
        subprocess.run(["openssl", "genpkey", "-algorithm", "ED25519", "-out", str(directory / "hostkey.pem")],
                       check=True, timeout=10)
        with (directory / "risk.img").open("wb") as image_file:
            image_file.truncate(384 * 1024 * 1024)
        image = Path(image).resolve()
        source = directory / "source.bin"
        # Cross the configured rekey threshold during a single file transfer.
        source.write_bytes(bytes(range(256)) * 136 + b"\x00\xff")
        target = directory / "received.bin"
        remote = "alice@127.0.0.1:"
        run(image, simulator, directory, "upload-rekey", [str(source), remote + "payload.bin"], rekey=True)
        run(image, simulator, directory, "overwrite-rejected", [str(source), remote + "payload.bin"],
            failure=b"SCP transfer failed")
        run(image, simulator, directory, "download-rekey", [remote + "payload.bin", str(target)], rekey=True)
        assert target.read_bytes() == source.read_bytes(), "SCP binary round trip corrupted the file"
        run(image, simulator, directory, "wrong-password", [remote + "payload.bin", str(target)],
            password="wrong", failure=b"Permission denied")
        run(image, simulator, directory, "credentials-protected", [remote + "ssh.users", str(target)],
            failure=b"exec request failed")
        source.write_bytes(b"")
        run(image, simulator, directory, "empty-upload", [str(source), remote + "empty.bin"])
        run(image, simulator, directory, "empty-download", [remote + "empty.bin", str(target)])
        assert target.read_bytes() == b""

    print("SSHInterop PASS")


if __name__ == "__main__":
    main()
