"""Compare RISC5 formatting with the exact decimal values of binary32 inputs."""

from decimal import Decimal, ROUND_HALF_UP, localcontext
import os
from pathlib import Path
import random
import shutil
import struct
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]


def run(work, *args):
    result = subprocess.run(args, cwd=work, stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT, text=True, timeout=60)
    if result.returncode or any(word in result.stdout for word in (
            "FAILED", "Link error", "TRAP", "read undefined", "fetch undefined", "not found")):
        raise RuntimeError(result.stdout)
    return result.stdout


def reference(bits, places, engineering):
    x = Decimal.from_float(struct.unpack("<f", struct.pack("<I", bits))[0])
    if x.is_nan():
        return "NaN"
    sign = "-" if x.is_signed() else "+"
    if x.is_infinite():
        return sign + "Inf"
    places = min(max(places, 0), 149)
    value = x.copy_abs()
    exponent = 0
    with localcontext() as ctx:
        ctx.prec = 220
        quantum = Decimal(1).scaleb(-places)
        if engineering and not value.is_zero():
            exponent = value.adjusted() // 3 * 3
        rounded = value.scaleb(-exponent).quantize(quantum, rounding=ROUND_HALF_UP)
        if engineering:
            if rounded == 1000:
                exponent += 3
                rounded = rounded.scaleb(-3)
            return f"{sign}{rounded:.{places}f}E{exponent:+03d}"
        return f"{sign}{rounded:.{places}f}"


def vectors():
    edge = [
        (0x00000000, 0), (0x80000000, 3), (0x3FA00000, 1), (0xBFA00000, 1),
        (0x3F000000, -1), (0xBF000000, 0), (0x3F7FFFFF, 3), (0x4479FFFE, 2),
        (0x447A0000, 2), (0x446A1810, 6), (0x3A83126E, 3), (0x3A83126F, 6),
        (0x00000001, 149), (0x007FFFFF, 149), (0x00800000, 149),
        (0x80000001, 151), (0x7F7FFFFF, 149), (0xFF7FFFFF, 7),
        (0x7F800000, 2), (0xFF800000, 2), (0x7FC00000, 2),
    ]
    randomizer = random.Random(20261121)
    return edge + [(randomizer.getrandbits(32), randomizer.choice((0, 1, 2, 6, 9, 23, 149)))
                   for _ in range(100)]


def main():
    cases = vectors()
    checks = "\n".join(f"  Check(0{bits:08X}H, {places});" for bits, places in cases)
    source = f"""MODULE RealsTest;
  IMPORT Main, MainDebug, Reals, OutReals, Out, UART, SYSTEM;
  VAR small: ARRAY 5 OF CHAR;
    exact: ARRAY 6 OF CHAR;

  PROCEDURE Check(bits, places: INTEGER);
    VAR x: REAL; s: ARRAY 191 OF CHAR;
  BEGIN
    x := SYSTEM.VAL(REAL, bits);
    Reals.RealToStrF(x, places, s); Out.Char("F"); Out.String(s); Out.Ln;
    Reals.RealToStrE(x, places, s); Out.Char("E"); Out.String(s); Out.Ln
  END Check;

BEGIN
  Out.Init(UART.PutCh);
  small := "abc"; Reals.RealToStrF(1.25, 2, small); ASSERT(small[0] = 0X);
  Reals.RealToStrF(1.25, 2, exact); ASSERT(exact = "+1.25");
  Reals.RealToStrE(1.25, 2, small); ASSERT(small[0] = 0X);
  Out.Char("|"); OutReals.Fixed(-1.25, 2, 9); Out.Char("|");
  OutReals.Real(1250.0, 2, 12); Out.Char("|");
  OutReals.Real(1250.0, 2, 1); Out.Char("|"); Out.Ln;
{checks}
  Main.Abort
END RealsTest.
"""
    with tempfile.TemporaryDirectory(prefix="comstime-reals-") as tmp:
        work = Path(tmp)
        for pattern in ("*.smb", "*.rsc"):
            for path in ROOT.glob(pattern):
                shutil.copy(path, work)
        (work / "RealsTest.Mod").write_text(source)
        run(work, os.environ.get("ORP", "ORP"), "Compile", "RealsTest.Mod/as")
        run(work, os.environ.get("ORL", "ORL"), "Link", "RealsTest/i")
        output = run(work, os.environ.get("ORTOOL0", "ORTool0"), "Execute", "RealsTest.bin")
    lines = output.splitlines()
    assert "|    -1.25|   +1.25E+03|+1.25E+03|" in lines, output
    records = [line for line in lines if line.startswith(("F", "E"))]
    assert len(records) == 2 * len(cases), output
    for index, (bits, places) in enumerate(cases):
        for offset, (prefix, engineering) in enumerate((("F", False), ("E", True))):
            expected = prefix + reference(bits, places, engineering)
            actual = records[2 * index + offset]
            assert actual == expected, (f"{bits:08X}", places, actual, expected)
    print(f"RealsTest PASS ({len(cases)} binary32 values, both formats and Out field widths)")


if __name__ == "__main__":
    main()
