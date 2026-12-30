#!/bin/zsh
set -e

PROJECT_DIR="$(cd -- "$(dirname -- "$0")" && pwd)"
APP_BUNDLE="$PROJECT_DIR/build/Universal Magic Mouse Pro.app"
MACOS_DIR="$APP_BUNDLE/Contents/MacOS"
RESOURCES_DIR="$APP_BUNDLE/Contents/Resources"

mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$PROJECT_DIR/Info.plist" "$APP_BUNDLE/Contents/Info.plist"

if [ -f "$PROJECT_DIR/AppIcon.icns" ]; then
    cp "$PROJECT_DIR/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"
fi

swiftc \
    -O \
    -target "$(uname -m)-apple-macosx13.0" \
    -F /System/Library/PrivateFrameworks \
    -framework Cocoa \
    -framework SwiftUI \
    -framework CoreGraphics \
    -framework ApplicationServices \
    -framework IOKit \
    -framework SkyLight \
    "$PROJECT_DIR/Sources/HIDDeviceManager.swift" \
    "$PROJECT_DIR/Sources/Models.swift" \
    "$PROJECT_DIR/Sources/SystemActions.swift" \
    "$PROJECT_DIR/Sources/MouseEventEngine.swift" \
    "$PROJECT_DIR/Sources/SettingsView.swift" \
    "$PROJECT_DIR/Sources/main.swift" \
    -o "$MACOS_DIR/UniversalMagicMousePro"

codesign --force --deep --sign - "$APP_BUNDLE"
echo "Build successful: $APP_BUNDLE"
