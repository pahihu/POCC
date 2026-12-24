"""Exercise ORP-produced RSC files from a disposable Flat SD image."""
import os
import selectors
from pathlib import Path
import shutil
import struct
import subprocess
import sys
import tempfile
import time

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent.parent
ORP = os.environ.get("ORP", "ORP")
ORL = os.environ.get("ORL", "ORL")
SIM = os.environ.get("ORTOOL0", "ORTool0")


def run(args, work):
    result = subprocess.run(args, cwd=work, text=True, stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT, timeout=60)
    output = result.stdout
    if result.returncode or any(word in output for word in (
            "FAILED", "Link error", "TRAP", "read undefined", "fetch undefined")):
        raise RuntimeError(f"{args}\n{output}")
    return output


def header(name, size=128, imports=b""):
    return name.encode() + b"\0" + struct.pack("<iBi", 0, 1, size) + imports + b"\0"


def console(work):
    shutil.copy(ROOT / "DynamicConsole.bin", work)
    output = bytearray()
    script = iter((b"Load ShellProbe\r", b"ShellProbe.Ping\r", b"Storage.Collect\r"))
    prompt_count = 0
    with subprocess.Popen([SIM, "Execute", "DynamicConsole.bin/isu"], cwd=work,
                          stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                          stderr=subprocess.STDOUT) as process, selectors.DefaultSelector() as selector:
        selector.register(process.stdout, selectors.EVENT_READ)
        deadline = time.monotonic() + 45
        try:
            while time.monotonic() < deadline:
                for key, _ in selector.select(timeout=0.2):
                    block = os.read(key.fileobj.fileno(), 65536)
                    if not block:
                        raise RuntimeError(output.decode(errors="replace"))
                    output.extend(block)
                    prompts = output.count(b"> ")
                    if prompts > prompt_count:
                        prompt_count = prompts
                        command = next(script, None)
                        if command is None:
                            assert b"ShellProbe initialized" in output, output
                            assert b"ShellProbe command PASS" in output, output
                            assert b"TRAP" not in output, output
                            print("DynamicConsole load, command and collection PASS")
                            return
                        process.stdin.write(command)
                        process.stdin.flush()
            raise RuntimeError(output.decode(errors="replace"))
        finally:
            process.kill()


with tempfile.TemporaryDirectory(prefix="comstime-dynamic-") as tmp:
    work = Path(tmp)
    for suffix in ("*.smb", "*.rsc"):
        for path in ROOT.glob(suffix):
            shutil.copy(path, work)
    for path in (*HERE.glob("*.Mod"), ROOT / "orp" / "tests" / "FilesWrapperTest.Mod"):
        shutil.copy(path, work)
    names = ("DynamicHost", "DynamicDep", "DynamicApp", "ModuleLoadTest",
             "HeapGCTest", "FilesWrapperTest", "ShellProbe")
    print(run([ORP, "Compile", *(f"{name}.Mod/as" for name in names)], work))
    for name in names[3:6]:
        run([ORL, "Link", f"{name}/i"], work)
        assert (work / f"{name}.bin").stat().st_size > 0
    (work / "BadImport.rsc").write_bytes(
        header("BadImport", imports=b"DynamicDep\0" + struct.pack("<i", 0)))
    (work / "Cycle.rsc").write_bytes(
        header("Cycle", imports=b"Cycle\0" + struct.pack("<i", 0)))
    (work / "Broken.rsc").write_bytes(header("Broken"))
    (work / "TooBig.rsc").write_bytes(header("TooBig", 0x1000000))

    flat = [sys.executable, str(ROOT / "flatsystem.py")]
    run([*flat, "mkfs", "--sectors", "128"], work)
    for name in (*names[1:3], "BadImport", "Cycle", "Broken", "TooBig", "ShellProbe"):
        run([*flat, "put", f"{name}.rsc"], work)

    for name, flags, switches in (
            ("ModuleLoadTest", "su", []),
            ("ModuleLoadTest", "slcu", []),
            ("ModuleLoadTest", "sn", []),
            ("ModuleLoadTest", "snuw", ["1"]),
            ("HeapGCTest", "iu", []),
            ("HeapGCTest", "inuw", ["1"])):
        output = run([SIM, "Execute", f"{name}.bin/{flags}", *switches], work)
        if f"{name} PASS" not in output:
            raise RuntimeError(f"{name}/{flags}\n{output}")
        print(f"{name}/{flags} PASS")

    shutil.copy(ROOT / "prom.mem", work)
    run([*flat, "boot", "ModuleLoadTest.bin"], work)
    for flags in ("suw", "slcuw"):
        output = run([SIM, "Execute", f"prom.mem/{flags}", "1"], work)
        if "ModuleLoadTest PASS" not in output:
            raise RuntimeError(f"prom.mem/{flags}\n{output}")
        print(f"PROM/{flags} dynamic load PASS")

    console(work)

    # The wrapper regression formats its volume, so run it after the RSC tests.
    output = run([SIM, "Execute", "FilesWrapperTest.bin/slu"], work)
    if "FilesWrapperTest PASS" not in output:
        raise RuntimeError(output)
    print("FilesWrapperTest/slu PASS")
