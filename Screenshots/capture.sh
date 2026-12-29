#!/bin/sh
# Rebuilds the README screenshots with sample data (needs Screen Recording for your terminal).
# The screen must be unlocked. Nothing here reads your devices, password or history.
set -e
cd "$(dirname "$0")/.."
OUT=build-demo/NearlockDemo.app
rm -rf build-demo && mkdir -p "$OUT/Contents/MacOS" "$OUT/Contents/Resources"
swiftc -D DEMO -parse-as-library -swift-version 5 -target arm64-apple-macos26.0 Sources/*.swift Screenshots/Demo.swift -o "$OUT/Contents/MacOS/Nearlock" -lsqlite3
cp Info.plist "$OUT/Contents/"
plutil -replace CFBundleIdentifier -string local.nearlock.demo "$OUT/Contents/Info.plist"
swift icon.swift build-demo/AppIcon.iconset && iconutil -c icns build-demo/AppIcon.iconset -o "$OUT/Contents/Resources/AppIcon.icns"
codesign --force --sign - "$OUT"
swiftc Screenshots/window.swift -o build-demo/window
for page in "home:Home" "device:My Device" "distance:Distance & Timing" "behaviour:Behaviour" "activity:Activity" "setup:Setup & Help"; do
  pkill -f NearlockDemo.app || true; sleep 1
  open -n "$OUT" --args -startPage "${page#*:}"; sleep 4
  screencapture -x -R "$(build-demo/window "$(pgrep -f NearlockDemo.app)" 40)" "docs/${page%%:*}.png"
done
