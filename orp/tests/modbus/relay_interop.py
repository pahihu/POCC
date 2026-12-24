#!/usr/bin/env python3
"""Run a three-master tree over real TCP links and exercise an indexed UART link."""
from contextlib import ExitStack, contextmanager
from pathlib import Path
import shutil
import socket
import subprocess
import tempfile
import time

from interop import PACKAGE, build, frame, tool
from master_interop import connect, serial_input, serial_output, use_tcp_slave


def ports(count):
    with ExitStack() as context:
        sockets = [context.enter_context(socket.socket()) for _ in range(count)]
        for sock in sockets:
            sock.bind(("127.0.0.1", 0))
        return [sock.getsockname()[1] for sock in sockets]


@contextmanager
def node(root, identifier, port, child=None, uart_child=0, target_port=None):
    work = Path(tempfile.mkdtemp(dir=root))
    for pattern in ("*.smb", "*.rsc"):
        for source in PACKAGE.glob(pattern):
            shutil.copyfile(source, work / source.name)
    source = (PACKAGE / "ModbusRelayDevice.Mod").read_text()
    source = source.replace("MasterID = 1;", f"MasterID = {identifier};")
    source = source.replace("ControlPort = 1502", f"ControlPort = {port}")
    source = source.replace("UARTChild = 0", f"UARTChild = {uart_child}")
    source = source.replace("PingInterval = 5000; PingTimeout = 1500",
                            "PingInterval = 250; PingTimeout = 750")
    settings = []
    if child:
        name, remote = child
        settings.append(f'    ok := ok & ModbusRelay.AddTCP({name}, "127.0.0.1", {remote})')
    if target_port:
        settings.append(f'    ok := ok & ModbusRelay.AddTarget(5, M.TCP, "127.0.0.1", {target_port}, 9)')
    source = source.replace("    RETURN ok\n  END Configure",
                            "\n".join(settings + ["    RETURN ok", "  END Configure"]))
    (work / "ModbusRelayDevice.Mod").write_text(source)
    build(work, "ORP", "Compile", "ModbusRelayDevice.Mod/as")
    build(work, "ORL", "Link", "ModbusRelayDevice/i")
    proc = subprocess.Popen([tool("ORTOOL0", "ORTool0"), "Execute", "ModbusRelayDevice.bin/ia"],
                            cwd=work, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT, bufsize=0)
    try:
        serial_output(proc, len(b" 00.00.00 00:00:00\n"))
        banner = b"load ModbusRelayDevice.bin\n"
        assert serial_output(proc, len(banner)) == banner
        yield proc
    finally:
        if proc.poll() is None:
            proc.terminate()
        proc.wait(timeout=5)
        proc.stdin.close()
        proc.stdout.close()


def query(sock, stream, command):
    sock.sendall(command + b"\n")
    return stream.readline()


def wait_tree(sock, stream, expected):
    deadline = time.monotonic() + 8
    while time.monotonic() < deadline:
        result = query(sock, stream, b"TREE 1")
        if result == expected:
            return
        time.sleep(0.08)
    raise AssertionError((expected, result))


def modbus_exchange(top, stream, slave, reply):
    top.sendall(b"RELAY 1.2.3.4 0300000001\n")
    wire = frame("RTU", bytes.fromhex("04 0300000001"))
    assert serial_output(slave, len(wire)) == wire
    serial_input(slave, frame("RTU", bytes([4]) + bytes.fromhex(reply)))
    assert stream.readline() == b"OK " + reply.encode() + b"\r\n"


def test_tree(root):
    root_port, middle_port, leaf_port = ports(3)
    with node(root, 1, root_port, (2, middle_port)), connect(root_port) as top, top.makefile("rb") as stream:
        wait_tree(top, stream, b"OK 1 1.2!\r\n")
        with node(root, 2, middle_port, (3, leaf_port)):
            with socket.socket() as target:
                target.bind(("127.0.0.1", 0))
                target.listen(1)
                target.settimeout(8)
                with node(root, 3, leaf_port, target_port=target.getsockname()[1]) as leaf:
                    wait_tree(top, stream, b"OK 1 1.2 1.2.3 1.2.3.5@\r\n")
                    assert query(top, stream, b"PING") == b"PONG 1\r\n"
                    assert query(top, stream, b"TREE 1.2") == b"OK 1.2 1.2.3 1.2.3.5@\r\n"
                    assert query(top, stream, b"TREE 1.2.3") == b"OK 1.2.3 1.2.3.5@\r\n"
                    assert query(top, stream, b"RELAY 1.9.4 03") == b"ERR 7\r\n"
                    assert query(top, stream, b"RELAY 2.4 03") == b"ERR 7\r\n"
                    assert query(top, stream, b"RELAY 1..3.4 03") == b"ERR 1\r\n"
                    modbus_exchange(top, stream, leaf, "03021234")
                    modbus_exchange(top, stream, leaf, "8302")
                    top.sendall(b"RELAY 1.2.3.5 0400000001\n")
                    use_tcp_slave(target, bytes.fromhex("0400000001"), bytes.fromhex("04021234"), 9)
                    assert stream.readline() == b"OK 04021234\r\n"

            wait_tree(top, stream, b"OK 1 1.2 1.2.3!\r\n")
            with node(root, 3, leaf_port) as leaf:
                wait_tree(top, stream, b"OK 1 1.2 1.2.3\r\n")
                modbus_exchange(top, stream, leaf, "0302ABCD")


def read_uart_line(proc):
    line = b""
    while not line.endswith(b"\n"):
        line += serial_output(proc, 1)
    return line


def test_uart_link(root):
    port, = ports(1)
    with node(root, 1, port, uart_child=4) as proc:
        # The monitor must start before there is an upstream TCP controller.
        assert read_uart_line(proc) == b"PING\r\n"
        serial_input(proc, b"PONG 9\r\n")
        assert read_uart_line(proc) == b"PING\r\n"
        serial_input(proc, b"PONG 4\r\n")
        with connect(port) as top, top.makefile("rb") as stream:
            top.sendall(b"RELAY 1.4.7 0300000001\n")
            line = read_uart_line(proc)
            while line == b"PING\r\n":
                serial_input(proc, b"PONG 4\r\n")
                line = read_uart_line(proc)
            assert line == b"RELAY 4.7 0300000001\r\n"
            serial_input(proc, b"OK 0302002A\r\n")
            assert stream.readline() == b"OK 0302002A\r\n"


def main():
    with tempfile.TemporaryDirectory() as root:
        test_tree(root)
        test_uart_link(root)
    print("Modbus relay TCP tree, downstream restart and uart0 link PASS")


if __name__ == "__main__":
    main()
