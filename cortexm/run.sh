#!/bin/sh
set -eu
pkg=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
app=${1:?Usage: cortexm/run.sh Module [Thumbulator options]}
shift
module=${app##*/}
module=${module%.bin}
case "$app" in
    */*) dir=$(dirname "$app");;
    *) dir=$pkg/build/cortexm/$module;;
esac
exec "${THUMBULATOR:-thumbulator}" -f "${THUMBULATOR_HZ:-12000000}" \
    -m "$dir/$module.sym" "$@" "$dir/$module.bin"
