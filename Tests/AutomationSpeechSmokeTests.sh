#!/bin/bash
set -euo pipefail
umask 077
[[ $# == 4 ]] || { echo 'Usage: AutomationSpeechSmokeTests.sh CLI STAGE VERIFIED_SYNTHETIC_WAV VERIFIED_MODEL' >&2; exit 1; }
CLI="$1"
STAGE="$(cd "$2" && pwd -P)"
WAV="$3"
MODEL="$4"
[[ -x "$CLI" && -s "$WAV" && -r "$MODEL" && ! -w "$MODEL" ]]
[[ "$(id -u)" != 0 ]]
CAPABILITIES=$("$CLI" capabilities)
grep -Fq '"harvester_build":"10911"' <<< "$CAPABILITIES"
grep -Fq '"network_enabled":false' <<< "$CAPABILITIES"
grep -Fq '"unattended_ready":false' <<< "$CAPABILITIES"
FFMPEG=""
for p in /opt/homebrew/bin/ffmpeg /usr/local/bin/ffmpeg; do
    if [[ -x "$p" ]]; then FFMPEG="$p"; break; fi
done
[[ -n "$FFMPEG" ]]
ROOT="$STAGE/speech-jobs"
mkdir -m 700 "$ROOT"
FIXTURE="$STAGE/speech-fixture.mp4"
[[ ! -e "$FIXTURE" ]]
digest() { /usr/bin/shasum -a 256 "$1" | awk '{print $1}'; }
WAV_BEFORE=$(digest "$WAV")
echo "=== Create authorized synthetic speech fixture ==="
"$FFMPEG" -nostdin -v error -f lavfi -i color=c=blue:s=320x240:r=10 -i "$WAV" -shortest -c:v libx264 -pix_fmt yuv420p -c:a aac "$FIXTURE"
BEFORE=$(digest "$FIXTURE")
ID=$(/usr/bin/uuidgen | tr '[:upper:]' '[:lower:]')
JOB="$ROOT/job-$ID"
echo "=== Integrated RC2 speech, frames, OCR and package ==="
time HARTBEAT_WHISPER_MODEL="$MODEL" "$CLI" harvest --job-id "$ID" --output-parent "$ROOT" \
    --source-file "$FIXTURE" --authorized-source --transcribe-local --profile compact > "$STAGE/result.json"
cat "$STAGE/result.json"
grep -Fq '"status":"complete"' "$STAGE/result.json"
grep -Fq '"missing_evidence":[]' "$STAGE/result.json"
[[ -s "$JOB/result.json" ]]
[[ "$(cat "$JOB/result.json")" == "$(cat "$STAGE/result.json")" ]]
ARCHIVE="$JOB/HartBeat_OS_Knowledge_Harvester_Library/Local Fixture/AI Knowledge Package/AI-Knowledge-Feed-Package.zip"
[[ -s "$ARCHIVE" ]]
/usr/bin/unzip -tq "$ARCHIVE"
DIGEST=$(digest "$ARCHIVE")
grep -Fq "\"archive_sha256\":\"$DIGEST\"" "$STAGE/result.json"
MANIFEST="$STAGE/manifest.json"
/usr/bin/unzip -p "$ARCHIVE" manifest.json > "$MANIFEST"
grep -Eq '"harvesterVersion"[[:space:]]*:[[:space:]]*"1\.8\.5"' "$MANIFEST"
grep -Eq '"harvesterBuild"[[:space:]]*:[[:space:]]*"10911"' "$MANIFEST"
grep -Eq '"profile"[[:space:]]*:[[:space:]]*"compact"' "$MANIFEST"
grep -Eq '"cueQuality"[[:space:]]*:' "$MANIFEST"
/usr/bin/unzip -p "$ARCHIVE" transcript.md > "$STAGE/transcript.md"
/usr/bin/unzip -p "$ARCHIVE" transcript-timestamped.srt > "$STAGE/transcript-timestamped.srt"
/usr/bin/unzip -p "$ARCHIVE" transcript-status.txt > "$STAGE/transcript-status.txt"
grep -Fq 'TRANSCRIPT_CREATED_FROM_LOCAL_AUDIO' "$STAGE/transcript-status.txt"
grep -Eiq 'knowledge[[:space:]]+harvester creates a knowledge package' "$STAGE/transcript.md"
grep -Eiq 'genie is ready' "$STAGE/transcript.md"
grep -Eq '[0-9]{2}:[0-9]{2}:[0-9]{2},[0-9]{3} --> ' "$STAGE/transcript-timestamped.srt"
grep -Eiq 'knowledge[[:space:]]+harvester' "$STAGE/transcript-timestamped.srt"
ENTRIES=$(/usr/bin/unzip -Z1 "$ARCHIVE")
grep -Fxq 'snapshot-ocr.json' <<< "$ENTRIES"
grep -Fxq 'snapshot-index.json' <<< "$ENTRIES"
if grep -Eq '^source-video\.' <<< "$ENTRIES"; then echo 'Unexpected source video in compact archive' >&2; exit 1; fi
[[ "$BEFORE" == "$(digest "$FIXTURE")" && "$WAV_BEFORE" == "$(digest "$WAV")" ]]
echo "=== Recognized speech ==="
cat "$STAGE/transcript.md"
echo "=== GENIE RC2 INTEGRATED SPEECH PACKAGE PASS ==="
echo "Archive: $ARCHIVE"
echo "SHA256: $DIGEST"
echo "Original synthetic WAV and MP4 preserved. No network harvesting or cloud inference."
