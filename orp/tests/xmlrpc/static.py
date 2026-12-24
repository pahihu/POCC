"""Exercise the linked command catalog and shared XML-RPC cache under ORPC."""
import argparse
from pathlib import Path
import shutil
import socket
import subprocess
import tempfile

from interop import HERE, ROOT, call, exchange


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("target", choices=("host", "cortexm"))
    target = parser.parse_args().target
    cases = [
        ("POST", "/rpc2", call(method), None, result)
        for method, result in (
            ("first.Unknown", -32601),
            ("alias.Winner", (1,)),
            ("first.Winner", (1,)),
            ("missing.Winner", -32601),
        )
    ]
    with tempfile.TemporaryDirectory(prefix="pocc-xmlrpc-static-") as tmp, socket.socket() as listener:
        work = Path(tmp)
        listener.bind(("127.0.0.1", 0))
        listener.listen()
        listener.settimeout(20)
        source = work / "XmlRpcStatic.Mod"
        source.write_text((HERE / source.name).read_text().replace("49160", str(listener.getsockname()[1])))
        shutil.copy(HERE / "RpcFirst.Mod", work)
        output = work / "build"
        build = subprocess.run([ROOT / target / "build.sh", source, output], stdout=subprocess.PIPE,
                               stderr=subprocess.STDOUT, text=True, timeout=60)
        assert build.returncode == 0, build.stdout
        if target == "cortexm":
            command = [ROOT / "cortexm/run.sh", output / "XmlRpcStatic.bin"]
        else:
            command = [output / ("XmlRpcStatic.exe" if (output / "XmlRpcStatic.exe").exists()
                                 else "XmlRpcStatic")]
        with subprocess.Popen(command, cwd=work, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                              stderr=subprocess.STDOUT, text=True) as guest:
            try:
                for case in cases:
                    sock, _ = listener.accept()
                    with sock:
                        sock.settimeout(10)
                        exchange(sock, case)
                log = guest.communicate(timeout=10)[0]
                assert guest.returncode == 0 and "XmlRpcStatic PASS" in log, log
            except BaseException:
                if guest.poll() is None:
                    guest.kill()
                print(guest.communicate()[0])
                raise
    print(f"XmlRpcStatic PASS ({target})")


if __name__ == "__main__":
    main()
