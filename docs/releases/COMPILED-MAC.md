# Compiled macOS distribution — v1.8.4 / build 10909

## Maintainer signing input (not an end-user installer)

Native Apple Silicon CI builds the stable source with warnings treated as errors, verifies the bundle, and runs `package-mac-signing-input.sh`. This produces:
- `HartBeatOS-KnowledgeHarvester-v1.8.4-build10909-arm64-UNNOTARIZED-signing-input.zip`
- SHA-256 checksum and provenance file (source commit, architecture, release identity and ad-hoc signing status).

The workflow uploads the files to its authenticated Actions artifact, with 90-day retention subject to repository settings. The archive contains the app only, including offline setup/guide, notices, authorized brand assets and bundled test samples. It contains no Homebrew binaries, model weights, developer credentials or user libraries. Download the exact artifact from the successful run and validate the hash. To regenerate later, check out the exact v1.8.4 release and run `bash build-mac.sh && bash package-mac-signing-input.sh` on an Apple Silicon development Mac. The package script only writes into the checkout's build directory; it does not install, change security or publish.

## Consumer package gate — pending founder signing setup

1. Use the official Apple Developer ID Application certificate authorized for HartBeat OS, and a protected notarization credential on an authorized Mac or release environment. Do not paste certificate passphrases, private keys, Apple credentials or API keys into chat, committed source or public logs.
2. Verify input ZIP SHA-256 and exact source tree; extract using macOS archive tooling. Review the app bundle, licenses, entitlements and supported macOS versions. Sign with Developer ID Application, hardened runtime and secure timestamp; preserve the reviewed explicit audio-input entitlement, not development signing settings.
3. Verify signature, submit a notarization archive to Apple's notary service, wait for Accepted, staple the returned ticket to the app, verify the staple and assess Gatekeeper. Inspect notarization logs if rejected. Never bypass an assessment failure.
4. Create the consumer ZIP or DMG from the verified stapled app; re-extract or mount and verify signature, ticket and Gatekeeper assessment. Record SHA-256 and source commit. Test download/install/launch on a clean supported Apple Silicon Mac, upgrade from RC9/source edition, permission prompts and authorized short capture/transcription workflows. Confirm the app's identity and version/build. A drag-to-Applications installation requires explicit handling of prior app copies; preserve backups and library data.
5. Only after these gates pass, attach the consumer package and checksum to the v1.8.4 release, with a clearly separated nontechnical installation guide. Do not attach the UNNOTARIZED signing input as the consumer download. If the developer identity, code signature, notarization, or clean-install evidence is missing, consumer distribution remains pending; source remains available.

No paid account enrollment or change to repository secrets is authorized by the source release itself. See Apple's official Developer ID and notarization guidance at https://developer.apple.com/developer-id/ and https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution.
