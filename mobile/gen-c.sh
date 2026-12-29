#!/usr/bin/env bash
# Regenerate the C that Lean's own compiler emits for Init/Std/Lean, with the *released* host
# toolchain, and check each module's .ir against the one shipped in that toolchain.
#
# Every module can be compiled independently because the toolchain already contains all .oleans.
# usage: gen-c.sh <out-dir>     (JOBS=5, resumable)
set -euo pipefail
OUT=$(mkdir -p "$1" && cd "$1" && pwd)
TC=${LEAN_TOOLCHAIN_DIR:-$HOME/.elan/toolchains/leanprover--lean4---v4.37.0}
# `gen-c.sh <out-dir> Lake` does Lake, some of whose modules Mathlib uses
WHAT=${2:-Lean} SRC=$TC/src/lean; [ $WHAT = Lean ] || SRC=$SRC/lake
export TC OUT SRC
one() {
  p=${1%.lean}; m=${p//\//.}
  [ -s "$OUT/$p.c" ] && return 0
  t=$OUT/$p.tmp; mkdir -p "$(dirname "$t")"
  mod=false; [ -f "$TC/lib/lean/$p.ir" ] && mod=true
  printf '{"name":"%s","isModule":%s,"importArts":{},"dynlibs":[],"plugins":[],"options":{}}' "$m" "$mod" > "$t.json"
  # same flags as src/CMakeLists.txt gives the stage1 library build
  if ! (cd "$SRC" && "$TC/bin/lean" -j1 -s40000 -Dinterpreter.prefer_native=false -Dpp.rawOnError=true \
      --setup "$t.json" -o "$t.olean" -c "$t.c" "$p.lean") > "$t.log" 2>&1; then
    echo "FAILED $m"; tail -5 "$t.log"; return 1
  fi
  ref=olean; [ $mod = true ] && ref=ir
  cmp -s "$t.$ref" "$TC/lib/lean/$p.$ref" || { echo "MISMATCH $m.$ref"; echo "$m" >> "$OUT/mismatch.txt"; }
  mv "$t.c" "$OUT/$p.c"; rm -f "$t".*
}
export -f one
rm -f "$OUT/mismatch.txt"
cd "$SRC"
{ if [ $WHAT = Lean ]; then echo Init.lean; echo Std.lean; echo Lean.lean; find Init Std Lean -name '*.lean' | sort; else find Lake -name '*.lean' | sort; fi; } \
  | xargs -P "${JOBS:-5}" -n 1 bash -c 'one "$1"' _
echo "$(find "$OUT" -name '*.c' | wc -l | tr -d ' ') C files; mismatches: $( [ -f "$OUT/mismatch.txt" ] && wc -l < "$OUT/mismatch.txt" || echo 0)"
