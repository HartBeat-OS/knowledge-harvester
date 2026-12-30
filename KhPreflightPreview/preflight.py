"""Signed single-use local-fixture admission. No public network entry point.

Trusted operator supplies the trust anchor, session ID and private session root.
No signer, private key, message connector, public resolver or credential access.
"""
import hashlib
import json
import os
import re
import stat
import subprocess
import sys
import tempfile
import time
import uuid
from pathlib import Path

# Reuse exact tested boundary and loopback transport, not an alternate client.
BASE = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(BASE / "KhAcquisitionPreview"))
sys.path.insert(0, str(BASE / "KhHTTPSPreview"))
from boundary import Denied, open_private_root, write_receipt, canonical_url, public_ipv4_answers
from transport import FixtureApproval, ORIGIN, MAX_BYTES, MAX_SECONDS, run_fixture

MAX_GRANT = 4096
MAX_RECORD = 8192
MAX_TTL = 120
FIELDS = {"version", "scope", "issuer", "audience", "job_id", "source", "redirect",
          "expected_sha256", "max_bytes", "max_seconds", "issued_at", "expires_at"}
SHA = re.compile(r"[0-9a-f]{64}\Z")
ED25519_PREFIX = bytes.fromhex("302a300506032b6570032100")


def require(ok, code):
    if not ok:
        raise Denied(code)


def digest(data):
    return hashlib.sha256(data).hexdigest()


def canonical(obj):
    return json.dumps(obj, sort_keys=True, separators=(",", ":"), ensure_ascii=True,
                      allow_nan=False).encode("ascii")


def no_duplicates(pairs):
    result = {}
    for key, value in pairs:
        require(key not in result, "duplicate_json_key")
        result[key] = value
    return result


def decode(raw, limit=MAX_GRANT):
    require(type(raw) is bytes and 0 < len(raw) <= limit, "record_size_denied")
    try:
        value = json.loads(raw.decode("ascii"), object_pairs_hook=no_duplicates,
                           parse_constant=lambda _: require(False, "nonfinite_json"))
        require(type(value) is dict and raw == canonical(value), "noncanonical_json")
    except (ValueError, UnicodeError, RecursionError, TypeError):
        raise Denied("invalid_json") from None
    return value


def uid(value):
    try:
        return type(value) is str and str(uuid.UUID(value)) == value
    except (ValueError, TypeError, AttributeError):
        return False


def openssl_path():
    path = "/opt/homebrew/bin/openssl" if sys.platform == "darwin" else "/usr/bin/openssl"
    require(os.path.isfile(path) and os.access(path, os.X_OK), "signature_backend_missing")
    return path


