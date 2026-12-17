#!/bin/bash
# Builds, signs and installs the app on a connected iPhone, then launches it (LAUNCH=0 skips the launch).
# DEVICE is the iPhone's UDID (`xcrun devicectl list devices`). Signing uses the App Store Connect
# API key, so Xcode needs no signed-in account: ASC_KEY is the .p8 file, or the keychain's
# kilo/app-store-connect is read when it is unset.
set -euo pipefail
cd "$(dirname "$0")/.."
: "${WINLAB_TEAM:?set WINLAB_TEAM to the Apple team id}"
: "${DEVICE:?set DEVICE to the iPhone UDID}"
source scripts/asc-key.sh
xcodegen generate -q
# Build products stay out of iCloud: its extended attributes break code signing.
build="$HOME/Library/Caches/winlab-ios-device"
xcodebuild -project WinLab.xcodeproj -scheme WinLab -destination "id=$DEVICE" -derivedDataPath "$build" \
  DEVELOPMENT_TEAM="$WINLAB_TEAM" -allowProvisioningDeviceRegistration "${auth[@]}" -quiet build
xcrun devicectl device install app --device "$DEVICE" "$build/Build/Products/Debug-iphoneos/WinLab.app"
if [ "${LAUNCH:-1}" = 1 ]; then xcrun devicectl device process launch --device "$DEVICE" tw.winlab.app; fi
