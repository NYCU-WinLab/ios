#!/bin/bash
# Generates the Xcode project and builds the app for a simulator on this Mac.
# The signing team comes from WINLAB_TEAM (Loki's Apple team id), never from the repo.
set -euo pipefail
cd "$(dirname "$0")/.."
: "${WINLAB_TEAM:?set WINLAB_TEAM to the Apple team id}"
SIM=${SIM:-$(xcrun simctl list devices booted -j | python3 -c 'import json,sys;d=[x for v in json.load(sys.stdin)["devices"].values() for x in v];print(d[0]["udid"] if d else "")')}
: "${SIM:?boot a simulator first}"
xcodegen generate -q
xcodebuild -project WinLab.xcodeproj -scheme WinLab -destination "platform=iOS Simulator,id=$SIM" \
  -derivedDataPath build -allowProvisioningUpdates DEVELOPMENT_TEAM="$WINLAB_TEAM" build -quiet
xcrun simctl install "$SIM" build/Build/Products/Debug-iphonesimulator/WinLab.app
xcrun simctl launch "$SIM" tw.winlab.app
