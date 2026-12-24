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
output=${2:-"$pkg/build/host/$name"}
mkdir -p "$output"
cd "$output"
# ORPC checks the importing module's directory first. Stage one selected
# source per module so a shared module also resolves the host variants.
python3 - "$pkg" "$source_dir" <<'PYTHON'
from pathlib import Path
from shutil import copyfile
from struct import calcsize
import sys

pkg, application = map(Path, sys.argv[1:])
selected = {}
for directory in (pkg / "Lib", pkg / "Lib/Host", pkg, application):
    selected.update((p.name, p) for p in directory.glob("*.Mod"))
if calcsize("P") == 4 and selected.get("MathConst.Mod") == pkg / "Lib/Host/MathConst.Mod":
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
if ! "$compiler" Compile "$name.Mod/albs" > translate.log; then
    cat translate.log
    exit 1
fi
cat translate.log
test -s "$name.mk"
if grep -Eq 'FAILED|^  build:' translate.log; then exit 1; fi
objects=
for obj in runtime native_files native_net native_sockets native_memshare; do
    if ! cmp -s "$pkg/host/$obj.c" "$obj.c"; then cp "$pkg/host/$obj.c" "$obj.c"; fi
    objects="$objects $obj.o"
done
if ! cmp -s "$pkg/host/native_sockets.h" native_sockets.h; then cp "$pkg/host/native_sockets.h" .; fi
libs="-lm -pthread"
extension=
case $(uname -s) in
    MINGW*|MSYS*|CYGWIN*) libs="-lm -lws2_32"; extension=.exe;;
esac
make -f "$name.mk" EXTRA_OBJS="$objects" EXEEXT="$extension" LDLIBS="$libs" \
    CPPFLAGS="-D_DEFAULT_SOURCE -D_DARWIN_C_SOURCE -D_XOPEN_SOURCE=700 ${CPPFLAGS:-}" \
    "${HOST_MAKE_TARGET:-all}"
