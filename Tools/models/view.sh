#!/bin/zsh
# Builds and opens Bikar Models, the window for looking at the authored models (Tools/ModelViewer).
# It shows every .usdz in Content/Base/models (its folders by kind) as the app draws it, and reloads a model when
# its file changes.
#
# Usage: Tools/models/view.sh [-install] [-model <name>] [-night]     (-install: also copy it to /Applications)
set -e
cd "$(dirname "$0")/../.."
app=build/mac/Build/Products/Debug/BikarModels.app
# Xcode builds it (incrementally after the first time): it links BikarModelKit, the models' reader the app uses
# (Packages/BikarEngine), so a model looks here as it does in a ride.
xcodegen generate >/dev/null
xcodebuild -project Bikar.xcodeproj -scheme BikarModels -destination 'platform=macOS' -derivedDataPath build/mac build 2>&1 \
  | grep -E "error:|BUILD FAILED" || true
# The icon (Tools/ModelViewer/AppIcon.icns), for a bundle built without one.
mkdir -p $app/Contents/Resources
cp Tools/ModelViewer/AppIcon.icns $app/Contents/Resources/AppIcon.icns
/usr/libexec/PlistBuddy -c "Add :CFBundleIconFile string AppIcon" $app/Contents/Info.plist 2>/dev/null || true
codesign --force --sign - $app 2>/dev/null
# `view.sh -install` puts a copy in /Applications and opens that one.
if [[ "$1" == "-install" ]]; then
  shift
  ditto $app /Applications/BikarModels.app
  app=/Applications/BikarModels.app
fi
open $app --args "$@"
