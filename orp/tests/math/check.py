"""Compare target REAL results with host math on identical binary32 inputs."""
import math
import os
from pathlib import Path
import random
import re
import shutil
import struct
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[3]
ORP = os.environ.get("ORP", "ORP")
ORL = os.environ.get("ORL", "ORL")
SIM = os.environ.get("ORTOOL0", "ORTool0")
ULP_LIMIT = {"sqrt": 3, "exp": 3, "ln": 3, "sin": 4, "cos": 4, "arctan": 3}


def word(x):
    return struct.unpack("<I", struct.pack("<f", x))[0]


def real(bits):
    return struct.unpack("<f", struct.pack("<I", bits))[0]


def float32(x):
    return real(word(x))


def ulps(x, y):
    def ordered(bits):
        return (0x80000000 - (bits & 0x7fffffff)) if bits >> 31 else 0x80000000 + bits
    return abs(ordered(word(x)) - ordered(word(y)))


def run(args, cwd):
    p = subprocess.run(args, cwd=cwd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                       text=True, timeout=30)
    if p.returncode or re.search(r"FAILED|Link error|TRAP|read undefined", p.stdout):
        raise AssertionError(f"{args}\n{p.stdout}")
    return p.stdout


def adjacent(x):
    bits = word(x)
    return [real(bits + i) for i in (-1, 0, 1)]


def cases():
    rng = random.Random(20261120)
    positive = [real((e << 23) | f) for e in range(1, 255)
                for f in (0, rng.randrange(1 << 23))]
    log_edge = [real(word(1.0) + k) for k in range(-32, 33)]
    exp_edge = [v for n in (-126, -100, -1, 0, 1, 100, 127, 128)
                for v in adjacent((n + 0.5) * math.log(2)) if abs(v) <= 87.3]
    exp_inputs = [-87.33654022216797, 88.72283172607422, 0.0, *exp_edge]
    exp_inputs += [rng.uniform(-87.33654, 88.72283) for _ in range(560)]
    angles = [rng.uniform(-1e6, 1e6) for _ in range(275)]
    angles += [rng.uniform(-10, 10) for _ in range(135)]
    angles += [v for n in (-630001, -400000, -65536, -8193, -1024, -5, -2, -1,
                           1, 2, 5, 1024, 8193, 65536, 400000, 630001)
               for v in adjacent(n * math.pi / 2)]
    angles += [0.0, -1e6, 1e6, -1e-30, 1e-30, -0.5, 0.5, -1.0, 1.0]
    atan_inputs = [0.0, *positive[::2], *(-v for v in positive[::2])]
    atan_inputs += [rng.uniform(-4, 4) for _ in range(145)]
    atan_inputs += [v for n in (math.sqrt(2)-1, 1.0, math.sqrt(2)+1)
                    for v in adjacent(n)]
    atan_inputs += [-v for v in atan_inputs[-9:]]
    return {"sqrt": [0.0, *positive], "exp": exp_inputs, "ln": [*positive, *log_edge],
            "sin": angles, "cos": angles, "arctan": atan_inputs}


def probe(cwd, name, inputs):
    data = [struct.pack("<f", x).hex().upper() for x in inputs]
    calls = []
    for start in range(0, len(data), 60):
        chunk = data[start:start+60]
        literal = "\n".join(" ".join(chunk[i:i+12]) for i in range(0, len(chunk), 12))
        calls.append(f"  Emit(SYSTEM.ADR($\n{literal}$), {len(chunk)});")
    body = "\n".join(calls)
    source = f"""MODULE MathProbe;
  IMPORT Main, Math, Out, UART, SYSTEM;
  PROCEDURE Emit(addr, count: INTEGER);
    VAR i, bits: INTEGER; x, y: REAL;
  BEGIN
    FOR i := 1 TO count DO
      SYSTEM.GET(addr, x); INC(addr, 4); y := Math.{name}(x);
      bits := SYSTEM.VAL(INTEGER, y);
      Out.Char("R"); Out.Hex(bits, 8); Out.Ln
    END
  END Emit;
BEGIN
  Out.Init(UART.PutCh);
{body}
  Main.Abort
END MathProbe.
"""
    (cwd / "MathProbe.Mod").write_text(source)
    run([ORP, "Compile", "MathProbe.Mod/as"], cwd)
    run([ORL, "Link", "MathProbe/i"], cwd)
    output = run([SIM, "Execute", "MathProbe.bin"], cwd)
    records = re.findall(r"^R([0-9A-F]{8})$", output, re.MULTILINE)
    assert len(records) == len(inputs), (name, output[-500:])
    return [real(int(bits, 16)) for bits in records]


def main():
    with tempfile.TemporaryDirectory(prefix="comstime-math-") as tmp:
        cwd = Path(tmp)
        for path in ROOT.iterdir():
            if path.suffix in {".rsc", ".smb"}:
                shutil.copy(path, cwd)
        shutil.copy(ROOT / "Lib/RISC5/Math.Mod", cwd)
        run([ORP, "Compile", "Math.Mod/as"], cwd)
        for name, inputs in cases().items():
            inputs = [float32(x) for x in inputs]
            ref = getattr(math, "log" if name == "ln" else "atan" if name == "arctan" else name)
            results = probe(cwd, name, inputs)
            errors = [(x, y, ref(x)) for x, y in zip(inputs, results)]
            assert all(math.isfinite(y) for y in results), (name, "non-finite result")
            max_abs = max(abs(y - expected) for _, y, expected in errors)
            max_ulp = max(ulps(y, expected) for _, y, expected in errors)
            print(f"{name}: {len(inputs)} samples, max absolute error {max_abs:.3g}, "
                  f"max ULP {max_ulp}", flush=True)
            if max_ulp > ULP_LIMIT[name]:
                worst = max(errors, key=lambda case: ulps(case[1], case[2]))
                raise AssertionError((name, max_ulp, worst))
        underflow = [real(0xFF7FFFFF), -104.0, -90.0, real(0xC2AEAC50)]
        assert probe(cwd, "exp", underflow) == [0.0] * len(underflow)
        print("exp underflow: 4 samples returned zero", flush=True)
    print("Math precision PASS")


if __name__ == "__main__":
    main()
