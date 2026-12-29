# Headless automation interface — developer preview (protocol v1)

**Status:** experimental standalone branch, based on v1.8.5 RC1 build 10910. Not a release, not a replacement for the GUI app, and not approved for unattended operation. Native compile and runtime acceptance still required. No new HartBeat OS Core coding or production deployment. No computer-control permission or network listener.

The goal is a direct, deterministic CLI for approved agent workflows, with the original downloader and visual knowledge engine as the single processing implementation. An agent can call the CLI without a screen, mouse, keyboard or another LLM. The CLI is deliberately a separate executable; launch behavior, preferences for the desktop UI, and existing installed copies are unaffected.

## Build and first offline test

From a fresh checkout of the reviewed preview commit, on an Apple Silicon Mac with existing Xcode command-line tools and FFmpeg:

~~~bash
bash build-automation-mac.sh
./build/kh-cli capabilities
~~~

This build compiles policy tests, builds the CLI against the app's existing Swift sources, and runs a real synthetic two-second MP4 test, verifying a compact and complete ZIP, original-input hash, duplicate job rejection, private output validation and invalid-URL rejection. No external source is contacted. The CLI is only published into the checkout's build directory when these steps pass. No installer or dependency installer is invoked. No existing .app is replaced. Native CI and regression review of the normal app remain required.

## Versioned invocation contract

A local, authorized operator or a later approved deterministic supervisor generates a fresh UUID and supplies a canonical, owner-only existing output parent (mode 0700; no symlinks, no root account). Do not accept the output path, job ID, flags or shell command from messages or source content. Call the binary with a structured argument array instead of constructing shell commands from user text.

Offline fixture example (an explicitly selected regular MP4 <= 256 MiB; no neighboring sidecars read):

~~~bash
umask 077
PARENT="$(mktemp -d "$HOME/KH-Automation-Test.XXXXXX")"
PARENT="$(cd "$PARENT" && pwd -P)"
./build/kh-cli harvest \
  --job-id "$(uuidgen)" --output-parent "$PARENT" \
  --source-file "/absolute/path/to/authorized-synthetic-fixture.mp4" \
  --authorized-source --profile compact
~~~

The local fixture path exists solely for offline integration testing: it exercises the frame/OCR/package engine, not speech recognition. No model or source network use is needed. Expect partial with a valid ZIP and missing transcript evidence.

Operator-approved public URL mode is present **for review, not yet authorized for real network testing or unattended use**. Only after native offline acceptance and separate isolation/egress approval, an operator can supply one authorized direct video link, with explicit network consent:

~~~bash
./build/kh-cli harvest \
  --job-id "$(uuidgen)" --output-parent "$PARENT" \
  --url 'https://www.instagram.com/reel/EXAMPLE/' \
  --authorized-source --allow-network --profile compact
~~~

This is the argument contract, not an instruction to download this fictitious URL. The initial URL policy limits supported host/path combinations to individual Instagram, TikTok, YouTube, X and Facebook posts/reels. Short shares may redirect. Playlist/profile, unknown host, alternate port, credentials and invalid inputs are rejected. A URL allowlist is **not** a network sandbox: redirect targets, DNS, CDN/extractor requests and network policy remain to be verified and externally enforced. No browser auth, cookies, user extractor config, plugins, remote JS components or cache are requested in this route; best-effort duration/size/retry/socket constraints are not total-job time/disk/process bounds. Existing installed toolchain must be audited. YouTube can fail without an installed compatible local JS component. Access restrictions are failures, never prompts to bypass them.

## Results and meaning

Stdout is one versioned JSON object. No third-party exception text is emitted by the CLI result. Other library/system diagnostics may go to stderr and must stay private. A completed package has a result.json in its private job folder, written atomically only after the engine validates the ZIP membership, CRC, each extracted evidence hash and manifest bytes; CLI checks mandatory visual evidence and calculates archive SHA-256. Existing raw source sidecars and media stay private in the job's Harvester library. The familiar ZIP filename is returned as an absolute path, not guessed by watching Finder. A new unique root prevents the doctoring or overwriting of earlier jobs.

| Exit | status | Meaning |
| --- | --- | --- |
| 0 | complete | Verified ZIP with transcript, timed evidence and required visual/provenance checks. Not all optional evidence is guaranteed; inspect omissions. |
| 3 | partial | Verified ZIP exists, but required knowledge evidence is missing; inspect missing_evidence and omissions before promotion. |
| 1 | failed | No completed result claimed; inspect bounded error code. Partial artifacts can remain in the reserved job folder. |

Example schema (illustrative fields, no actual run):

~~~json
{"schema_version":1,"status":"partial","code":"verified_archive_missing_evidence","job_id":"12345678-1234-1234-1234-123456789abc","archive_path":"/private/work/job-ID/.../AI-Knowledge-Feed-Package.zip","archive_sha256":"<64 hex characters>","missing_evidence":["timed_transcript_or_captions","transcript.md"],"omissions":["captions.srt"]}
~~~

Same job UUID is rejected after any reservation, including interruption. Reconcile result.json and the actual ZIP/hash before making retry decisions; do not automatically delete job folders or create another job for the same source. Source-identity deduplication across distinct jobs belongs to the later durable intake queue. No background server or external API, credentials, auto-updates, analytics, cloud inference, AI submission, clipboard or Finder navigation are added.

## Acceptance steps remaining

1. Native Apple Silicon compile with warnings as errors, offline smoke and existing full GUI build/regression suite on exact commit. Test app still launches; no changes to stable version or GUI build identity.
2. Independent review of CLI and dependency/egress restrictions. Confirm private standard-user VM, no personal data, isolated filesystem, network sandbox enforcing redirects/private addresses, controlled tool versions/environment, bounded whole-job time/disk/process tree, cancellation/recovery, and no remote components/cookies/credential access. Apply fail-closed controls before handing untrusted URLs to the CLI.
3. Only with scoped approval, test one authorized public source in the isolated VM, inspect archive and manifest, test all platforms and adverse cases, measure runtime and resource use. Verify source captions/local Whisper pair and omissions. Do not assume every shared link is extractable.
4. Durable local queue and deterministic supervisor implement mission authorization, idempotency by source identity, bounded retries, cancellation, status and delivery receipts. No Telegram/email, Genie runtime, auto-upload, or customer-private operation until separately approved.
5. Candidate version/build and signed packaging/installation are separate release work. Never bypass Gatekeeper or change production systems to make this preview run.
