"""Drive XmlRpcClient with Python XML-RPC over a loopback socket."""
import argparse
import os
from pathlib import Path
import socket
from subprocess import DEVNULL, PIPE, STDOUT, Popen
import tempfile
from xmlrpc.client import dumps, Fault, loads

from interop import HERE, ROOT, run


def response(body, version="1.0"):
    return (f"HTTP/{version} 200 OK\r\ncOnTeNt-LeNgTh:\t{len(body)} \r\n"
            "Content-Type: text/xml\r\n\r\n").encode() + body


def read_request(sock, port):
    with sock.makefile("rb") as stream:
        request = stream.readline().rstrip(b"\r\n")
        headers = {}
        while (line := stream.readline()) != b"\r\n":
            assert line, "Incomplete HTTP request"
            name, value = line.split(b":", 1)
            headers[name.lower()] = value.strip()
        assert headers[b"host"] == f"127.0.0.1:{port}".encode(), headers
        assert headers[b"content-type"] == b"text/xml", headers
        body = stream.read(int(headers[b"content-length"]))
        assert len(body) == int(headers[b"content-length"]), body
    return request, loads(body)


def build(target, work, source):
    if target == "risc5":
        red = work / "orp.red"
        red.write_text(f"*.Mod = .; {ROOT / 'Lib/RISC5'}; {ROOT / 'Lib'}\n*.rsc, *.smb, *.pos = .\n")
        os.environ["ORPRED"] = str(red)
        orp, orl, sim = (os.environ.get(name, default)
                         for name, default in (("ORP", "ORP"), ("ORL", "ORL"), ("ORTOOL0", "ORTool0")))
        run(work, orp, "Compile", *(name + ".Mod/as" for name in (
            "Main", "Machine", "UART", "Out", "MainDebug", "Timers", "WatchDog", "Coroutines",
            "FilePrefix", "COberon", "TCPUART", "TCPNet", "UTF8", "DateTime", "Base64Alphabet",
            "XmlRpc", "XmlRpcClient", source.stem,
        )))
        run(work, orl, "Link", source.stem + "/i")
        return [sim, "Execute", source.stem + ".bin/aim"]
    out = work / "build"
    run(work, ROOT / target / "build.sh", source, out)
    if target == "cortexm":
        return [ROOT / target / "run.sh", out / (source.stem + ".bin")]
    return [out / (source.stem + ".exe" if (out / (source.stem + ".exe")).exists() else source.stem)]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("target", choices=("risc5", "host", "cortexm"))
    target = parser.parse_args().target
    tree = (b"\xef\xbb\xbf<?xml version='1.0'?><!-- note --><methodResponse><params><param>"
            b"<value><struct><member><name>a&amp;b</name><value><array><data>"
            b"<value><int>-2147483648</int></value><value><boolean>1</boolean></value>"
            b"<value> &#x1F642;&lt;<![CDATA[&raw]]> </value>"
            b"<value><base64> A P8= </base64></value></data></array></value></member>"
            b"</struct></value></param></params></methodResponse>")
    invalid_fault = b"<methodResponse><fault><value>bad fault</value></fault></methodResponse>"
    nested = "ok"
    for _ in range(7):
        nested = [nested]
    cases = [
        (b"/RPC2", "demo.echo", ("árvíz <&>\r",), response(tree.ljust(2048), "1.1")),
        (b"/rpc2", "demo.fault", (-2147483648,), response(dumps(Fault(-2147483648, "failure <&>")).encode())),
        (b"/rpc2", "demo.httpError", (), b"HTTP/1.0 404 Not Found\r\nContent-Length: 0\r\n\r\n"),
        (b"/rpc2", "demo.badHTTP", (), b"HTTP/1.1 200 OK\r\nContent-Length: 0\r\nContent-Length: 0\r\n\r\n"),
        (b"/rpc2", "demo.tooLarge", (), b"HTTP/1.0 200 OK\r\nContent-Length: 2049\r\n\r\n"),
        (b"/rpc2", "demo.badXML", (), response(b"<!DOCTYPE methodResponse><methodResponse/>")),
        (b"/rpc2", "demo.badFault", (), response(invalid_fault)),
        (b"/rpc2", "demo.short", (), b"HTTP/1.0 200 OK\r\nContent-Length: 100\r\n\r\nshort"),
        (b"/rpc2", "demo.chunked", (),
         b"HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n0\r\n\r\n"),
        (b"/rpc2", "demo.after", (), response(dumps((nested,), methodresponse=True).encode())),
    ]
    with tempfile.TemporaryDirectory(prefix="pocc-xmlrpc-client-") as tmp, socket.socket() as listener:
        work = Path(tmp)
        listener.bind(("127.0.0.1", 0))
        listener.listen()
        listener.settimeout(15)
        port = listener.getsockname()[1]
        source = work / "XmlRpcClientTest.Mod"
        source.write_text((HERE / source.name).read_text().replace("49160", str(port)))
        command = build(target, work, source)
        with Popen(command, cwd=work, stdin=DEVNULL, stdout=PIPE, stderr=STDOUT) as guest:
            try:
                for path, method, params, reply in cases:
                    sock, _ = listener.accept()
                    with sock:
                        sock.settimeout(10)
                        assert read_request(sock, port) == (b"POST " + path + b" HTTP/1.0", (params, method))
                        # Cross both HTTP line boundaries and the client's receive-buffer boundary.
                        chunk_size = 37 if method == "demo.echo" else len(reply)
                        for pos in range(0, len(reply), chunk_size):
                            sock.sendall(reply[pos:pos+chunk_size])
                        if method == "demo.short":
                            sock.shutdown(socket.SHUT_WR)
                        assert sock.recv(1) == b""
                log = guest.communicate(timeout=10)[0]
                assert guest.returncode == 0 and b"XmlRpcClientTest PASS" in log and b"TRAP" not in log, log
            except BaseException:
                if guest.poll() is None:
                    guest.kill()
                print(guest.communicate()[0].decode(errors="replace"))
                raise
    print(f"XmlRpcClientTest PASS ({target}, {len(cases)} calls)")


if __name__ == "__main__":
    main()
