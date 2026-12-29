#!/usr/bin/env bash
# Lean 4.37.0 for Android arm64-v8a: mobile/out/android-arm64/{lib,include}
# Env: ANDROID_NDK_HOME (default: newest under $ANDROID_HOME/ndk), ANDROID_API (28)
source "$(dirname "${BASH_SOURCE[0]}")/build-common.sh"
ANDROID_HOME=${ANDROID_HOME:-$HOME/Library/Android/sdk}
NDK=${ANDROID_NDK_HOME:-$(ls -d "$ANDROID_HOME"/ndk/* | sort -V | tail -1)}
API=${ANDROID_API:-28}
BIN=$(echo "$NDK"/toolchains/llvm/prebuilt/*/bin)
fetch_sources
[ -n "${SKIP_GEN_C:-}" ] || "$MOBILE/gen-c.sh" "$WORK/c"
CC=$BIN/clang
CXX=$BIN/clang++
AR=$BIN/llvm-ar
RANLIB=$BIN/llvm-ranlib
PLATFORM_TARGET=aarch64-linux-android$API
TFLAGS="--target=$PLATFORM_TARGET"
DEFS="-DLEAN_NO_OPENSSL"
GMP_HOST=aarch64-linux-android
CMAKE_TARGET_ARGS=(-DCMAKE_TOOLCHAIN_FILE="$NDK/build/cmake/android.toolchain.cmake"
  -DANDROID_ABI=arm64-v8a -DANDROID_PLATFORM="android-$API")
SHARED=libleanshared.so
L=$MOBILE/out/android-arm64/lib
LIBS="-Wl,--whole-archive $L/libInit.a $L/libStd.a $L/libLean.a $L/libleancpp.a -Wl,--no-whole-archive $L/libcadical.a $L/libgmp.a $L/libuv.a -static-libstdc++ -ldl -lm -llog"
# 16 KB pages; -Bsymbolic: Lean calls itself directly rather than through the PLT
SHARED_LDFLAGS="-Wl,-soname,libleanshared.so -Wl,-z,max-page-size=16384 -Wl,-Bsymbolic -Wl,--no-undefined -Wl,--exclude-libs,libc++_static.a:libc++abi.a:libunwind.a -Wl,-s"
build_target android-arm64
