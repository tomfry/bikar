#!/bin/bash
# Writes Bikar's language files from the code (Bikar/Resources/Languages/README.md): builds the app with the Swift
# compiler's string extraction into build/strings, then Tools/languages/sync.py turns what it found into
# en.lproj/Localizable.strings and brings the other 29 languages up to date. Then checks them.
set -euo pipefail
cd "$(dirname "$0")/../.."
xcodebuild -project Bikar.xcodeproj -scheme Bikar -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath build/strings SWIFT_EMIT_LOC_STRINGS=YES build -quiet
python3 Tools/languages/sync.py build/strings
python3 Tools/languages/check.py | tail -1
