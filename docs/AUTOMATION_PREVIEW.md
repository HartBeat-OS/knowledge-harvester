# RC2-based headless automation — offline developer preview (schema 1)

Based on exact v1.8.5 RC2 build 10911 commit e0727662634b934e8acea839c7e96eea1c61721e, carrying forward the separate entry point from 752db09cae3f07c0ee69140bc3aaf401a4ef252f. GUI, downloader, model catalog, and RC2 knowledge evidence engine are unchanged except for a compile-time guard around the GUI entry point. No application installation, signing, listener, customer runtime, or production deployment is provided.

## Native developer tests

On Apple Silicon macOS, from a fresh checkout with the existing Xcode command-line tools and FFmpeg, run:

```bash
bash build-automation-mac.sh
./build/kh-cli capabilities
```

This compiles request policy and separate executable with warnings as errors and runs actual synthetic silent-video tests (compact/complete ZIP, file hash, input preservation, exclusive job ID, private output, rejection of invalid or even consented supported URLs, rejection of silent speech mode and missing model). It does not access an external source or download a model. New CLI is placed only in the checkout.

The separate positive test requires an existing local synthetic speech WAV containing "Knowledge Harvester creates a knowledge package. Genie is ready.", the verified pinned Whisper Large v3 Turbo model readable but not writable by the standard user, and a fresh owner-only test directory. Run as that standard user and pass four explicit arguments:

```bash
bash Tests/AutomationSpeechSmokeTests.sh /absolute/path/to/kh-cli /absolute/private/test-directory /absolute/path/to/synthetic-speech.wav /absolute/protected/models/ggml-large-v3-turbo.bin
```

It generates a short synthetic MP4 and checks actual recognized text, SRT, RC2 manifest/build, OCR and snapshot index, compact archive CRC and SHA-256, complete result receipt, and unchanged input hashes. The model is verified against the existing catalog SHA-256; no model download occurs. This is not a claim of native acceptance until the test runs successfully.

## Contract and limits

Only local regular MP4 fixtures no larger than 256 MiB are staged (no source neighbor files), into a unique job under an existing canonical owner-only output parent. The operator must explicitly authorize the fixture; the supervisor, not message content, sets paths, identifiers and flags. Example:

```bash
umask 077
PARENT="$(mktemp -d "$HOME/KH-Offline-Test.XXXXXX")"
PARENT="$(cd "$PARENT" && pwd -P)"
./build/kh-cli harvest --job-id "$(uuidgen)" --output-parent "$PARENT" --source-file /absolute/path/to/authorized-fixture.mp4 --authorized-source --profile compact
```

Default local fixture mode intentionally omits transcription and returns partial for silent media. Explicit `--transcribe-local` requires a fixture with an audio track of at most 30 seconds and the operator-provided environment variable `HARTBEAT_WHISPER_MODEL` pointing to a canonical root-owned, read-only pinned Turbo model under a non-writable parent. The existing visual engine transcribes once locally, writes the transcript pair and local status code, then packages those staged sidecars with the RC2 evidence engine. The complete result requires the transcript pair and cue-quality evidence; explicit speech failures never claim a completed receipt. Raw working files stay private. Compact mode excludes source media; complete mode includes the source video.

All URL acquisition is disabled, even when the initial supported URL policy and network-consent flag pass. The former preview URL route is NOT carried forward. No network listener, browser credentials, computer control, cloud inference or submission is implemented. This is not an egress sandbox.

Stdout is one JSON receipt. Exit 0 = verified archive with required transcript and visual evidence; exit 3 = verified archive but missing evidence; exit 1 = failed (no completed receipt claimed; reconcile any reserved job and partial artifacts). The engine validates ZIP membership, CRC, extracted file hashes and manifest bytes. CLI checks required evidence, RC2 manifest identity and archive SHA-256, then atomically writes result.json. Duplicate job IDs are rejected, even after interruption. Do not automatically delete or retry jobs. Inspect missing evidence and omissions; never equate a machine-generated transcript with verified Truth.

## Remaining gates

Native Mac acceptance and independent review. Before public URL mode or intake is enabled, separately authorize and enforce isolated egress (including DNS, redirects and private-address rejection), toolchain integrity, bounded time/disk/process-tree usage, cancellation/recovery and explicit source rights. No browser credentials or access-control bypass. Durable queue, verified source deduplication, sender authorization, reporting and downstream submission are subsequent work. No Gate 4 closure, merge or release is implied.
