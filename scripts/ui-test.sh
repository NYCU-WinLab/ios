#!/bin/bash
# Runs the UI tests on one simulator against scripts/mock-portal.py (made-up people only), in light and dark, and
# exports their screenshots and a screen recording of each run to build/shots/<appearance>/.
# CI runs it on every pull request; on a Mac: SIM=<udid> scripts/ui-test.sh. APPEARANCES=light runs one;
# TEST_ARGS adds xcodebuild flags, such as -only-testing:WinLabUITests/ChatTests/testFilePreview -test-iterations 20.
# TEST_GROUP=app runs the tests that stay in the app, system every other one (a new test class is in system until it
# is listed here), so CI runs them on two Macs. PRODUCTS=<dir> tests a build made elsewhere (build-for-testing).
set -euo pipefail
cd "$(dirname "$0")/.."
in_app=(ChatTests ComposerTests TabBarTests TabsTests)
group=()
case ${TEST_GROUP:-all} in
  all) ;;
  app) group=("${in_app[@]/#/-only-testing:WinLabUITests/}") ;;
  system) group=("${in_app[@]/#/-skip-testing:WinLabUITests/}") ;;
  *) echo "TEST_GROUP is app, system or all" >&2; exit 2 ;;
esac
SIM=${SIM:-$(xcrun simctl list devices available -j | python3 -c '
import json, sys
phones = [d for runtime, ds in json.load(sys.stdin)["devices"].items() if "iOS" in runtime
          for d in ds if d["name"].startswith("iPhone") and "Pro" in d["name"] and "Max" not in d["name"]]
print(phones[-1]["udid"])')}
xcrun simctl boot "$SIM" 2>/dev/null || true
xcrun simctl bootstatus "$SIM" -b >/dev/null
# The keyboard's first showing explains slide-to-type over the field: mark it seen.
xcrun simctl spawn "$SIM" defaults write com.apple.keyboard.preferences DidShowContinuousPathIntroduction -bool true || true
# The first launch of Photos (its sample library) and of Shortcuts outlasts XCTest's launch timeout: start them here.
if [ "${TEST_GROUP:-all}" != app ]; then
  for warm in com.apple.mobileslideshow com.apple.shortcuts; do
    xcrun simctl launch "$SIM" $warm >/dev/null && sleep 20 && xcrun simctl terminate "$SIM" $warm || true
  done
fi
SIM=$SIM python3 scripts/mock-portal.py 8765 &
mock=$!
trap 'kill $mock 2>/dev/null; xcrun simctl shutdown "$SIM" 2>/dev/null || true' EXIT
if [ -z "${PRODUCTS:-}" ]; then
  xcodegen generate -q
  xcodebuild -project WinLab.xcodeproj -scheme WinLab -destination "id=$SIM" -derivedDataPath build/dd \
    CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= build-for-testing -quiet
  PRODUCTS=build/dd/Build/Products
fi
run=$(ls "$PRODUCTS"/*.xctestrun)
status=0
for appearance in ${APPEARANCES:-light dark}; do
  out=build/shots/$appearance
  rm -rf "$out" "build/$appearance.xcresult" && mkdir -p "$out"
  # A change of appearance, even back to the same one: on a fresh simulator that never changed it, Control Center's
  # gallery stays empty, the system's own controls included (3 of 3 light runs, 0 of 3 dark).
  for look in dark light "$appearance"; do xcrun simctl ui "$SIM" appearance $look; sleep 1; done
  xcrun simctl uninstall "$SIM" tw.winlab.app 2>/dev/null || true
  xcrun simctl io "$SIM" recordVideo --force "$out/run.mov" &
  video=$!
  sleep 2
  xcodebuild test-without-building -xctestrun "$run" -destination "id=$SIM" \
    -resultBundlePath "build/$appearance.xcresult" -quiet ${group[@]+"${group[@]}"} ${TEST_ARGS:-} || status=1
  kill -INT $video && wait $video || true
  # What iOS's widget service did with the app: when the galleries miss the app's controls, only this says why.
  xcrun simctl spawn "$SIM" log show --last 40m --style compact --info --predicate \
    'process == "chronod" AND (eventMessage CONTAINS[c] "winlab" OR messageType >= 16)' 2>/dev/null \
    | grep -E '^20' | cut -c1-400 | gzip > "$out/widget-service.txt.gz" || true
  # -quiet hides why a test failed: print each failure.
  xcrun xcresulttool get test-results summary --path "build/$appearance.xcresult" 2>/dev/null | python3 -c '
import json, sys
for f in json.load(sys.stdin).get("testFailures", []):
    print("FAILED", f.get("testName"), f.get("failureText"))' || true
  xcrun xcresulttool export attachments --path "build/$appearance.xcresult" --output-path "$out" >/dev/null || true
  # Keep the screenshots, each named after its attachment (0-sign-in.png, 1-list.png, ...); drop what XCTest adds
  # on a failure (debug descriptions), whose names a CI artifact cannot hold.
  python3 - "$out" <<'PY'
import json, os, re, sys
out = sys.argv[1]
for test in json.load(open(os.path.join(out, "manifest.json"))):
    for a in test.get("attachments", []):
        name = a.get("suggestedHumanReadableName", "").split("_")[0]
        path = os.path.join(out, a["exportedFileName"])
        if re.fullmatch(r"\d+-[a-z-]+-tree", name):
            os.replace(path, os.path.join(out, name + ".txt"))
        elif re.fullmatch(r"\d+-[a-z-]+", name):
            os.replace(path, os.path.join(out, name + ".png"))
        elif os.path.exists(path):
            os.remove(path)
PY
done
exit $status
