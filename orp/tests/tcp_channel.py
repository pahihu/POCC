"""Exercise the two TCPChannel endpoints across real loopback connections."""
import argparse
import os
from pathlib import Path
import shutil
import socket
import subprocess
import tempfile
import time

ROOT = Path(__file__).resolve().parents[2]
SOURCE = Path(__file__).with_name("TCPChannelTest.Mod")


def build(target, directory, sender, port):
    work = directory / ("sender" if sender else "receiver")
    work.mkdir()
    text = SOURCE.read_text().replace("Port = 49160", f"Port = {port}")
    if sender:
        text = text.replace("Sender = FALSE", "Sender = TRUE")
    name = SOURCE.stem
    module = work / SOURCE.name
    module.write_text(text)
    if target == "risc5":
        for pattern in ("*.smb", "*.rsc"):
            for artifact in ROOT.glob(pattern):
                shutil.copy(artifact, work)
        for command in ([os.getenv("ORP", "ORP"), "Compile", f"{name}.Mod/ash"],
                        [os.getenv("ORL", "ORL"), "Link", f"{name}/i"]):
            output = subprocess.check_output(command, cwd=work, text=True, stderr=subprocess.STDOUT)
            assert "FAILED" not in output and "Link error" not in output, output
        binary = work / f"{name}.bin"
        assert binary.is_file(), binary
        return [os.getenv("ORTOOL0", "ORTool0"), "Execute", f"{binary.name}/i"]

    output = subprocess.run(
        ["sh", ROOT / target / "build.sh", module, work / "build"],
        text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=120,
    )
    assert output.returncode == 0, output.stdout
    if target == "cortexm":
        return ["sh", ROOT / target / "run.sh", work / "build" / f"{name}.bin"]
    suffix = ".exe" if os.name == "nt" else ""
    return [work / "build" / f"{name}{suffix}"]


def check_receiver(port, process, log):
    deadline = time.monotonic() + 12
    while process.poll() is None and time.monotonic() < deadline:
        if "TCPChannel ready" in log.read_text():
            try:
                peer = socket.create_connection(("127.0.0.1", port), timeout=1)
            except ConnectionRefusedError:
                pass
            else:
                with peer:
                    peer.settimeout(5)
                    # An invalid header must not reach a consumer.
                    peer.sendall(b"TC\x63\x01\x08\x00")
                    assert peer.recv(1) == b""
                return
        time.sleep(0.02)
    raise AssertionError("TCPChannel listener did not start")


def check_output(output):
    assert "TCPChannelTest PASS" in output, output
    assert not any(marker in output for marker in ("TRAP", "Oberon trap:", "invalid instruction")), output


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("target", choices=("host", "cortexm", "risc5"))
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as tmp:
        work = Path(tmp)
        with socket.socket() as reservation:
            reservation.bind(("127.0.0.1", 0))
            port = reservation.getsockname()[1]
            receiver = build(args.target, work, False, port)
            sender = build(args.target, work, True, port)
        log = work / "receiver.log"
        with log.open("w") as stream:
            with subprocess.Popen(receiver, cwd=work / "receiver", stdin=subprocess.DEVNULL,
                                  stdout=stream, stderr=subprocess.STDOUT) as process:
                try:
                    check_receiver(port, process, log)
                    output = subprocess.run(sender, cwd=work / "sender", stdin=subprocess.DEVNULL,
                                            timeout=35, text=True, stdout=subprocess.PIPE,
                                            stderr=subprocess.STDOUT)
                    assert output.returncode == 0, output.stdout
                    check_output(output.stdout)
                    assert process.wait(timeout=12) == 0, log.read_text()
                    check_output(log.read_text())
                except (AssertionError, OSError, subprocess.TimeoutExpired) as error:
                    if process.poll() is None:
                        process.kill()
                    process.wait()
                    raise AssertionError(f"{error}\nReceiver output:\n{log.read_text()}") from error
    print(f"TCPChannel rendezvous PASS ({args.target})")


if __name__ == "__main__":
    main()
