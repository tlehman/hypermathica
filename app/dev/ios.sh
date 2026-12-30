#!/bin/sh
# Builds the app, signs it and installs it on an iPhone. usage: dev/ios.sh UDID TEAM
# TEAM is the ID of your team at Apple. The phone needs Developer Mode, and Xcode your account.
set -e
cd "$(dirname "$0")/.."
bun run build
cd src-tauri
PATH="$(dirname "$(rustup which cargo)"):$PATH" IPHONEOS_DEPLOYMENT_TARGET=15.0 \
  cargo build --lib --release --target aarch64-apple-ios --features tauri/custom-protocol
cd gen/apple
mkdir -p Externals/arm64/release
cp ../../target/aarch64-apple-ios/release/libhypermathica_lib.a Externals/arm64/release/libapp.a
# DEST="generic/platform=iOS" builds while the phone is away
xcodebuild -quiet -project hypermathica.xcodeproj -scheme hypermathica_iOS -configuration release \
  -destination "${DEST:-id=$1}" -derivedDataPath build -allowProvisioningUpdates -allowProvisioningDeviceRegistration \
  HM_PREBUILT=1 DEVELOPMENT_TEAM="$2" CODE_SIGN_STYLE=Automatic build
xcrun devicectl device install app --device "$1" build/Build/Products/release-iphoneos/Hypermathica.app
