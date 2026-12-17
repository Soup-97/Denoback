#!/bin/zsh
# Builds Denoback.app in build.noindex/ (release, ad-hoc signed). Spotlight skips folders ending in .noindex.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release
BIN="$(swift build -c release --show-bin-path)/Denoback"

APP=build.noindex/Denoback.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN" "$APP/Contents/MacOS/Denoback"

# SwiftPM records the deployment target (14.0) as the SDK version. macOS then treats the app as old
# and draws it in the old style instead of Liquid Glass, so write the real SDK version.
SDK_VERSION="$(xcrun --sdk macosx --show-sdk-version)"
vtool -set-build-version macos 14.0 "$SDK_VERSION" -replace \
  -output "$APP/Contents/MacOS/Denoback" "$APP/Contents/MacOS/Denoback"
cp Resources/Info.plist "$APP/Contents/Info.plist"
mkdir -p "$APP/Contents/Resources"
cp Resources/AppIcon.icns Resources/MenuBarIcon.png Resources/MenuBarIcon@2x.png "$APP/Contents/Resources/"

# Bake in the community server (not changeable in the app), e.g.:
#   DENOBACK_SERVER_URL=https://denoback.example.com ./scripts/build-app.sh
if [[ -n "${DENOBACK_SERVER_URL:-}" ]]; then
  /usr/libexec/PlistBuddy -c "Add :DenobackServerURL string $DENOBACK_SERVER_URL" "$APP/Contents/Info.plist"
  echo "Community server: $DENOBACK_SERVER_URL"
fi
codesign --force --sign - "$APP" >/dev/null
echo "Built: $PWD/$APP"
