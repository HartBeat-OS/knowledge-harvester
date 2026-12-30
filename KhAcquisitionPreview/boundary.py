"""Offline-only acquisition contract. No DNS, sockets, HTTP, browser or downloader.

The resolver/transport in the test harness is scripted. This is a policy and
transaction prototype, NOT an operating-system egress sandbox.
"""
import hashlib
import ipaddress
import json
import math
import os
import re
import stat
import time
import uuid
from dataclasses import dataclass
from urllib.parse import urlsplit

MAX_BYTES = 256 * 1024 * 1024
MAX_SECONDS = 60
MAX_REDIRECTS = 2
MAX_CHUNK = 64 * 1024
_LABEL = re.compile(r"[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\Z")
_PATH = re.compile(r"/(?:[A-Za-z0-9_-]+/)*[A-Za-z0-9_-]+\.mp4\Z")
_SHA = re.compile(r"[0-9a-f]{64}\Z")
# Reject special ranges even where Python versions differ on is_global.
_DENY = tuple(map(ipaddress.ip_network, (
    "0.0.0.0/8", "10.0.0.0/8", "100.64.0.0/10", "127.0.0.0/8",
    "169.254.0.0/16", "172.16.0.0/12", "192.0.0.0/24", "192.0.2.0/24",
    "192.168.0.0/16", "192.88.99.0/24", "198.18.0.0/15", "198.51.100.0/24",
    "203.0.113.0/24", "224.0.0.0/4", "240.0.0.0/4",
)))

class Denied(Exception):
    """Stable, non-secret failure code."""

def deny(code):
    raise Denied(code)

def canonical_url(raw):
    if not isinstance(raw, str) or not 1 <= len(raw) <= 2048:
        deny("url_invalid")
    if not raw.isascii() or any(ord(c) <= 32 or ord(c) >= 127 for c in raw):
        deny("url_invalid")
    # Deliberately narrow direct HTTPS file contract; no encoding, credentials,
    # queries/fragments, custom ports, numeric host aliases, or relative paths.
    if not raw.startswith("https://") or any(c in raw for c in "%\\?#@"):
        deny("url_invalid")
    try:
        u = urlsplit(raw)
    except ValueError:
        deny("url_invalid")
    host = u.netloc
    labels = host.split(".")
    if (not 1 <= len(host) <= 253 or len(labels) < 2
            or any(not _LABEL.fullmatch(x) for x in labels)
            or not re.fullmatch(r"[a-z]{2,63}", labels[-1])
            or not _PATH.fullmatch(u.path)):
        deny("url_invalid")
    if raw != "https://" + host + u.path:
        deny("url_invalid")
    return raw, host

def public_ipv4_answers(answers):
    # Fail closed on mixed, empty, oversized, noncanonical, IPv6, or special IP
    # results. This preview accepts IPv4 only; future IPv6 support needs review.
    if not isinstance(answers, (list, tuple)) or not 1 <= len(answers) <= 16:
        deny("dns_denied")
    allowed = []
    for item in answers:
        try:
            if not isinstance(item, str):
                deny("dns_denied")
            ip = ipaddress.IPv4Address(item)
        except ValueError:
            deny("dns_denied")
        if str(ip) != item or not ip.is_global or any(ip in n for n in _DENY):
            deny("dns_denied")
        allowed.append(item)
    return tuple(sorted(set(allowed)))

@dataclass(frozen=True)
class Approval:
    # Created by trusted operator/test code, never derived from message content.
    job_id: str
    source: str
    expected_sha256: str
    redirects: tuple = ()
    max_bytes: int = MAX_BYTES
    max_seconds: float = MAX_SECONDS
    rights: str = "synthetic_fixture"

    def check(self):
        try:
            if str(uuid.UUID(self.job_id)) != self.job_id:
                deny("approval_invalid")
        except (ValueError, TypeError, AttributeError):
            deny("approval_invalid")
        canonical_url(self.source)
        if (self.rights != "synthetic_fixture" or not isinstance(self.expected_sha256, str)
                or not _SHA.fullmatch(self.expected_sha256)
                or type(self.max_bytes) is not int or not 1 <= self.max_bytes <= MAX_BYTES
                or type(self.max_seconds) not in (float, int)
                or not math.isfinite(self.max_seconds) or not 0 < self.max_seconds <= MAX_SECONDS
                or not isinstance(self.redirects, tuple) or len(self.redirects) > MAX_REDIRECTS):
            deny("approval_invalid")
        for url in self.redirects:
            canonical_url(url)
        if len(set((self.source,) + self.redirects)) != 1 + len(self.redirects):
            deny("approval_invalid")

