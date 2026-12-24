#!/usr/bin/env python3
"""Exercise ORPC's $K on the startup stack and on POCC coroutine stacks."""
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[2]


def run(command, **kwargs):
    return subprocess.run(command, cwd=ROOT, stdin=subprocess.DEVNULL,
                          text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                          timeout=90, **kwargs)


def check(target, work, coroutine):
    name = "StackCoroutine" if coroutine else "StackStartup"
    path = work / (name + ".Mod")
    imports = ", O := COberon" if coroutine else ""
    storage = (
        "task: O.TaskDesc; stack: ARRAY 8192 * O.StackScale OF BYTE;"
        if coroutine else ""
    )
    worker = """
PROCEDURE Worker;
BEGIN
  O.Delay(2); ASSERT(Probe() = 42);
  Out.String("checked coroutine after resume"); Out.Ln;
  Recurse(0)
END Worker;
""" if coroutine else ""
    start = "O.InstallLo(O.NewTask(task, Worker, 0, 0), stack); O.Loop" if coroutine else "Recurse(0)"
    path.write_text(f"""MODULE {name};
IMPORT SYSTEM, MainDebug, Out{imports};
VAR {storage} sink: INTEGER;
(*$K+*)
PROCEDURE Probe(): INTEGER;
  PROCEDURE Nested(): INTEGER;
  RETURN 42 END Nested;
RETURN Nested() END Probe;
PROCEDURE Recurse(n: INTEGER);
VAR data: ARRAY 1024 OF BYTE; address: INTEGER;
BEGIN
  address := SYSTEM.ADR(data); SYSTEM.PUT(address, n);
  Recurse(n+1); SYSTEM.GET(address, sink)
END Recurse;
{worker}
(*$K-*)
PROCEDURE Unchecked; BEGIN INC(sink) END Unchecked;
(*$K+*)
BEGIN
  Unchecked; ASSERT(Probe() = 42);
  Out.String("checked module body"); Out.Ln;
  {start}
END {name}.
""")
    output = work / name
    built = run([ROOT / target / "build.sh", path, output])
    assert built.returncode == 0, built.stdout
    generated = (output / (name + ".c")).read_text()
    assert generated.count(f'ocg_stack_check_at("{name}"') == (5 if coroutine else 4)
    assert re.search(r"Unchecked\(void\) \{\s*\(.*?sink", generated), generated
    command = [ROOT / "cortexm/run.sh", output / (name + ".bin")] if target == "cortexm" else [output / name]
    result = run(command)
    assert "checked module body" in result.stdout, result.stdout
    if coroutine:
        assert "checked coroutine after resume" in result.stdout, result.stdout
    assert re.search(rf"\b{re.escape(name)}\b[^\n]*stack overflow|stack overflow[^\n]*\b{re.escape(name)}\b",
                     result.stdout), result.stdout
    if target == "host":
        assert result.returncode != 0
    print(f"ORPC $K {target}, {name} PASS")


def main():
    target = sys.argv[1]
    assert target in ("host", "cortexm")
    os.environ.setdefault("THUMBULATOR", "thumbulator")
    with tempfile.TemporaryDirectory(prefix="pocc-stack-") as tmp:
        work = Path(tmp)
        check(target, work, False)
        check(target, work, True)


if __name__ == "__main__":
    main()
