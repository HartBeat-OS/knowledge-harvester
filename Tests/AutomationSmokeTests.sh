#!/bin/bash
set -euo pipefail
umask 077
CLI="$1"
STAGE="$2"
[[ -x "$CLI" && -d "$STAGE" ]]
CAPABILITIES=$("$CLI" capabilities)
grep -Fq '"unattended_ready":false' <<< "$CAPABILITIES"
grep -Fq '"network_enabled":false' <<< "$CAPABILITIES"
grep -Fq '"harvester_build":"10911"' <<< "$CAPABILITIES"
grep -Fq '"local_mp4_speech_fixture"' <<< "$CAPABILITIES"
FFMPEG=""
for p in /opt/homebrew/bin/ffmpeg /usr/local/bin/ffmpeg; do
    if [[ -x "$p" ]]; then FFMPEG="$p"; break; fi
done
[[ -n "$FFMPEG" ]] || { echo 'Offline real-media smoke test requires installed FFmpeg.' >&2; exit 1; }
ROOT="$(cd "$STAGE" && pwd -P)/offline-jobs"
mkdir -m 700 "$ROOT"
FIXTURE="$(cd "$STAGE" && pwd -P)/fixture.mp4"
"$FFMPEG" -nostdin -v error -f lavfi -i color=c=blue:s=320x240:r=10 -t 2 -an -c:v libx264 -pix_fmt yuv420p "$FIXTURE"
BEFORE=$(/usr/bin/shasum -a 256 "$FIXTURE" | awk '{print $1}')
ID=12345678-1234-1234-1234-123456789abc
JOB="$ROOT/job-$ID"
ARGS=(harvest --job-id "$ID" --output-parent "$ROOT" --source-file "$FIXTURE" --authorized-source)
rc=0
"$CLI" "${ARGS[@]}" > "$STAGE/smoke-result.json" || rc=$?
[[ "$rc" == 3 ]]
grep -Fq '"status":"partial"' "$STAGE/smoke-result.json"
grep -Fq '"code":"verified_archive_missing_evidence"' "$STAGE/smoke-result.json"
[[ -s "$JOB/result.json" ]]
ARCHIVE="$JOB/HartBeat_OS_Knowledge_Harvester_Library/Local Fixture/AI Knowledge Package/AI-Knowledge-Feed-Package.zip"
[[ -s "$ARCHIVE" ]]
/usr/bin/unzip -tq "$ARCHIVE"
DIGEST=$(/usr/bin/shasum -a 256 "$ARCHIVE" | awk '{print $1}')
grep -Fq "\"archive_sha256\":\"$DIGEST\"" "$STAGE/smoke-result.json"
[[ "$BEFORE" == "$(/usr/bin/shasum -a 256 "$FIXTURE" | awk '{print $1}')" ]]
rc=0
"$CLI" "${ARGS[@]}" > "$STAGE/replay-result.json" || rc=$?
[[ "$rc" == 1 ]]
grep -Fq '"code":"job_exists_reconcile_before_retry"' "$STAGE/replay-result.json"
[[ "$DIGEST" == "$(/usr/bin/shasum -a 256 "$ARCHIVE" | awk '{print $1}')" ]]
rc=0
"$CLI" harvest --job-id 12345678-1234-1234-1234-123456789abd --output-parent "$ROOT" \
    --url https://example.invalid/video --authorized-source --allow-network > "$STAGE/rejected-result.json" || rc=$?
[[ "$rc" == 1 ]]
grep -Fq '"code":"unsupported_or_non_single_video_url"' "$STAGE/rejected-result.json"
[[ ! -e "$ROOT/job-12345678-1234-1234-1234-123456789abd" ]]
# Complete evidence profile must include a byte-identical copy of the synthetic input.
FULL_ID=12345678-1234-1234-1234-123456789abe
rc=0
"$CLI" harvest --job-id "$FULL_ID" --output-parent "$ROOT" \
    --source-file "$FIXTURE" --authorized-source --profile complete > "$STAGE/full-result.json" || rc=$?
[[ "$rc" == 3 ]]
FULL="$ROOT/job-$FULL_ID/HartBeat_OS_Knowledge_Harvester_Library/Local Fixture/AI Knowledge Package/AI-Knowledge-Feed-Package.zip"
/usr/bin/unzip -tq "$FULL"
[[ "$BEFORE" == "$(/usr/bin/unzip -p "$FULL" source-video.mp4 | /usr/bin/shasum -a 256 | awk '{print $1}')" ]]
! /usr/bin/unzip -Z1 "$ARCHIVE" | grep -Fxq 'source-video.mp4'
# A directory accessible by others must not be used as a job output parent.
PUBLIC="$STAGE/nonprivate"
mkdir -m 755 "$PUBLIC"
chmod 755 "$PUBLIC"
rc=0
"$CLI" harvest --job-id 12345678-1234-1234-1234-123456789abf --output-parent "$PUBLIC" \
    --source-file "$FIXTURE" --authorized-source > "$STAGE/output-rejection.json" || rc=$?
[[ "$rc" == 1 ]]
grep -Fq '"code":"output_parent_must_be_private_existing_directory"' "$STAGE/output-rejection.json"
[[ ! -e "$PUBLIC/job-12345678-1234-1234-1234-123456789abf" ]]
# Even otherwise valid consented URLs must fail before creating a job.
NET_ID=12345678-1234-1234-1234-123456789ac0
rc=0
"$CLI" harvest --job-id "$NET_ID" --output-parent "$ROOT" --url https://youtu.be/abc123 \
    --authorized-source --allow-network > "$STAGE/network-disabled.json" || rc=$?
[[ "$rc" == 1 ]]
grep -Fq '"code":"network_disabled_pending_isolation"' "$STAGE/network-disabled.json"
[[ ! -e "$ROOT/job-$NET_ID" ]]
SILENT_ID=12345678-1234-1234-1234-123456789ac1
rc=0
"$CLI" harvest --job-id "$SILENT_ID" --output-parent "$ROOT" --source-file "$FIXTURE" \
    --authorized-source --transcribe-local > "$STAGE/silent-speech-rejection.json" || rc=$?
[[ "$rc" == 1 ]]
grep -Fq '"code":"local_speech_fixture_requires_audio_max_30_seconds"' "$STAGE/silent-speech-rejection.json"
[[ ! -e "$ROOT/job-$SILENT_ID/result.json" ]]
TONE="$STAGE/tone.mp4"
"$FFMPEG" -nostdin -v error -f lavfi -i color=c=blue:s=320x240:r=10 -f lavfi -i sine=frequency=440:sample_rate=16000 -t 2 -c:v libx264 -pix_fmt yuv420p -c:a aac "$TONE"
MODEL_ID=12345678-1234-1234-1234-123456789ac2
rc=0
HARTBEAT_WHISPER_MODEL= "$CLI" harvest --job-id "$MODEL_ID" --output-parent "$ROOT" --source-file "$TONE" \
    --authorized-source --transcribe-local > "$STAGE/no-model-rejection.json" || rc=$?
[[ "$rc" == 1 ]]
grep -Fq '"code":"verified_local_speech_model_required"' "$STAGE/no-model-rejection.json"
[[ ! -e "$ROOT/job-$MODEL_ID/result.json" ]]
echo 'Offline automation smoke passed: verified ZIP, missing evidence, input preservation, replay rejection, invalid URL rejection.'
