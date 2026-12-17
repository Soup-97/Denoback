#!/bin/zsh
# Builds Denoback.app and packs it as build/Denoback.zip for a GitHub release.
#   DENOBACK_SERVER_URL=https://your-server ./scripts/package-release.sh
set -euo pipefail
cd "$(dirname "$0")/.."
./scripts/build-app.sh
rm -f build/Denoback.zip
ditto -c -k --keepParent --sequesterRsrc build/Denoback.app build/Denoback.zip
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" build/Denoback.app/Contents/Info.plist)
echo "Release ready: build/Denoback.zip (version $VERSION, $(du -h build/Denoback.zip | cut -f1))"
echo "Publish:  gh release create v$VERSION build/Denoback.zip --title \"Denoback $VERSION\""
