#!/bin/sh
# ORTool0's host ESP-AT engine objects must already exist.
set -eu
here=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
thumb=${1:?Usage: cortexm/simulator/build.sh thumbulator-checkout Oberon07-tools-checkout o2c-system-directory [output]}
tools=${2:?Set Oberon07-tools checkout}
system=${3:?Set o2c system directory containing _OGCC.h}
output=${4:-"$here/thumbulator"}
obj=$tools/Oberon0/obj
for file in TCPNet.o TCPSockets.o _OGCC.o; do
    test -f "$obj/$file" || { echo "Build ORTool0 first: missing $obj/$file" >&2; exit 1; }
done
"${CC:-cc}" -O3 -D_XOPEN_SOURCE=500 -DHAVE_ESP_AT ${CPPFLAGS:-} ${CFLAGS:-} \
    -I "$here" -I "$obj" -I "$system" \
    "$thumb/thumbulator.c" "$here/esp_at_bridge.c" \
    "$obj/TCPNet.o" "$obj/TCPSockets.o" "$obj/_OGCC.o" \
    ${LDFLAGS:-} -lgc -pthread ${LDLIBS:-} -o "$output"
