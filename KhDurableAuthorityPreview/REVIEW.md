# HB-KH-GENIE-LIVE-01 — Phase 4A offline fixture remediation

Founder-approved follow-up to pinned Harvester PR #55
`509593cc4876e94de9bf7fb6c1e9c5e512e43f5e`, independently reviewed in
[Core PR #44](https://github.com/HartBeat-OS/HartBeatOS/pull/44#pullrequestreview-6564886908).
Original review evidence remains pinned; this is a new stacked draft, not approval
or acceptance of the earlier review. Gate 4 OPEN; external trial NOT READY.

Only three standalone fixture files changed. The Harvester CLI, application, URL
denial, prior preview sources, accounts, sandbox profiles, permissions, OS/network
configuration, release, signing and production are untouched. No public media,
network transport, real worker/media/parser/Whisper, real signing credential,
provider or autonomous dispatch. Tests use only private disposable synthetic roots,
fixed bounded local test children and an ephemeral symmetric fixture key. No
runtime installation or migration from prior fixture state.

## Run (existing non-root POSIX Python 3.12+; no installs)

From a trusted checkout of the exact draft head:

    cd KhDurableAuthorityPreview
    python3 -I -B -m unittest discover -s . -p test_fixture.py -v

Local Linux Python 3.12.16: 70/70 tests passed, including all 45 original test
method names with sharpened assertions and 25 new test methods. No native or
independent acceptance of Phase 4A is implied. Native execution requires
separate authorization and exact source pins. Never run as root.

## Remediation and verification map

| Finding | Fixture improvement | Residual boundary |
| --- | --- | --- |
| F-01 / KH-03 | In-memory sequence and digest high-water mark updated after validated load and successful two-record commit, under lock. Reject lower sequence and same-sequence conflicting digest. Exact paired-rollback and equal-sequence tests in private synthetic roots. | Same live Authority instance only, no persistent monotonic counter or independently owned anchor. New instances/restarts and snapshot or power-loss rollback remain unproven. |
| F-02 / KH-17, F-06 | Signing helper and crash seams moved exclusively to test module; no fault parameter exposed in fixture API. Tests inject fixed failures using test-only mocks. | Symmetric ephemeral fixture HMAC verifier can still sign; no real key custody, issuer separation, or revocation. |
| F-03 / KH-15 | Read-only reconciliation reports fixed quarantine_authority_inconsistent status and fixed reason for failed authority state load. Admission denied; lock busy, wrong parent/caller and unknown job remain distinct denials. | No automatic repair, overwrite, resume, or grant reuse. Trusted operator recovery procedure separately gated. |
| F-04 / KH-11 | Fresh empty directory mode probe in trusted private root before reservation (and initialization), removed in finally; reject owner-restricting umask without consuming grant. No process-global umask change or chmod of unexpected entries. | Caller must keep umask stable during admission; interrupted probe fails exact-tree check and is not auto-repaired. No native ACL/ancestor guarantee. |
| F-05 / KH-17 | Type/size and MAC verification before decoding or taking lock; bounded syntax depth of 16 (ignores quoted and escaped brackets); expiry rechecked after lock, before reservation and before completing. | No trusted clock, external identity or hostile external parser proof. |
| F-07 / KH-10 | Reserved roots checked for type, owner, exact allowed modes, bounded known entry names and metadata (regular file, single link, permitted restrictive modes, size caps). Never read reserved artifact contents; reject dirty/inconsistent reserved entries. | Not recursive or aggregate CPU/RAM/disk enforcement, same-UID model only. |
| F-08 / KH-06 | Exact denial assertions distinguish grant policy-binding failure from synthetic policy-pin failure; latter exercised with test-only changed policy constants. | Synthetic membership/digest checks only, no native executable, dylib/loader, trust-chain or model attestation. |
| F-09 / KH-12 | Phase 4A fixture build label distinct; explicitly label rather than measured identity. | Independent artifact and native build verification still BLOCKED. |
| F-10 / KH-10/11/15 | Document remaining platform, filesystem, ACL/ancestor/capabilities and durability requirements. | No power-loss or native FS semantics proof. |
| F-11 | Exact denial reasons, unchanged-state checks, completed-grant root copy, lock-busy, input/signature, clock boundaries, identity, concurrency, reserved-tree and interrupted-write tests. | Test execution is not independent source review or a product system guarantee. |
| F-12 / KH-07 | Existing verified_synthetic_fixture status explicitly means same-component byte consistency, not independent verification. | Immutable cross-UID handoff and independent result verification still BLOCKED. |

## Existing contract preserved

- Fixed input, strict scope and ephemeral fixture HMAC; no URL/path/executable fields.
- Explicit private parent, trusted identity pins and exclusive bounded lock. One
  consumed grant/job/nonce; reservation persists before job staging. Bounded
  record, job and byte counts. Ledger-before-anchor synced replacement; inconsistent
  state, missing store, interrupted transition and pending records fail closed.
- Descriptor-relative no-follow accesses, exact owner/modes, single-link bounded
  regular-file reads and readback; completed job contains exactly four known
  artifacts. No implicit repair or retry. Source bytes and receipt bound by
  digest and size. Reserved artifact metadata is checked, not trusted as evidence.
- The empty mode probe is not job staging and contains no media or grant data.
  A crash may leave a probe, which is quarantined by exact tree validation.
  No process-global mode adjustment. Existing file modes remain restricted.
- Resource bounds here cover synthetic record and entry sizes/counts and lock
  wait, not whole-job resources or public network egress. One supported test
  process may still own all fixture resources under the same UID.
- Native filesystem durability (including power loss), real independent anchor,
  separate-UID trust, real verify-only authorization, immutable handoff, native
  dependency/build identity, parser confinement, descendant termination and
  aggregate CPU/RAM/disk/process/output/time enforcement remain separate work.
  KH-01/02/04/05/08/09 and all existing KH findings remain open. No security
  finding is closed by developer tests.

## Rollback and acceptance

Abandon this new stacked draft or use ordinary reviewed Git workflow. Do not
merge or install. Original PR #55, prior #49–54, Core #44 review and working RC2
are unchanged. Independent source review and native VM1 testing of this exact
candidate require separate acceptance. Phase 5 is separately gated; no public
harvesting, external trial or production approval.
