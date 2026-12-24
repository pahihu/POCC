"""Test MemShareChannel with separate native POCC processes."""
import os
from pathlib import Path
import subprocess
import tempfile
import time

ROOT = Path(__file__).resolve().parents[3]
SOURCE = Path(__file__).with_name("MemShareTest.Mod")


def build(work, role):
    directory = work / str(role)
    directory.mkdir()
    source = directory / SOURCE.name
    source.write_text(SOURCE.read_text().replace("Role = 0", f"Role = {role}", 1))
    build_dir = directory / "build"
    result = subprocess.run(["sh", ROOT / "host/build.sh", source, build_dir],
                            text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=120)
    assert result.returncode == 0, result.stdout
    suffix = ".exe" if os.name == "nt" else ""
    return build_dir / f"{SOURCE.stem}{suffix}"


def ready(process, log, marker):
    deadline = time.monotonic() + 6
    while process.poll() is None and time.monotonic() < deadline:
        if marker in log.read_text():
            return
        time.sleep(0.01)
    raise AssertionError(log.read_text())


def check(process, log):
    assert process.wait(timeout=6) == 0, log.read_text()
    assert "MemShareChannel PASS" in log.read_text(), log.read_text()


def terminate(process):
    if process.poll() is None:
        process.kill()
        process.wait()


def main():
    with tempfile.TemporaryDirectory() as tmp:
        work = Path(tmp)
        binaries = [build(work, role) for role in range(5)]
        processes = []

        def launch(role, name):
            log = work / f"{name}.log"
            with log.open("w") as stream:
                process = subprocess.Popen([binaries[role]], stdout=stream, stderr=subprocess.STDOUT,
                                           env=dict(os.environ, POCC_MEMSHARE_DIR=tmp))
            processes.append(process)
            return process, log

        try:
            receiver = launch(0, "receiver")
            ready(*receiver, "ready")
            duplicate, log = launch(0, "duplicate")
            assert duplicate.wait(timeout=6) == 0 and "busy" in log.read_text(), log.read_text()
            check(*launch(1, "sender"))
            check(*receiver)

            receiver = launch(3, "receiver-recovery")
            ready(*receiver, "ready")
            sender = launch(2, "sender-killed")
            ready(*receiver, "pending")
            terminate(sender[0])
            check(*launch(4, "sender-replacement"))
            check(*receiver)

            receiver = launch(3, "receiver-killed")
            ready(*receiver, "ready")
            sender = launch(2, "sender-detects-disconnect")
            ready(*receiver, "pending")
            terminate(receiver[0])
            check(*sender)
        finally:
            for process in processes:
                terminate(process)
    print("MemShareChannel interprocess rendezvous and restart PASS")


if __name__ == "__main__":
    main()
