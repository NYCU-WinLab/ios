#!/bin/bash
# Archives a release build and uploads it to TestFlight. UPLOAD=0 exports the .ipa to build/export
# instead, to check signing and entitlements without sending anything to Apple. METHOD=release-testing
# (with UPLOAD=0) exports an ad hoc build for the team's registered iPhones: production APNs on a real
# phone before TestFlight (`xcrun devicectl device install app --device <udid> build/export/WinLab.ipa`).
# The build number goes up by itself (App Store Connect manages it); the version is MARKETING_VERSION
# in project.yml. Signing uses the App Store Connect API key, as in device.sh.
set -euo pipefail
cd "$(dirname "$0")/.."
: "${WINLAB_TEAM:?set WINLAB_TEAM to the Apple team id}"
source scripts/asc-key.sh
destination=upload
[ "${UPLOAD:-1}" = 0 ] && destination=export
method=${METHOD:-app-store-connect}
cat > "$key_dir/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>method</key><string>$method</string>
<key>destination</key><string>$destination</string>
<key>teamID</key><string>$WINLAB_TEAM</string>
<key>signingStyle</key><string>automatic</string>
</dict></plist>
PLIST
# Only an App Store Connect upload may raise the build number by itself.
if [ "$method" = app-store-connect ]; then
  /usr/libexec/PlistBuddy -c "Add :manageAppVersionAndBuildNumber bool true" "$key_dir/ExportOptions.plist"
fi
xcodegen generate -q
xcodebuild -project WinLab.xcodeproj -scheme WinLab -configuration Release -destination 'generic/platform=iOS' \
  -archivePath "$key_dir/WinLab.xcarchive" -derivedDataPath "$HOME/Library/Caches/winlab-ios-archive" \
  DEVELOPMENT_TEAM="$WINLAB_TEAM" "${auth[@]}" -quiet archive
xcodebuild -exportArchive -archivePath "$key_dir/WinLab.xcarchive" -exportOptionsPlist "$key_dir/ExportOptions.plist" \
  -exportPath build/export "${auth[@]}"
