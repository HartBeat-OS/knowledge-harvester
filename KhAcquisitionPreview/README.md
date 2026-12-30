# HB-KH-GENIE-LIVE-01 — synthetic acquisition boundary

**Developer preview, synthetic only.** Based on the accepted RC2 headless candidate
`4dfcdb2fe0b22f133f68e17239b8ce63b74024ec`. This directory is separate from the
GUI/CLI and contains no live resolver, HTTP client, downloader, browser, server,
message connector or media processor. The existing CLI's URL acquisition remains
disabled. No new installation, root execution, privileges, paid inference,
automatic runtime or Gate 4 acceptance.

## Run

From a trusted checkout with existing Python 3.8+ on a non-root macOS/Linux
operator account, use:

    cd KhAcquisitionPreview
    python3 -B test_boundary.py

No packages or services are installed. Tests create private temporary directories
and delete only their own test fixtures. The worker uses the current Python
interpreter; do not point it at an untrusted checkout. The synthetic data is
intentionally *not* a playable MP4; the prior RC2 native processing test remains
separate and is not repeated.

## Components

- `boundary.py`: typed operator approval and exact direct HTTPS MP4 source,
  canonical URL, all-answer IPv4 public-class check, explicit approved redirect
  list, simulated endpoint binding, deadline/cancel checks, byte and chunk caps,
  expected SHA-256, private reserved job, atomic non-overwriting receipt,
  read-only hash recovery.
- `fixtures.py`: fixed in-memory source and transport; DNS/HTTP examples are
  fabricated. No real DNS resolution or external request occurs.
- `supervisor.py` / `fixture_worker.py`: fixed local process modes, explicit
  interpreter, minimal environment, no command-string or arbitrary command
  input, no inherited stdin or output, new process group, deadline/cancel kill,
  per-process file/CPU/open-file limits, ordinary descendant test.
- `test_boundary.py`: positive and adverse cases; prior receipt and interrupted
  job preservation, no implicit retries/cleanup of existing jobs.

## Intentional pilot limits

Only exact approved, canonical direct HTTPS .mp4 identities, no credentials,
queries, fragments, percent encoding, arbitrary ports, IP-literal or ambiguous
hosts. Only IPv4 public-class answers, all answers must pass; IPv6 fails closed.
Redirects must be individually approved, checked again, bounded and cycle-free.
Model approval is trusted in-process test construction, not a signature or an
authentication mechanism. The expected digest binds the permitted synthetic
bytes to the specific job. There is no public API for operator approval and no
production trust in these receipts.

Policy maxima: 256 MiB, 60 seconds, 2 redirects, 64 KiB per chunk; fixtures use
much smaller amounts. The fake reader cannot establish real DNS, connection,
TLS, media validity, network isolation or transport limits. The check between
events is cooperative; the separate fixed fixture supervisor demonstrates an
actual outer wall deadline and cancellation. Its file cap is per-file, CPU
and fd limits per-process, process-group kill covers ordinary group members,
not arbitrary escaped/untrusted subprocesses. No aggregate filesystem quota,
memory ceiling, PID namespace, crash/restart daemon or OS egress sandbox is
implemented. Same-UID adversaries and hostile code are not isolated. Proof on
Linux is not proof on macOS. Recovery never grants authorization or retries an
interrupted job. Failure never claims a verified package; receipt-less or
inconsistent jobs require reconciliation.

## Release boundary and next dependency

Use the two-stage architecture: a separately isolated acquisition process may
eventually retrieve one explicitly authorized user-owned or public-domain
direct media source, and a separate offline processing worker receives only
validated local bytes and a provenance receipt. No broad URL fetching or
social platform extractor is included. Before a separately approved live test,
independent review must address actual network allowlisting at OS/proxy layer,
DNS rebinding/redirect restrictions and exact peer/TLS validation, bounded
transport including blocked I/O, independently enforced storage and process
limits/containment, authenticated approval and provenance, immutable runtime
dependency chain and no provider credentials, verified offline worker egress
denial, content and platform rights, and native Mac behavior. Retain denial by
default if any isolation evidence is missing. Treat social-platform adapters
as later rights-reviewed, separately gated work.

References for review: OWASP Server-Side Request Forgery Prevention Cheat Sheet
and Python standard-library subprocess, os and resource documentation.
