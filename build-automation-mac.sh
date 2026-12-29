#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
ROOT="$(pwd -P)"
if [[ "$(uname -s)" != Darwin || "$(uname -m)" != arm64 ]]; then
    echo 'Requires an Apple Silicon Mac with Xcode command-line tools.' >&2; exit 1
fi
umask 077
mkdir -p "$ROOT/build"
[[ ! -e "$ROOT/build/kh-cli" ]] || { echo 'Automation preview already exists; use a fresh checkout.' >&2; exit 1; }
STAGE=$(mktemp -d "$ROOT/build/.automation-preview.XXXXXX")
echo "=== Test automation request policy ==="
/usr/bin/xcrun swiftc -warnings-as-errors -parse-as-library -target arm64-apple-macos13.0 \
  "$ROOT/AutomationCLI.swift" "$ROOT/Tests/AutomationPolicyTests.swift" -o "$STAGE/policy-tests"
"$STAGE/policy-tests"
echo "=== Compile headless developer CLI using the existing engines ==="
/usr/bin/xcrun swiftc -warnings-as-errors -O -parse-as-library -target arm64-apple-macos13.0 -D HARVESTER_AUTOMATION \
  "$ROOT/main.swift" "$ROOT/MainWindowFitPolicy.swift" "$ROOT/MainWindowFitView.swift" "$ROOT/ProcessingProgress.swift" "$ROOT/ProcessingProgressView.swift" "$ROOT/ShareInvitationPolicy.swift" "$ROOT/ShareInvitationView.swift" "$ROOT/InvitationBranding.swift" "$ROOT/IllustratedInstructions.swift" "$ROOT/LibraryDestination.swift" "$ROOT/LocalMediaProvenance.swift" "$ROOT/VisualKnowledgePolicy.swift" "$ROOT/VisualKnowledgeEngine.swift" "$ROOT/SpeechTranscript.swift" "$ROOT/VisualKnowledgeView.swift" "$ROOT/SourceMetadata.swift" "$ROOT/CreatorLibraryPolicy.swift" "$ROOT/CreatorLibraryStorage.swift" "$ROOT/CreatorLibraryEngine.swift" "$ROOT/CreatorLibraryView.swift" "$ROOT/CompactActionPolicy.swift" "$ROOT/ReleaseUpdatePolicy.swift" "$ROOT/ReleaseUpdateView.swift" "$ROOT/SystemAudioCapture.swift" "$ROOT/RecordingIndicatorPolicy.swift" "$ROOT/Capture.swift" "$ROOT/StillCapture.swift" "$ROOT/ScreenshotOutput.swift" "$ROOT/ScreenshotImageCodec.swift" "$ROOT/BackgroundRemoval.swift" "$ROOT/CaptureOptions.swift" "$ROOT/CaptureSource.swift" "$ROOT/RegionEditor.swift" "$ROOT/WhisperModelManager.swift" "$ROOT/WhisperWindowLayout.swift" "$ROOT/AutomationCLI.swift" \
  -o "$STAGE/kh-cli"
echo "=== Run offline headless smoke test ==="
/bin/bash "$ROOT/Tests/AutomationSmokeTests.sh" "$STAGE/kh-cli" "$STAGE"
[[ ! -e "$ROOT/build/kh-cli" ]]
mv "$STAGE/kh-cli" "$ROOT/build/kh-cli"
/usr/bin/file "$ROOT/build/kh-cli"
echo "Built developer preview at $ROOT/build/kh-cli; no app installed or opened."
echo "Offline test evidence remains in $STAGE."
