# REAL math

The shared `Lib/Math.Mod` exports `sqrt`, `exp`, `ln`, `sin`, `cos`, and
`arctan` on RISC5, Cortex-M, and the native host. Trigonometric inputs and
the result of `arctan` are in radians. `MathConst` provides
`pi`, `twoDivPi`, `fourDivPi`, `piDivTwo`, `piDivFour`, `ln2`, and `e`
for the target's native `REAL`. The binary32 module also holds the
RISC5 software backend's split constants and range limits.

| Module | Target | Precision |
| --- | --- | --- |
| `Math` | RISC5 | Binary32 software math |
| `Math` | Cortex-M and 32-bit host | Binary32 C math |
| `Math` | 64-bit host | Binary64 C math |
| `MathLib` | Cortex-M and host | Binary32 constants and C `*f` routines |
| `MathLibL` | Host | C double routines and binary64 constants on 64-bit hosts |

On a 64-bit host, `MathLib` takes `REAL` arguments, narrows them to `float`
at the C call, and widens the `float` result exactly. The 32-bit ORPC
`REAL` ABI exposes only binary32 values, including the constants and
return values from `MathLibL`. On C targets, `Math` follows the C math
library's input domains and special-value behavior.

## RISC5 software backend

| Function | Supported inputs | Maximum observed error |
| --- | --- | ---: |
| `sqrt(x)` | Zero or positive normal values | 2 ULP |
| `exp(x)` | Finite values up to 88.72283172607422 | 1 ULP |
| `ln(x)` | Positive normal values | 1 ULP |
| `sin(x)` | Finite angles with `ABS(x) <= 1.0E6` | 1 ULP |
| `cos(x)` | Finite angles with `ABS(x) <= 1.0E6` | 1 ULP |
| `arctan(x)` | Zero and finite normal values of either sign | 1 ULP |

`exp` returns zero below −87.33654022216797. The module has no contract for
NaN, infinity, or subnormal inputs. `arctan` uses odd symmetry and reduces
the polynomial argument with the `pi/4` and reciprocal identities.
`sin` and `cos` share the same quadrant reduction. `ln` normalizes the
mantissa before evaluating the odd series. Exact hexadecimal constants
keep the split values for `ln(2)` and `pi/2` stable across decimal
literal conversion.

## Tests

Run `make test-math` for RISC5, `make cortexm-test` for Thumbulator,
or `make host-test` for the native host. The same test drives all six
functions with exact target input bits and compares the results against
90-digit decimal reference calculations. The comparison counts
representable steps between the rounded reference and the result.
The tests cover exponent ranges, arguments near one for logarithms,
angles near quadrant boundaries, and exponential underflow. Cortex-M
and host also check subnormals, signed zero, infinities, and NaN.
The test checks exported constant bits and the float and double wrappers
where available.

The default RISC5 build compiles `MathConst.Mod`, `MathCore.Mod`, and
`Math.Mod`. An application links them by importing `Math`.
