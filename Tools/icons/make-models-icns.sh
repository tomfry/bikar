#!/bin/zsh
# Draws the Bikar Models icon (models-icon.swift) and writes it as Tools/ModelViewer/AppIcon.icns, every size macOS uses.
# Usage: Tools/icons/make-models-icns.sh
set -e
cd "$(dirname "$0")/../.."
work=$(mktemp -d)
swift Tools/icons/models-icon.swift "$work/models-1024.png" >/dev/null
mkdir "$work/AppIcon.iconset"
for s in 16 32 128 256 512; do
  sips -z $s $s "$work/models-1024.png" --out "$work/AppIcon.iconset/icon_${s}x${s}.png" >/dev/null
  sips -z $((s * 2)) $((s * 2)) "$work/models-1024.png" --out "$work/AppIcon.iconset/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$work/AppIcon.iconset" -o Tools/ModelViewer/AppIcon.icns
rm -rf "$work"
echo "Tools/ModelViewer/AppIcon.icns"
