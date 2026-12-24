#!/usr/bin/env python3
"""Run the Cortex-M0 port with disposable images and loopback network peers."""
from pathlib import Path
import importlib.util
import re
import socket
import subprocess
import sys
import tempfile
import time

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
BUILD = ROOT / "cortexm/build.sh"
RUN = ROOT / "cortexm/run.sh"
FLAT = [sys.executable, str(ROOT / "flatsystem.py")]
spec = importlib.util.spec_from_file_location("collatz", ROOT / "orp/tests/test_collatz.py")
collatz = importlib.util.module_from_spec(spec)
spec.loader.exec_module(collatz)


def build(work, name, source=None):
    target = work / name
    result = subprocess.run([BUILD, source or name, target], stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT, text=True)
    assert result.returncode == 0, result.stdout
    return target / f"{name}.bin"


def run(bin_path, *args):
    return [RUN, bin_path, *args]


def check(output, marker):
    assert marker in output and not re.search(r"TRAP|invalid instruction|cannot branch", output), output


def run_once(bin_path, marker, *args):
    output = subprocess.check_output(run(bin_path, *args), stdin=subprocess.DEVNULL,
                                     stderr=subprocess.STDOUT, text=True, timeout=100)
    check(output, marker)
    print(marker)
    return output


def shell(work):
    console = build(work, "ShellConsole")
    command = run(console)
    with subprocess.Popen(command, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT) as proc:
        try:
            output, _ = proc.communicate(b"ShowModules\rShowCommands Shell\r", timeout=2)
        except subprocess.TimeoutExpired:
            proc.kill()
            output, _ = proc.communicate()
    check(output.decode(errors="replace"), "ShellConsole")
    assert b"\r\nShellConsole\r\n> ShowCommands Shell" in output, output
    assert b"\r\nShowModules\r\nShowCommands\r\nLoad\r\nRun" in output, output
    print("ShellConsole module and command discovery PASS")


def network_source(work, name, port, alternate):
    fixture = work / f"{name}.Mod"
    data = (HERE / fixture.name).read_text()
    fixture.write_text(re.sub(r"4916[01]", lambda m: str(port if m[0] == "49160" else alternate), data))
    return fixture


def tcp_exchange(connection):
    message = b"hello\0"
    with connection:
        connection.settimeout(10)
        connection.sendall(message)
        with connection.makefile("rb") as response:
            assert response.read(len(message)) == message


def tcp(work):
    with socket.socket() as server, socket.socket() as reservation:
        server.bind(("127.0.0.1", 0))
        server.listen()
        server.settimeout(10)
        reservation.bind(("127.0.0.1", 0))
        port = reservation.getsockname()[1]
        source = network_source(work, "CortexTcpTest", server.getsockname()[1], port)
        binary = build(work, source.stem, source)
        reservation.close()
        with subprocess.Popen(run(binary), stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                              stderr=subprocess.STDOUT, text=True) as proc:
            try:
                tcp_exchange(server.accept()[0])
                deadline = time.monotonic() + 8
                while True:
                    try:
                        connection = socket.create_connection(("127.0.0.1", port), timeout=1)
                        break
                    except ConnectionRefusedError:
                        if proc.poll() is not None:
                            raise AssertionError(proc.communicate()[0])
                        if time.monotonic() >= deadline:
                            raise
                        time.sleep(0.02)
                tcp_exchange(connection)
                check(proc.communicate(timeout=12)[0], "CortexTcpTest PASS")
            finally:
                if proc.poll() is None:
                    proc.kill()
    print("ESP-AT TCP client and listener PASS")


def udp(work):
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as server:
        server.bind(("127.0.0.1", 0))
        server.settimeout(10)
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as reservation:
            reservation.bind(("127.0.0.1", 0))
            port = reservation.getsockname()[1]
        source = network_source(work, "CortexUdpTest", server.getsockname()[1], port)
        binary = build(work, source.stem, source)
        with subprocess.Popen(run(binary), stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                              stderr=subprocess.STDOUT, text=True) as proc:
            try:
                data, sender = server.recvfrom(32)
                assert data == b"\x11\x00\xff\x2a" and sender == ("127.0.0.1", port), (data, sender)
                server.sendto(data[::-1], sender)
                check(proc.communicate(timeout=12)[0], "CortexUdpTest PASS")
            finally:
                if proc.poll() is None:
                    proc.kill()
    print("ESP-AT UDP datagrams PASS")


def main():
    with tempfile.TemporaryDirectory() as directory:
        work = Path(directory)
        output = run_once(build(work, "ComsTime"), "Channel comm + Context Switch")
        assert output.startswith("Communication Time benchmark\nNofTasks="), output
        math = HERE / "MathConstants.Mod"
        run_once(build(work, math.stem, math), "MathConstants PASS")
        shell(work)
        disk = work / "flat.img"
        subprocess.run([*FLAT, "-i", disk, "mkfs", "--sectors", "96"], check=True)
        run_once(build(work, "CollatzBench"), "CollatzBench PASS", "-h", disk)
        dbf = work / "collatz.dbf"
        subprocess.run([*FLAT, "-i", disk, "get", "collatz.DBF", dbf], check=True)
        assert collatz.read_rows(dbf.read_bytes()) == collatz.expected_rows(100)
        print("Persisted Collatz DBF rows PASS")
        tcp(work)
        udp(work)


if __name__ == "__main__":
    main()
