#!/bin/bash
set -Eeuo pipefail
cd "$(dirname "$0")"
[[ "$(uname -s)" == Darwin && "$(uname -m)" == arm64 ]] || { echo "Requires Apple Silicon macOS." >&2; exit 1; }
APP="$PWD/build/HartBeat OS Knowledge Harvester.app"
PLIST="$APP/Contents/Info.plist"
[[ -d "$APP" && ! -L "$APP" ]]
[[ "$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$PLIST")" == com.hartbeatos.videodownloader ]]
[[ "$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$PLIST")" == 1.8.4 ]]
[[ "$(/usr/libexec/PlistBuddy -c 'Print CFBundleVersion' "$PLIST")" == 10909 ]]
if /usr/libexec/PlistBuddy -c 'Print HartBeatReleaseCandidate' "$PLIST" >/dev/null 2>&1; then
  echo "Refusing to package a release candidate as stable." >&2; exit 1
fi
[[ "$(/usr/bin/lipo -archs "$APP/Contents/MacOS/HartBeatVideo")" == arm64 ]]
/usr/bin/codesign --verify --strict --verbose=2 "$APP"
DETAILS=$(/usr/bin/codesign -d --verbose=4 "$APP" 2>&1)
grep -Fxq 'Signature=adhoc' <<< "$DETAILS"
SHA=$(git rev-parse HEAD)
[[ "$SHA" =~ ^[a-f0-9]{40}$ ]]
# Ensure the app was produced in a verified source checkout; no tracked edits.
git diff --quiet HEAD --
[[ -z "$(git status --porcelain --untracked-files=no)" ]]
OUT="$PWD/build/distribution"
[[ ! -e "$OUT" && ! -L "$OUT" ]] || { echo "Use a fresh build directory." >&2; exit 1; }
mkdir "$OUT"
NAME="HartBeatOS-KnowledgeHarvester-v1.8.4-build10909-arm64-UNNOTARIZED-signing-input.zip"
/usr/bin/ditto -c -k --sequesterRsrc --keepParent "$APP" "$OUT/$NAME"
CHECK=$(mktemp -d "$PWD/build/.verify-signing-input.XXXXXX")
/usr/bin/ditto -x -k "$OUT/$NAME" "$CHECK"
EXTRACTED="$CHECK/HartBeat OS Knowledge Harvester.app"
/usr/bin/codesign --verify --strict --verbose=2 "$EXTRACTED"
cmp "$APP/Contents/MacOS/HartBeatVideo" "$EXTRACTED/Contents/MacOS/HartBeatVideo"
cmp "$PLIST" "$EXTRACTED/Contents/Info.plist"
# Only temporary verified copies are here; leave them for inspection; upload only distribution.
(
  cd "$OUT"
  /usr/bin/shasum -a 256 "$NAME" > SHA256SUMS.txt
  /usr/bin/shasum -a 256 -c SHA256SUMS.txt
  printf 'Source commit: %s\nVersion: 1.8.4\nBuild: 10909\nArchitecture: arm64\nSigning: ad-hoc (NOT Developer ID or notarized)\nPurpose: maintainer signing input; NOT a consumer installer\n' "$SHA" > BUILD-PROVENANCE.txt
)
echo "Verified compiled signing input: $OUT/$NAME"
