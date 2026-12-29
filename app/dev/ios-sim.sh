#!/bin/sh
# Builds the app for an iOS simulator and installs it. usage: dev/ios-sim.sh UDID
# (`tauri ios build` wants the newest simulator installed; this takes any that is there.)
set -e
cd "$(dirname "$0")/../src-tauri"
[ -f ../dist/index.html ] || (cd .. && bun run build)
PATH="$(dirname "$(rustup which cargo)"):$PATH" IPHONEOS_DEPLOYMENT_TARGET=15.0 \
  cargo build --lib --release --target aarch64-apple-ios-sim --features tauri/custom-protocol
cd gen/apple
mkdir -p Externals/arm64/release
cp ../../target/aarch64-apple-ios-sim/release/libhypermathica_lib.a Externals/arm64/release/libapp.a
xcodebuild -quiet -project hypermathica.xcodeproj -scheme hypermathica_iOS -configuration release \
  -destination "id=$1" -derivedDataPath build HM_PREBUILT=1 CODE_SIGN_IDENTITY=- build
xcrun simctl install "$1" build/Build/Products/release-iphonesimulator/Hypermathica.app
