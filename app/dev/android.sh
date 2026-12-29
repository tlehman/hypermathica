#!/bin/sh
# Builds an APK with the kernel and Mathlib in it, for arm64. usage: dev/android.sh KEYSTORE ALIAS [apksigner options]
# Needs ../mobile/out/android-arm64 (build-lean-android.sh, build-kernel.sh, kernel.tar.zst; see ../mobile/README.md).
set -e
KEYS=$(cd "$(dirname "$1")" && pwd)/$(basename "$1") ALIAS=$2
shift 2
cd "$(dirname "$0")/.."
export ANDROID_HOME="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
export NDK_HOME="${NDK_HOME:-$(ls -d "$ANDROID_HOME"/ndk/* | sort -V | tail -1)}"
TOOLS=$(ls -d "$ANDROID_HOME"/build-tools/* | sort -V | tail -1)
K=../mobile/out/android-arm64
mkdir -p $K/jniLibs/arm64-v8a
cp $K/lib/libleanshared.so $K/libhyperkernel.so $K/jniLibs/arm64-v8a/
PATH="$(dirname "$(rustup which cargo)"):$PATH" bunx --bun tauri android build --apk --target aarch64 --ci
OUT=src-tauri/gen/android/app/build/outputs/apk/universal/release
# Mathlib goes in here: it is compressed already, and too big for the Android build
W=$OUT/pack; rm -rf $W; mkdir -p $W/assets
ln "$K/kernel.tar.zst" $W/assets/ || cp "$K/kernel.tar.zst" $W/assets/
cp $OUT/app-universal-release-unsigned.apk $W/app.apk
(cd $W && zip -q -0 app.apk assets/kernel.tar.zst)
"$TOOLS/zipalign" -f -P 16 4 $W/app.apk $OUT/hypermathica.apk
rm -rf $W
"$TOOLS/apksigner" sign --ks "$KEYS" --ks-key-alias "$ALIAS" "$@" $OUT/hypermathica.apk
ls -la $OUT/hypermathica.apk
