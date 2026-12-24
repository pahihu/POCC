#!/bin/sh
# Translate and link one top-level Oberon module for Thumbulator.
set -eu
cc_flags=
if [ "${1:-}" = --no-cc ]; then
    cc_flags="-UOCG_CORTEX_M_CC -DOCG_CORTEX_M_CC=0"
    shift
fi
pkg=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
: "${OCG_RUNTIME_DIR:?Set OCG_RUNTIME_DIR to the patched Oberon07-tools/ORPC directory}"
OCG_RUNTIME_DIR=$(CDPATH='' cd -- "$OCG_RUNTIME_DIR" && pwd)
export OCG_RUNTIME_DIR
compiler=${ORPC:-"$OCG_RUNTIME_DIR/ORPC"}
case "$compiler" in */*) compiler=$(realpath "$compiler");; esac
app=${1:?Usage: cortexm/build.sh [--no-cc] Module [output-directory]}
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
if ! "$compiler" Compile "$name.Mod/albsm0" > translate.log; then
    cat translate.log
    exit 1
fi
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
ln -sfn "$OCG_RUNTIME_DIR/cortexm/coro.c" coro.c
ln -sfn "$OCG_RUNTIME_DIR/cortexm/coro.h" coro.h
# Older ORPC startup files used SWI 1 to stop Thumbulator when main returned.
# Keep that exit separate from the architectural SVCall vector.
awk '
    /^[[:space:]]*(swi|svc)[[:space:]]+1[[:space:]]*$/ {
        print "    ldr r0, =0xF0000000"
        print "    str r0, [r0]"
        next
    }
    { print }
' "$OCG_RUNTIME_DIR/cortexm/vectors.s" > vectors.s.new
if ! cmp -s vectors.s.new vectors.s; then
    mv -f vectors.s.new vectors.s
else
    rm -f vectors.s.new
fi
ln -sfn "$pkg/cortexm/runtime.c" runtime.c
# Rebuild the startup file if the vector selection differs from a prior run.
printf '%s\n' "$timers" > vectors.mode.new
if ! cmp -s vectors.mode.new vectors.mode; then
    mv vectors.mode.new vectors.mode
    rm -f vectors.o
else
    rm -f vectors.mode.new
fi
cppflags="-fno-delete-null-pointer-checks $trap_flags ${CPPFLAGS:-} $cc_flags"
# Make does not normally rebuild C objects when only CPPFLAGS change.
printf '%s\n' "$cppflags" > cppflags.mode.new
if ! cmp -s cppflags.mode.new cppflags.mode; then
    mv cppflags.mode.new cppflags.mode
else
    rm -f cppflags.mode.new
fi
make -f "$name.mk" -f - LDSCRIPT="$OCG_RUNTIME_DIR/cortexm/memmap.gnu" \
    STARTUP_OBJS=vectors.o EXTRA_OBJS="$extras" \
    ASFLAGS="-Wa,--defsym,HAVE_OCG_IRQ_15_Handler=$timers" \
    CPPFLAGS="$cppflags" "${CORTEXM_MAKE_TARGET:-all}" <<'MAKE'
$(OBJECTS) $(EXTRA_OBJS): cppflags.mode
MAKE
if [ "${CORTEXM_MAKE_TARGET:-all}" = all ]; then
    bash "$OCG_RUNTIME_DIR/elf2bin.sh" "$name"
    test -s "$name.bin"
fi
