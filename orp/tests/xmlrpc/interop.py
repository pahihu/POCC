"""Send XML-RPC requests to dynamically loaded RISC5 commands in ORTool0."""
import http.client
import os
from pathlib import Path
import shutil
import socket
import subprocess
import sys
import tempfile
import xmlrpc.client as xml

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]


def run(work, *args):
    result = subprocess.run(args, cwd=work, stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT, text=True, timeout=60)
    if result.returncode or any(word in result.stdout for word in ("FAILED", "Link error")):
        raise RuntimeError(result.stdout)
    return result.stdout


def call(method, *params):
    return xml.dumps(params, methodname=method, encoding="utf-8").encode()


def raw(value):
    return (b"<methodCall><methodName>examples.Echo</methodName><params><param>" +
            value + b"</param></params></methodCall>")


def cases():
    # (HTTP method, target, request body, headers or None for standard, expected)
    yield "POST", "/rpc2", call("RpcHidden.Echo"), None, -32601
    yield "POST", "/rpc2", call("examples.Winner"), None, (1,)
    yield "POST", "/rpc2", call("examples.Echo", "árvíz <&>"), None, ("árvíz <&>",)
    yield "POST", "/rpc2", raw(b"<value> &#x1F642;&lt;<![CDATA[&raw]]><!--note--> </value>"), None, (" 🙂<&raw ",)
    yield "POST", "/rpc2", raw(b"<value><string/></value>"), None, ("",)
    yield "POST", "/rpc2", call(
        "examples.Inspect", {"a&b": [-2147483648, True, "x<y"]}, 1.25,
        xml.DateTime("20240229T01:02:03"), xml.Binary(b"\x00\xff"), []
    ), None, ([True, b"\x00\xff"],)
    yield "POST", "/rpc2", call("examples.Silent"), None, -32603
    yield "POST", "/rpc2", call("examples.Fail"), None, -2147483648
    yield "POST", "/rpc2", call("examples.DoesNotExist"), None, -32601
    yield "POST", "/rpc2", call("EXAMPLES.Echo"), None, -32601
    yield "POST", "/rpc2", call("examples.Echo.Extra"), None, -32700
    yield "POST", "/rpc2", call("examples.Echo"), None, -32602
    for malformed in (
        b"<value><int>2147483648</int></value>",
        b"<value><boolean>2</boolean></value>",
        b"<value><double>1e+</double></value>",
        b"<value><dateTime.iso8601>20230229T01:02:03</dateTime.iso8601></value>",
        b"<value><base64>YR==</base64></value>",
        b"<value>bad&unknown;</value>",
        b"<value>bad\0text</value>",
        b"<value>\xff</value>",
        b"<value>bad&#0;</value>",
        b"<value><array><data>" * 9 + b"</data></array></value>" * 9,
    ):
        yield "POST", "/rpc2", raw(malformed), None, -32700
    padded = call("examples.Echo", "body limit")
    yield "POST", "/rpc2", padded.ljust(2048), None, ("body limit",)
    yield "POST", "/rpc2", call("examples.Echo", *range(17)), None, -32700
    yield "POST", "/rpc2", call("examples.Echo", list(range(48))), None, -32700
    yield "POST", "/rpc2", b"<!DOCTYPE methodCall>" + call("examples.Echo"), None, -32700
    yield "POST", "/rpc2", b"", b"Content-Type: text/xml\r\n", 411
    yield "POST", "/rpc2", b"", b"Content-Type: text/xml\r\nContent-Length: 2049\r\n", 413
    yield "POST", "/rpc2", b"", b"Content-Type: text/plain\r\nContent-Length: 0\r\n", 415
    yield "POST", "/rpc2", b"", b"Content-Type: text/xml\r\nContent-Length: 0\r\nContent-Length: 0\r\n", 400
    yield "POST", "/rpc2", b"", b"Content-Type: text/xml\r\nTransfer-Encoding: chunked\r\n", 400
    yield "GET", "/rpc2", b"", b"", 404
    yield "POST", "/rpc20", b"", b"Content-Length: 0\r\n", 404
    yield "GET", "/RpcEcho/Echo", b"", b"", 404
    yield "POST", "/health", b"body", b"Content-Length: 4\r\n", b"ready"
    yield "POST", "/rpc2", call("alias.Echo", "after faults"), None, ("after faults",)
    yield "POST", "/rpc2", call("linked.Linked"), None, ("linked",)


def exchange(sock, case):
    method, path, body, headers, expected = case
    if headers is None:
        headers = f"Content-Type: text/xml\r\nContent-Length: {len(body)}\r\n".encode()
    sock.sendall(f"{method} {path} HTTP/1.1\r\nHost: localhost\r\nUser-Agent: POCC test\r\n".encode()
                 + headers + b"\r\n" + body)
    response = http.client.HTTPResponse(sock)
    response.begin()
    payload = response.read()
    assert len(payload) == int(response.getheader("Content-Length")), (case, payload)
    assert sock.recv(1) == b"", case
    if isinstance(expected, int) and expected >= 100:
        assert response.status == expected and not payload, (case, response.status, payload)
    else:
        assert response.status == 200, (case, response.status, payload)
        if isinstance(expected, bytes):
            assert payload == expected, (case, payload)
            return
        assert response.getheader("Content-Type") == "text/xml; charset=UTF-8"
        try:
            result, method_name = xml.loads(payload, use_builtin_types=True)
        except xml.Fault as error:
            assert error.faultCode == expected, (case, error)
            if expected == -2147483648:
                assert error.faultString == "failure <&>", error
        else:
            assert method_name is None and result == expected, (case, payload)


def main():
    requests = list(cases())
    orp, orl, sim = (os.environ.get(name, default)
                     for name, default in (("ORP", "ORP"), ("ORL", "ORL"), ("ORTOOL0", "ORTool0")))
    with tempfile.TemporaryDirectory(prefix="pocc-xmlrpc-") as tmp, socket.socket() as listener:
        work = Path(tmp)
        for path in (*ROOT.glob("*.smb"), *ROOT.glob("*.rsc"), *HERE.glob("*.Mod")):
            shutil.copy(path, work)
        shutil.copy(ROOT / "Lib/HTTPPost.Mod", work)
        run(work, orp, "Compile", "HTTPPost.Mod/as", "RpcFirst.Mod/as",
            "RpcEcho.Mod/as", "RpcHidden.Mod/as", "XmlRpcInterop.Mod/as")
        run(work, orl, "Link", "XmlRpcInterop/i")
        flat = (sys.executable, str(ROOT / "flatsystem.py"))
        run(work, *flat, "mkfs", "--sectors", "96")
        for name in ("RpcFirst", "RpcEcho", "RpcHidden"):
            run(work, *flat, "put", f"{name}.rsc")
        listener.bind(("127.0.0.1", 0))
        listener.listen()
        listener.settimeout(20)
        switches = str(len(requests) * 65536 + listener.getsockname()[1])
        with subprocess.Popen([sim, "Execute", "XmlRpcInterop.bin/ailmsw", switches], cwd=work,
                              stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                              stderr=subprocess.STDOUT) as guest:
            try:
                for case in requests:
                    sock, _ = listener.accept()
                    with sock:
                        sock.settimeout(10)
                        exchange(sock, case)
                output = guest.communicate(timeout=10)[0]
                assert b"XmlRpcInterop PASS" in output and b"TRAP" not in output, output
            except BaseException:
                if guest.poll() is None:
                    guest.kill()
                sys.stderr.buffer.write(guest.communicate()[0])
                raise
    print(f"XmlRpcInterop PASS ({len(requests)} requests)")


if __name__ == "__main__":
    main()
