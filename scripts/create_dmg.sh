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
  -destination "platform=macOS,arch=arm64" \
  STRIP_INSTALLED_PRODUCT=YES \
  COPY_PHASE_STRIP=YES \
  DEAD_CODE_STRIPPING=YES \
  clean build \
  CONFIGURATION_BUILD_DIR="$BUILD_DIR" \
  "$@" \
  -quiet

if [ ! -d "$APP_PATH" ]; then
    echo "Error: Build failed. Application not found at $APP_PATH"
    exit 1
fi

echo "=== Creating DMG ==="

# Remove existing DMG if it exists
rm -f "$DMG_PATH"

# Create a staging directory
STAGING_DIR="$BUILD_DIR/dmg_stage"
echo "Preparing staging directory..."
rm -rf "$STAGING_DIR"
mkdir -p "$STAGING_DIR"

# Copy the app to the staging directory
cp -R "$APP_PATH" "$STAGING_DIR/"

# Add the Applications symlink inside the staging directory for drag-and-drop installation
echo "Adding Applications folder symlink..."
ln -s /Applications "$STAGING_DIR/Applications"

# Create a compressed DMG directly from the staging directory
echo "Creating compressed DMG..."
hdiutil create -volname "$APP_NAME" -srcfolder "$STAGING_DIR" -ov -format UDZO -imagekey zlib-level=9 "$DMG_PATH"

# Clean up staging directory
rm -rf "$STAGING_DIR"

echo "=== Success ==="
echo "DMG created at: $DMG_PATH"
