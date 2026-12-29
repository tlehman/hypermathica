#!/usr/bin/env bash
# Compiles the kernel, with Mathlib and SymLean in it, into one library for a phone.
# usage: build-kernel.sh iphoneos|iphonesimulator|android-arm64
# Needs `lake build hyperkernel Mobile` in ../kernel, and out/<target> from build-lean-*.sh.
# Output: out/<target>/libhyperkernel.so or hyperkernel.framework. JOBS (5) compilers run at once.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
T=$1
L=$HERE/out/$T
O=${HM_MOBILE_WORK:-$HERE/.work}/kernel-$T
K=$(cd "$HERE/../kernel" && pwd)
mkdir -p "$O"
case $T in
  iphoneos) CC="$(xcrun --sdk iphoneos -f clang) -target arm64-apple-ios14.0 -isysroot $(xcrun --sdk iphoneos --show-sdk-path)" ;;
  iphonesimulator) CC="$(xcrun --sdk iphonesimulator -f clang) -target arm64-apple-ios14.0-simulator -isysroot $(xcrun --sdk iphonesimulator --show-sdk-path)" ;;
  android-arm64)
    NDK=${ANDROID_NDK_HOME:-$(ls -d "$HOME"/Library/Android/sdk/ndk/* | sort -V | tail -1)}
    CC="$(ls -d "$NDK"/toolchains/llvm/prebuilt/*/bin | head -1)/clang --target=aarch64-linux-android28"
    AR=${CC%/clang *}/llvm-ar ;;
  *) echo "unknown target $T" >&2; exit 2 ;;
esac
export CC CFLAGS="-I$L/include -O2 -DNDEBUG -fPIC -fvisibility=hidden -ffunction-sections -fdata-sections -ffp-contract=off -fstack-clash-protection -DLEAN_EXPORTING -w"

# the modules that are linked into the kernel for this computer, with Mobile in the place of Main
tr -d '"' < "$K/.lake/build/bin/hyperkernel.rsp" | grep '/ir/.*\.c\.o\.export$' | sed 's/\.o\.export$//; s#/ir/Main\.c$#/ir/Mobile.c#' > "$O/sources"
echo "$(wc -l < "$O/sources") modules"
compile() {
  o=$2/$(printf %s "${1#"$3"}" | tr '/' '_').o
  [ "$o" -nt "$1" ] || { $CC $CFLAGS -c "$1" -o "$o.tmp" && mv "$o.tmp" "$o"; }
  echo "$o" >> "$2/objects.$$"
}
export -f compile
rm -f "$O"/objects.*
xargs -P "${JOBS:-5}" -n 1 -I{} bash -c 'compile "$@"' _ {} "$O" "$K" < "$O/sources"
cat "$O"/objects.* > "$O/objects"
# Mathlib also refers to a few modules of Lake: an archive, from which the linker takes what it needs
W=${HM_MOBILE_WORK:-$HERE/.work}
"$HERE/gen-c.sh" "$W/lake" Lake
rm -f "$O"/objects.*; mkdir -p "$O/lake"
find "$W/lake" -name '*.c' | xargs -P "${JOBS:-5}" -n 1 -I{} bash -c 'compile "$@"' _ {} "$O/lake" "$W/lake"
rm -f "$O/libLake.a"
${AR:-ar} rcs "$O/libLake.a" "$O"/lake/*.o
$CC $CFLAGS -c "$HERE/bridge.c" -o "$O/bridge.o"
if [ "$T" = android-arm64 ]; then
  $CC -shared -o "$L/libhyperkernel.so" -Wl,-soname,libhyperkernel.so -Wl,-z,max-page-size=16384 -Wl,--gc-sections -Wl,-s \
    @"$O/objects" "$O/bridge.o" "$O/libLake.a" -L"$L/lib" -lleanshared -lm -llog
  ls -la "$L/libhyperkernel.so"
else
  $CC -dynamiclib -o "$L/libhyperkernel.dylib" -install_name @rpath/hyperkernel.framework/hyperkernel \
    -Wl,-filelist,"$O/objects" "$O/bridge.o" "$O/libLake.a" -Wl,-force_load,"$L/lib/libInit.a" -Wl,-force_load,"$L/lib/libStd.a" \
    -Wl,-force_load,"$L/lib/libLean.a" -Wl,-force_load,"$L/lib/libleancpp.a" "$L/lib/libcadical.a" "$L/lib/libgmp.a" "$L/lib/libuv.a" -lc++
  strip -x "$L/libhyperkernel.dylib"
  # iOS takes libraries as frameworks only
  F=$L/hyperkernel.framework
  rm -rf "$F"; mkdir -p "$F"; mv "$L/libhyperkernel.dylib" "$F/hyperkernel"
  cat > "$F/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.tobilehman.hyperkernel</string>
<key>CFBundleName</key><string>hyperkernel</string>
<key>CFBundleExecutable</key><string>hyperkernel</string>
<key>CFBundlePackageType</key><string>FMWK</string>
<key>CFBundleShortVersionString</key><string>0.1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>MinimumOSVersion</key><string>14.0</string>
</dict></plist>
P
  codesign --force --sign - "$F"
  ls -la "$F/hyperkernel"
fi
