"""Check Reals formatting and OutReals output against exact decimal values."""

import argparse
from decimal import Decimal, ROUND_HALF_UP, localcontext
from pathlib import Path
import random
import struct
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from run_module import run_module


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


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("target", choices=("risc5", "cortexm", "host"),
                        nargs="?", default="risc5")
    target = parser.parse_args().target
    size = struct.calcsize("P") if target == "host" else 4
    cases = vectors(size)
    for value, places in ((999.5, 0), (-999.5, 0), (9.5, 0), (-9.5, 0), (-0.125, 2)):
        bits = int.from_bytes(struct.pack("<f" if size == 4 else "<d", value), "little")
        cases.append((bits, places))

    expected = []
    checks = []
    for i, (bits, places) in enumerate(cases):
        fixed = reference(bits, places, False, size)
        engineering = reference(bits, places, True, size)
        # Exercise unpadded, narrower, exact-fit, and wider fields in both styles.
        widths = [
            (-7, 0, len(value)-1, len(value), len(value)+5)[i % 5]
            for value in (fixed, engineering)
        ]
        checks.append(f"  Check(0{bits:0{2*size}X}H, {places}, {widths[0]}, {widths[1]});")
        line = f"R|{fixed}|{engineering}|{fixed.rjust(widths[0])}|{engineering.rjust(widths[1])}|"
        expected.append(line)

    body = "\n".join(checks)
    source = f"""MODULE RealsTest;
  IMPORT Main, MainDebug, Machine, Reals, OutReals, Out, UART, SYSTEM;
  VAR small: ARRAY 5 OF CHAR;
    exact: ARRAY 6 OF CHAR;

  PROCEDURE Check(bits, places, fixedWidth, realWidth: INTEGER);
    VAR x: REAL; s: ARRAY Machine.RealTextSize OF CHAR;
  BEGIN
    x := SYSTEM.VAL(REAL, bits);
    Out.String("R|"); Reals.RealToStrF(x, places, s); Out.String(s);
    Out.Char("|"); Reals.RealToStrE(x, places, s); Out.String(s);
    Out.Char("|"); OutReals.Fixed(x, places, fixedWidth);
    Out.Char("|"); OutReals.Real(x, places, realWidth); Out.Char("|"); Out.Ln
  END Check;

BEGIN
  Out.Init(UART.PutCh);
  small := "abc"; Reals.RealToStrF(1.25, 2, small); ASSERT(small[0] = 0X);
  Reals.RealToStrF(1.25, 2, exact); ASSERT(exact = "+1.25");
  Reals.RealToStrE(1.25, 2, small); ASSERT(small[0] = 0X);
{body}
  Main.Abort
END RealsTest.
"""
    output = run_module(target, "RealsTest", source)
    records = [line for line in output.splitlines() if line.startswith("R|")]
    assert len(records) == len(cases), (target, len(records), len(cases), output[-500:])
    for case, got, want in zip(cases, records, expected):
        bits, places = case
        assert got == want, (target, f"{bits:0{2*size}X}", places, got, want)
    print(f"Reals and OutReals PASS ({target}, {len(cases)} binary{8*size} values, "
          "both formats and field widths)")


if __name__ == "__main__":
    main()
