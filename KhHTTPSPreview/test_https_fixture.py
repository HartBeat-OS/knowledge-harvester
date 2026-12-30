"""Native local-only adversarial TLS and containment tests; no media downloads."""
import hashlib
import json
import os
import socket
import socketserver
import ssl
import subprocess
import tempfile
import threading
import time
import unittest
import uuid
from pathlib import Path

from transport import FixtureApproval, ORIGIN, MAX_BYTES, Rejected, run_fixture
from containment import isolated_probe, probe

DATA = b"controlled synthetic bytes, not playable media"
HASH = hashlib.sha256(DATA).hexdigest()


def cert(root, name, host):
    cfg = root / (name + ".cnf")
    key = root / (name + ".key")
    crt = root / (name + ".crt")
    cfg.write_text("[req]\ndistinguished_name=dn\nprompt=no\nx509_extensions=v3\n"
                   "[dn]\nCN=" + host + "\n[v3]\nsubjectAltName=DNS:" + host +
                   "\nbasicConstraints=critical,CA:TRUE\n"
                   "keyUsage=critical,digitalSignature,keyEncipherment,keyCertSign\n")
    subprocess.run(["openssl", "req", "-x509", "-nodes", "-newkey", "rsa:2048",
                    "-days", "2", "-config", str(cfg), "-keyout", str(key), "-out", str(crt)],
                   check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                   timeout=15)
    key.chmod(0o600)
    return str(crt), str(key)


class Handler(socketserver.BaseRequestHandler):
    def handle(self):
        try:
            self.request.settimeout(2)
            with self.server.ctx.wrap_socket(self.request, server_side=True) as tls:
                with tls.makefile("rb") as f:
                    line = f.readline(2048)
                    for _ in range(16):
                        if f.readline(2048) in (b"\r\n", b""):
                            break
                path = line.split(b" ")[1]
                self.server.seen.append(path.decode())
                case = self.server.case
                if case == "stall_headers":
                    time.sleep(1.8)
                    return
                if path == b"/redirect.mp4":
                    loc = {
                        "redirect": ORIGIN + "/video.mp4",
                        "loop": ORIGIN + "/redirect.mp4",
                        "external": "https://unapproved.invalid/video.mp4",
                        "duplicate_redirect": ORIGIN + "/video.mp4",
                    }.get(case, ORIGIN + "/video.mp4")
                    other = ("Location: " + loc + "\r\n") if case == "duplicate_redirect" else ""
                    tls.sendall(("HTTP/1.1 302 Found\r\nLocation: " + loc + "\r\n" + other +
                                 "Content-Length: 0\r\nConnection: close\r\n\r\n").encode())
                    return
                body = DATA
                status = "200 OK" if case != "status" else "404 Not Found"
                ct = "video/mp4" if case != "type" else "text/html"
                length = len(body)
                extras = ""
                if case == "duplicate_length":
                    extras = "Content-Length: " + str(length) + "\r\n"
                if case == "encoding":
                    extras = "Content-Encoding: gzip\r\n"
                if case == "transfer":
                    extras = "Transfer-Encoding: chunked\r\n"
                if case == "oversize":
                    length = MAX_BYTES + 1
                if case == "truncated":
                    body = body[:4]
                if case == "tamper":
                    body = b"x" * length
                if case == "missing_length":
                    length_header = ""
                else:
                    length_header = "Content-Length: " + str(length) + "\r\n"
                tls.sendall(("HTTP/1.1 " + status + "\r\nContent-Type: " + ct + "\r\n" +
                             length_header + extras + "Connection: close\r\n\r\n").encode())
                if case == "stall_body":
                    tls.sendall(body[:4])
                    time.sleep(1.8)
                    return
                tls.sendall(body)
        except (OSError, ValueError, IndexError):
            pass


class Server(socketserver.ThreadingTCPServer):
    daemon_threads = True
    allow_reuse_address = True


