#!/bin/zsh
# Draws the Bikar Maps icon (maps-icon.swift) and writes every size the app needs into BikarMaps/Assets.xcassets:
# MapsIcon.appiconset (the Mac's 16–1024 px) and WelcomeIcon.imageset (the welcome screen's picture).
# Usage: Tools/icons/make-maps-icon.sh
set -e
cd "$(dirname "$0")/../.."
work=$(mktemp -d)
swift Tools/icons/maps-icon.swift "$work/maps-1024.png" >/dev/null
icons=BikarMaps/Assets.xcassets/MapsIcon.appiconset
welcome=BikarMaps/Assets.xcassets/WelcomeIcon.imageset
mkdir -p "$icons" "$welcome"
find "$icons" "$welcome" -name "*.png" -delete
images=""
for s in 16 32 128 256 512; do
  sips -z $s $s "$work/maps-1024.png" --out "$icons/icon_${s}.png" >/dev/null
  sips -z $((s * 2)) $((s * 2)) "$work/maps-1024.png" --out "$icons/icon_${s}@2x.png" >/dev/null
  images="$images    { \"filename\" : \"icon_${s}.png\", \"idiom\" : \"mac\", \"scale\" : \"1x\", \"size\" : \"${s}x${s}\" },
    { \"filename\" : \"icon_${s}@2x.png\", \"idiom\" : \"mac\", \"scale\" : \"2x\", \"size\" : \"${s}x${s}\" },
"
done
cat > "$icons/Contents.json" <<EOF
{
  "images" : [
${images%,
}
  ],
  "info" : { "author" : "xcode", "version" : 1 }
}
EOF
sips -z 128 128 "$work/maps-1024.png" --out "$welcome/welcome.png" >/dev/null
sips -z 256 256 "$work/maps-1024.png" --out "$welcome/welcome@2x.png" >/dev/null
cat > "$welcome/Contents.json" <<EOF
{
  "images" : [
    { "filename" : "welcome.png", "idiom" : "universal", "scale" : "1x" },
    { "filename" : "welcome@2x.png", "idiom" : "universal", "scale" : "2x" }
  ],
  "info" : { "author" : "xcode", "version" : 1 }
}
EOF
cp "$work/maps-1024.png" "${MAPS_ICON_PREVIEW:-/dev/null}" 2>/dev/null || true
rm -rf "$work"
echo "$icons, $welcome"
