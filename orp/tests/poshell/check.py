"""Run the POShell tests against a disposable Flat SD image."""
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[3]


def run(work, *args):
    result = subprocess.run(args, cwd=work, stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT, text=True, timeout=60)
    bad = ("FAILED", "Link error", "TRAP", "read undefined", "fetch undefined", "not found", "address out of range")
    if result.returncode or any(marker in result.stdout for marker in bad):
        raise RuntimeError(result.stdout)
    return result.stdout


def main():
    with tempfile.TemporaryDirectory(prefix="comstime-poshell-") as tmp:
        work = Path(tmp)
        for pattern in ("*.smb", "*.rsc"):
            for path in ROOT.glob(pattern):
                shutil.copy(path, work)
        shutil.copy(Path(__file__).with_name("POShellTest.Mod"), work)
        run(work, sys.executable, str(ROOT / "flatsystem.py"), "mkfs", "--sectors", "64")
        run(work, os.environ.get("ORP", "ORP"), "Compile", "POShellTest.Mod/as")
        run(work, os.environ.get("ORL", "ORL"), "Link", "POShellTest/i")
        output = run(work, os.environ.get("ORTOOL0", "ORTool0"), "Execute", "POShellTest.bin/s")
        if "POShellTest PASS" not in output:
            raise RuntimeError(output)
        print("POShellTest PASS")


if __name__ == "__main__":
    main()