@dataclass(frozen=True)
class Reply:
    status: int
    peer: str
    tls_hostname: str
    body: tuple = ()
    location: str = ""
    length: object = None
    content_type: str = "video/mp4"

def open_private_root(root):
    if (os.geteuid() == 0 or not os.path.isabs(root)
            or os.path.realpath(root) != root):
        deny("private_root_required")
    try:
        fd = os.open(root, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    except OSError:
        deny("private_root_required")
    st = os.fstat(fd)
    if st.st_uid != os.geteuid() or st.st_mode & 0o077:
        os.close(fd)
        deny("private_root_required")
    return fd

def write_receipt(fd, result):
    # Only newly reserved jobs can publish. No overwrite of a prior receipt.
    data = (json.dumps(result, sort_keys=True, separators=(",", ":")) + "\n").encode()
    with os.fdopen(os.open("receipt.tmp", os.O_WRONLY | os.O_CREAT | os.O_EXCL
                           | os.O_NOFOLLOW, 0o600, dir_fd=fd), "wb") as out:
        out.write(data)
        out.flush()
        os.fsync(out.fileno())
    os.link("receipt.tmp", "result.json", src_dir_fd=fd, dst_dir_fd=fd, follow_symlinks=False)
    os.unlink("receipt.tmp", dir_fd=fd)
    os.fsync(fd)

def acquire(root, request_url, approval, transport, clock=time.monotonic, cancelled=lambda: False):
    """Run one synthetic transaction; return bounded receipt or raise Denied.

    Transport contract: resolve(host), request(url, selected_ip, hostname,
    remaining_seconds) -> scripted Reply; chunks never fetched from a socket.
    """

    approval.check()
    canonical_url(request_url)
    if request_url != approval.source:
        deny("source_not_authorized")
    root_fd = open_private_root(root)
    job_fd = None
    try:
        try:
            os.mkdir("job-" + approval.job_id, 0o700, dir_fd=root_fd)
        except FileExistsError:
            deny("job_exists_reconcile")
        os.fsync(root_fd)
        job_fd = os.open("job-" + approval.job_id, os.O_RDONLY | os.O_DIRECTORY
                         | os.O_NOFOLLOW, dir_fd=root_fd)
        deadline = clock() + approval.max_seconds
        result = {"schema_version": 1, "job_id": approval.job_id,
                  "mode": "synthetic_only", "live_network_enabled": False,
                  "source_sha256": hashlib.sha256(request_url.encode()).hexdigest()}
        def remaining():
            if cancelled():
                deny("cancelled")
            value = deadline - clock()
            if not math.isfinite(value) or value <= 0:
                deny("deadline_exceeded")
            return value
        try:
            current = request_url
            visited = set()
            redirect_count = 0
            while True:
                remaining()
                _, host = canonical_url(current)
                if current in visited or current not in (approval.source,) + approval.redirects:
                    deny("redirect_denied")
                visited.add(current)
                pinned = public_ipv4_answers(transport.resolve(host))
                remaining()
                # Pass the selected exact destination and TLS hostname to transport.
                # Fake peer assertion is NOT real transport-level DNS/TLS assurance.
                peer = pinned[0]
                reply = transport.request(current, peer, host, remaining())
                remaining()
                if reply.peer != peer or reply.tls_hostname != host:
                    deny("peer_or_tls_mismatch")
                if reply.status in (301, 302, 303, 307, 308):
                    redirect_count += 1
                    if redirect_count > MAX_REDIRECTS or reply.location not in approval.redirects:
                        deny("redirect_denied")
                    current = reply.location
                    continue
                if reply.status != 200 or reply.content_type != "video/mp4":
                    deny("response_denied")
                break
            if (type(reply.length) is not int or not 1 <= reply.length <= approval.max_bytes):
                deny("size_denied")
            size = 0
            digest = hashlib.sha256()
            with os.fdopen(os.open("media.part", os.O_WRONLY | os.O_CREAT | os.O_EXCL
                                  | os.O_NOFOLLOW, 0o600, dir_fd=job_fd), "wb") as out:
                for chunk in reply.body:
                    remaining()
                    if type(chunk) is not bytes or not 1 <= len(chunk) <= MAX_CHUNK:
                        deny("chunk_denied")
                    size += len(chunk)
                    if size > approval.max_bytes or size > reply.length:
                        deny("size_denied")
                    out.write(chunk)
                    digest.update(chunk)
                if size != reply.length or digest.hexdigest() != approval.expected_sha256:
                    deny("integrity_denied")
                remaining()
                out.flush()
                os.fsync(out.fileno())
            remaining()
            os.link("media.part", "media.mp4", src_dir_fd=job_fd,
                    dst_dir_fd=job_fd, follow_symlinks=False)
            os.unlink("media.part", dir_fd=job_fd)
            os.fsync(job_fd)
            result.update(status="complete_synthetic", code="verified_fixture",
                          size_bytes=size, media_sha256=digest.hexdigest(), redirect_count=redirect_count)
        except Denied as e:
            try:
                os.unlink("media.part", dir_fd=job_fd)
            except FileNotFoundError:
                pass
            result.update(status="failed", code=str(e))
        except Exception:
            # Transport/IO failures cannot produce a completed result. No raw errors.
            try:
                os.unlink("media.part", dir_fd=job_fd)
            except FileNotFoundError:
                pass
            result.update(status="failed", code="fixture_or_io_failure")
        write_receipt(job_fd, result)
        return result
    finally:
        if job_fd is not None:
            os.close(job_fd)
        os.close(root_fd)

def reconcile(root, job_id):
    """Read-only recovery; never rerun, erase, or grant authority."""
    try:
        if str(uuid.UUID(job_id)) != job_id:
            deny("approval_invalid")
    except (ValueError, TypeError, AttributeError):
        deny("approval_invalid")
    fd = open_private_root(root)
    job = None
    try:
        try:
            job = os.open("job-" + job_id, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW,
                          dir_fd=fd)
            job_stat = os.fstat(job)
            if job_stat.st_uid != os.geteuid() or job_stat.st_mode & 0o077:
                return "reconcile_required"
            with os.fdopen(os.open("result.json", os.O_RDONLY | os.O_NOFOLLOW
                                   | os.O_NONBLOCK, dir_fd=job), "rb") as src:
                if not stat.S_ISREG(os.fstat(src.fileno()).st_mode):
                    return "reconcile_required"
                raw = src.read(8193)
                if len(raw) > 8192:
                    return "reconcile_required"
                data = json.loads(raw)
            if (data.get("job_id") != job_id or data.get("schema_version") != 1
                    or data.get("mode") != "synthetic_only"
                    or data.get("live_network_enabled") is not False):
                return "reconcile_required"
            if data.get("status") == "failed":
                # Failed jobs with a published media file or partial are quarantined.
                for name in ("media.mp4", "media.part"):
                    try:
                        os.stat(name, dir_fd=job, follow_symlinks=False)
                        return "reconcile_required"
                    except FileNotFoundError:
                        pass
                return "failed_recorded"
            if data.get("status") != "complete_synthetic" or data.get("code") != "verified_fixture":
                return "reconcile_required"
            for name in ("media.part", "receipt.tmp"):
                try:
                    os.stat(name, dir_fd=job, follow_symlinks=False)
                    return "reconcile_required"
                except FileNotFoundError:
                    pass
            expected = data["size_bytes"]
            if type(expected) is not int or not 1 <= expected <= MAX_BYTES:
                return "reconcile_required"
            digest = hashlib.sha256()
            size = 0
            with os.fdopen(os.open("media.mp4", os.O_RDONLY | os.O_NOFOLLOW
                                   | os.O_NONBLOCK, dir_fd=job), "rb") as media:
                if not stat.S_ISREG(os.fstat(media.fileno()).st_mode):
                    return "reconcile_required"
                for block in iter(lambda: media.read(MAX_CHUNK), b""):
                    size += len(block)
                    if size > expected:
                        return "reconcile_required"
                    digest.update(block)
            if size == expected and digest.hexdigest() == data["media_sha256"]:
                return "complete_synthetic_verified"
        except (OSError, ValueError, TypeError, KeyError, AttributeError):
            pass
        return "reconcile_required"
    finally:
        if job is not None:
            os.close(job)
        os.close(fd)
