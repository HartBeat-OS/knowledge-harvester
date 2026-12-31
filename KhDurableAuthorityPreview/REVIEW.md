# HB-KH-GENIE-LIVE-01 — Phase 4B offline fixture security remediation

Founder-authorized bounded follow-up to Harvester draft PR #56,
`5f357750a30f1578e1f21402a2b8f6e411ec7956`, independently source-reviewed in
[Core PR #45](https://github.com/HartBeat-OS/HartBeatOS/pull/45#pullrequestreview-6568759038).
Prior drafts, code and independent comments are preserved. Gate 4 OPEN;
external trial NOT READY. No KH finding closed.

Only three standalone synthetic fixture files changed. No product CLI,
application, URL denial, acquisition, public media, external network transport,
real worker, real credential, new dependency, runtime installation, release,
account, permission, sandbox or operating-system configuration change. No
migration from older fixture state. All keys are ephemeral synthetic test-only
material. No autonomous dispatch. The review does not establish the inherited
product call graph.

## Run (existing non-root POSIX Python 3.12+; no installs)

From a trusted checkout of the exact draft head:

    cd KhDurableAuthorityPreview
    python3 -I -B -m unittest discover -s . -p test_fixture.py -v

Local Linux Python 3.12.16: 92/92 tests passed (70 retained names and intents,
22 additional tests). Includes an expressly labelled limitation test: a passed
limitation test is not proof of durable rollback resistance. Native VM1 and
independent source-only acceptance of this increment require separate founder
authorization and exact source pins.

## Phase 4B review-disposition map

| Observation | Fixture-only change | Residual boundary |
| --- | --- | --- |
| N-01 / F-01 / I-09 | Under the pinned lock, an immutable bounded in-memory observation binds sequence, digest, ordered stable identity fields, state and receipt digest. Prior records must persist as an ordered prefix; only reserved-to-complete progression is allowed, and completed receipt binding cannot change. Validate proposed commit observation before writing; advance only after both stores are replaced. Tests cover omission, changed identity, reorder, reverse transition and changed completed receipt at higher sequence, and valid concurrent extensions. | Same live instance only. Fresh instance or restart has no independently durable history; interrupted first commit may leave the last observed state unchanged. Explicit limitation test demonstrates acceptance of an older valid synthetic pair by a fresh instance (unknown job, not quarantine). No durable anti-rollback claim or repair. |
| I-10 / F-01 | Version 2 anchor includes a synthetic HMAC over domain-separated canonical audience, sequence and ledger digest. Exact comparison on readback; MAC tamper and grant-MAC substitution tests. | Same ephemeral symmetric key belongs to trusted fixture caller; cannot stop replay of prior authentic pairs, key-holder compromise, snapshot/power-loss rollback, or prove independent authority. No persistent key or migration. |
| N-02/N-03 | Explicitly preserve fail-closed availability coupling, probe leftovers and dirty evidence; tests cover the leftover probe, dirty reserved job blocking all admissions/reconciliation, and tampered completed output blocking new admission while unrelated clean jobs can still reconcile. | No automatic cleanup, deletion, retry, repair, resumption, grant reuse, or operator recovery procedure. A caller must keep its process umask stable. |
| N-04/N-05 / F-03 | Fixed distinctions for pending ledger/anchor records, invalid parent context/tree, authority I/O denial, busy and unknown job. Initialization maps creation conflicts and OS errors to bounded fixed reasons; no overwrite or cleanup of competing/partial state. Tests fault-inject initialization conflict and I/O, reconcile I/O and busy, parent context and pending anchor. | I/O category is not proof that a failure is transient; no automatic retries. Initialization is not a cross-user synchronized service. Exact error distinctions are fixture diagnostics, not permission to repair. |
| N-06 / F-11 | Read-only and denial assertions include inode/device, mtime_ns, mode, link count, size and bytes for tested evidence; all hardlink artifacts inside private outer temp root. Fork-based process tests now run inside separate clean single-threaded Python test interpreters with bounded timeouts (no fixture secrets in argv); prior abrupt exit and one-winner assertions retained. Additional ledger depth, nonfinite and byte budget tests; authenticated invalid scope/binding rejected before lock. | Native ACL/ancestor semantics, filesystem locking, actual storage durability, platform-specific process behavior and complete independent runtime reproduction not established. Test-only injected faults are not power-loss testing. |
| N-07 / F-02 | Document that trust is ephemeral and not a custody boundary; reject ordinary pickle serialization and omit key from repr. | Key remains accessible to trusted Python caller and dataclass field introspection/asdict; not a secure secret container, issuer separation, revocation or real key custody. Never export or log. |

## Existing contract and security boundaries

- Fixed synthetic bytes; bounded canonical grant, authenticating before parsing
  or locking, strict scope/audience/binding, exact denial codes, expiry rechecks,
  explicit non-root private parent and pinned identities. Exclusive bounded lock,
  consumed grant/job/nonce, reservation before staging, bounded records/jobs and
  byte counts, ledger-before-anchor replacement, exact tree and metadata checks.
- Descriptor-relative no-follow regular-file reads with exact restrictive
  modes, ownership, single links, size/identity checks and readback remain.
  Reserved artifacts are inspected by metadata only, never trusted or resumed.
  Completed output remains same-component byte consistency, not independently
  verified evidence. Reconciliation is read-only; unsafe state is denied or
  quarantined, not made usable. Old evidence and old fixture stores are not
  migrated or rewritten by initialization.
- No whole-job CPU/RAM/disk/process/output/time containment, deny-default worker
  confinement, native dependency/build attestation, independent result
  verification, independently owned rollback-resistant anchor, real verify-only
  issuer, native ACL/ancestor checks, trusted clock or crash/power-loss proof.
  KH-01/02/03/04/05/06/07/08/09 and all remaining KH findings stay open.
- Phase 5 (native confinement, descendant lifecycle, egress and aggregate
  resource enforcement feasibility) remains separately gated. No public
  harvesting, real external trial, unattended operation, product integration,
  deployment, approval or merge.

## Rollback and acceptance

Abandon this new stacked draft through ordinary reviewed Git workflow. Do not
modify the earlier drafts or evidence, merge, install, or deploy. Next step is
separately authorized exact-pin native and independent source-only evaluation;
do not automatically reopen indefinite fixture polishing. Assess outstanding
production-only controls as blocked requirements in the next bounded design
decision.
