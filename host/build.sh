#!/bin/sh
set -eu
pkg=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
: "${OCG_RUNTIME_DIR:?Set OCG_RUNTIME_DIR to the Oberon07-tools/ORPC directory}"
OCG_RUNTIME_DIR=$(CDPATH='' cd -- "$OCG_RUNTIME_DIR" && pwd)
export OCG_RUNTIME_DIR
compiler=${ORPC:-"$OCG_RUNTIME_DIR/ORPC"}
case "$compiler" in */*) compiler=$(CDPATH='' cd -- "$(dirname -- "$compiler")" && pwd)/$(basename -- "$compiler");; esac
app=${1:?Usage: host/build.sh Module [output-directory]}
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
output=${2:-"$pkg/build/$platform/$name"}
mkdir -p "$output"
cd "$output"
# ORPC checks the importing module's directory first. Stage one selected
# source per module so a shared module also resolves the host variants.
python3 - "$pkg" "$source_dir" "$target" <<'PYTHON'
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
view = Path("sources")
view.mkdir(exist_ok=True)
for old in view.glob("*.Mod"):
    if old.name not in selected:
        old.unlink()
for name, source in selected.items():
    staged = view / name
    if not staged.exists() or staged.read_bytes() != source.read_bytes():
        copyfile(source, staged)
PYTHON
export ORPRED="$PWD/port.red"
printf '*.Mod = sources\n*.c, *.h, *.csmb, *.pos = .\n' > "$ORPRED"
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
objects=
for obj in runtime native_files native_net native_sockets native_memshare native_syslog $metrics; do
    if ! cmp -s "$pkg/host/$obj.c" "$obj.c"; then cp "$pkg/host/$obj.c" "$obj.c"; fi
    objects="$objects $obj.o"
done
if ! cmp -s "$pkg/host/native_sockets.h" native_sockets.h; then cp "$pkg/host/native_sockets.h" .; fi
libs="-lm -pthread"
extension=
case $target:$(uname -s) in
    native:MINGW*|native:MSYS*|native:CYGWIN*)
        libs="-lm -lws2_32 -ladvapi32"; extension=.exe
        if [ -n "$metrics" ]; then libs="$libs -lpsapi"; fi
        ;;
esac
make -f "$name.mk" EXTRA_OBJS="$objects" EXEEXT="$extension" LDLIBS="$libs" \
    CPPFLAGS="-D_DEFAULT_SOURCE -D_DARWIN_C_SOURCE -D_XOPEN_SOURCE=700 ${CPPFLAGS:-}" \
    "${HOST_MAKE_TARGET:-all}"
