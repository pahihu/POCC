"""Check Math accuracy and IEEE edge cases on RISC5, Cortex-M, and host."""
import argparse
from decimal import Decimal, localcontext
import math
from pathlib import Path
import random
import re
import struct
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from run_module import run_module

ULP_LIMIT = {"sqrt": 3, "exp": 3, "ln": 3, "sin": 4, "cos": 4, "arctan": 3}
# Sufficient precision for independent reduction over the tested angle range.
PI = Decimal("3.14159265358979323846264338327950288419716939937510"
             "58209749445923078164062862089986280348253421170679")


def word(x, size):
    return int.from_bytes(struct.pack("<f" if size == 4 else "<d", x), "little")


def real(bits, size):
    return struct.unpack("<f" if size == 4 else "<d", bits.to_bytes(size, "little"))[0]


def ulps(x, y, size):
    sign = 1 << (8 * size - 1)

    def ordered(value):
        bits = word(value, size)
        return sign - (bits & (sign - 1)) if bits & sign else sign + bits

    return abs(ordered(x) - ordered(y))


def cases(size):
    def adjacent(x):
        bits = word(x, size)
        return [real(bits + i, size) for i in (-1, 0, 1)]

    rng = random.Random(20261120)
    fraction, top, step = (23, 254, 1) if size == 4 else (52, 2046, 8)
    exponents = sorted(set(range(1, top + 1, step)) | {top})
    positive = [real((e << fraction) | f, size) for e in exponents
                for f in (0, rng.randrange(1 << fraction))]
    log_edge = [real(word(1.0, size) + k, size) for k in range(-32, 33)]
    lo, hi = (-87.33654022216797, 88.72283172607422) if size == 4 else (-708.3964185322641, 709.782712893384)
    exp_edge = [v for n in (-1022, -126, -100, -1, 0, 1, 100, 127, 128, 1023)
                for v in adjacent((n + 0.5) * math.log(2)) if lo < v < hi]
    exp_inputs = [lo, hi, 0.0, *exp_edge]
    exp_inputs += [rng.uniform(lo, hi) for _ in range(560)]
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


def trig_reference(x, cosine):
    half_pi = PI / 2
    quadrant = int((x / half_pi).to_integral_value())
    x -= quadrant * half_pi
    quadrant = (quadrant + int(cosine)) % 4
    term = Decimal(1) if quadrant % 2 else x
    total = term
    degree = 0 if quadrant % 2 else 1
    while term:
        term *= -x * x / ((degree + 1) * (degree + 2))
        degree += 2
        updated = total + term
        if updated == total:
            break
        total = updated
    return -total if quadrant >= 2 else total


def atan_reference(x):
    negative = x < 0
    x = abs(x)
    reciprocal = x > 1
    if reciprocal:
        x = 1 / x
    offset = Decimal(0)
    if x > Decimal("0.4"):
        x = (x - 1) / (x + 1)
        offset = PI / 4
    term = total = x
    degree = 1
    while term:
        term *= -x * x
        degree += 2
        updated = total + term / degree
        if updated == total:
            break
        total = updated
    total += offset
    if reciprocal:
        total = PI / 2 - total
    return -total if negative else total


def reference(name, value):
    with localcontext() as ctx:
        ctx.prec = 90
        x = Decimal.from_float(value)
        if name in ("sqrt", "ln", "exp"):
            return float(getattr(x, name)())
        if name == "arctan":
            return float(atan_reference(x))
        return float(trig_reference(x, name == "cos"))


def special_cases(name, size, portable):
    if portable:
        if name == "exp":
            underflow = (real(0xFF7FFFFF, 4), -104.0, -90.0, real(0xC2AEAC50, 4))
            if size == 8:
                underflow = (-1000.0, -746.0, -744.0, math.nextafter(-708.3964185322641, -math.inf))
            return [(x, 0.0) for x in underflow]
        return []
    inf, nan = math.inf, math.nan
    return {
        "sqrt": [(-0.0, -0.0), (-1.0, nan), (-inf, nan), (inf, inf)],
        "ln": [(0.0, -inf), (-0.0, -inf), (-1.0, nan), (inf, inf)],
        "exp": [(-inf, 0.0), (inf, inf), (100.0 if size == 4 else 1000.0, inf)],
        "sin": [(-0.0, -0.0), (-inf, nan), (inf, nan)],
        "cos": [(-0.0, 1.0), (-inf, nan), (inf, nan)],
        "arctan": [(-0.0, -0.0), (-inf, -math.pi / 2), (inf, math.pi / 2)],
    }[name] + [(nan, nan)]


