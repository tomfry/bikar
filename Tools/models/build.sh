#!/bin/zsh
# Builds Bikar's authored models with Blender (brew install --cask blender): each Tools/models/<name>.py
# writes Content/Base/models/<kind>/<name>.usdz and renders previews into build/models/. The base's models sit in
# folders by kind: a script names its folder in a `# Models folder: <kind>` line (else its model goes back in the
# folder its file is in). The app reads the model as OBJ (ModelLibrary; only the rider reads its USDZ): convert with
# ModelExport (TEST_RUNNER_BIKAR_RESOURCES), which ModelParityTests checks against the USDZ, or write the OBJ directly
# with BIKAR_OBJ=1.
#
# Usage: Tools/models/build.sh [name…]     (every model when none is named)
set -e
cd "$(dirname "$0")/../.."
blender=${BLENDER:-/Applications/Blender.app/Contents/MacOS/Blender}
names=("$@")
[[ ${#names} -eq 0 ]] && names=(${${(@f)"$(ls Tools/models/*.py)"}:t:r}) && names=(${names:#kit}) && names=(${names:#adapt})
for name in $names; do
  file=${name//_/-}
  kind=$(sed -n -E 's/^# Models folder: ([a-z0-9-]+).*/\1/p' "Tools/models/$name.py" | head -1)
  if [[ -z $kind ]]; then
    existing=(Content/Base/models/*/$file.usdz(N))
    (( ${#existing} )) && kind=${existing[1]:h:t}
  fi
  dir="$PWD/Content/Base/models${kind:+/$kind}"
  mkdir -p "$dir"
  "$blender" --background --factory-startup --python-exit-code 1 --python "Tools/models/$name.py" -- \
    "$dir/$file.usdz" "$PWD/build/models" 2>&1 \
    | grep -v -E "^(Blender |Fra:|Saved:|Time:|Read prefs| *$)" || true
done
