#!/bin/sh
set -eu
pkg=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
: "${OCG_RUNTIME_DIR:?Set OCG_RUNTIME_DIR to the Oberon07-tools/ORPC directory}"
OCG_RUNTIME_DIR=$(CDPATH='' cd -- "$OCG_RUNTIME_DIR" && pwd)
export OCG_RUNTIME_DIR
compiler=${ORPC:-"$OCG_RUNTIME_DIR/ORPC"}
case "$compiler" in */*) compiler=$(CDPATH='' cd -- "$(dirname -- "$compiler")" && pwd)/$(basename -- "$compiler");; esac
mode=program
case "${1:-}" in
    --shared) mode=shared; shift;;
    --module) mode=module; shift;;
esac
app=${1:?Usage: host/build.sh [--shared | --module] Module [output-directory]}
name=${app##*/}; name=${name%.Mod}
case "$app" in
    */*) source_dir=$(CDPATH='' cd -- "$(dirname -- "$app")" && pwd);;
    *) source_dir=$pkg;;
esac
test -f "$source_dir/$name.Mod"
target=${HOST_TARGET:-native}
case "$target" in
    native) options=albs; platform=host;;
    armv5te) options=albsv5; platform=host-armv5te;;
    *) printf 'Unknown HOST_TARGET: %s\n' "$target" >&2; exit 1;;
esac
shared=${HOST_SHARED:-0}
if [ "$mode" != program ]; then shared=1; fi
case "$shared:$mode" in
    0:program) ;;
    1:*)
        platform="$platform-shared"
        options=albd
        if [ "$mode" = module ]; then options=ald; fi
        if [ "$target" = armv5te ]; then options="${options}v5"; fi
        ;;
    *) printf 'Unknown HOST_SHARED: %s\n' "$shared" >&2; exit 1;;
esac
output=${2:-"$pkg/build/$platform/$name"}
mkdir -p "$output"
cd "$output"
# ORPC checks the importing module's directory first. Stage one selected
# source per module so a shared module also resolves the host variants.
view=sources
redir=port.red
if [ "$shared" = 1 ]; then view="sources/$name"; redir="$name.red"; fi
python3 - "$pkg" "$source_dir" "$target" "$view" <<'PYTHON'
from pathlib import Path
from shutil import copyfile
from struct import calcsize
import sys

pkg, application = map(Path, sys.argv[1:3])
target = sys.argv[3]
selected = {}
for directory in (pkg / "Lib", pkg / "Lib/Host", pkg, application):
    selected.update((p.name, p) for p in directory.glob("*.Mod"))
if target == "armv5te" or calcsize("P") == 4:
    if selected.get("MathConst.Mod") == pkg / "Lib/Host/MathConst.Mod":
        selected["MathConst.Mod"] = pkg / "Lib/MathConst.Mod"
view = Path(sys.argv[4])
view.mkdir(parents=True, exist_ok=True)
for old in view.glob("*.Mod"):
    if old.name not in selected:
        old.unlink()
for name, source in selected.items():
    staged = view / name
    if not staged.exists() or staged.read_bytes() != source.read_bytes():
        copyfile(source, staged)
PYTHON
export ORPRED="$PWD/$redir"
printf '*.Mod = %s\n*.c, *.h, *.csmb, *.pos = .\n' "$view" > "$ORPRED"
rm -f "$name.mk"
if ! "$compiler" Compile "$name.Mod/$options" > translate.log; then
    cat translate.log
    exit 1
fi
cat translate.log
test -s "$name.mk"
if grep -Eq 'FAILED|^  build:' translate.log; then exit 1; fi
metrics=
if grep -Eq '^MODULES := .* OTLPMetrics( |$)' "$name.mk"; then metrics=native_metrics; fi
suffix=.o
shared_flags=
stack_override=
objects=
if [ "$shared" = 1 ]; then
    suffix=.shared.o
    shared_flags=-DPOCC_SHARED_HOST
    metrics=native_metrics
    if [ -f "$OCG_RUNTIME_DIR/host/stack.c" ]; then
        if ! cmp -s "$OCG_RUNTIME_DIR/host/stack.c" pocc_ocg_stack.c; then
            cp "$OCG_RUNTIME_DIR/host/stack.c" pocc_ocg_stack.c
        fi
        objects="pocc_ocg_stack$suffix"
        stack_override=OCG_STACK_RUNTIME=
    fi
fi
for obj in runtime native_files native_net native_sockets native_memshare native_syslog native_modules $metrics; do
    if ! cmp -s "$pkg/host/$obj.c" "$obj.c"; then cp "$pkg/host/$obj.c" "$obj.c"; fi
    objects="$objects $obj$suffix"
done
if ! cmp -s "$pkg/host/native_sockets.h" native_sockets.h; then cp "$pkg/host/native_sockets.h" .; fi
libs="-lm -pthread"
extension=
case "$target" in
    native) default_cc=cc;;
    armv5te) default_cc=${CROSS_COMPILE:-arm-linux-gnueabi-}gcc;;
esac
host_cc=${CC:-$default_cc}
# Like make's CC, this may contain a compiler launcher and arguments.
case $($host_cc -dumpmachine) in
    *mingw*|*cygwin*)
        libs="-lm -lws2_32 -ladvapi32"; extension=.exe
        if [ -n "$metrics" ]; then libs="$libs -lpsapi"; fi
        ;;
    *linux*) if [ "$shared" = 1 ]; then libs="$libs -ldl"; fi;;
esac
make -f "$name.mk" EXTRA_OBJS="$objects" EXEEXT="$extension" LDLIBS="$libs" \
    $stack_override \
    CPPFLAGS="-D_DEFAULT_SOURCE -D_DARWIN_C_SOURCE -D_XOPEN_SOURCE=700 $shared_flags ${CPPFLAGS:-}" \
    "${HOST_MAKE_TARGET:-all}"
