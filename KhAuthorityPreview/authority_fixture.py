"""Local-only cross-account fixture. Run as Admin, never as root or Genie.

A fixed, protected Admin supervisor retains the session and grants; Genie gets
only synthetic read-only bytes and a fixed digest worker. Not a service.
"""
import json
import os
import pwd
import ssl
import subprocess
import sys
import tempfile
import threading
import time
import unittest
import uuid
from pathlib import Path

BASE = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(BASE / "KhPreflightPreview"))
from preflight import (Denied, ORIGIN, canonical, digest, openssl_path,
                       reconcile, run_approved, verify_grant)
from test_preflight import DATA, Handler, Server, cert

PROBES = {"signer_read_denied", "trust_write_denied", "grant_write_denied", "session_read_denied", "session_write_denied",
          "session_create_denied", "manifest_write_denied", "media_write_denied",
          "worker_create_denied", "rename_denied", "root_create_denied",
          "worker_code_write_denied"}


def require(ok, reason):
    if not ok:
        raise Denied(reason)


def cmd(*args):
    subprocess.run([openssl_path(), *map(str, args)], check=True,
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                   stdin=subprocess.DEVNULL, env={"LC_ALL": "C"}, timeout=5)


def keypair(directory, name):
    secret = directory / (name + ".pem")
    der = directory / (name + ".der")
    cmd("genpkey", "-algorithm", "ED25519", "-out", secret)
    secret.chmod(0o600)
    cmd("pkey", "-in", secret, "-pubout", "-outform", "DER", "-out", der)
    return secret, der.read_bytes()


def sign(directory, raw, key):
    with tempfile.TemporaryDirectory(dir=directory) as tmp:
        p = Path(tmp)
        (p / "grant").write_bytes(raw)
        cmd("pkeyutl", "-sign", "-inkey", key, "-rawin", "-in", p / "grant",
            "-out", p / "signature")
        return (p / "signature").read_bytes()


def protected_write(path, data, mode=0o400):
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
    with os.fdopen(fd, "wb") as f:
        f.write(data)
        f.flush()
        os.fchmod(f.fileno(), mode)
        os.fsync(f.fileno())


def validate_worker(raw, expected, worker_uid):
    require(type(raw) is bytes and 0 < len(raw) <= 4096, "worker_result_size")
    # Canonical representation rejects duplicate/extra fields and ambiguous encodings.
    try:
        result = json.loads(raw)
        require(raw == canonical(result) + b"\n", "worker_result_noncanonical")
    except (ValueError, TypeError, RecursionError, UnicodeError):
        raise Denied("worker_result_invalid") from None
    good = dict(expected, version=1, worker_uid=worker_uid,
                probes={name: True for name in PROBES})
    require(type(result) is dict and type(result.get("worker_uid")) is int
            and type(result.get("version")) is int and type(result.get("size_bytes")) is int
            and type(result.get("probes")) is dict
            and all(type(x) is bool for x in result["probes"].values())
            and result == good, "worker_contract_denied")
    return result


def stage(root, manifest, media):
    staging = root / "staging"
    staging.mkdir(mode=0o700)
    protected_write(staging / "manifest.json", manifest, 0o444)
    protected_write(staging / "media.mp4", media, 0o444)
    protected_write(staging / "canary", b"disposable\n", 0o444)
    staging.chmod(0o555)
    staging.rename(root / "handoff")
    protected_write(root / "worker.py", (BASE / "KhAuthorityPreview" / "worker.py").read_bytes(), 0o444)
    root.chmod(0o755)


def run_native_worker(root, genie):
    # Existing Admin sudo only changes identity DOWN to the existing standard
    # user; never launches Python as root. No sudoers, accounts or OS settings edit.
    require(sys.platform == "darwin", "native_macos_required")
    admin = pwd.getpwuid(os.geteuid())
    require(admin.pw_name == "admin" and admin.pw_uid == os.getuid()
            and admin.pw_uid != 0 and genie.pw_uid not in (admin.pw_uid, 0),
            "existing_distinct_admin_genie_required")
    groups = subprocess.run(["/usr/bin/id", "-Gn", "genie"], check=True,
                            stdout=subprocess.PIPE, timeout=3).stdout.split()
    require(b"admin" not in groups and b"wheel" not in groups, "genie_privileged_group")
    python = "/opt/homebrew/bin/python3"
    require(os.path.isfile(python) and os.path.isfile("/usr/bin/sandbox-exec"),
            "native_worker_prerequisite_missing")
    args = ["/usr/bin/sudo", "-n", "-H", "-u", "genie", "/usr/bin/env", "-i",
            "PATH=/opt/homebrew/bin:/usr/bin:/bin", "HOME=" + genie.pw_dir, "LC_ALL=C",
            "/usr/bin/sandbox-exec", "-p", "(version 1) (allow default) (deny network*)",
            python, "-I", "-B", str(root / "worker.py"), str(root),
            str(admin.pw_uid), str(genie.pw_uid)]
    # Fixed bounded test program, not a generic untrusted output supervisor.
    result = subprocess.run(args, cwd=root, env={"PATH": "/usr/bin:/bin", "LC_ALL": "C"},
                            stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                            stderr=subprocess.PIPE, timeout=15)
    if result.returncode:
        # No key/receipt data is included in errors; report fixed exit code only.
        raise Denied("native_worker_failed_" + str(result.returncode))
    return result.stdout


