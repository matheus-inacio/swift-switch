#!/bin/bash

# Stop on errors
set -e

# Get the script directory and move to the project root
DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" && pwd )"
PROJECT_ROOT="$(dirname "$DIR")"
cd "$PROJECT_ROOT"

APP_NAME="SwiftSwitch"
BUILD_DIR="$PROJECT_ROOT/build/Release"
APP_PATH="$BUILD_DIR/$APP_NAME.app"
DMG_NAME="${APP_NAME}.dmg"
DMG_PATH="$PROJECT_ROOT/build/$DMG_NAME"
TEMP_DMG="$PROJECT_ROOT/build/temp_${APP_NAME}.dmg"

echo "=== Building $APP_NAME for Release ==="
# Build the application using xcodebuild
xcodebuild \
  -project "${APP_NAME}.xcodeproj" \
  -scheme "${APP_NAME}" \
  -configuration Release \
  clean build \
  CONFIGURATION_BUILD_DIR="$BUILD_DIR" \
  -quiet

if [ ! -d "$APP_PATH" ]; then
    echo "Error: Build failed. Application not found at $APP_PATH"
    exit 1
fi

echo "=== Creating DMG ==="

# Remove existing DMG and temporary files if they exist
rm -f "$DMG_PATH"
rm -f "$TEMP_DMG"

# Create a temporary read-write DMG
echo "Creating temporary DMG..."
hdiutil create -volname "$APP_NAME" -srcfolder "$APP_PATH" -ov -format UDRW "$TEMP_DMG"

# Mount the temporary DMG
echo "Mounting temporary DMG..."
DEVICE=$(hdiutil attach -readwrite -noverify -noautoopen "$TEMP_DMG" | egrep '^/dev/' | sed 1q | awk '{print $1}')

# Wait a moment to ensure it's fully mounted
sleep 2

# Add the Applications symlink inside the DMG for drag-and-drop installation
echo "Adding Applications folder symlink..."
ln -s /Applications "/Volumes/$APP_NAME/Applications"

# Unmount the temporary DMG
echo "Unmounting temporary DMG..."
hdiutil detach "$DEVICE"

# Convert the temporary DMG to a compressed, read-only DMG
echo "Compressing DMG..."
hdiutil convert "$TEMP_DMG" -format UDZO -imagekey zlib-level=9 -o "$DMG_PATH"

# Clean up temporary DMG
rm -f "$TEMP_DMG"

echo "=== Success ==="
echo "DMG created at: $DMG_PATH"
