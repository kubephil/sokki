#!/bin/bash
# Builds Sokki for a simulator and runs Tests/ on it. Screenshots end up in
# build/shots. No microphone and no Mac link needed:
#   scripts/test.sh [xcodebuild's -only-testing:… flags]
# SOKKI_SIM: the simulator's name (default "iPhone 17 Pro").
# SOKKI_MODEL: a downloaded parakeet-ultra-coreml folder, so the dictation
# test doesn't fetch 630 MB again; without one it is skipped.
set -euo pipefail
cd "$(dirname "$0")/.."
SIM="${SOKKI_SIM:-iPhone 17 Pro}"
xcodegen --quiet
xcrun simctl boot "$SIM" 2>/dev/null || true
xcrun simctl bootstatus "$SIM" >/dev/null
xcodebuild build-for-testing -quiet -project Sokki.xcodeproj -scheme Sokki \
  -destination "platform=iOS Simulator,name=$SIM" -derivedDataPath build
APP=build/Build/Products/Debug-iphonesimulator/Sokki.app
xcrun simctl install "$SIM" "$APP"
ID="$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$APP/Info.plist")"
xcrun simctl privacy "$SIM" grant microphone "$ID"

SHARED="$(xcrun simctl get_app_container "$SIM" "$ID" "group.$ID")"
SKIP=()
if [[ -n "${SOKKI_MODEL:-}" ]]; then
  mkdir -p "$SHARED/models"
  [[ -d "$SHARED/models/parakeet-ultra-coreml" ]] || cp -R "$SOKKI_MODEL" "$SHARED/models/parakeet-ultra-coreml"
fi
[[ -d "$SHARED/models/parakeet-ultra-coreml" ]] || SKIP=(-skip-testing:SokkiUITests/SokkiUITests/test4_dictates)
# Words whose fix an earlier run undid stay as typed; test3 needs them fixed.
for p in "${SHARED%/Shared/*}"/Data/PluginKitPlugin/*/Library/Preferences/"$ID.keyboard.plist"; do
  [[ -f "$p" ]] && xcrun simctl spawn "$SIM" defaults delete "${p%.plist}" kept_words 2>/dev/null || true
done
# Text without anyone's voice or name in it.
say -v Samantha -o "$SHARED/sokki_test.wav" --file-format=WAVE --data-format=LEI16@16000 \
  "Hello, the meeting starts at ten tomorrow. Please bring the numbers."

rm -rf build/result.xcresult build/shots
STATUS=0
xcodebuild test-without-building -project Sokki.xcodeproj -scheme Sokki \
  -destination "platform=iOS Simulator,name=$SIM" -derivedDataPath build \
  -resultBundlePath build/result.xcresult ${SKIP[@]+"${SKIP[@]}"} "$@" || STATUS=$?
xcrun xcresulttool export attachments --path build/result.xcresult --output-path build/shots >/dev/null || true
exit $STATUS
