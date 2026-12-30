# HB-KH-GENIE-LIVE-01 — durable authority, offline synthetic preview

Founder-approved Phase 4 only; additive to exact Harvester PR #54 base
`b93f929ad95ba06f555055ecb0fe0a5f9840f669`. No change to the existing
CLI, application, URL denial, prior preview sources, accounts, sandbox profiles,
permissions, OS or network configuration, release, signing or production.
No public media, network transport, subprocess worker, real media parser,
Whisper, provider, actual signing credential or autonomous dispatch is used.
Gate 4 OPEN; external trial NOT READY.

## Run (existing non-root POSIX Python 3.12+; no installs)

From a trusted checkout of the exact new draft head, with the existing
non-root local interpreter:

    cd KhDurableAuthorityPreview
    python3 -I -B -m unittest discover -s . -p test_fixture.py -v

The test suite imports its sibling fixture module through discovery, uses only
private, disposable synthetic roots, and runs bounded fixed local child
processes. No sudo, downloads, external requests or package installation.
Native test execution must be separately authorized. Local portable suite results
do not represent native macOS or independent-review acceptance.

## Design and test coverage

- Explicit setup once in an empty authority-owned private parent. Reopening
  requires the trusted ephemeral fixture configuration, including pinned parent,
  authority, anchor, jobs and lock identities. Authority, not the worker,
  owns the ledger. The independent simulated authority audience and ephemeral
  HMAC secret are not job data; fixture keys never persisted or published.
  HMAC is a **distinct synthetic-only** protocol; existing Ed25519 loopback
  grant policy is unchanged. No production authentication or key custody proof.
- Canonical bounded JSON and strict fields, expiration/size/scope/policy checks
  before reservation. Only one known synthetic input, no URL/source/path
  fields, arbitrary executable, or network API.
- Single authority lock across jobs and independently opened handles/processes;
  bound lock wait, 32 records, 64 KiB ledger, 4 KiB grant, 8 KiB receipt and
  1 KiB synthetic media. Exclusive job ID, grant digest and nonce reservation
  persisted before any staging. Ledger and separately stored model anchor
  committed by synced temporary write and same-directory rename. If either
  side is missing, rolled back independently, or update interrupted, fail
  closed. No automatic repair, retry, reuse or garbage collection.
- Directory-descriptor-relative paths, exact owner/modes, no-follow and
  single-link bounded regular-file reads, exact membership, explicit modes,
  readback before simulated processing and completion. Private sealed fixture
  job contains exactly four files: input, handoff, deterministic synthetic
  result and receipt. Receipt binds job, input, grant, policy, handoff and
  actual result digest/size. Reconciliation reads/validates without mutations;
  reserved/incomplete or tampered completion quarantines. An inconsistent
  completed artifact prevents new admission.
- Dependency policy covers an exact manifest of four **synthetic byte
  identities** for processor, verifier, model and runtime; missing, extra,
  wrong digest or mismatched policy rejected. This is not native dynamic
  library or executable attestation, and no real executable is run by it.
- Tests cover exclusive admission (threads and two child processes), distinct
  root/authority denial, repeated nonce/job/grant, re-open, process exit
  after reservation without normal cleanup, persisted ledger/anchor mismatch
  and interruption, read-only recovery, exact receipt/input/result binding,
  symlink/hardlink/extra artifacts, unsafe mode, lock replacement, malformed,
  oversized and expired grants, policy mismatch, explicit umask and bounds.
  Local test children only; no pressure or arbitrary execution.

## Finding disposition

| Contract group | Fixture contribution | Still required |
| --- | --- | --- |
| S03 / KH-03 | Durable authority-owned single-use model across job roots, reopens, concurrent admission and process exit | Protected real authority, independent rollback-resistant storage and native reproduction |
| S06 / KH-07, KH-10 | Bounded synthetic byte/manifest/result handoff and tamper rejection | Actual immutable cross-UID/parser handoff, bounded independent package verifier and full ancestor/ACL review |
| S09 / KH-10, KH-11, KH-15 | Non-follow descriptor reads, exact tree/modes, no-write quarantine/recovery | Native FS semantics and actual crash/power-loss/recovery review |
| S10 / KH-17 | Fixed scope and bounded canonical grant parser, fixture authentication | Real operator signature/key custody and trusted clock review |
| S05 / KH-06, KH-12 | Exact synthetic dependency membership and digest policy | Native source/artifact/linkage/loader/certificate/backend verification |
| S11 / KH-19 | Fixed, bounded result, job-relative artifact name, no paths or raw logs in receipts | Actual processing/AI evidence validation and log confinement |

No finding is closed by the developer's fixture tests. KH-01/02/04/05/08
(default-deny confinement, native whole-job limits and termination/egress)
are outside this increment. KH-09 real operator credentials are unchanged.
Independent source and native evidence, plus founder acceptance, remain mandatory.

## Explicit limitations / trust model

Authority-local same-UID code and the caller's private root/identity pins are
trusted. File modes provide a fixture model, not protection against a compromised
authority or actual separate UID. The anchor lives in a distinct private
directory but shares the test authority and filesystem: simultaneous rollback
of both stores, filesystem snapshot rollback, trusted-clock rollback, actual
power loss, privileged ACL/mount/native differences, hostile media/parser
behavior and OS-level containment are **not** proven. Abrupt child exit tests
process interruption, not storage power failure. A fresh fixture authority has
a distinct audience and key; no recovery of a lost key/config is attempted.
A failed initialization requires a new explicitly created test root, not
automatic recreation of the same authority. No external credentials or real
keys. Future durable trusted anchor and signature custody require a distinct
authorization and independent review.

Reference API definitions: [Python file-descriptor and filesystem operations](https://docs.python.org/3/library/os.html),
[Python file locking](https://docs.python.org/3/library/fcntl.html).
These are design primitives, not guarantees across all filesystems.

Rollback: abandon this additive draft, or revert its files through ordinary
reviewed Git workflow. Existing #49–54 and RC2 stay intact. Do not merge,
install or redeploy from this fixture.
