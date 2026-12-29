#!/usr/bin/env bash
# Collect what a phone needs in order to import some modules, with phone-friendly base addresses.
# usage: pack-oleans.sh <olean-root[:root...]> <Module[,Module...]> <out-dir> [ios|android|sim|<address>]
# The last argument says where to put the files in the address space:
#   ios, android (default): from 32 GB. Below 63 GB, the limit for iOS apps with the
#       extended-virtual-addressing entitlement, and within the 512 GB of a 39-bit Android kernel.
#   sim: from 16 TB. macOS, and so the simulator, does not honour lower addresses.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
TC=${LEAN_TOOLCHAIN_DIR:-$HOME/.elan/toolchains/leanprover--lean4---v4.37.0}
mkdir -p "$3"
case ${4:-ios} in ios|android) ADDR=0x800000000 ;; sim) ADDR=0x100000000000 ;; *) ADDR=$4 ;; esac
cc -O2 -DNDEBUG -w -I"$TC/include" -o "$3/.rebase" "$HERE/pack/rebase.c"
"$TC/bin/lean" --run "$HERE/pack/closure.lean" "$1" "$2" > "$3/.closure.txt"
"$3/.rebase" "$ADDR" "$3" < "$3/.closure.txt"
du -sh "$3"