class HTTPSFixtures(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.temp = tempfile.TemporaryDirectory(prefix="kh-https-")
        cls.root = Path(cls.temp.name).resolve()
        cls.good, cls.good_key = cert(cls.root, "fixture", "fixture.test")
        cls.wrong, cls.wrong_key = cert(cls.root, "wrong", "other.test")
        cls.untrusted, cls.untrusted_key = cert(cls.root, "other", "fixture.test")

    @classmethod
    def tearDownClass(cls):
        cls.temp.cleanup()

    def setUp(self):
        self.jobs = Path(tempfile.mkdtemp(prefix="jobs-", dir=self.root))
        self.server = None

    def tearDown(self):
        if self.server is not None:
            self.server.shutdown()
            self.server.server_close()

    def start(self, case="ok", crt=None, key=None):
        self.server = Server(("127.0.0.1", 0), Handler)
        self.server.case = case
        self.server.seen = []
        self.server.ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        self.server.ctx.minimum_version = ssl.TLSVersion.TLSv1_2
        self.server.ctx.load_cert_chain(crt or self.good, key or self.good_key)
        threading.Thread(target=self.server.serve_forever, kwargs={"poll_interval": 0.02}, daemon=True).start()

    def run_case(self, case="ok", *, source="/video.mp4", redirect="", crt=None, key=None,
                 trust=None, seconds=3, digest=HASH, max_bytes=MAX_BYTES, cancel=None):
        self.start(case, crt, key)
        a = FixtureApproval(str(uuid.uuid4()), ORIGIN + source, digest, redirect, max_bytes, seconds)
        result = run_fixture(self.jobs, a, self.server.server_address[1], trust or self.good,
                             cancelled=cancel or (lambda: False))
        job = self.jobs / ("job-" + a.job_id)
        self.assertEqual(result, json.loads((job / "result.json").read_text()))
        self.assertFalse((job / "media.part").exists())
        self.assertFalse(result["live_network_enabled"])
        if result["status"] == "complete_fixture":
            self.assertEqual((job / "media.mp4").read_bytes(), DATA)
            self.assertEqual(result["expected_sha256"], HASH)
            self.assertEqual(result["media_sha256"], HASH)
            self.assertEqual(result["tls_hostname"], "fixture.test")
            self.assertEqual(result["verified_peer"], "127.0.0.1")
        else:
            self.assertFalse((job / "media.mp4").exists())
        return a, result

    def expect(self, code, *args, **kwargs):
        a, result = self.run_case(*args, **kwargs)
        self.assertEqual(result["code"], code)
        return a

    def test_success_replay(self):
        a = self.expect("verified_fixture")
        with self.assertRaises(Rejected):
            run_fixture(self.jobs, a, self.server.server_address[1], self.good)
        self.assertEqual(self.server.seen, ["/video.mp4"])

    def test_untrusted_certificate(self):
        self.expect("tls_denied", crt=self.untrusted, key=self.untrusted_key)
        self.assertEqual(self.server.seen, [])

    def test_bad_hostname(self):
        self.expect("tls_denied", crt=self.wrong, key=self.wrong_key, trust=self.wrong)
        self.assertEqual(self.server.seen, [])

    def test_approved_redirect(self):
        self.expect("verified_fixture", "redirect", source="/redirect.mp4", redirect=ORIGIN + "/video.mp4")
        self.assertEqual(self.server.seen, ["/redirect.mp4", "/video.mp4"])

    def test_unapproved_redirect(self):
        self.expect("redirect_denied", "redirect", source="/redirect.mp4")
        self.assertEqual(self.server.seen, ["/redirect.mp4"])

    def test_external_redirect(self):
        self.expect("redirect_denied", "external", source="/redirect.mp4", redirect=ORIGIN + "/video.mp4")
        self.assertEqual(self.server.seen, ["/redirect.mp4"])

    def test_redirect_loop(self):
        self.expect("redirect_denied", "loop", source="/redirect.mp4", redirect=ORIGIN + "/video.mp4")

    def test_duplicate_redirect(self):
        self.expect("redirect_denied", "duplicate_redirect", source="/redirect.mp4", redirect=ORIGIN + "/video.mp4")

    def test_unapproved_external_source(self):
        self.start()
        a = FixtureApproval(str(uuid.uuid4()), "https://unapproved.invalid/video.mp4", HASH)
        with self.assertRaises(Rejected):
            run_fixture(self.jobs, a, self.server.server_address[1], self.good)
        self.assertEqual(self.server.seen, [])
        self.assertEqual(list(self.jobs.iterdir()), [])

    def test_status(self):
        self.expect("response_denied", "status")

    def test_type(self):
        self.expect("response_denied", "type")

    def test_transfer_encoding(self):
        self.expect("response_denied", "transfer")

    def test_content_encoding(self):
        self.expect("response_denied", "encoding")

    def test_duplicate_length(self):
        self.expect("size_denied", "duplicate_length")

    def test_missing_length(self):
        self.expect("size_denied", "missing_length")

    def test_excess_length(self):
        self.expect("size_denied", "oversize")

    def test_approval_length(self):
        self.expect("size_denied", max_bytes=2)

    def test_truncated(self):
        self.expect("integrity_denied", "truncated")

    def test_digest(self):
        self.expect("integrity_denied", "tamper")

    def test_stalled_headers(self):
        started = time.monotonic()
        self.expect("deadline_exceeded", "stall_headers", seconds=0.6)
        self.assertLess(time.monotonic() - started, 1.5)

    def test_stalled_body(self):
        started = time.monotonic()
        self.expect("deadline_exceeded", "stall_body", seconds=0.6)
        self.assertLess(time.monotonic() - started, 1.5)

    def test_cancel_blocked_body(self):
        started = time.monotonic()
        self.expect("cancelled", "stall_body", seconds=3, cancel=lambda: time.monotonic() - started > 0.6)

    def test_private_root(self):
        self.start()
        self.jobs.chmod(0o755)
        a = FixtureApproval(str(uuid.uuid4()), ORIGIN + "/video.mp4", HASH)
        with self.assertRaises(Rejected):
            run_fixture(self.jobs, a, self.server.server_address[1], self.good)
        self.assertEqual(self.server.seen, [])


class ContainmentFixture(unittest.TestCase):
    def test_kernel_denies_reachable_loopback_to_worker_and_child(self):
        # Baseline listener genuinely reachable; no remote host is contacted.
        with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as listener:
            listener.bind(("127.0.0.1", 0))
            listener.listen(8)
            port = listener.getsockname()[1]
            self.assertFalse(probe(port), "baseline listener must be reachable")
            result = isolated_probe(port)
            self.assertEqual(result, "denied", "OS containment not verified: " + result)


if __name__ == "__main__":
    unittest.main(verbosity=2)
