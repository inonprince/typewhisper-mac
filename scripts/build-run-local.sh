#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
SCHEME="TypeWhisper"
SONIOX_SCHEME="SonioxPlugin"
PROJECT="TypeWhisper.xcodeproj"
APP_NAME="TypeWhisper"
SONIOX_BUNDLE_NAME="SonioxPlugin.bundle"
BUILD_DIR="$PROJECT_DIR/build-run-local"
DESTINATION="platform=macOS,arch=arm64"

echo "=== TypeWhisper Local Optimized Build ==="
echo "Configuration: Release"
echo "Signing: Xcode project settings"
echo ""

rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR"

echo "--- Resolving Swift packages ---"
xcodebuild -resolvePackageDependencies \
  -project "$PROJECT_DIR/$PROJECT" \
  -scheme "$SCHEME"

echo "--- Building Release for local run ---"
set -o pipefail
xcodebuild -project "$PROJECT_DIR/$PROJECT" \
  -scheme "$SCHEME" \
  -configuration Release \
  -derivedDataPath "$BUILD_DIR" \
  -destination "$DESTINATION" | tee "$BUILD_DIR/build.log"

bash "$PROJECT_DIR/scripts/check_first_party_warnings.sh" "$BUILD_DIR/build.log"

APP_PATH="$BUILD_DIR/Build/Products/Release/$APP_NAME.app"

if [ ! -d "$APP_PATH" ]; then
  echo "ERROR: App not found at $APP_PATH"
  exit 1
fi

echo "--- Building Soniox plugin for local run ---"
xcodebuild -project "$PROJECT_DIR/$PROJECT" \
  -scheme "$SONIOX_SCHEME" \
  -configuration Release \
  -derivedDataPath "$BUILD_DIR" \
  -destination "$DESTINATION" | tee "$BUILD_DIR/soniox-plugin-build.log"

bash "$PROJECT_DIR/scripts/check_first_party_warnings.sh" "$BUILD_DIR/soniox-plugin-build.log"

SONIOX_BUNDLE_PATH="$BUILD_DIR/Build/Products/Release/$SONIOX_BUNDLE_NAME"

if [ ! -d "$SONIOX_BUNDLE_PATH" ]; then
  echo "ERROR: Soniox plugin not found at $SONIOX_BUNDLE_PATH"
  exit 1
fi

echo ""
echo "=== Done ==="
echo "App: $APP_PATH"
echo "Soniox plugin: $SONIOX_BUNDLE_PATH"
