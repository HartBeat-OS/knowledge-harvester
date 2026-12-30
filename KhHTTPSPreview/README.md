# Genie HTTPS and isolation — local-only preview

Founder-authorized incremental experiment, separate from RC2, headless CLI and
synthetic boundary. **No operational acquisition route exists.** No externally
reachable service, external resolver query, media URL, real account or cloud
inference. Not a production security boundary or release.

## Native test

From this directory as non-root, with existing Python 3.8+ and OpenSSL:

```sh
python3 -B test_https_fixture.py
```

The test generates ephemeral self-signed fixture certificates and temporary
keys in a private directory, starts a server bound to 127.0.0.1 only, and
cleans up. It never writes the system trust store. No install, sudo, new
permissions, persistent service or network settings changes. Test data is
synthetic bytes, not playable media. Do not substitute a public hostname.

- Actual localhost resolution, numeric endpoint pin, actual peer check before
  and after TLS; fixture certificate trust, SNI and hostname verification.
  Only the two fixed logical fixture URLs are allowed. Redirects are manually
  checked; no external URLs or arbitrary address overrides enter the flow.
- HTTP success, exact content type and unambiguous bounded Content-Length;
  reject encoding, missing/duplicate lengths, oversized/truncated/hash-invalid
  payloads. Parent rechecks bytes before publishing a non-overwriting receipt.
- Fixed child has a clean environment, no inherited descriptors except stdio,
  CPU/file/descriptor/core limits, one 64 KiB media ceiling and maximum five
  seconds watchdog with process group cancellation even during blocked TLS/HTTP
  reads. No generic shell launcher. Receipt/final fsync, process startup and
  filesystem stalls are not proven hard whole-job limits; no aggregate
  filesystem quota or malicious descendant containment.
- OS containment fixture: verify an actual local listener is reachable outside
  isolation, then prove the same endpoint unreachable from isolated fixed
  worker and its normal Python child. Linux uses an unprivileged user/network
  namespace with current UID mapping. macOS uses existing sandbox-exec
  with deny network policy if supported; failure is a failed test, not a
  fallback. Native macOS behavior is unverified until tested. No privilege
  expansion. This is not full isolation of Harvester/FFmpeg/Whisper,
  filesystem, IPC, namespace escape or hostile arbitrary code.

## Required before operational acquisition

Actual external DNS/public routing, real external egress allowlist and DNS
rebinding/peer enforcement outside loopback, signed/trusted approval
authority, private immutable storage under distinct identities, authenticated
provenance and whole-job supervision still need implementation and
independent review. Keep acquisition and offline processing separate.
Use a dedicated constrained acquisition identity or network namespace with
deny-by-default egress allowlist, and externally enforced offline restriction
on the actual media-processing executable and its descendants. Test actual
dependency chain, bypass attempts and fail closed if enforcement unavailable.
No new OS configuration without explicit scope. Later direct user-owned
synthetic media acquisition requires separate approval; no social platform
adapter or unattended listener. Existing synthetic boundary remains in
KhAcquisitionPreview and existing CLI capabilities remain unchanged.

Reference: Python ssl documentation and Linux network_namespaces(7).
