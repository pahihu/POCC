"""Compare native REAL formatting with an exact decimal reference."""

import argparse
from decimal import Decimal, ROUND_HALF_UP, localcontext
import os
from pathlib import Path
import random
import shutil
import struct
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[3]


def run(work, *args):
    result = subprocess.run(args, cwd=work, stdout=subprocess.PIPE,
                            stdin=subprocess.DEVNULL, stderr=subprocess.STDOUT,
                            text=True, timeout=120)
    if result.returncode or any(word in result.stdout for word in (
            "FAILED", "Link error", "TRAP", "read undefined", "fetch undefined", "not found")):
        raise RuntimeError(result.stdout)
    return result.stdout


def reference(bits, places, engineering, size):
    binary = struct.unpack("<f" if size == 4 else "<d", bits.to_bytes(size, "little"))[0]
    x = Decimal.from_float(binary)
    if x.is_nan():
        return "NaN"
    sign = "-" if x.is_signed() else "+"
    if x.is_infinite():
        return sign + "Inf"
    places = min(max(places, 0), 149 if size == 4 else 1074)
    value = x.copy_abs()
    exponent = 0
    with localcontext() as ctx:
        ctx.prec = 220 if size == 4 else 1400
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


def vectors(size):
    edge = [
        (0x00000000, 0), (0x80000000, 3), (0x3FA00000, 1), (0xBFA00000, 1),
        (0x3F000000, -1), (0xBF000000, 0), (0x3F7FFFFF, 3), (0x4479FFFE, 2),
        (0x447A0000, 2), (0x446A1810, 6), (0x3A83126E, 3), (0x3A83126F, 6),
        (0x00000001, 149), (0x007FFFFF, 149), (0x00800000, 149),
        (0x80000001, 151), (0x7F7FFFFF, 149), (0xFF7FFFFF, 7),
        (0x7F800000, 2), (0xFF800000, 2), (0x7FC00000, 2),
    ]
    places = (0, 1, 2, 6, 9, 23, 149)
    if size == 8:
        edge = [
            (0x0000000000000000, 0), (0x8000000000000000, 3),
            (0x3FF4000000000000, 1), (0xBFF4000000000000, 1),
            (0x3FF0000000000001, 17), (0x408F3FFFE0000000, 2),
            (0x0000000000000001, 1074), (0x000FFFFFFFFFFFFF, 1074),
            (0x0010000000000000, 1074), (0x8000000000000001, 1076),
            (0x7FEFFFFFFFFFFFFF, 1074), (0xFFEFFFFFFFFFFFFF, 9),
            (0x7FF0000000000000, 2), (0xFFF0000000000000, 2),
            (0x7FF8000000000000, 2),
        ]
        places += (324, 1074)
    randomizer = random.Random(20261121)
    return edge + [(randomizer.getrandbits(8 * size), randomizer.choice(places))
                   for _ in range(100)]


def constants(size, modules):
    names = ("pi", "twoDivPi", "fourDivPi", "piDivTwo", "piDivFour", "ln2", "e")
    single = (0x40490FDB, 0x3F22F983, 0x3FA2F983, 0x3FC90FDB,
              0x3F490FDB, 0x3F317218, 0x402DF854)
    double = (0x400921FB54442D18, 0x3FE45F306DC9C883, 0x3FF45F306DC9C883,
              0x3FF921FB54442D18, 0x3FE921FB54442D18, 0x3FE62E42FEFA39EF,
              0x4005BF0A8B145769)
    widened = tuple(int.from_bytes(struct.pack("<d", struct.unpack("<f",
                    value.to_bytes(4, "little"))[0]), "little") for value in single)
    return "\n".join(
        f"  ASSERT(SYSTEM.VAL(INTEGER, {module}.{name}) = 0{value:X}H);"
        for module in modules
        for name, value in zip(names, single if size == 4 else widened if module == "MathLib" else double)
    )


