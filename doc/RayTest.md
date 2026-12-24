# RayTest

RayTest ports the Oberon-2 benchmark from the supplied RayTest archive.
It renders the same 33 spheres and reports elapsed milliseconds for scene setup
and rendering. The image is a grayscale P2 PGM named `sphere.pgm` in the
mounted Flat volume. A successful render replaces any previous image of that
name.

The default resolution multiplier is 4, which produces a 400 × 400 image.
For another size, put the decimal multiplier in `raytest.cfg` in the output
directory or Flat image. Values from 1 through 200 give images from 100 × 100 to
20,000 × 20,000. Use an optional LF, CRLF, or CR after the digits. Large images
need more free space and take longer to render. About 1 MiB of free space
suffices at the default resolution, including space for a staged replacement.

## Run on the native host

Set up ORPC as described in the [host guide](../host/README.md), then run:

```sh
mkdir -p ray-data
FLATDIR="$PWD/ray-data" make host-run HOST_APP=RayTest
```

The image is `ray-data/sphere.pgm`. To render a smaller test image, write
`printf '1\n' > ray-data/raytest.cfg` before running.

## Run on RISC5 or Cortex-M0

The following commands create a separate 1 MiB Flat image and select a
100 × 100 test render. See the [RISC5 simulator guide](../orp/simulator/README.md)
and the [Cortex-M guide](../cortexm/README.md) for toolchain setup.

```sh
mkdir -p ray-data
python3 flatsystem.py -i ray-data/risk.img mkfs --sectors 1024
printf '1\n' > ray-data/raytest.cfg
python3 flatsystem.py -i ray-data/risk.img put ray-data/raytest.cfg
```

For RISC5, use ORTool0 from the directory containing `risk.img`:

```sh
make raytest
cp RayTest.bin ray-data/
(cd ray-data && ORTool0 Execute RayTest.bin/ims)
```

For Cortex-M0, give the image to Thumbulator:

```sh
make cortexm-run CORTEXM_APP=RayTest CORTEXM_RUN_ARGS="-h $PWD/ray-data/risk.img"
```

After either run, extract the PGM:

```sh
python3 flatsystem.py -i ray-data/risk.img get sphere.pgm ray-data/sphere.pgm
```

## Oberon-07 dispatch

`Points` replaces its record-bound methods with module procedures.
`Spheres.SphereDesc` extends `Surfaces.SurfaceDesc`. Each surface stores
intersection and normal callbacks. The wrappers pass the receiver as
`VAR SurfaceDesc`, preserving its dynamic type. Each sphere callback uses
`CASE s OF SphereDesc` once and accesses the sphere fields directly within
that branch.

`Tracer` keeps the sphere records in a fixed array and visits them in the
original reverse insertion order. The port uses target-native `REAL` and
POCC's `Math.sqrt`. The original shading formula, including its use of the
Y normal component in the Z term, is preserved for image comparison.
Minor pixel differences can occur at binary32 precision. Pixel positions
come from integer row and column indices so the PGM always contains the
declared number of pixels, including at multipliers such as 3.

## Type CASE benchmark

The previous implementation used a type guard on each sphere field access.
With one type CASE per callback, the 100 × 100 render dropped from 26.486 s
to 25.761 s in ORTool0 and from 165.250 s to 157.674 s in Thumbulator.
These are simulated guest times. The native 1000 × 1000 render showed no
clear improvement across nine runs per version. Both implementations
produced byte-identical images on each target.
