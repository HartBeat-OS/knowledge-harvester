# Controlled HTTPS to native Knowledge Harvester: integrated fixture preview

Mission HB-KH-GENIE-LIVE-01. Founder approved this bounded local-only integration on 2026-12-29 Pacific. This is a test harness, not a production acquisition interface. Builds on the exact PR #51 controlled-HTTPS fixture and the protected RC2 offline speech CLI (build 10911, source 4dfcdb2fe0b22f133f68e17239b8ce63b74024ec).

## Acceptance
- Create a small, original playable MP4 using a fixed text frame and, on VM1, the previously validated synthetic speech WAV. Assert both streams and bounded duration and size.
- Acquire over fixture-specific TLS on loopback; verify exact approved URL, peer, hostname, bytes, SHA-256 and persisted receipt. Reject replay, cancellation and altered receipt.
- With the same real FFmpeg command, prove reachable loopback baseline, then deny network under OS restriction; verify local decode and watchdog cancellation.
- On arm64 macOS only, as non-admin Genie, verify the protected CLI SHA against the prior native-tested binary and verify the protected pinned Whisper model. Execute the actual CLI with network denied and bounded elapsed time. No fallback if restriction fails.
- Verify complete result, ZIP CRC, exact manifest membership and all file hashes, input preservation, expected speech, timestamped SRT, OCR text and frame references. Reject replay and preserve result.
- Evidence is private in a new account-owned directory. The ephemeral loopback listeners close; no public listener or trust-store modification. No existing app, CLI, model, source, permission or account is changed.

## Run
Portable regression: `python3 -B test_https_fixture.py`, `python3 -B test_integrated_fixture.py`, `python3 -B integrated_fixture.py --linux-decoder-test`. Linux requires existing ffmpeg, ffprobe, openssl and permitted unprivileged network namespace; uses synthetic tone instead of speech. Mock ZIP unit tests test verifier only.
Native acceptance: stage these scripts and their PR #51 dependencies from pinned checkout in a new read-only-for-Genie source directory, then switch to standard Genie with a clean environment and accessible working directory. Run `python3 -B integrated_fixture.py --native CLI MODEL WAV CLI_SHA256`, with absolute protected paths, prior tested synthetic WAV and SHA of the prior tested executable. Do not run as root, download models or reinstall. Native success marker: GENIE NATIVE HTTPS TO KNOWLEDGE PACKAGE PASS; inspect private integration-result.json and archive digest.

## Status / limits
Linux: 24 HTTPS and isolation regressions passed, 6 package verifier unit tests passed, and actual local playable MP4 TLS acquisition plus real FFmpeg network-denial/local-decode/cancellation test passed. Native integrated acceptance is pending founder-run VM1 execution. The fixture's deny-network test is not a general hostile-code sandbox or proof of all IPC routes; the model/binary checks are not comprehensive supply-chain attestations; watchdog does not enforce aggregate disk/log/CPU quotas or guarantee recovery from a filesystem stall. No public URL, credentials, browser/session access, automatic intake, background service, unattended readiness or deployment is authorized. Independent review and separate founder approval remain prerequisites for any external trial. Gate 4 remains OPEN.
