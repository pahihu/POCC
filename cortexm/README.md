# ComsTime on Cortex-M0 and Thumbulator

Shared modules live in `Lib/`. The redirection files select `Lib/RISC5/`
for ORP and `Lib/CortexM/` for ORPC ahead of the shared library. Direct ORP
use from the package root can set `ORPRED=$PWD/orp.red`. The Cortex-M driver
makes an equivalent redirection file with absolute source paths so that
generated C, symbols, ELF and binary files live under `build/cortexm/Module/`.

## Toolchains

The port was tested against Oberon07-tools revision
`d15dc7b35148ce2d4ad57ced9589d95e218867ba` and Thumbulator revision
`9eb2c8f1b0aeccf96d7b5c967f84e48885a623a8`. Use the
[Oberon07-tools](https://github.com/pahihu/Oberon07-tools) and
[Thumbulator](https://github.com/pahihu/thumbulator) checkouts.

From this package root, apply the ORPC patch and build ORPC and ORTool0
with the host `o2c` toolchain. The ORPC patch adds a byte size to each C record
descriptor for Channels, allows callbacks that take their enclosing record
by reference, fixes `SYSTEM.ADR` for open arrays, and connects the Cortex-M
startup vector to ORPC's SysTick alias. Apply patches once to their
respective checkouts. The guest binaries were compiled with the compatible
Debian `arm-none-eabi-gcc` 14.2.1 toolchain.

```sh
tools=/path/to/Oberon07-tools
thumb=/path/to/thumbulator
git -C "$tools" apply "$PWD/cortexm/toolchain/orpc.patch"
git -C "$thumb" apply "$PWD/cortexm/simulator/thumbulator.patch"
```

Build ORTool0 in `Oberon0/` so the host ESP-AT objects are available in
`Oberon0/obj/`. The network-enabled simulator uses the same ESP-AT parser
and socket transport as ORTool0. Its POSIX build needs a native C compiler,
pthread, Boehm GC headers and library, and o2c's `_OGCC.h`.

```sh
cortexm/simulator/build.sh "$thumb" "$tools" /path/to/o2c/system "$PWD/thumbulator"
export THUMBULATOR="$PWD/thumbulator"
export OCG_RUNTIME_DIR="$tools/ORPC"
export PATH="/path/to/arm-gnu-toolchain/bin:$PATH"
```

## Build and run

```sh
make cortexm-run
make cortexm-run CORTEXM_APP=ShellConsole
python3 flatsystem.py -i flat.img mkfs --sectors 96
make cortexm-run CORTEXM_APP=CollatzBench CORTEXM_RUN_ARGS="-h flat.img"
make cortexm-test
```

The driver runs `ORPC Compile Module.Mod/albsm0`, invokes the generated
`Module.mk` with the startup and coroutine objects, and calls ORPC's
`elf2bin.sh` to produce the ROM and symbol map. Like ORPC's `mkthul.sh`, it
uses the runtime linker script. It detects indirect imports of Timers and
MainDebug from the generated import graph. `cortexm/run.sh` accepts additional
Thumbulator options and defaults to 12 MHz. Set `THUMBULATOR_HZ` to change it.
Use `cortexm/build.sh path/to/Module.Mod [output-directory]` for a top-level
module outside the package root.

The shell's command table is generated from exported parameterless
procedures in the linked modules. RISC5 PROM boot, slot updates, and
dynamic `.rsc` loading use the RISC5 ABI. Their applications are built with ORP.
Cortex-M watchdog expiry halts the simulator, avoiding a context switch out of
Handler mode. Cortex-M coroutine stacks use four times the RISC5 allocation.

## Thumbulator I/O

Use aligned word accesses. The console remains on its original UART.
The guest TCPNet and UDPNet use the independent ESP-AT UART through
`Lib/CortexM/TCPUART.Mod`.

| Address | Access | Meaning |
| --- | --- | --- |
| `0xE0000040` | Write | ESP-AT UART TX. Write the low byte when TX-ready is set. |
| `0xE0000044` | Read | ESP-AT UART RX. Consume one byte when RX-ready is set. |
| `0xE0000048` | Read | Bit 0 is RX-ready. Bit 1 is TX-ready. |
| `0xE000004C` | Read | Host Unix time in whole seconds, represented in a 32-bit word. |

The Flat v3 image uses the existing Thumbulator IDE interface. Supply
it with `-h image` in slot 0. The Cortex-M SDCard adapter transfers each
1,024-byte logical sector as two 512-byte blocks using the existing
`0xE3000000` control registers and `0xE3004000` buffer.
The simulator patch permits a transfer at the last complete block.
Both architectures share the same byte-level filesystem and DBF formats.

The cipher, key exchange, and MAC names exported by AESCTR and SSHCrypto
are read-only character arrays. ORPC's symbol format does not carry string
constants, so callers should use these names as values at runtime.
