# REAL math

The shared `Lib/Math.Mod` implements `sqrt`, `exp`, `ln`, `sin`, `cos`,
and `arctan` in Oberon for RISC5, Cortex-M, and the native host. Trigonometric
inputs and the result of `arctan` are in radians. Both `MathConst` variants
export the same names, including the range limits and reduction splits used
by `Math`. `Math` re-exports `pi`, `twoDivPi`, `fourDivPi`, `piDivTwo`,
`piDivFour`, `ln2`, and `e` at native `REAL` precision.

| Module | Target | Precision |
| --- | --- | --- |
| `Math` | RISC5, Cortex-M, and 32-bit host | Binary32 software math |
| `Math` | 64-bit host | Binary64 software math |
| `MathLib` | Cortex-M and host | Binary32 constants and C `*f` routines |
| `MathLibL` | Host | C double routines and binary64 constants on 64-bit hosts |

On a 64-bit host, `MathLib` takes `REAL` arguments, narrows them to `float`
at the C call, and widens the `float` result exactly. The 32-bit ORPC
`REAL` ABI exposes only binary32 values, including the constants and
return values from `MathLibL`. The standard host build selects `MathConst`
by host word size. With a manual ORPC redirection table on a 32-bit host,
select `Lib/MathConst.Mod` ahead of `Lib/Host/MathConst.Mod`.

The C-backed modules export the same names and signatures as `Math`.
For example, `IMPORT Math := MathLib;` lets existing `Math.sqrt(x)` calls use
the single-precision C routine. The C-backed modules follow their C math
library's input domains and special-value behavior.

## Software implementation

| Function | Supported inputs | Maximum observed error on RISC5 |
| --- | --- | ---: |
| `sqrt(x)` | Zero or positive normal values | 2 ULP |
| `exp(x)` | Finite values up to `MathConst.ExpFiniteLimit` | 1 ULP |
| `ln(x)` | Positive normal values | 1 ULP |
| `sin(x)` | Finite angles with `ABS(x) <= 1.0E6` | 1 ULP |
| `cos(x)` | Finite angles with `ABS(x) <= 1.0E6` | 1 ULP |
| `arctan(x)` | Zero and finite normal values of either sign | 1 ULP |

`exp` returns zero below `MathConst.ExpNormalLimit`. Its binary32 limits are
−87.33654022216797 and +88.72283172607422. Its binary64 limits are
−708.3964185322641 and +709.782712893384. The software implementation targets
finite normal values and zero where allowed in the table. `arctan` uses odd symmetry and reduces
the polynomial argument with the `pi/4` and reciprocal identities.
`sin` and `cos` share the same quadrant reduction. `ln` normalizes the
mantissa before evaluating the odd series. Exact hexadecimal constants
keep the split values for `ln(2)` and `pi/2` stable across decimal
literal conversion on RISC5. Binary64 uses longer polynomial expansions.

## Tests

Run `make test-math` for RISC5, `make cortexm-test` for Thumbulator,
or `make host-test` for the native host. The same test drives all six
functions with exact target input bits and compares the results against
90-digit decimal reference calculations. The comparison counts
representable steps between the rounded reference and the result.
The tests cover exponent ranges, arguments near one for logarithms,
angles near quadrant boundaries, and exponential underflow. The C-library
tests additionally check subnormals, signed zero, infinities, and NaN.
The test checks exported constant bits and exercises each available module
using the same caller interface.

The default RISC5 build compiles `MathConst.Mod` and `Math.Mod`.
An application links them by importing `Math`.
