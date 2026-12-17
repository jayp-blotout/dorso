#!/bin/bash
# Quick script to test DMG appearance without full release process

set -e

APP_NAME=$(grep '^APP_NAME=' build.sh | cut -d'"' -f2)
DISPLAY_NAME=$(grep '^DISPLAY_NAME=' build.sh | cut -d'"' -f2)

echo "Creating test DMG..."

# Unmount if already mounted
hdiutil detach /Volumes/"$DISPLAY_NAME" 2>/dev/null || true

# Remove old test DMG
rm -f build/$APP_NAME-test.dmg

# Make sure we have a built app
if [ ! -d "build/$APP_NAME.app" ]; then
    echo "Building app first..."
    ./build.sh
fi

# Create DMG with new layout
create-dmg \
    --volname "$DISPLAY_NAME" \
    --volicon "build/$APP_NAME.app/Contents/Resources/AppIcon.icns" \
    --background "assets/dmg-background.png" \
    --window-pos 200 120 \
    --window-size 654 444 \
    --icon-size 140 \
    --text-size 12 \
    --icon "$APP_NAME.app" 197 195 \
    --hide-extension "$APP_NAME.app" \
    --app-drop-link 473 195 \
    "build/$APP_NAME-test.dmg" \
    build/$APP_NAME.app

echo ""
echo "Test DMG created: build/$APP_NAME-test.dmg"
echo "Opening DMG to preview..."
open build/$APP_NAME-test.dmg
