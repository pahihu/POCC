"""Build and run a generated Oberon test module on a ComsTime target."""

import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]


def run(work, *args):
    result = subprocess.run(args, cwd=work, stdin=subprocess.DEVNULL,
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                            text=True, timeout=120)
    if result.returncode or re.search(
            r"FAILED|Link error|TRAP|Oberon trap:|read undefined|fetch undefined",
            result.stdout):
        raise RuntimeError(f"{args}\n{result.stdout}")
    return result.stdout


def run_module(target, name, source):
    with tempfile.TemporaryDirectory(prefix="comstime-test-") as tmp:
        work = Path(tmp)
        module = work / f"{name}.Mod"
        module.write_text(source)
        if target == "risc5":
            for pattern in ("*.smb", "*.rsc"):
                for path in ROOT.glob(pattern):
                    shutil.copy(path, work)
            run(work, os.environ.get("ORP", "ORP"), "Compile", f"{module.name}/as")
            run(work, os.environ.get("ORL", "ORL"), "Link", f"{name}/i")
            return run(work, os.environ.get("ORTOOL0", "ORTool0"), "Execute", f"{name}.bin")

        build = work / "build"
        run(work, "sh", ROOT / target / "build.sh", module, build)
        if target == "cortexm":
            return run(work, "sh", ROOT / "cortexm/run.sh", build / f"{name}.bin")
        suffix = ".exe" if os.name == "nt" else ""
        return run(work, build / (name + suffix))
