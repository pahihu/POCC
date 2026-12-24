# RISC5 REAL math

Import `Math` to use the six functions. Arguments and results are binary32
`REAL` values. Trigonometric inputs and the result of `arctan` are in
radians.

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

Run `make test-math` to reproduce the measurements with ORTool0. It tests
3,269 accuracy samples plus four exponential underflow cases. The reference
uses host math on the exact same input bits, rounded to binary32 for the
ULP comparison. In this check a ULP is one step between adjacent binary32
representations. The maximum absolute errors were `6.61e-8` for `sin`,
`7.92e-8` for `cos`, and `1.13e-7` radians for `arctan`. These are
simulator measurements, and actual FPGA floating-point results may differ.

The default build compiles `Math.Mod`. An application links it by
importing `Math`.
