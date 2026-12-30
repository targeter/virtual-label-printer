#!/usr/bin/env bash

set -euo pipefail

APP_NAME="VirtualLabelPrinter"
APP_DISPLAY_NAME="Virtual Label Printer"
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
APP_DIR="$DIST_DIR/$APP_DISPLAY_NAME.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
FRAMEWORKS_DIR="$CONTENTS_DIR/Frameworks"
SPARKLE_DIR="$ROOT_DIR/.build/artifacts/sparkle/Sparkle"
ZIP_PATH="$DIST_DIR/$APP_DISPLAY_NAME.zip"

rm -rf "$APP_DIR" "$ZIP_PATH"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR" "$FRAMEWORKS_DIR"

swift build -c release --product "$APP_NAME" --package-path "$ROOT_DIR"
BIN_DIR="$(swift build -c release --show-bin-path --package-path "$ROOT_DIR")"

cp "$BIN_DIR/$APP_NAME" "$MACOS_DIR/$APP_NAME"
ditto "$SPARKLE_DIR/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework" "$FRAMEWORKS_DIR/Sparkle.framework"
cp "$ROOT_DIR/App/Resources/Info.plist" "$CONTENTS_DIR/Info.plist"
if [[ -n "${RELEASE_VERSION:-}" ]]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $RELEASE_VERSION" "$CONTENTS_DIR/Info.plist"
  /usr/libexec/PlistBuddy -c "Set :CFBundleVersion ${RELEASE_BUILD_NUMBER:?Set RELEASE_BUILD_NUMBER}" "$CONTENTS_DIR/Info.plist"
fi
if [[ -f "$ROOT_DIR/App/Resources/AppIcon.icns" ]]; then
  cp "$ROOT_DIR/App/Resources/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"
fi
chmod +x "$MACOS_DIR/$APP_NAME"

if [[ -n "${CODESIGN_IDENTITY:-}" ]]; then
  sign_args=(--force --sign "$CODESIGN_IDENTITY")
  if [[ "$CODESIGN_IDENTITY" == "Developer ID Application: "* ]]; then
    sign_args+=(--options runtime --timestamp)
  fi

  sparkle_version="$FRAMEWORKS_DIR/Sparkle.framework/Versions/Current"
  for helper in "$sparkle_version/Autoupdate" "$sparkle_version/Updater.app" "$sparkle_version/XPCServices/"*.xpc; do
    codesign "${sign_args[@]}" --preserve-metadata=entitlements "$helper"
  done
  codesign "${sign_args[@]}" "$sparkle_version"
  codesign "${sign_args[@]}" "$APP_DIR"
fi

ditto -c -k --sequesterRsrc --keepParent "$APP_DIR" "$ZIP_PATH"

printf "Built app bundle: %s\n" "$APP_DIR"
printf "Built zip archive: %s\n" "$ZIP_PATH"
