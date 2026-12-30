"""Controlled HTTPS experiment only. No operational URL acquisition entry point.

Uses a fixed logical origin and actual loopback DNS/TCP/TLS/HTTP, never an
external host. The caller is trusted fixture code, not a messaging endpoint.
"""
import hashlib
import http.client
import json
import math
import os
import resource
import signal
import socket
import ssl
import stat
import subprocess
import sys
import time
import uuid
from dataclasses import dataclass
from pathlib import Path

ORIGIN = "https://fixture.test"
HOST = "fixture.test"
PATHS = ("/video.mp4", "/redirect.mp4")
MAX_BYTES = 65536
MAX_SECONDS = 5
CODES = {
    10: "dns_denied", 11: "tls_denied", 12: "peer_denied",
    13: "redirect_denied", 14: "response_denied", 15: "size_denied",
    16: "integrity_denied", 17: "io_denied",
}


class Rejected(Exception):
    def __init__(self, code):
        self.code = code


def reject(code):
    raise Rejected(code)


@dataclass(frozen=True)
class FixtureApproval:
    job_id: str
    source: str
    sha256: str
    redirect: str = ""
    max_bytes: int = MAX_BYTES
    seconds: float = MAX_SECONDS

    def check(self):
        try:
            valid_id = str(uuid.UUID(self.job_id)) == self.job_id
            valid_hash = (isinstance(self.sha256, str) and len(self.sha256) == 64 and
                          all(c in "0123456789abcdef" for c in self.sha256))
        except (AttributeError, TypeError, ValueError):
            reject("approval_denied")
        if (not valid_id or not valid_hash
                or not isinstance(self.source, str) or not isinstance(self.redirect, str)
                or self.source not in tuple(ORIGIN + x for x in PATHS)
                or self.redirect not in ("", ORIGIN + "/video.mp4")
                or self.redirect == self.source
                or type(self.max_bytes) is not int or not 1 <= self.max_bytes <= MAX_BYTES
                or type(self.seconds) not in (int, float)
                or not math.isfinite(self.seconds) or not 0 < self.seconds <= MAX_SECONDS):
            reject("approval_denied")


def resolve_fixture(port):
    # Actual resolver API, but only localhost is ever looked up. No DNS
    # configuration, external lookups or public-IP override in this preview.
    answers = socket.getaddrinfo("localhost", port, socket.AF_INET, socket.SOCK_STREAM)
    if not answers or any(a[4] != ("127.0.0.1", port) for a in answers):
        reject("dns_denied")
    return "127.0.0.1"


def request(path, port, ca, deadline):
    def remaining():
        left = deadline - time.monotonic()
        if left <= 0:
            reject("io_denied")
        return left

    ip = resolve_fixture(port)
    ctx = ssl.create_default_context(cafile=ca)
    ctx.minimum_version = ssl.TLSVersion.TLSv1_2
    # Only the ephemeral fixture trust anchor is used.
    ctx.check_hostname = True
    ctx.verify_mode = ssl.CERT_REQUIRED
    raw = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    try:
        raw.settimeout(remaining())
        raw.connect((ip, port))
        if raw.getpeername() != (ip, port):
            reject("peer_denied")
        raw.settimeout(remaining())
        with ctx.wrap_socket(raw, server_hostname=HOST) as tls:
            if tls.getpeername() != (ip, port):
                reject("peer_denied")
            tls.settimeout(remaining())
            # Fixed path from approved fixture list, no injected header fields.
            tls.sendall(("GET " + path + " HTTP/1.1\r\nHost: " + HOST +
                         "\r\nAccept: video/mp4\r\nAccept-Encoding: identity\r\n"
                         "Connection: close\r\n\r\n").encode("ascii"))
            response = http.client.HTTPResponse(tls)
            try:
                tls.settimeout(remaining())
                response.begin()
                yield response, tls, remaining
            finally:
                response.close()
    finally:
        raw.close()


def exact_header(response, name):
    values = response.headers.get_all(name, [])
    if len(values) != 1:
        reject("response_denied")
    return values[0]


