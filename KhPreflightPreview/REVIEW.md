# Genie pre-external-trial hardening and independent-review packet

Mission HB-KH-GENIE-LIVE-01. Founder authorized bounded security hardening and review preparation, not public harvesting. This is an additive standalone preview on the previously accepted PR #52 base f0e4317bd30152d446a1eb1f4dfca5712a69677a. No Core product code, GUI/CLI change, release, credentials, network configuration, new dependencies or unattended service.

## Run / evidence

From a trusted pinned checkout, as an existing non-root local operator:

    umask 077
    python3 -B KhPreflightPreview/test_preflight.py

Existing Python 3.8+ and OpenSSL with Ed25519 support required (Homebrew absolute path on macOS; /usr/bin/openssl on Linux). The test generates ephemeral fixture signing keys and TLS certificates in private temp directories, uses only the fixed loopback transport, then removes its own fixtures. No system trust store changes. Egress policy tests use fabricated DNS answers and never resolve or connect externally. No new software installation. No need to re-run the accepted actual Whisper/Harvester test: none of its code changes. Native new-suite acceptance pending.

Linux non-root: 35/35 new tests PASS (3.035 s), including actual local HTTPS after signed admission, invalid signature and substituted key, scope, audience, expiry, malformed JSON, over-budget grant, signed external URL/redirect denial, concurrent one-winner admission, cancellation, digest mismatch, interrupted reservation and read-only quarantine. The earlier 31-test increment passed before four further cases were added. Reconciliation checks exact artifact membership, private file ownership/modes, source digest and receipt binding. The test's use of a separate fixture-signer directory does **not** demonstrate separate OS identity/key custody.

## Proposed architecture and test ceilings (not production defaults)

- One trusted session root + unique trusted session audience, one signed grant/job; no retry or recreation after reserve. Authority signs canonical bytes (Ed25519). Trusted caller supplies pinned public-key digest and audience, not the message sender. Maximum grant size 4096 bytes, lifetime 120 s. Signed exact source/optional redirect, expected media SHA-256, byte and acquisition-time ceilings. No unsigned or expired input is admitted. Scope explicitly loopback-only even for a valid signature.
- Reuse PR #51 transport (64 KiB ceiling, 5 seconds max acquisition watchdog, fixed authenticated loopback, one explicitly approved redirect). Reserved private session and receipts bind grant, signature, key, acquisition receipt hash, job ID and audience. Reconciliation is read-only, including authentic expired grant; interrupted/inconsistent jobs quarantined, never silently rerun. Post-run artifact accounting checks exact membership and byte limits, **not** an aggregate live storage quota.
- Separate policy-only exact URL and IP:443 allowlist model builds on PR #50 canonical URL and public IPv4 checks. All fabricated answers must be allowed; mixed/private/IPv6 or unapproved redirects rejected. Real public DNS, egress firewall/proxy enforcement, route changes and bypass tests remain absent. The policy model has no live transport.
- Production candidate must retain separate acquisition identity, externally enforced deny-network processing, and immutable trust/approval storage outside the executing account. No general shell command or browser/session/cookie access.

## Independent reviewer checklist (request, not an independent review)

Review exact stacked PRs #49–52 and this additive candidate from pinned hashes. Do not access any signer private fixture key or copy Reviewer credentials into the Dev VM. Run tests from a trusted checkout in an independently controlled non-root environment; capture concise signed/attributable evidence using the existing separate Reviewer identity/authorized process. Review all failures and report severity, relevant file/line, reproducibility and remediation. A same-identity review, COMMENT, or passing test is not independent acceptance.

| Requirement | Evidence / remaining blocker |
| --- | --- |
| Authenticated exact-source approval | This preview verifies Ed25519 and pin, scope/audience/expiry/limits; prove real operator authorization and distinct protected key custody/trust configuration. |
| Single use and mission-state recovery | Atomic one-admission directory in trusted session, concurrent test, fail-closed reconciliation. Session root and audience must be immutable/unique outside worker control; prove crash durability, concurrent restart coordination, cross-identity tamper and rollback resistance. |
| Source rights | Only synthetic fixture signed; first external candidate must be a specific founder-owned/licensed or public-domain direct MP4, explicit rights/URL/digest, expiry and limits. Public social adapters, login/session cookies, DRM or bypasses excluded. |
| Egress / SSRF | PR #50 model, PR #51 loopback TLS, this exact-address allowlist model. Before any live trial, real deny-default acquisition egress at OS/proxy layer, constrained resolver, no inherited proxy/credentials, peer pinned and verified, revalidate every allowed redirect, IPv6 denied, test unauthorized endpoint/port, mixed/rebound DNS and redirect aliases. Do not enable live route until separate scope. |
| Offline processing | PR #52 founder native PASS for real FFmpeg/CLI/Whisper/OCR under macOS deny-network profile, no known fixture-listener contact. Not full hostile-code, IPC, filesystem or side-channel isolation; require protected dependencies and independent tests of process/ordinary descendants and escape paths. |
| Resource control | Existing transport outer watchdog + per-process CPU/file/fd limits and media cap; signed bounds and post-run artifact accounting. No aggregate kernel storage, memory/PID/CPU or full lifecycle hard timeout proof. Must validate OS-enforced controls on actual native worker before any external trial. |
| Package integrity | PR #52 native fixture ZIP CRC/manifest hashes/speech/SRT/frame/OCR, replay and original preserved. Verify immutable handoff between identities, source-to-package receipt integrity, untrusted parser handling and retention/recovery policies. |
| No operational reachability | CLI unchanged, fixture verifier rejects public source even with authentic fixture signature; inspect diff and entry points, fail closed if any required control unavailable. |
| Rollback | Discard only this additive test checkout/temporary fixtures if desired. Keep accepted VM clone and RC2 binary/model/evidence unchanged. No merge, install or deployment. |

## Decisions and blocked scope

35 test results are developer evidence, not certification. Native acceptance must precede independent assessment of this candidate. Missing OS enforcement, authentic real-world approval custody, protected runtime transitions and whole-job resource limits are blockers, not PASS. No public URL allowed. No changes to production Genie, Reviewer credentials, Golden Masters, budgets, main, MVP1-001 or Gate 4. Further work on actual external acquisition requires a separately scoped security design/implementation and review; a live trial requires separate explicit founder approval after blockers are resolved. Avoid repeated native tests of unchanged components.