def exercise(native):
    require(os.getuid() == os.geteuid() and os.geteuid() != 0, "nonroot_authority_required")
    if native:
        require(sys.platform == "darwin" and pwd.getpwuid(os.getuid()).pw_name == "admin",
                "existing_admin_required")
        genie = pwd.getpwnam("genie")
        require(genie.pw_uid not in (0, os.getuid()), "distinct_genie_required")
    with tempfile.TemporaryDirectory(prefix="kh-cross-account-", dir="/tmp") as tmp:
        root = Path(tmp).resolve()
        private = root / "authority"
        private.mkdir(mode=0o700)
        session = private / "session"
        session.mkdir(mode=0o700)
        key, public = keypair(private, "seed")
        other, other_public = keypair(private, "untrusted-test")
        pin = digest(public)
        crt, tls_key = cert(private, "tls", "fixture.test")
        now = int(time.time())
        g = {"version": 1, "scope": "loopback_https_fixture", "issuer": "fixture-authority",
             "audience": str(uuid.uuid4()), "job_id": str(uuid.uuid4()),
             "source": ORIGIN + "/video.mp4", "redirect": "",
             "expected_sha256": digest(DATA), "max_bytes": 1024, "max_seconds": 3,
             "issued_at": now, "expires_at": now + 60}
        raw = canonical(g)
        sig = sign(private, raw, key)
        trust = canonical({"key_sha256": pin, "audience": g["audience"],
                           "scope": "loopback_https_fixture"})
        protected_write(private / "trust.json", trust)
        protected_write(private / "grant.json", raw)
        protected_write(private / "grant.sig", sig)
        grant_args = (raw, sig, public, pin, g["audience"], g["source"])
        # Independently generated wrong key and signature cannot authorize a job.
        try:
            verify_grant(raw, sign(private, raw, other), other_public, pin,
                         g["audience"], g["source"])
        except Denied as e:
            require(str(e) == "trust_anchor_denied", "unexpected_substitution_result")
        else:
            raise Denied("substituted_key_accepted")
        try:
            verify_grant(raw, sign(private, raw, other), public, pin, g["audience"], g["source"])
        except Denied as e:
            require(str(e) == "signature_denied", "unexpected_signature_result")
        else:
            raise Denied("untrusted_signature_accepted")
        print("PASS: independent fixture key and signature rejected")
        server = Server(("127.0.0.1", 0), Handler)
        server.case = "ok"
        server.seen = []
        server.ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        server.ctx.load_cert_chain(crt, tls_key)
        thread = threading.Thread(target=server.serve_forever, kwargs={"poll_interval": 0.02}, daemon=True)
        thread.start()
        try:
            final = run_approved(session, *grant_args, server.server_address[1], crt)
            require(final["status"] == "complete_fixture", "acquisition_failed")
            require(reconcile(session, *grant_args) == "complete_fixture_verified", "reconcile_failed")
            try:
                run_approved(session, *grant_args, server.server_address[1], crt)
            except Denied as exc:
                require(str(exc) == "session_consumed_reconcile", "unexpected_replay_result")
            else:
                raise Denied("replay_accepted")
            require(server.seen == ["/video.mp4"], "unexpected_transport")
        finally:
            server.shutdown()
            server.server_close()
            thread.join(timeout=2)
        print("PASS: authority-only reservation, authenticated loopback and replay rejection")
        job = session / "admission" / "acquisition" / ("job-" + g["job_id"])
        media = (job / "media.mp4").read_bytes()
        manifest = canonical({"version": 1, "job_id": g["job_id"], "size_bytes": len(media),
                              "media_sha256": digest(media), "grant_sha256": digest(raw),
                              "signature_sha256": digest(sig), "key_sha256": pin,
                              "acquisition_receipt_sha256": final["acquisition_receipt_sha256"],
                              "scope": "loopback_https_fixture", "public_harvesting": False})
        stage(root, manifest, media)
        expected = {"job_id": g["job_id"], "manifest_sha256": digest(manifest),
                    "media_sha256": digest(media), "size_bytes": len(media)}
        try:
            if native:
                reply = run_native_worker(root, genie)
                result = validate_worker(reply, expected, genie.pw_uid)
                print("PASS: distinct standard Genie UID and all 12 permission probes")
            else:
                # Exercise the same contract without pretending to switch identity.
                result = validate_worker(canonical(dict(expected, version=1, worker_uid=12345,
                                         probes={name: True for name in PROBES})) + b"\n",
                                         expected, 12345)
                print("PASS: simulated worker result contract; cross-account NOT TESTED")
            require(reconcile(session, *grant_args) == "complete_fixture_verified", "handoff_source_changed")
            require({p.name for p in (root / "handoff").iterdir()} ==
                    {"manifest.json", "media.mp4", "canary"}, "handoff_membership_changed")
            require((root / "handoff" / "media.mp4").read_bytes() == media
                    and (root / "handoff" / "manifest.json").read_bytes() == manifest
                    and (root / "handoff" / "canary").read_bytes() == b"disposable\n",
                    "handoff_changed")
            require({p.name for p in root.iterdir()} == {"authority", "handoff", "worker.py"},
                    "root_membership_changed")
            require(not (private / "worker-reservation").exists(), "worker_reserved")
            require((private / "trust.json").read_bytes() == trust
                    and (private / "grant.json").read_bytes() == raw
                    and (private / "grant.sig").read_bytes() == sig
                    and (root / "worker.py").read_bytes() ==
                        (BASE / "KhAuthorityPreview" / "worker.py").read_bytes(),
                    "protected_input_changed")
            # Receipt is authored ONLY here, validated against the trusted copy.
            receipt = canonical({"version": 1, "scope": "synthetic_handoff",
                                 "native_cross_account": native, "grant_sha256": digest(raw),
                                 "manifest_sha256": digest(manifest), "worker_result_sha256": digest(canonical(result)),
                                 "job_id": g["job_id"], "public_harvesting": False})
            protected_write(private / "handoff-receipt.json", receipt)
            require((private / "handoff-receipt.json").read_bytes() == receipt, "receipt_changed")
            print("PASS: trusted handoff binding and authority-only completion receipt")
            if native:
                print("Receipt SHA256:", digest(receipt))
                print("=== GENIE NATIVE CROSS-ACCOUNT AUTHORITY PASS ===")
            else:
                print("=== LOCAL FIXTURE CONTRACT PASS (NOT NATIVE CROSS-ACCOUNT ACCEPTANCE) ===")
        finally:
            # Only our disposable fixture, never any existing directory or user data.
            (root / "handoff").chmod(0o700)
            root.chmod(0o700)