def worker(approval, port, ca, job):
    """Fixed fixture worker. Parent watchdog also bounds blocking DNS/TLS/I/O."""
    resource.setrlimit(resource.RLIMIT_CORE, (0, 0))
    resource.setrlimit(resource.RLIMIT_FSIZE, (MAX_BYTES, MAX_BYTES))
    resource.setrlimit(resource.RLIMIT_CPU, (5, 5))
    resource.setrlimit(resource.RLIMIT_NOFILE, (32, 32))
    approval.check()
    if type(port) is not int or not 1024 <= port <= 65535:
        reject("approval_denied")
    deadline = time.monotonic() + approval.seconds
    current = approval.source
    visited = set()
    while True:
        if current in visited or current not in (approval.source, approval.redirect):
            reject("redirect_denied")
        visited.add(current)
        if current not in tuple(ORIGIN + x for x in PATHS):
            reject("redirect_denied")
        with _request_context(current[len(ORIGIN):], port, ca, deadline) as (response, tls, remaining):
            if response.status in (301, 302, 303, 307, 308):
                locations = response.headers.get_all("Location", [])
                if len(locations) != 1 or not approval.redirect or locations[0] != approval.redirect:
                    reject("redirect_denied")
                current = locations[0]
                continue
            if response.status != 200 or exact_header(response, "Content-Type") != "video/mp4":
                reject("response_denied")
            if response.headers.get_all("Transfer-Encoding") or response.headers.get_all("Content-Encoding"):
                reject("response_denied")
            lengths = response.headers.get_all("Content-Length", [])
            if (len(lengths) != 1 or not lengths[0].isascii() or not lengths[0].isdigit()
                    or len(lengths[0]) > 6):
                reject("size_denied")
            length = int(lengths[0])
            if not 1 <= length <= approval.max_bytes:
                reject("size_denied")
            digest = hashlib.sha256()
            size = 0
            fd = os.open(str(job / "media.part"), os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
            with os.fdopen(fd, "wb") as out:
                while size < length:
                    tls.settimeout(remaining())
                    chunk = response.read(min(4096, length - size))
                    if not chunk:
                        reject("integrity_denied")
                    out.write(chunk)
                    digest.update(chunk)
                    size += len(chunk)
                if size != length or digest.hexdigest() != approval.sha256:
                    reject("integrity_denied")
                remaining()
                out.flush()
                os.fsync(out.fileno())
            return


from contextlib import contextmanager
_request_context = contextmanager(request)


def run_fixture(root, approval, port, ca, cancelled=lambda: False):
    """Run only one bounded controlled fixture; no public endpoint accepted."""
    approval.check()
    if (type(port) is not int or not 1024 <= port <= 65535
            or not os.path.isabs(ca) or not os.path.isfile(ca)):
        reject("approval_denied")
    root = Path(root)
    st = root.lstat()
    if (os.geteuid() == 0 or not root.is_absolute() or root.resolve() != root
            or not stat.S_ISDIR(st.st_mode) or st.st_uid != os.geteuid() or st.st_mode & 0o077):
        reject("private_root_required")
    job = root / ("job-" + approval.job_id)
    try:
        job.mkdir(mode=0o700)
    except FileExistsError:
        reject("job_exists_reconcile")
    started = time.monotonic()
    cmd = [sys.executable, "-I", "-B", str(Path(__file__).resolve()), "--fixture-worker",
           json.dumps(approval.__dict__), str(port), ca, str(job)]
    child = None
    code = "io_denied"
    size = 0
    try:
        if cancelled():
            code = "cancelled"
        else:
            child = subprocess.Popen(cmd, cwd=job, env={"LC_ALL": "C"},
                                     stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                                     stderr=subprocess.DEVNULL, close_fds=True, start_new_session=True)
            while True:
                if cancelled():
                    code = "cancelled"
                    break
                if time.monotonic() - started >= approval.seconds:
                    code = "deadline_exceeded"
                    break
                rc = child.poll()
                if rc is not None:
                    code = "verified_fixture" if rc == 0 else CODES.get(rc, "io_denied")
                    break
                time.sleep(0.01)
        if code == "verified_fixture":
            part = job / "media.part"
            fd = os.open(part, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
            with os.fdopen(fd, "rb") as src:
                st = os.fstat(src.fileno())
                if not stat.S_ISREG(st.st_mode) or st.st_uid != os.geteuid():
                    reject("integrity_denied")
                data = src.read(approval.max_bytes + 1)
            size = len(data)
            if not 1 <= size <= approval.max_bytes or hashlib.sha256(data).hexdigest() != approval.sha256:
                reject("integrity_denied")
            if cancelled():
                reject("cancelled")
            if time.monotonic() - started >= approval.seconds:
                reject("deadline_exceeded")
            os.link(part, job / "media.mp4", follow_symlinks=False)
    except Rejected as exc:
        code = exc.code
    except Exception:
        code = "io_denied"
    finally:
        if child is not None:
            if child.poll() is None:
                try:
                    os.killpg(child.pid, signal.SIGKILL)
                except ProcessLookupError:
                    pass
            child.wait(timeout=2)
        (job / "media.part").unlink(missing_ok=True)
    result = {"schema_version": 1, "job_id": approval.job_id, "mode": "loopback_https_fixture",
              "live_network_enabled": False, "status": "complete_fixture" if code == "verified_fixture" else "failed",
              "code": code, "source_sha256": hashlib.sha256(approval.source.encode()).hexdigest(),
              "approved_redirect_sha256": hashlib.sha256(approval.redirect.encode()).hexdigest(),
              "expected_sha256": approval.sha256, "size_bytes": size if code == "verified_fixture" else 0}
    if code == "verified_fixture":
        result.update(media_sha256=approval.sha256, tls_hostname=HOST,
                      verified_peer="127.0.0.1")
    # No overwrite or auto-resume, even on interruption. Evidence is synthetic.
    with (job / "receipt.tmp").open("x", encoding="utf-8") as out:
        json.dump(result, out, sort_keys=True)
        out.write("\n")
        out.flush()
        os.fsync(out.fileno())
    os.link(job / "receipt.tmp", job / "result.json")
    (job / "receipt.tmp").unlink()
    fd = os.open(job, os.O_RDONLY | os.O_DIRECTORY)
    try:
        os.fsync(fd)
    finally:
        os.close(fd)
    return result


if __name__ == "__main__":
    if len(sys.argv) != 6 or sys.argv[1] != "--fixture-worker":
        sys.exit(17)
    try:
        worker(FixtureApproval(**json.loads(sys.argv[2])), int(sys.argv[3]), sys.argv[4], Path(sys.argv[5]))
    except Rejected as e:
        sys.exit(next((n for n, code in CODES.items() if code == e.code), 17))
    except ssl.SSLError:
        sys.exit(11)
    except (OSError, ValueError, http.client.HTTPException):
        sys.exit(17)
