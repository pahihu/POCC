#!/bin/sh
# Translate and link one top-level Oberon module for Thumbulator.
set -eu
pkg=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
: "${OCG_RUNTIME_DIR:?Set OCG_RUNTIME_DIR to the patched Oberon07-tools/ORPC directory}"
OCG_RUNTIME_DIR=$(CDPATH='' cd -- "$OCG_RUNTIME_DIR" && pwd)
export OCG_RUNTIME_DIR
compiler=${ORPC:-"$OCG_RUNTIME_DIR/ORPC"}
case "$compiler" in */*) compiler=$(realpath "$compiler");; esac
app=${1:?Usage: cortexm/build.sh Module [output-directory]}
name=${app##*/}; name=${name%.Mod}
case "$app" in
    */*) source=$(realpath "$app");;
    *) source=$pkg/$name.Mod;;
esac
test -f "$source"
output=${2:-"$pkg/build/cortexm/$name"}
mkdir -p "$output"
cd "$output"

export ORPRED="$PWD/port.red"
printf '*.Mod = %s; %s; %s/Lib/CortexM; %s/Lib\n*.c, *.h, *.csmb, *.pos = .\n' \
       "$(dirname "$source")" "$pkg" "$pkg" "$pkg" > "$ORPRED"
rm -f "$name.mk"
"$compiler" Compile "$name.Mod/albsm0" > translate.log
cat translate.log
if grep -Eq 'FAILED|^  build:|^  line [0-9]+:[0-9]+ [^w]' translate.log; then
    exit 1
fi
test -s "$name.mk"

# Use the resolved import graph. Timers and MainDebug can be indirect imports.
timers=0
trap_flags=
if grep -Eq '^MODULES := .*\bTimers\b' "$name.mk"; then timers=1; fi
if grep -Eq '^MODULES := .*\bMainDebug\b' "$name.mk"; then
    trap_flags="-include $OCG_RUNTIME_DIR/cortexm/ocg_trap_decl.h"
fi
extras="coro.o runtime.o"
if grep -Eq '^MODULES := .*\bModuleInfo\b' "$name.mk"; then
    python3 "$pkg/cortexm/commands.py" "$name.mk"
    extras="$extras commands.o"
fi
ln -sfn "$OCG_RUNTIME_DIR/cortexm/coro.c" coro.c
ln -sfn "$OCG_RUNTIME_DIR/cortexm/coro.h" coro.h
ln -sfn "$OCG_RUNTIME_DIR/cortexm/vectors.s" vectors.s
ln -sfn "$pkg/cortexm/runtime.c" runtime.c
# Rebuild the startup file if the vector selection differs from a prior run.
printf '%s\n' "$timers" > vectors.mode.new
if ! cmp -s vectors.mode.new vectors.mode; then
    mv vectors.mode.new vectors.mode
    rm -f vectors.o
else
    rm -f vectors.mode.new
fi
make -f "$name.mk" LDSCRIPT="$OCG_RUNTIME_DIR/cortexm/memmap.gnu" \
    STARTUP_OBJS=vectors.o EXTRA_OBJS="$extras" \
    ASFLAGS="-Wa,--defsym,HAVE_OCG_IRQ_15_Handler=$timers" \
    CPPFLAGS="-fno-delete-null-pointer-checks $trap_flags ${CPPFLAGS:-}" \
    "${CORTEXM_MAKE_TARGET:-all}"
if [ "${CORTEXM_MAKE_TARGET:-all}" = all ]; then
    bash "$OCG_RUNTIME_DIR/elf2bin.sh" "$name"
    test -s "$name.bin"
fi
