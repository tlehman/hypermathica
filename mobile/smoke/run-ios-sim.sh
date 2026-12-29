#!/usr/bin/env bash
# Builds the smoke test against mobile/out/iphonesimulator and runs it on a booted simulator.
# usage: run-ios-sim.sh <booted-udid> <packed-olean-dir> <Module[+Module][,...]> [static|shared]
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
OUT=$HERE/../out/iphonesimulator
OUT=$(cd "$OUT" && pwd)
TC=${LEAN_TOOLCHAIN_DIR:-$HOME/.elan/toolchains/leanprover--lean4---v4.37.0}
MODE=${4:-shared}
STRIPFLAGS=${STRIPFLAGS--x} # STRIPFLAGS= strips all: see README, that breaks a static link
B=${SMOKE_BUILD:-$HERE/../.work/smoke}/ios-$MODE
mkdir -p "$B"
"$TC/bin/lean" -R "$HERE" -c "$B/Smoke.c" "$HERE/Smoke.lean"
CC="$(xcrun --sdk iphonesimulator -f clang) -target arm64-apple-ios14.0-simulator -isysroot $(xcrun --sdk iphonesimulator --show-sdk-path)"
if [ "$MODE" = static ]; then
  # -force_load + -export_dynamic keep every compiled Lean definition findable by dlsym
  LINK="-Wl,-export_dynamic"
  for l in Init Std Lean leancpp; do LINK="$LINK -Wl,-force_load,$OUT/lib/lib$l.a"; done
  LINK="$LINK $OUT/lib/libcadical.a $OUT/lib/libgmp.a $OUT/lib/libuv.a -lc++"
else
  LINK="-L$OUT/lib -lleanshared -Wl,-rpath,$OUT/lib"
fi
$CC -O2 -w -I"$OUT/include" -o "$B/smoke" "$HERE/smoke.c" "$B/Smoke.c" $LINK
[ "$MODE" = static ] && xcrun strip $STRIPFLAGS "$B/smoke" # what Xcode does to a release app
ls -lh "$B/smoke"
xcrun simctl spawn "$1" "$B/smoke" "$2" "$3"