def probe(target, size, name, inputs, setup):
    data = [word(x, size).to_bytes(size, "little").hex().upper() for x in inputs]
    calls = []
    chunk_size = 240 // size  # Stay below the compiler's 256-byte literal limit.
    for start in range(0, len(data), chunk_size):
        chunk = data[start:start+chunk_size]
        literal = "\n".join(" ".join(chunk[i:i+12]) for i in range(0, len(chunk), 12))
        calls.append(f"  Emit(SYSTEM.ADR($\n{literal}$), {len(chunk)});")
    body = "\n".join(calls)
    imports, checks = setup
    source = f"""MODULE MathProbe;
  IMPORT Main, MainDebug, Machine, Out, UART, SYSTEM, {imports};
  PROCEDURE Emit(addr, count: INTEGER);
    VAR i, j, bits: INTEGER; octet: BYTE; x, y: REAL;
  BEGIN
    FOR i := 1 TO count DO
      bits := 0;
      FOR j := 0 TO Machine.RealSize-1 DO
        SYSTEM.GET(addr, octet); INC(addr); bits := bits + LSL(octet, 8*j)
      END;
      x := SYSTEM.VAL(REAL, bits); y := M.{name}(x);
      Out.Char("R"); Out.Hex(SYSTEM.VAL(INTEGER, y), 2*Machine.RealSize); Out.Ln
    END
  END Emit;
BEGIN
  Out.Init(UART.PutCh);
{checks}
{body}
  Main.Abort
END MathProbe.
"""
    output = run_module(target, "MathProbe", source)
    records = re.findall(rf"^R([0-9A-F]{{{2*size}}})$", output, re.MULTILINE)
    assert len(records) == len(inputs), (name, len(records), len(inputs), output[-500:])
    return [real(int(bits, 16), size) for bits in records]


def constants(size, modules):
    names = ("pi", "twoDivPi", "fourDivPi", "piDivTwo", "piDivFour", "ln2", "e")
    single = (0x40490FDB, 0x3F22F983, 0x3FA2F983, 0x3FC90FDB,
              0x3F490FDB, 0x3F317218, 0x402DF854)
    double = (0x400921FB54442D18, 0x3FE45F306DC9C883, 0x3FF45F306DC9C883,
              0x3FF921FB54442D18, 0x3FE921FB54442D18, 0x3FE62E42FEFA39EF,
              0x4005BF0A8B145769)
    widened = tuple(word(real(value, 4), 8) for value in single)
    checks = []
    for module, precision in modules:
        bits = double if precision == 8 else widened if size == 8 else single
        for name, value in zip(names, bits):
            checks.append(f"  ASSERT(SYSTEM.VAL(INTEGER, {module}.{name}) = 0{value:X}H);")
    return "\n".join(checks)


def check_backend(target, native_size, backend):
    size = 4 if backend == "MathLib" else native_size
    portable = backend == "Math"
    checks = constants(native_size, (("M", size), ("MathConst", native_size)))
    if native_size == 8:
        assertion = "= 0.0" if size == 4 else "> 0.0"
        checks += f"\n  ASSERT(M.ln(1.000000001) {assertion});"
    total = 0
    for name, inputs in cases(size).items():
        if not portable:
            tiny = real(1, size)
            if name in ("sqrt", "ln", "sin", "cos", "arctan"):
                inputs += [tiny] if name in ("sqrt", "ln") else [tiny, -tiny]
                if name in ("sin", "cos"):
                    inputs += [-1e20, -1e12, 1e12, 1e20]
            elif name == "exp":
                inputs += [-100.0, -104.0] if size == 4 else [-744.0, -746.0]
        inputs = [real(word(x, size), size) for x in inputs]
        special = special_cases(name, size, portable)
        results = probe(target, native_size, name, inputs + [x for x, _ in special],
                        (f"M := {backend}, MathConst", checks))
        checks = ""  # Constant and ABI assertions only need to run once.
        errors = []
        for x, got in zip(inputs, results):
            expected = reference(name, x)
            assert math.isfinite(got), (target, backend, name, x, got)
            if size != native_size:
                assert got == real(word(got, size), size), (backend, name, x, got)
            errors.append((ulps(got, expected, size), x, got, expected))
        worst = max(errors, key=lambda case: case[0])
        assert worst[0] <= ULP_LIMIT[name], (target, backend, name, worst)
        for (x, expected), got in zip(special, results[len(inputs):]):
            matches = (math.isnan(got) if math.isnan(expected)
                       else word(got, native_size) == word(real(word(expected, size), size), native_size))
            assert matches, (target, backend, name, x, got, expected)
        total += len(results)
        print(f"{backend}.{name}: {len(inputs)} accuracy samples, max {worst[0]} ULP, "
              f"{len(special)} special cases", flush=True)
    print(f"{backend} precision PASS ({target}, {total} binary{8*size} cases)")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("target", choices=("risc5", "cortexm", "host"),
                        nargs="?", default="risc5")
    target = parser.parse_args().target
    size = struct.calcsize("P") if target == "host" else 4
    backends = ("Math",) + {
        "risc5": (), "cortexm": ("MathLib",), "host": ("MathLib", "MathLibL"),
    }[target]
    for backend in backends:
        check_backend(target, size, backend)


if __name__ == "__main__":
    main()
