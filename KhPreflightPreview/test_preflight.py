"""Offline/local-only signed fixture tests. Ephemeral keys are test data."""
import hashlib
from concurrent.futures import ThreadPoolExecutor
import os
import ssl
import subprocess
import tempfile
import threading
import time
import unittest
import uuid
from pathlib import Path

from preflight import (Denied, ORIGIN, candidate_endpoint, canonical, digest, openssl_path,
                       reconcile, run_approved, verify_grant)
from test_https_fixture import DATA, Handler, Server, cert


class PreflightTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.old_umask = os.umask(0o077)
        cls.temp = tempfile.TemporaryDirectory(prefix="kh-preflight-")
        cls.root = Path(cls.temp.name).resolve()
        cls.signers = cls.root / "fixture-signer"
        cls.signers.mkdir(mode=0o700)
        cls.key, cls.public = cls.keypair("trusted")
        cls.other, cls.other_public = cls.keypair("other")
        cls.pin = digest(cls.public)
        cls.crt, cls.tls_key = cert(cls.root, "tls", "fixture.test")

    @classmethod
    def cmd(cls, *args):
        subprocess.run([openssl_path(), *map(str, args)], check=True,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                       stdin=subprocess.DEVNULL, env={"LC_ALL": "C"}, timeout=5)

    @classmethod
    def keypair(cls, name):
        private = cls.signers / (name + ".pem")
        public = cls.signers / (name + ".der")
        cls.cmd("genpkey", "-algorithm", "ED25519", "-out", private)
        cls.cmd("pkey", "-in", private, "-pubout", "-outform", "DER", "-out", public)
        return private, public.read_bytes()

    @classmethod
    def tearDownClass(cls):
        cls.temp.cleanup()
        os.umask(cls.old_umask)

    def setUp(self):
        self.session = Path(tempfile.mkdtemp(dir=self.root, prefix="session-"))
        self.audience = str(uuid.uuid4())
        now = int(time.time())
        self.g = {"version": 1, "scope": "loopback_https_fixture", "issuer": "fixture-authority",
                  "audience": self.audience, "job_id": str(uuid.uuid4()),
                  "source": ORIGIN + "/video.mp4", "redirect": "",
                  "expected_sha256": hashlib.sha256(DATA).hexdigest(),
                  "max_bytes": 1024, "max_seconds": 3, "issued_at": now - 1, "expires_at": now + 60}
        self.server = None

    def tearDown(self):
        if self.server is not None:
            self.server.shutdown()
            self.server.server_close()

    def signed(self, raw=None, key=None):
        raw = canonical(self.g) if raw is None else raw
        with tempfile.TemporaryDirectory(dir=self.signers) as tmp:
            p = Path(tmp)
            (p / "data").write_bytes(raw)
            self.cmd("pkeyutl", "-sign", "-inkey", key or self.key,
                     "-rawin", "-in", p / "data", "-out", p / "sig")
            return raw, (p / "sig").read_bytes()

    def start(self, case="ok"):
        self.server = Server(("127.0.0.1", 0), Handler)
        self.server.case = case
        self.server.seen = []
        self.server.ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        self.server.ctx.load_cert_chain(self.crt, self.tls_key)
        threading.Thread(target=self.server.serve_forever, kwargs={"poll_interval": 0.02}, daemon=True).start()

    def args(self, signed=None, *, public=None, pin=None, audience=None, url=None):
        raw, sig = self.signed() if signed is None else signed
        return (raw, sig, self.public if public is None else public,
                self.pin if pin is None else pin, self.audience if audience is None else audience,
                self.g["source"] if url is None else url)

    def run_case(self, args, **kw):
        return run_approved(self.session, *args, self.server.server_address[1], self.crt, **kw)

    def no_request(self, args, code):
        if self.server is None:
            self.start()
        with self.assertRaisesRegex(Denied, code):
            self.run_case(args)
        self.assertEqual(self.server.seen, [])
        self.assertFalse((self.session / "admission").exists())

    def test_real_tls_single_use_and_recovery(self):
        self.start()
        args = self.args()
        self.assertEqual(self.run_case(args)["status"], "complete_fixture")
        self.assertEqual(reconcile(self.session, *args), "complete_fixture_verified")
        with self.assertRaisesRegex(Denied, "session_consumed"):
            self.run_case(args)
        self.g["job_id"] = str(uuid.uuid4())
        with self.assertRaisesRegex(Denied, "session_consumed"):
            self.run_case(self.args())
        self.assertEqual(self.server.seen, ["/video.mp4"])

    def test_concurrent_admission_one_winner(self):
        self.start()
        args = self.args()
        def attempt():
            try:
                return self.run_case(args)["status"]
            except Denied as e:
                return str(e)
        with ThreadPoolExecutor(max_workers=2) as pool:
            results = list(pool.map(lambda _: attempt(), range(2)))
        self.assertCountEqual(results, ["complete_fixture", "session_consumed_reconcile"])
        self.assertEqual(self.server.seen, ["/video.mp4"])

    def test_signed_media_hash_mismatch(self):
        self.start()
        self.g["expected_sha256"] = "0" * 64
        args = self.args()
        self.assertEqual(self.run_case(args)["status"], "failed")
        self.assertEqual(reconcile(self.session, *args), "failed_recorded")

    def test_signed_redirect_no_authority_for_external_location(self):
        self.start("external")
        self.g.update(source=ORIGIN + "/redirect.mp4", redirect=ORIGIN + "/video.mp4")
        args = self.args()
        self.assertEqual(self.run_case(args)["status"], "failed")
        self.assertEqual(reconcile(self.session, *args), "failed_recorded")
        self.assertEqual(self.server.seen, ["/redirect.mp4"])

    def test_acquisition_receipt_tampering(self):
        self.start()
        args = self.args()
        self.run_case(args)
        receipt = self.session / "admission" / "acquisition" / ("job-" + self.g["job_id"]) / "result.json"
        receipt.write_bytes(receipt.read_bytes() + b" ")
        self.assertEqual(reconcile(self.session, *args), "reconcile_required")

    def test_wrong_signature(self):
        self.no_request(self.args(self.signed(key=self.other)), "signature_denied")

    def test_key_substitution(self):
        self.no_request(self.args(self.signed(key=self.other), public=self.other_public), "trust_anchor_denied")

    def test_tampered_grant(self):
        raw, sig = self.signed()
        self.g["max_bytes"] = 2048
        self.no_request(self.args((canonical(self.g), sig)), "signature_denied")

    def test_signed_public_source_denied(self):
        self.g["source"] = "https://external.invalid/video.mp4"
        self.no_request(self.args(), "source_denied")

    def test_signed_public_redirect_denied(self):
        self.g["redirect"] = "https://external.invalid/video.mp4"
        self.no_request(self.args(), "source_denied")

    def test_wrong_requested_source(self):
        self.no_request(self.args(url=ORIGIN + "/redirect.mp4"), "source_denied")

    def test_wrong_audience(self):
        self.no_request(self.args(audience=str(uuid.uuid4())), "scope_denied")

    def test_expired(self):
        self.g.update(issued_at=int(time.time()) - 10, expires_at=int(time.time()) - 1)
        self.no_request(self.args(), "grant_expired")

    def test_future_issue(self):
        now = int(time.time())
        self.g.update(issued_at=now + 15, expires_at=now + 30)
        self.no_request(self.args(), "grant_expired")

    def test_long_ttl(self):
        self.g["expires_at"] = self.g["issued_at"] + 121
        self.no_request(self.args(), "grant_expired")

    def test_signed_excess_budget(self):
        self.g["max_bytes"] = 65537
        self.no_request(self.args(), "budget_denied")

    def test_signed_excess_time(self):
        self.g["max_seconds"] = 6
        self.no_request(self.args(), "budget_denied")

    def test_boolean_budget_rejected(self):
        self.g["max_bytes"] = True
        self.no_request(self.args(), "budget_denied")

    def test_extra_field(self):
        self.g["public_harvesting"] = True
        self.no_request(self.args(), "scope_denied")

    def test_duplicate_field(self):
        raw = canonical(self.g)
        self.no_request(self.args(self.signed(raw=raw[:-1] + b',"version":1}')), "duplicate_json_key")

    def test_noncanonical_encoding(self):
        self.no_request(self.args(self.signed(raw=canonical(self.g) + b" ")), "noncanonical_json")

    def test_oversize_record(self):
        self.no_request(self.args((b" " * 4097, b"x" * 64)), "record_size_denied")

    def test_signed_redirect_real_tls(self):
        self.start("redirect")
        self.g.update(source=ORIGIN + "/redirect.mp4", redirect=ORIGIN + "/video.mp4")
        args = self.args()
        self.assertEqual(self.run_case(args)["status"], "complete_fixture")
        self.assertEqual(reconcile(self.session, *args), "complete_fixture_verified")
        self.assertEqual(self.server.seen, ["/redirect.mp4", "/video.mp4"])

    def test_signed_size_enforced_real_tls(self):
        self.start()
        self.g["max_bytes"] = 1
        args = self.args()
        self.assertEqual(self.run_case(args)["status"], "failed")
        self.assertEqual(reconcile(self.session, *args), "failed_recorded")

    def test_cancel_consumes_session(self):
        self.start()
        args = self.args()
        self.assertEqual(self.run_case(args, cancelled=lambda: True)["status"], "failed")
        self.assertEqual(reconcile(self.session, *args), "failed_recorded")
        with self.assertRaisesRegex(Denied, "session_consumed"):
            self.run_case(args)
        self.assertEqual(self.server.seen, [])

    def test_interrupted_reservation_no_retry(self):
        self.start()
        (self.session / "admission").mkdir(mode=0o700)
        args = self.args()
        self.assertEqual(reconcile(self.session, *args), "reconcile_required")
        with self.assertRaisesRegex(Denied, "session_consumed"):
            self.run_case(args)
        self.assertEqual(self.server.seen, [])

    def test_media_tamper_or_extra_output_quarantine(self):
        self.start()
        args = self.args()
        self.run_case(args)
        job = self.session / "admission" / "acquisition" / ("job-" + self.g["job_id"])
        media = job / "media.mp4"
        media.write_bytes(b"tamper")
        self.assertEqual(reconcile(self.session, *args), "reconcile_required")
        media.write_bytes(DATA)
        (job / "media.part").write_bytes(b"interrupted")
        self.assertEqual(reconcile(self.session, *args), "reconcile_required")

    def test_symlink_and_receipt_tamper_quarantine(self):
        self.start()
        args = self.args()
        self.run_case(args)
        job = self.session / "admission" / "acquisition" / ("job-" + self.g["job_id"])
        media = job / "media.mp4"
        media.unlink()
        target = self.session / "outside"
        target.write_bytes(DATA)
        media.symlink_to(target)
        self.assertEqual(reconcile(self.session, *args), "reconcile_required")
        media.unlink()
        media.write_bytes(DATA)
        final = self.session / "admission" / "final" / "result.json"
        final.write_text("{}")
        self.assertEqual(reconcile(self.session, *args), "reconcile_required")

    def test_nonprivate_session_denied(self):
        self.start()
        self.session.chmod(0o755)
        with self.assertRaisesRegex(Denied, "private_root_required"):
            self.run_case(self.args())
        self.assertEqual(self.server.seen, [])

    def test_expired_grant_read_only_recovery(self):
        args = self.args()
        g = verify_grant(*args)
        with self.assertRaisesRegex(Denied, "grant_expired"):
            verify_grant(*args, now=g["expires_at"])
        self.assertEqual(verify_grant(*args, now=g["expires_at"], recovery=True), g)


