#!/usr/bin/env bash
# Lean 4.37.0 for iOS arm64: mobile/out/{iphoneos,iphonesimulator}/{lib,include}
# usage: build-lean-ios.sh [iphoneos|iphonesimulator ...]   (default: both)
source "$(dirname "${BASH_SOURCE[0]}")/build-common.sh"
IOS_MIN=${IOS_MIN:-14.0}
fetch_sources
[ -n "${SKIP_GEN_C:-}" ] || "$MOBILE/gen-c.sh" "$WORK/c"
[ $# -gt 0 ] || set -- iphonesimulator iphoneos
for sdk in "$@"; do
  sysroot=$(xcrun --sdk "$sdk" --show-sdk-path)
  suffix=
  [ "$sdk" = iphonesimulator ] && suffix=-simulator
  CC=$(xcrun --sdk "$sdk" -f clang)
  CXX=$CC++
  AR=$LEAN_TOOLCHAIN_DIR/bin/llvm-ar # Apple's ar has no response files
  RANLIB=$(xcrun -f ranlib)
  PLATFORM_TARGET=arm64-apple-ios$IOS_MIN$suffix
  TFLAGS="-target $PLATFORM_TARGET -isysroot $sysroot"
  DEFS="-DLEAN_NO_PROCESS -DLEAN_NO_OPENSSL"
  GMP_HOST=aarch64-apple-darwin
  CMAKE_TARGET_ARGS=(-DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_SYSROOT="$sdk" -DCMAKE_OSX_ARCHITECTURES=arm64
    -DCMAKE_OSX_DEPLOYMENT_TARGET="$IOS_MIN")
  SHARED=libleanshared.dylib
  L=$MOBILE/out/$sdk/lib
  LIBS="-Wl,-force_load,$L/libInit.a -Wl,-force_load,$L/libStd.a -Wl,-force_load,$L/libLean.a -Wl,-force_load,$L/libleancpp.a $L/libcadical.a $L/libgmp.a $L/libuv.a"
  SHARED_LDFLAGS="-install_name @rpath/libleanshared.dylib"
  build_target "$sdk"
done
