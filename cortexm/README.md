# POCC on Cortex-M0 and Thumbulator

Shared modules live in `Lib/`. The redirection files select `Lib/RISC5/`
for ORP and `Lib/CortexM/` for ORPC ahead of the shared library. Direct ORP
use from the package root can set `ORPRED=$PWD/orp.red`. The Cortex-M driver
makes an equivalent redirection file with absolute source paths so that
generated C, symbols, ELF and binary files live under `build/cortexm/Module/`.

## Toolchains

The build uses Oberon07-tools commit `3640930` with the
[POCC export patch](toolchain/orpc-pocc-exports.patch). The patch renames the
two compiler-generated command-table bindings to `pocc_module_root` and
`pocc_module_command`. Use Thumbulator commit `2197afe59d1e` or later for
the standalone ESP-AT UART.
[Oberon07-tools](https://github.com/pahihu/Oberon07-tools) ·
[Thumbulator](https://github.com/pahihu/thumbulator)

Build ORPC with the host `o2c` toolchain. Build Thumbulator with the
Cosmopolitan compiler or a native POSIX C compiler. Use the ARM GNU Toolchain
or a compatible `arm-none-eabi-gcc` to build the firmware.

```sh
tools=/path/to/Oberon07-tools
thumb=/path/to/thumbulator
git -C "$tools" apply "$PWD/cortexm/toolchain/orpc-pocc-exports.patch"
# Rebuild ORPC after applying the patch.
make -C "$thumb" CC=cosmocc        # use CC=cc for a native POSIX executable
export THUMBULATOR="$thumb/thumbulator"
export OCG_RUNTIME_DIR="$tools/ORPC"
export PATH="/path/to/arm-gnu-toolchain/bin:$PATH"
```

The [sign-extension patch](simulator/thumbulator-sxtb.patch) adds `SXTB`
and `SXTH`. The [system-instruction patch](simulator/thumbulator-system-instructions.patch)
adds `MRS` and `MSR` for the Cortex-M0 special registers. It also routes
`SVC` through the guest SVCall vector, including immediates `1` and
`0xCC`. Apply both patches to Thumbulator `2197afe59d1e` and rebuild:

```sh
git -C "$thumb" apply "$PWD/cortexm/simulator/thumbulator-sxtb.patch" \
    "$PWD/cortexm/simulator/thumbulator-system-instructions.patch"
make -C "$thumb" CC=cc
```

Rebuild POCC Cortex-M images built with older ORPC startup code. The
POCC build replaces the old `SWI 1` startup exit with a write to the
emulator's halt register. Guest code that reads flags can use `MRS APSR`.

The [assembly fixture](simulator/system-instructions.s) checks special
registers, SVCall stacking on MSP and PSP, nested exceptions, and
HardFault escalation when SVCall is masked. Build and run it with:

```sh
arm-none-eabi-as -o system-instructions.o cortexm/simulator/system-instructions.s
arm-none-eabi-ld -Ttext=0 -e reset -o system-instructions.elf system-instructions.o
arm-none-eabi-objcopy -O binary system-instructions.elf system-instructions.bin
"$THUMBULATOR" system-instructions.bin
```

The fixture prints `P` on success and `F` on a failed check.

For Oberon07-tools `f328d83ee4a2`, apply the
[full command-table patch](toolchain/orpc-command-tables.patch) in place of
the POCC export patch. The current Thumbulator build has the network
transport in its single C source. The archived simulator patch targets
`9eb2c8f1b0aeccf96d7b5c967f84e48885a623a8`.

## Build and run

```sh
make cortexm-run
make cortexm-run CORTEXM_APP=ShellConsole
python3 flatsystem.py -i flat.img mkfs --sectors 96
make cortexm-run CORTEXM_APP=CollatzBench CORTEXM_RUN_ARGS="-h flat.img"
make cortexm-test
```

`make cortexm-run` runs the default benchmark from
`build/cortexm/ComsTime/ComsTime.bin`. The driver runs `ORPC Compile Module.Mod/albsm0`, invokes the generated
`Module.mk` with the startup and coroutine objects, and calls ORPC's
`elf2bin.sh` to produce the ROM and symbol map. Like ORPC's `mkthul.sh`, it
uses the runtime linker script. It detects indirect imports of Timers and
MainDebug from the generated import graph. `cortexm/run.sh` accepts additional
Thumbulator options and defaults to 12 MHz. Set `THUMBULATOR_HZ` to change it.
Use `cortexm/build.sh path/to/Module.Mod [output-directory]` for a top-level
module outside the package root.

The runtime enables condition-code emulation by default so `SYSTEM.COND()`
can read the emulated flags. For an application that does not rely on those
flags, use `./cortexm/build.sh --no-cc ComsTime` to compile with
`-DOCG_CORTEX_M_CC=0`. Switching modes rebuilds the C objects even when
reusing the same output directory.

ORPC writes the shell's static command tables into the main module's generated C.
Commands come from exported parameterless procedures in the linked modules.
RISC5 PROM boot, slot updates, and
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
