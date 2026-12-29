#!/bin/sh
# Builds build/Nearlock.app (Apple Silicon, macOS 26 or newer).
set -e
cd "$(dirname "$0")"
swiftc Sources/Engine.swift Tests/main.swift -o "${TMPDIR:-/tmp}/nearlock-tests" && "${TMPDIR:-/tmp}/nearlock-tests"
APP=build/Nearlock.app
rm -rf build && mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" build/AppIcon.iconset
swiftc -O -whole-module-optimization -parse-as-library -swift-version 5 -target arm64-apple-macos26.0 Sources/*.swift -o "$APP/Contents/MacOS/Nearlock" -lsqlite3
swift icon.swift build/AppIcon.iconset && iconutil -c icns build/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"
cp Info.plist "$APP/Contents/"
cp LICENSE "$APP/Contents/Resources/"
codesign --force --options runtime --sign "${SIGN_ID:--}" "$APP"
codesign --verify --strict "$APP" && echo "Built $APP"
