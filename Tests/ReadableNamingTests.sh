#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
grep -Fq 'Darwin.mkdir' LibraryDestination.swift
grep -Fq 'EEXIST' LibraryDestination.swift
grep -Fq 'nextImageStem' ScreenshotOutput.swift
grep -Fq '.withoutOverwriting' ScreenshotOutput.swift
grep -Fq 'let stem = "Screenshot_" + formatter.string(from: Date())' StillCapture.swift
grep -Fq 'createNumberedDirectory' main.swift
grep -Fq 'appendingPathComponent("source-id.txt")' main.swift
grep -Fq 'Show Test Media in Finder' main.swift
grep -Fq '<!-- test-media -->' INSTALL_MAC.md
grep -Fq '## Test Your Installation' INSTALL_MAC.md
for sample in Test.mp3 Test.aiff 'Expected Transcript.txt' README.md; do
    test -s "Resources/Test Media/$sample"
done
echo "Readable naming and bundled test guide source checks passed."

# Keep the source build and safe installer guard in sync for every RC revision.
build=$(awk '/<key>CFBundleVersion<\/key>/ { getline; gsub(/^[[:space:]]*<string>|<\/string>[[:space:]]*$/, ""); print; exit }' Info.plist)
version=$(awk '/<key>CFBundleShortVersionString<\/key>/ { getline; gsub(/^[[:space:]]*<string>|<\/string>[[:space:]]*$/, ""); print; exit }' Info.plist)
candidate=$(awk '/<key>HartBeatReleaseCandidate<\/key>/ { getline; gsub(/^[[:space:]]*<string>|<\/string>[[:space:]]*$/, ""); print; exit }' Info.plist)
[[ "$build" =~ ^[0-9]+$ && -z "$candidate" ]]
! grep -Fq '<key>HartBeatReleaseCandidate</key>' Info.plist
grep -Fq "== $build ]]" install-mac.sh
grep -Fq "$build:RC9|$build:)" install-mac.sh
grep -Fq 'plist "$1" HartBeatReleaseCandidate >/dev/null 2>&1 || return 1' install-mac.sh
grep -Fq "Installed v$version build $build" install-mac.sh
bash -n install-mac.sh
echo "Stable installer identity, RC upgrade and stable reinstall allowlist match Info.plist."
