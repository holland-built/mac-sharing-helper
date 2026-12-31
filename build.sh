#!/bin/bash
# Builds and signs "Mac Sharing Helper.app" into build/. Does not open or install it.
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release
app="build/Mac Sharing Helper.app"
mkdir -p "$app/Contents/MacOS"
cp Info.plist "$app/Contents/Info.plist"
cp "$(swift build -c release --show-bin-path)/MacSharingHelper" "$app/Contents/MacOS/"
codesign --force --options runtime --entitlements entitlements.plist --sign "${SIGN_AS:--}" "$app"
codesign --verify --strict "$app"
echo "Built $app"