def verify_signature(raw, signature, public_der, pinned_sha):
    require(type(public_der) is bytes and len(public_der) == 44
            and public_der.startswith(ED25519_PREFIX)
            and type(pinned_sha) is str and SHA.fullmatch(pinned_sha)
            and digest(public_der) == pinned_sha, "trust_anchor_denied")
    require(type(signature) is bytes and len(signature) == 64, "signature_denied")
    # Private transient copies, no arbitrary user-supplied executable or key path.
    with tempfile.TemporaryDirectory(prefix="kh-verify-") as work:
        root = Path(work)
        for name, data in (("grant", raw), ("signature", signature), ("public.der", public_der)):
            fd = os.open(str(root / name), os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
            with os.fdopen(fd, "wb") as out:
                out.write(data)
        try:
            rc = subprocess.run([openssl_path(), "pkeyutl", "-verify", "-pubin",
                                 "-keyform", "DER", "-inkey", str(root / "public.der"),
                                 "-rawin", "-in", str(root / "grant"),
                                 "-sigfile", str(root / "signature")],
                                env={"LC_ALL": "C"}, stdin=subprocess.DEVNULL,
                                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                                close_fds=True, timeout=3).returncode
        except (OSError, subprocess.TimeoutExpired):
            raise Denied("signature_backend_failed") from None
        require(rc == 0, "signature_denied")


def verify_grant(raw, sig, public_der, pinned_sha, audience, request_url, *, now=None,
                 recovery=False):
    """Recovery accepts an expired authentic grant for read-only verification only."""
    grant = decode(raw)
    verify_signature(raw, sig, public_der, pinned_sha)
    require(set(grant) == FIELDS and type(grant["version"]) is int and grant["version"] == 1
            and grant["scope"] == "loopback_https_fixture" and grant["issuer"] == "fixture-authority"
            and uid(audience) and grant["audience"] == audience and uid(grant["job_id"]),
            "scope_denied")
    require(grant["source"] in (ORIGIN + "/video.mp4", ORIGIN + "/redirect.mp4")
            and grant["source"] == request_url
            and grant["redirect"] in ("", ORIGIN + "/video.mp4")
            and grant["source"] != grant["redirect"], "source_denied")
    require(type(grant["expected_sha256"]) is str and SHA.fullmatch(grant["expected_sha256"])
            and type(grant["max_bytes"]) is int and 1 <= grant["max_bytes"] <= MAX_BYTES
            and type(grant["max_seconds"]) is int and 1 <= grant["max_seconds"] <= MAX_SECONDS,
            "budget_denied")
    now = int(time.time()) if now is None else now
    issued, expires = grant["issued_at"], grant["expires_at"]
    require(type(now) is int and type(issued) is int and type(expires) is int
            and 0 <= issued <= now and 0 < expires - issued <= MAX_TTL
            and (recovery or now < expires), "grant_expired_or_invalid")
    return grant


def candidate_endpoint(url, approved_urls, approved_endpoints, dns_answers):
    """Offline policy model ONLY: no resolution or connection. Exact IPv4:443 allowlist.
    DNS is supplied by tests; all answers must belong to the separate trusted policy.
    """
    _, host = canonical_url(url)
    require(url in approved_urls and host in approved_endpoints, "egress_not_approved")
    pinned = public_ipv4_answers(dns_answers)
    allowed = public_ipv4_answers(approved_endpoints[host])
    require(set(pinned).issubset(allowed), "egress_address_denied")
    return pinned[0], 443, host


def read_regular(path, cap):
    fd = os.open(str(path), os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
    with os.fdopen(fd, "rb") as src:
        st = os.fstat(src.fileno())
        require(stat.S_ISREG(st.st_mode) and st.st_uid == os.geteuid()
                and not st.st_mode & 0o077 and st.st_nlink == 1, "private_file_required")
        data = src.read(cap + 1)
        require(len(data) <= cap and len(data) == st.st_size, "artifact_budget_denied")
        return data


def private_dir(path):
    fd = open_private_root(str(path))
    os.close(fd)


def inspect_artifacts(admission, grant):
    """Positive completion only after exact private artifact tree and byte budget checks."""
    private_dir(admission)
    require({p.name for p in admission.iterdir()} in
            ({"result.json", "acquisition"}, {"result.json", "acquisition", "final"}),
            "admission_artifact_denied")
    acq = admission / "acquisition"
    private_dir(acq)
    require({p.name for p in acq.iterdir()} == {"job-" + grant["job_id"]},
            "acquisition_artifact_denied")
    job = acq / ("job-" + grant["job_id"])
    private_dir(job)
    raw = read_regular(job / "result.json", MAX_RECORD)
    r = json.loads(raw.decode("ascii"), object_pairs_hook=no_duplicates)
    require(type(r) is dict and r.get("schema_version") == 1
            and r.get("job_id") == grant["job_id"] and r.get("mode") == "loopback_https_fixture"
            and r.get("live_network_enabled") is False
            and r.get("source_sha256") == digest(grant["source"].encode())
            and r.get("approved_redirect_sha256") == digest(grant["redirect"].encode())
            and r.get("expected_sha256") == grant["expected_sha256"], "receipt_binding_denied")
    files = {p.name for p in job.iterdir()}
    if r.get("status") == "complete_fixture":
        require(files == {"result.json", "media.mp4"} and r.get("code") == "verified_fixture"
                and r.get("verified_peer") == "127.0.0.1" and r.get("tls_hostname") == "fixture.test",
                "complete_artifact_denied")
        media = read_regular(job / "media.mp4", grant["max_bytes"])
        require(0 < len(media) == r.get("size_bytes")
                and digest(media) == r.get("media_sha256") == grant["expected_sha256"],
                "media_integrity_denied")
    else:
        require(files == {"result.json"} and r.get("status") == "failed"
                and r.get("size_bytes") == 0 and r.get("code") in
                {"cancelled", "deadline_exceeded", "dns_denied", "tls_denied", "peer_denied",
                 "redirect_denied", "response_denied", "size_denied", "integrity_denied", "io_denied"},
                "failed_artifact_denied")
    # Post-execution accounting, not kernel-enforced storage quota.
    return r, digest(raw)


def binding(grant, raw, sig, pin):
    return {"grant_sha256": digest(raw), "signature_sha256": digest(sig), "key_sha256": pin,
            "audience": grant["audience"], "job_id": grant["job_id"],
            "scope": "loopback_https_fixture", "public_harvesting": False}


def save_record(path, record):
    fd = open_private_root(str(path))
    try:
        write_receipt(fd, record)
    finally:
        os.close(fd)


def run_approved(root, raw, sig, public_der, pinned_sha, audience, request_url,
                 port, fixture_ca, cancelled=lambda: False):
    """One signed job per trusted session root; existing reservation never retried."""
    g = verify_grant(raw, sig, public_der, pinned_sha, audience, request_url)
    root = Path(root)
    fd = open_private_root(str(root))
    try:
        try:
            os.mkdir("admission", 0o700, dir_fd=fd)
        except FileExistsError:
            raise Denied("session_consumed_reconcile") from None
        os.fsync(fd)
    finally:
        os.close(fd)
    a = root / "admission"
    record = binding(g, raw, sig, pinned_sha)
    save_record(a, record)
    acq = a / "acquisition"
    acq.mkdir(mode=0o700)
    approval = FixtureApproval(g["job_id"], g["source"], g["expected_sha256"],
                               g["redirect"], g["max_bytes"], g["max_seconds"])
    # Expiry/cancellation rechecked during controlled acquisition. The session
    # remains consumed on any failure, including interrupted receipt publication.
    expired_or_cancelled = lambda: time.time() >= g["expires_at"] or cancelled()
    result = run_fixture(acq, approval, port, fixture_ca, cancelled=expired_or_cancelled)
    verified, receipt_hash = inspect_artifacts(a, g)
    require(result == verified, "receipt_disagreement")
    final = dict(record, acquisition_receipt_sha256=receipt_hash, status=
                 "complete_fixture" if result["status"] == "complete_fixture" else "failed")
    final_dir = a / "final"
    final_dir.mkdir(mode=0o700)
    save_record(final_dir, final)
    return final


def reconcile(root, raw, sig, public_der, pinned_sha, audience, request_url):
    """Read only; never rerun, repair, restore, delete or admit any job."""
    try:
        g = verify_grant(raw, sig, public_der, pinned_sha, audience, request_url, recovery=True)
        root = Path(root)
        private_dir(root)
        a = root / "admission"
        private_dir(a)
        expected = binding(g, raw, sig, pinned_sha)
        require(json.loads(read_regular(a / "result.json", MAX_RECORD),
                           object_pairs_hook=no_duplicates) == expected, "grant_binding_denied")
        r, rh = inspect_artifacts(a, g)
        final_dir = a / "final"
        private_dir(final_dir)
        require({p.name for p in final_dir.iterdir()} == {"result.json"}, "final_artifact_denied")
        status = "complete_fixture" if r["status"] == "complete_fixture" else "failed"
        final = dict(expected, acquisition_receipt_sha256=rh, status=status)
        require(json.loads(read_regular(final_dir / "result.json", MAX_RECORD),
                           object_pairs_hook=no_duplicates) == final, "final_receipt_denied")
        return "complete_fixture_verified" if status == "complete_fixture" else "failed_recorded"
    except (Denied, OSError, ValueError, KeyError, TypeError, AttributeError):
        return "reconcile_required"
