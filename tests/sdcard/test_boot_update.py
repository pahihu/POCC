"""Exercise the paired SD updater through the actual PROM and ESP-AT simulator."""
import os
from pathlib import Path
import secrets
import shutil
import socket
import subprocess
import sys
import tempfile
import time

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
import flatsystem
import sd_update

HOST = "127.0.0.1"


def run_tool(work, name, *args):
    result = subprocess.run(
        [os.environ.get(name.upper(), name), *args],
        cwd=work, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, check=True,
    )
    if any(marker in result.stdout.lower() for marker in ("failed", "link error", "not found")):
        raise RuntimeError(result.stdout)


def build(work, module, source):
    (work / f"{module}.Mod").write_text(source)
    run_tool(work, "ORP", "Compile", f"{module}.Mod/as")
    run_tool(work, "ORL", "Link", f"{module}/i")
    return sd_update.read_binary(work / f"{module}.bin")


def eventually(test, timeout=120):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        try:
            result = test()
            if result:
                return result
        except (ConnectionError, TimeoutError, ValueError):
            pass
        time.sleep(0.2)
    raise TimeoutError("device did not reach expected state")


def check_dynamic_application(work, manager, fallback, key):
    boot = build(work, "BootManager", manager.replace('"Application.bin"', '"DynamicBoot.rsc"'))
    (work / "DynamicDep.Mod").write_text('''MODULE DynamicDep;
  VAR value*: INTEGER;
BEGIN value := 42
END DynamicDep.
''')
    (work / "DynamicBoot.Mod").write_text('''MODULE DynamicBoot;
  IMPORT DynamicDep, O := COberon, UART, Main;
  TYPE Item = POINTER TO RECORD value: INTEGER END;
  VAR item: Item; desc: O.TaskDesc; stack: ARRAY 512 OF BYTE;

  PROCEDURE Run;
  BEGIN
    ASSERT(Main.memoryBusy = 0);
    ASSERT(item.value = 42);
    UART.PutCh("T"); UART.PutCh(0AX);
    O.Suspend(0)
  END Run;

BEGIN
  NEW(item); ASSERT(item # NIL);
  item.value := DynamicDep.value;
  UART.PutCh("R"); UART.PutCh(0AX);
  O.InstallLo(O.NewTask(desc, Run, 0, 0), stack)
END DynamicBoot.
''')
    run_tool(work, "ORP", "Compile", "DynamicDep.Mod/as", "DynamicBoot.Mod/as")

    image = work / "risk.img"
    flatsystem.format_image(image, 1024, None, True)
    sd_update.provision(image, work / "BootSelector.bin", boot, fallback, key, "DynamicBoot.rsc")
    for name in ("DynamicDep.rsc", "DynamicBoot.rsc"):
        subprocess.run([sys.executable, str(ROOT / "flatsystem.py"), "put", name],
                       cwd=work, check=True)

    log = work / "dynamic-console"
    with log.open("wb") as output:
        simulator = subprocess.Popen(
            [os.environ.get("ORTOOL0", "ORTool0"), "Execute", "prom.mem/iams"],
            cwd=work, stdin=subprocess.PIPE, stdout=output, stderr=subprocess.STDOUT,
        )
        try:
            def started():
                trace = log.read_bytes()
                assert simulator.poll() is None and b"TRAP" not in trace, trace
                return trace if b"R\nT\n" in trace else None

            trace = eventually(started, timeout=60)
            assert b"aPP\n" not in trace, trace
            print("dynamic application body, dependency, heap and scheduler passed", flush=True)
        except Exception:
            print(log.read_bytes().decode("ascii", "backslashreplace"), file=sys.stderr)
            raise
        finally:
            simulator.terminate()
            simulator.wait(timeout=5)


