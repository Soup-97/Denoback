#!/bin/zsh
# Generates the app icon (Resources/AppIcon.icns) and menu bar icon from the SVGs.
set -euo pipefail
cd "$(dirname "$0")"
python3 generate.py
TMP=$(mktemp -d); trap 'rm -rf $TMP' EXIT
swiftc -O render.swift -o $TMP/render
SET=$TMP/AppIcon.iconset; mkdir -p $SET
for s in 16 32 128 256 512; do
  $TMP/render icon.svg $SET/icon_${s}x${s}.png $s
  $TMP/render icon.svg $SET/icon_${s}x${s}@2x.png $((s*2))
done
iconutil -c icns $SET -o ../Resources/AppIcon.icns
# Menu bar: template image (white), macOS tints it
$TMP/render mark-white.svg ../Resources/MenuBarIcon.png 18
$TMP/render mark-white.svg ../Resources/MenuBarIcon@2x.png 36
$TMP/render logo.svg logo.png 940 256
$TMP/render icon.svg icon-1024.png 1024
echo "Icons done"
