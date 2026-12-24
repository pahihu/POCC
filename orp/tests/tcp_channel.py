"""Exercise the TCPChannel and UDPChannel endpoints on loopback."""
import argparse
import os
from pathlib import Path
import shutil
import socket
import subprocess
import tempfile
import time

ROOT = Path(__file__).resolve().parents[2]
PORT = 1978
SOURCE = Path(__file__).with_name("TCPChannelTest.Mod")


def build(target, directory, sender, protocol):
    work = directory / ("sender" if sender else "receiver")
    work.mkdir()
    text = SOURCE.read_text().replace("TCP", protocol)
    if sender:
        text = text.replace("Sender = FALSE", "Sender = TRUE")
    name = f"{protocol}ChannelTest"
    module = work / f"{name}.Mod"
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


def check_receiver(process, log, protocol):
    deadline = time.monotonic() + 12
    while process.poll() is None and time.monotonic() < deadline:
        if f"{protocol}Channel ready" in log.read_text():
            if protocol == "UDP":
                with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as peer:
                    peer.sendto(b"UC\x63\x01\x00\x08\x00", ("127.0.0.1", PORT))
                return
            try:
                peer = socket.create_connection(("127.0.0.1", PORT), timeout=1)
            except ConnectionRefusedError:
                pass
            else:
                with peer:
                    peer.settimeout(5)
                    # An invalid header must not reach a consumer.
                    peer.sendall(b"TC\x63\x01\x00\x08\x00")
                    assert peer.recv(1) == b""
                return
        time.sleep(0.02)
    raise AssertionError(f"{protocol}Channel listener did not start")


def check_output(output, protocol):
    assert f"{protocol}ChannelTest PASS" in output, output
    assert not any(marker in output for marker in ("TRAP", "Oberon trap:", "invalid instruction")), output


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("target", choices=("host", "cortexm", "risc5"))
    parser.add_argument("--udp", action="store_true")
    args = parser.parse_args()
    protocol = "UDP" if args.udp else "TCP"
    with tempfile.TemporaryDirectory() as tmp:
        work = Path(tmp)
        receiver = build(args.target, work, False, protocol)
        sender = build(args.target, work, True, protocol)
        log = work / "receiver.log"
        with log.open("w") as stream:
            with subprocess.Popen(receiver, cwd=work / "receiver", stdin=subprocess.DEVNULL,
                                  stdout=stream, stderr=subprocess.STDOUT) as process:
                try:
                    check_receiver(process, log, protocol)
                    output = subprocess.run(sender, cwd=work / "sender", stdin=subprocess.DEVNULL,
                                            timeout=35, text=True, stdout=subprocess.PIPE,
                                            stderr=subprocess.STDOUT)
                    assert output.returncode == 0, output.stdout
                    check_output(output.stdout, protocol)
                    assert process.wait(timeout=12) == 0, log.read_text()
                    check_output(log.read_text(), protocol)
                except (AssertionError, OSError, subprocess.TimeoutExpired) as error:
                    if process.poll() is None:
                        process.kill()
                    process.wait()
                    raise AssertionError(f"{error}\nReceiver output:\n{log.read_text()}") from error
    print(f"{protocol}Channel rendezvous PASS ({args.target})")


if __name__ == "__main__":
    main()