class EgressPolicyTests(unittest.TestCase):
    # Fabricated DNS answers only; no resolver/socket called.
    def setUp(self):
        self.url = "https://approved.invalid/video.mp4"
        self.urls = {self.url}
        self.endpoints = {"approved.invalid": ["8.8.8.8", "8.8.4.4"]}

    def endpoint(self, answers, url=None):
        return candidate_endpoint(url or self.url, self.urls, self.endpoints, answers)

    def test_exact_pinned_endpoint(self):
        self.assertEqual(self.endpoint(["8.8.8.8"]), ("8.8.8.8", 443, "approved.invalid"))

    def test_public_but_not_allowlisted(self):
        with self.assertRaisesRegex(Denied, "egress_address_denied"):
            self.endpoint(["1.1.1.1"])

    def test_mixed_valid_and_unapproved(self):
        with self.assertRaisesRegex(Denied, "egress_address_denied"):
            self.endpoint(["8.8.8.8", "1.1.1.1"])

    def test_private_or_ipv6_denied(self):
        for addr in ("127.0.0.1", "10.0.0.1", "169.254.169.254", "::ffff:8.8.8.8"):
            with self.subTest(addr=addr), self.assertRaises(Denied):
                self.endpoint(["8.8.8.8", addr])

    def test_unapproved_redirect_exact_path(self):
        with self.assertRaisesRegex(Denied, "egress_not_approved"):
            self.endpoint(["8.8.8.8"], "https://approved.invalid/other.mp4")


if __name__ == "__main__":
    unittest.main(verbosity=2)
