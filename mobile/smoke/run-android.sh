#!/usr/bin/env bash
# Builds the smoke test against mobile/out/android-arm64 and runs it over adb.
# usage: run-android.sh <adb-serial> <packed-olean-dir> <Module[+Module][,...]>
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
OUT=$(cd "$HERE/../out/android-arm64" && pwd)
TC=${LEAN_TOOLCHAIN_DIR:-$HOME/.elan/toolchains/leanprover--lean4---v4.37.0}
ANDROID_HOME=${ANDROID_HOME:-$HOME/Library/Android/sdk}
NDK=${ANDROID_NDK_HOME:-$(ls -d "$ANDROID_HOME"/ndk/* | sort -V | tail -1)}
ADB="$ANDROID_HOME/platform-tools/adb -s $1"
B=${SMOKE_BUILD:-$HERE/../.work/smoke}/android
D=/data/local/tmp/lean
P=$D/$(basename "$2")
mkdir -p "$B"
"$TC/bin/lean" -R "$HERE" -c "$B/Smoke.c" "$HERE/Smoke.lean"
CC="$(echo "$NDK"/toolchains/llvm/prebuilt/*/bin/clang) --target=aarch64-linux-android28 -O2 -w -Wl,-z,max-page-size=16384"
$CC -fPIC -shared -I"$OUT/include" -o "$B/libsmoke.so" "$HERE/smoke.c" "$B/Smoke.c" -L"$OUT/lib" -lleanshared
$CC -o "$B/launcher" "$HERE/launcher.c"
$ADB shell mkdir -p "$D"
$ADB push --sync "$OUT/lib/libleanshared.so" "$B/libsmoke.so" "$B/launcher" "$D/" | tail -1
$ADB push --sync "$2" "$D/" | tail -1
$ADB shell "getconf PAGESIZE; uname -rm; cd $D && LD_LIBRARY_PATH=$D ./launcher $P $3"
