#!/bin/zsh
# Builds every app that rides together from the same source tree, so they all carry the same maps:
#   the iOS/iPadOS app (simulator), the Mac app (Mac Catalyst), the Mac monitor (which runs bots) and the
#   `bikar` command-line tool (swarm, node). Then writes build/MAP-VERSION.txt: each map's physics hash.
#
# Riders only meet when their apps have the same map versions (a race's ID includes the map's physics hash,
# and free rides place riders by lap distance). After any change to maps or riding rules, run this, then
# redeploy everything: phones, iPads and Macs, the monitor's bots, and any `bikar node`/`swarm` you run.
#
# If one doesn't build, it stops there, and MAP-VERSION.txt stays as it was: it only ever vouches for builds of this
# source tree. Each build's whole log is in build/logs/.
#
# Usage: Tools/build-all.sh            (into build/: Debug apps; the monitor and `bikar`, which run for days, Release,
#                                       since a Debug build leaves the network's code unoptimised)
set -eo pipefail
cd "$(dirname "$0")/.."
xcodegen generate >/dev/null
mkdir -p build/logs

build() {  # scheme destination derived-data product [extra build settings…]
  local scheme=$1 dest=$2 dd=$3 product=$3/Build/Products/$4; shift 4
  local log=build/logs/$scheme-${dd:t}.log
  echo "== $scheme ($dest)"
  # The last build's product goes first, so what's there afterwards is this one's.
  rm -rf "$product"
  if ! xcodebuild -project Bikar.xcodeproj -scheme "$scheme" -destination "$dest" -derivedDataPath "$dd" "$@" build >"$log" 2>&1 \
    || [[ ! -e "$product" ]]; then
    grep -E "error:|BUILD FAILED" "$log" | tail -5 || true
    echo "$scheme didn't build: see $log. Nothing after it was built, and build/MAP-VERSION.txt wasn't changed." >&2
    exit 1
  fi
  echo "** BUILD SUCCEEDED **"
}

build Bikar 'generic/platform=iOS Simulator' build/ios Debug-iphonesimulator/Bikar.app
# The Mac app: signed with your team when SIGNED=1 (needs the Mac Catalyst profile, which Xcode makes the first
# time you run "My Mac (Mac Catalyst)"); otherwise signed to run locally, without iCloud sync.
if [[ "$SIGNED" == 1 ]]; then
  build Bikar 'platform=macOS,variant=Mac Catalyst' build/catalyst Debug-maccatalyst/Bikar.app
else
  build Bikar 'platform=macOS,variant=Mac Catalyst' build/catalyst Debug-maccatalyst/Bikar.app CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- \
    DEVELOPMENT_TEAM= PROVISIONING_PROFILE_SPECIFIER= CODE_SIGN_ENTITLEMENTS="$PWD/Config/Bikar-local-mac.entitlements"
fi
# For this Mac's own processor only, as a Debug build is.
build BikarMonitor 'platform=macOS' build/mac Release/BikarMonitor.app -configuration Release ONLY_ACTIVE_ARCH=YES
build bikar-cli 'platform=macOS' build/mac Release/bikar -configuration Release ONLY_ACTIVE_ARCH=YES

{
  echo "Built $(date -u '+%Y-%m-%d %H:%M UTC') from $(pwd)"
  echo
  build/mac/Build/Products/Release/bikar maps
} > build/MAP-VERSION.txt.new
mv build/MAP-VERSION.txt.new build/MAP-VERSION.txt
echo
cat build/MAP-VERSION.txt