def main():
    with tempfile.TemporaryDirectory(prefix="sd-boot-update-") as tmp:
        work = Path(tmp)
        for pattern in ("*.rsc", "*.smb", "prom.mem", "BootSelector.bin"):
            for path in ROOT.glob(pattern):
                shutil.copy(path, work)
        with socket.socket() as probe:
            probe.bind((HOST, 0))
            port = probe.getsockname()[1]

        manager = (ROOT / "BootManager.Mod").read_text().replace(
            "IMPORT Main,", "IMPORT UART, Main,"
        ).replace("BootUpdate.Port", str(port))
        manager = manager.replace(
            "status := TCPNet.Init(5000);",
            'UART.PutCh("M"); UART.PutCh("A"); UART.PutCh(0AX); status := TCPNet.Init(5000);',
        )
        boot_a = build(work, "BootManager", manager)
        boot_b = build(work, "BootManager", manager.replace('UART.PutCh("A")', 'UART.PutCh("B")'))
        example = (ROOT / "BootAppExample.Mod").read_text().replace("BootUpdate.Port", str(port))
        app_a = build(work, "BootAppExample", example.replace('UART.PutCh("A")', 'UART.PutCh("a")'))
        app_b = build(work, "BootAppExample", example.replace('UART.PutCh("A")', 'UART.PutCh("b")'))
        bad = build(work, "RejectedApp", """MODULE RejectedApp;
  IMPORT SYSTEM, BootSlots;
BEGIN
  REPEAT UNTIL SYSTEM.BIT(-52,1); SYSTEM.PUT(-56, 70);
  BootSlots.Reboot
END RejectedApp.
""")
        image = work / "risk.img"
        key = secrets.token_bytes(32)
        flatsystem.format_image(image, 1024, None, False)
        sd_update.provision(image, work / "BootSelector.bin", boot_a, app_a, key)
        log = work / "console"
        with log.open("wb") as output:
            simulator = subprocess.Popen(
                [os.environ.get("ORTOOL0", "ORTool0"), "Execute", "prom.mem/iams"],
                cwd=work, stdin=subprocess.PIPE, stdout=output, stderr=subprocess.STDOUT,
            )
            try:
                def remote(op, payload=b"", secret=key):
                    return sd_update.remote(HOST, port, 90, op, secret, payload)

                def status(side, phase):
                    current = sd_update.remote(HOST, port, 2, "status")
                    return current if (current.permanent, current.phase) == (side, phase) else None

                def console(marker, count=1):
                    return eventually(lambda: log.read_bytes().count(marker) >= count)

                def rejected(op, payload=b"", secret=key):
                    try:
                        remote(op, payload, secret)
                    except ValueError as error:
                        if "'ERR'" in str(error):
                            return
                        raise
                    raise AssertionError(f"{op} unexpectedly succeeded")

                console(b"aPP\n")
                initial = eventually(lambda: status(0, 0))
                rejected("swap")
                rejected("stage-app", app_b, bytes(32))
                assert eventually(lambda: status(0, 0)) == initial
                print("initial pair and authorization passed", flush=True)

                # An interrupted transfer must stay invalid and leave the permanent pair active.
                with socket.create_connection((HOST, port), 5) as client, client.makefile("rb") as stream:
                    current = sd_update.read_status(stream)
                    client.sendall(sd_update.command_header(2, current.generation, app_b, key))
                    sd_update.expect(stream, "READY")
                    client.sendall(app_b[:sd_update.CHUNK])
                    sd_update.expect(stream, "NEXT")
                assert eventually(lambda: status(0, 0)).staged == 0
                rejected("trial")
                print("interrupted staging passed", flush=True)

                remote("stage-boot", boot_b)
                remote("stage-app", app_b)
                assert eventually(lambda: status(0, 0)).staged == 3
                remote("trial")
                console(b"MB\n")
                console(b"bPP\n")
                eventually(lambda: status(0, 3))
                remote("swap")
                assert eventually(lambda: status(1, 0)).staged == 0
                remote("reboot")
                console(b"MB\n", 2)
                console(b"bPP\n", 2)
                print("paired trial, promotion and reboot passed", flush=True)

                eventually(lambda: status(1, 0))
                remote("stage-app", bad)
                remote("trial")
                console(b"F")
                console(b"MB\n", 4)
                console(b"bPP\n", 3)
                eventually(lambda: status(1, 4))
                rejected("swap")
                print("unconfirmed trial restored permanent pair", flush=True)
            except Exception:
                print(log.read_bytes().decode("ascii", "backslashreplace"), file=sys.stderr)
                raise
            finally:
                simulator.terminate()
                simulator.wait(timeout=5)

        check_dynamic_application(work, manager, app_a, key)


if __name__ == "__main__":
    main()