class ContractTests(unittest.TestCase):
    def setUp(self):
        self.expected = {"job_id": str(uuid.uuid4()), "manifest_sha256": "a"*64,
                         "media_sha256": "b"*64, "size_bytes": 42}
        self.good = dict(self.expected, version=1, worker_uid=12345,
                         probes={name: True for name in PROBES})

    def test_same_uid_worker_rejected(self):
        sys.path.insert(0, str(BASE / "KhAuthorityPreview"))
        from worker import consume
        with self.assertRaisesRegex(ValueError, "distinct_nonroot_worker_required"):
            consume("/nonexistent", os.getuid(), os.getuid())

    def test_valid(self):
        self.assertEqual(validate_worker(canonical(self.good)+b"\n", self.expected, 12345), self.good)

    def test_bad_results(self):
        cases = [dict(self.good, worker_uid=0), dict(self.good, worker_uid=12346),
                 dict(self.good, media_sha256="c"*64), dict(self.good, job_id=str(uuid.uuid4())),
                 dict(self.good, size_bytes=43), dict(self.good, public_harvesting=True),
                 dict(self.good, probes={}), dict(self.good, probes=dict(self.good["probes"], signer_read_denied=False)),
                 dict(self.good, probes=dict(self.good["probes"], signer_read_denied=1)),
                 dict(self.good, version=True)]
        for case in cases:
            with self.subTest(case=case), self.assertRaises(Denied):
                validate_worker(canonical(case)+b"\n", self.expected, 12345)

    def test_noncanonical_duplicate_oversized(self):
        for raw in (b"{}", b" "*4097, canonical(self.good)+b" \n",
                    canonical(self.good)[:-1]+b',"version":1}\n', b"not json"):
            with self.subTest(raw=raw[:40]), self.assertRaises(Denied):
                validate_worker(raw, self.expected, 12345)


if __name__ == "__main__":
    os.umask(0o077)
    if sys.argv[1:] == ["--local-tests"]:
        suite = unittest.defaultTestLoader.loadTestsFromTestCase(ContractTests)
        if not unittest.TextTestRunner(verbosity=2).run(suite).wasSuccessful():
            sys.exit(1)
        exercise(False)
    elif sys.argv[1:] == ["--native"]:
        exercise(True)
    else:
        sys.exit("Choose --local-tests or --native; no public acquisition.")