def math_calls(size, modules):
    functions = (("sqrt", "Sqrt", "2.0", "1.4142135623730950488"),
                 ("ln", "Ln", "2.0", "0.6931471805599453094"),
                 ("exp", "Exp", "1.0", "2.7182818284590452354"),
                 ("sin", "Sin", "1.0", "0.8414709848078965067"),
                 ("cos", "Cos", "1.0", "0.5403023058681397174"),
                 ("arctan", "ArcTan", "1.0", "0.7853981633974483096"))
    checks = []
    for module in (name for name in modules if name != "MathConst"):
        tolerance = "3.0E-15" if size == 8 and module != "MathLib" else "4.0E-7"
        for native, wrapper, arg, ref in functions:
            name = native if module == "Math" else wrapper
            checks.append(f"  ASSERT(ABS({module}.{name}({arg}) - {ref}) < {tolerance});")
    if size == 8:
        checks += [
            "  ASSERT(MathLib.Ln(1.000000001) = 0.0);",
            "  ASSERT(MathLib.Sqrt(2.0) = 1.41421353816986083984375);",
            "  ASSERT(MathLibL.Ln(1.000000001) > 0.0);",
            "  ASSERT(Math.ln(1.000000001) = MathLibL.Ln(1.000000001));",
        ]
    return "\n".join(checks)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("target", choices=("risc5", "cortexm", "host"),
                        nargs="?", default="risc5")
    target = parser.parse_args().target
    size = struct.calcsize("P") if target == "host" else 4
    modules = ("Math", "MathConst") + {
        "risc5": (), "cortexm": ("MathLib",), "host": ("MathLib", "MathLibL"),
    }[target]
    cases = vectors(size)
    max_bits = 0x7F7FFFFF if size == 4 else 0x7FEFFFFFFFFFFFFF
    checks = "\n".join(f"  Check(0{bits:0{2*size}X}H, {places});" for bits, places in cases)
    source = f"""MODULE RealsTest;
  IMPORT Main, MainDebug, Machine, Reals, OutReals, Out, UART, SYSTEM, {", ".join(modules)};
  VAR small: ARRAY 5 OF CHAR;
    exact: ARRAY 6 OF CHAR;

  PROCEDURE Check(bits, places: INTEGER);
    VAR x: REAL; s: ARRAY Machine.RealTextSize OF CHAR;
  BEGIN
    x := SYSTEM.VAL(REAL, bits);
    Reals.RealToStrF(x, places, s); Out.Char("F"); Out.String(s); Out.Ln;
    Reals.RealToStrE(x, places, s); Out.Char("E"); Out.String(s); Out.Ln
  END Check;

BEGIN
  Out.Init(UART.PutCh);
{constants(size, modules)}
{math_calls(size, modules)}
  small := "abc"; Reals.RealToStrF(1.25, 2, small); ASSERT(small[0] = 0X);
  Reals.RealToStrF(1.25, 2, exact); ASSERT(exact = "+1.25");
  Reals.RealToStrE(1.25, 2, small); ASSERT(small[0] = 0X);
  Out.Char("|"); OutReals.Fixed(-1.25, 2, 9); Out.Char("|");
  OutReals.Real(1250.0, 2, 12); Out.Char("|");
  OutReals.Real(1250.0, 2, 1); Out.Char("|"); Out.Ln;
  OutReals.Fixed(SYSTEM.VAL(REAL, 0{max_bits:X}H), Machine.RealMaxPlaces, 0); Out.Ln;
{checks}
  Main.Abort
END RealsTest.
"""
    with tempfile.TemporaryDirectory(prefix="comstime-reals-") as tmp:
        work = Path(tmp)
        module = work / "RealsTest.Mod"
        module.write_text(source)
        if target == "risc5":
            for pattern in ("*.smb", "*.rsc"):
                for path in ROOT.glob(pattern):
                    shutil.copy(path, work)
            run(work, os.environ.get("ORP", "ORP"), "Compile", "RealsTest.Mod/as")
            run(work, os.environ.get("ORL", "ORL"), "Link", "RealsTest/i")
            output = run(work, os.environ.get("ORTOOL0", "ORTool0"), "Execute", "RealsTest.bin")
        else:
            build = work / "build"
            run(work, "sh", ROOT / target / "build.sh", module, build)
            if target == "cortexm":
                output = run(work, "sh", ROOT / "cortexm/run.sh", build / "RealsTest.bin")
            else:
                output = run(work, build / ("RealsTest.exe" if os.name == "nt" else "RealsTest"))
    lines = output.splitlines()
    assert "|    -1.25|   +1.25E+03|+1.25E+03|" in lines, output
    assert reference(max_bits, 1074, False, size) in lines, output
    records = [line for line in lines if line.startswith(("F", "E"))]
    assert len(records) == 2 * len(cases), output
    for index, (bits, places) in enumerate(cases):
        for offset, (prefix, engineering) in enumerate((("F", False), ("E", True))):
            expected = prefix + reference(bits, places, engineering, size)
            actual = records[2 * index + offset]
            assert actual == expected, (f"{bits:08X}", places, actual, expected)
    print(f"RealsTest PASS ({target}, {len(cases)} binary{8*size} values, "
          "both formats, field widths, math constants and functions)")


if __name__ == "__main__":
    main()
