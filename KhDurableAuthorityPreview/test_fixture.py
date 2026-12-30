"""Bounded portable tests: no network, real signing key, or media parsing."""
import concurrent.futures
import hmac
import json
import os
from pathlib import Path
import shutil
import signal
import stat
import tempfile
import time
import unittest
from unittest.mock import patch
import uuid

from fixture import (Authority, Denied, Interrupted, DEPENDENCIES, FIXTURE,
                     MAX_GRANT, canonical, digest, fixture_grant,
                     initialize)


class FixtureTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="kh-offline-durable-")
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.fd = os.open(self.root, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
        self.addCleanup(os.close, self.fd)
        self.trust = initialize(self.fd)
        self.authority = Authority(self.fd, self.trust)
        self.ledger = self.root / "authority" / "ledger.json"
        self.anchor = self.root / "anchor" / "anchor.json"
        self.jobs = self.root / "authority" / "jobs"
        self.raw, self.sig = fixture_grant(self.trust, int(time.time()))
        self.job_id = json.loads(self.raw)["job_id"]

    def tearDown(self):
        # Test-owned tree only, no deletion of actual job evidence elsewhere.
        for path in self.jobs.iterdir() if self.jobs.is_dir() else ():
            if path.is_dir() and not path.is_symlink():
                path.chmod(0o700)

    def grant(self, **changes):
        g = json.loads(self.raw)
        g.update(changes)
        raw = canonical(g)
        return raw, hmac.digest(self.trust.key, raw, "sha256")

    def run_fixture(self, raw=None, sig=None, media=FIXTURE, evidence=None, **opts):
        return self.authority.run_fixture(self.raw if raw is None else raw,
                                          self.sig if sig is None else sig, media,
                                          dict(DEPENDENCIES) if evidence is None else evidence,
                                          **opts)

    def assert_unused(self):
        self.assertEqual(json.loads(self.ledger.read_bytes())["records"], [])
        self.assertEqual(list(self.jobs.iterdir()), [])

    def deny_unused(self, raw=None, sig=None, **opts):
        with self.assertRaises(Denied):
            self.run_fixture(raw, sig, **opts)
        self.assert_unused()

    def assert_replay_denied(self):
        with self.assertRaisesRegex(Denied, "grant_consumed_reconcile_only"):
            self.run_fixture()

    def complete(self):
        completed = self.run_fixture()
        self.assertEqual(completed["status"], "verified_synthetic_fixture")
        self.assertFalse(completed["network_enabled"])
        self.assertEqual(completed, self.authority.reconcile(self.job_id))
        return completed

    def test_success_exact_receipt_and_read_only_recovery(self):
        result = self.complete()
        job = self.jobs / self.job_id
        before = {p.name: (p.read_bytes(), stat.S_IMODE(p.stat().st_mode)) for p in job.iterdir()}
        ledger, anchor = self.ledger.read_bytes(), self.anchor.read_bytes()
        self.assertEqual(result["receipt_sha256"], digest(before["receipt.json"][0]))
        receipt = json.loads(before["receipt.json"][0])
        self.assertEqual(receipt["artifact_sha256"], digest(before["result.synthetic"][0]))
        self.assertEqual(receipt["artifact_size_bytes"], len(before["result.synthetic"][0]))
        self.assertEqual(set(before), {"media.synthetic", "handoff.json", "result.synthetic", "receipt.json"})
        self.assertEqual(before["media.synthetic"], (FIXTURE, 0o400))
        self.assertEqual(stat.S_IMODE(job.stat().st_mode), 0o500)
        self.assertEqual(self.authority.reconcile(self.job_id), result)
        self.assertEqual(before, {p.name: (p.read_bytes(), stat.S_IMODE(p.stat().st_mode)) for p in job.iterdir()})
        self.assertEqual((ledger, anchor), (self.ledger.read_bytes(), self.anchor.read_bytes()))
        self.assert_replay_denied()

    def test_fresh_instance_replay_denied(self):
        result = self.complete()
        fd = os.open(self.root, os.O_RDONLY | os.O_DIRECTORY)
        try:
            fresh = Authority(fd, self.trust)
            self.assertEqual(fresh.reconcile(self.job_id), result)
            with self.assertRaises(Denied):
                fresh.run_fixture(self.raw, self.sig, FIXTURE, dict(DEPENDENCIES))
        finally:
            os.close(fd)

    def test_concurrent_admission_one_winner(self):
        def attempt():
            fd = os.open(self.root, os.O_RDONLY | os.O_DIRECTORY)
            try:
                try:
                    return Authority(fd, self.trust).run_fixture(self.raw, self.sig, FIXTURE, dict(DEPENDENCIES))["status"]
                except Denied as exc:
                    return str(exc)
            finally:
                os.close(fd)
        with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
            outcomes = list(pool.map(lambda _: attempt(), range(2)))
        self.assertCountEqual(outcomes, ["verified_synthetic_fixture", "grant_consumed_reconcile_only"])
        self.assertEqual(len(json.loads(self.ledger.read_bytes())["records"]), 1)

    def test_distinct_job_same_nonce_denied(self):
        self.complete()
        raw, sig = self.grant(job_id=str(uuid.uuid4()))
        with self.assertRaisesRegex(Denied, "grant_consumed"):
            self.run_fixture(raw, sig)

    def test_distinct_nonce_same_job_denied(self):
        self.complete()
        raw, sig = self.grant(nonce=str(uuid.uuid4()))
        with self.assertRaisesRegex(Denied, "grant_consumed"):
            self.run_fixture(raw, sig)

    def test_distinct_fresh_grant_completes(self):
        self.complete()
        raw, sig = fixture_grant(self.trust, int(time.time()))
        self.assertEqual(self.run_fixture(raw, sig)["status"], "verified_synthetic_fixture")
        self.assertEqual(len(json.loads(self.ledger.read_bytes())["records"]), 2)

    def test_other_authority_cannot_admit_same_grant(self):
        with tempfile.TemporaryDirectory(prefix="kh-independent-fixture-") as other:
            fd = os.open(other, os.O_RDONLY | os.O_DIRECTORY)
            try:
                different = initialize(fd)
                with self.assertRaises(Denied):
                    Authority(fd, different).run_fixture(self.raw, self.sig, FIXTURE, dict(DEPENDENCIES))
                with self.assertRaises(Denied):
                    Authority(fd, self.trust).run_fixture(self.raw, self.sig, FIXTURE, dict(DEPENDENCIES))
            finally:
                os.close(fd)
        self.assert_unused()

    def test_copied_root_cannot_replay(self):
        with tempfile.TemporaryDirectory(prefix="kh-copy-fixture-") as other:
            for node in self.root.iterdir():
                shutil.copytree(node, Path(other) / node.name)
            fd = os.open(other, os.O_RDONLY | os.O_DIRECTORY)
            try:
                with self.assertRaisesRegex(Denied, "authority_parent_identity_denied"):
                    Authority(fd, self.trust).run_fixture(self.raw, self.sig, FIXTURE, dict(DEPENDENCIES))
            finally:
                os.close(fd)
        self.assert_unused()

    def test_interrupted_reservation_consumed(self):
        with self.assertRaises(Interrupted):
            self.run_fixture(fault="after_reserve")
        before = (self.ledger.read_bytes(), self.anchor.read_bytes())
        self.assertEqual(self.authority.reconcile(self.job_id)["status"], "quarantine_reserved")
        self.assert_replay_denied()
        self.assertEqual(before, (self.ledger.read_bytes(), self.anchor.read_bytes()))
        self.assertEqual(list(self.jobs.iterdir()), [])

    def test_interrupted_handoff_not_resumed(self):
        with self.assertRaises(Interrupted):
            self.run_fixture(fault="after_handoff")
        self.assertEqual(self.authority.reconcile(self.job_id)["status"], "quarantine_reserved")
        self.assert_replay_denied()
        self.assertEqual({p.name for p in (self.jobs / self.job_id).iterdir()},
                         {"handoff.json", "media.synthetic"})

    def test_interrupted_ledger_anchor_admission_quarantined(self):
        with self.assertRaises(Interrupted):
            self.run_fixture(fault="before_anchor")
        with self.assertRaisesRegex(Denied, "ledger_anchor_mismatch"):
            self.authority.reconcile(self.job_id)
        with self.assertRaisesRegex(Denied, "ledger_anchor_mismatch"):
            self.run_fixture()
        self.assertEqual(list(self.jobs.iterdir()), [])

    def test_interrupted_completion_anchor_quarantined(self):
        with self.assertRaises(Interrupted):
            self.run_fixture(fault="before_final_anchor")
        with self.assertRaisesRegex(Denied, "ledger_anchor_mismatch"):
            self.authority.reconcile(self.job_id)
        with self.assertRaisesRegex(Denied, "ledger_anchor_mismatch"):
            self.run_fixture()

    def wait_child(self, pid):
        deadline = time.monotonic() + 4
        while time.monotonic() < deadline:
            found, status = os.waitpid(pid, os.WNOHANG)
            if found:
                return os.waitstatus_to_exitcode(status)
            time.sleep(0.01)
        os.kill(pid, signal.SIGKILL)
        os.waitpid(pid, 0)
        self.fail("bounded test child timed out")

    def test_abrupt_separate_process_reservation(self):
        # Exit in the fixed child immediately after durable reservation commit,
        # without exception unwinding or normal context-manager cleanup.
        pid = os.fork()
        if pid == 0:
            try:
                original = self.authority.commit
                def commit_then_exit(*args, **kwargs):
                    original(*args, **kwargs)
                    os._exit(0)
                self.authority.commit = commit_then_exit
                self.run_fixture()
            except BaseException:
                os._exit(2)
            os._exit(3)
        self.assertEqual(self.wait_child(pid), 0)
        fresh = Authority(self.fd, self.trust)
        self.assertEqual(fresh.reconcile(self.job_id)["status"], "quarantine_reserved")
        self.assert_replay_denied()

    def test_two_processes_single_winner(self):
        children = []
        for _ in range(2):
            pid = os.fork()
            if pid == 0:
                fd = os.open(self.root, os.O_RDONLY | os.O_DIRECTORY)
                try:
                    Authority(fd, self.trust).run_fixture(self.raw, self.sig, FIXTURE, dict(DEPENDENCIES))
                except Denied as exc:
                    os._exit(1 if str(exc) == "grant_consumed_reconcile_only" else 2)
                except BaseException:
                    os._exit(3)
                os._exit(0)
            children.append(pid)
        try:
            outcomes = [self.wait_child(pid) for pid in children]
        finally:
            for pid in children:
                try:
                    found, _ = os.waitpid(pid, os.WNOHANG)
                    if found:
                        continue
                except ChildProcessError:
                    continue
                try:
                    os.kill(pid, signal.SIGKILL)
                except ProcessLookupError:
                    pass
                try:
                    os.waitpid(pid, 0)
                except ChildProcessError:
                    pass
        self.assertCountEqual(outcomes, [0, 1])
        self.assertEqual(len(json.loads(self.ledger.read_bytes())["records"]), 1)

    def test_ledger_rollback_detected(self):
        old = self.ledger.read_bytes()
        self.complete()
        self.ledger.write_bytes(old)
        with self.assertRaisesRegex(Denied, "ledger_anchor_mismatch"):
            self.run_fixture()

    def test_anchor_rollback_detected(self):
        old = self.anchor.read_bytes()
        self.complete()
        self.anchor.write_bytes(old)
        with self.assertRaisesRegex(Denied, "ledger_anchor_mismatch"):
            self.authority.reconcile(self.job_id)

    def test_missing_anchor_denied_no_auto_repair(self):
        self.anchor.unlink()
        with self.assertRaises(Denied):
            self.run_fixture()
        self.assertFalse(self.anchor.exists())

    def test_pending_record_denied(self):
        p = self.ledger.with_name("ledger.json.pending")
        p.write_bytes(b"interrupted")
        p.chmod(0o600)
        with self.assertRaises(Denied):
            self.run_fixture()
        self.assertTrue(p.exists())

    def test_missing_completed_job_denied(self):
        self.complete()
        job = self.jobs / self.job_id
        job.chmod(0o700)
        shutil.rmtree(job)
        with self.assertRaises(Denied):
            self.authority.reconcile(self.job_id)

    def test_media_tamper_quarantined(self):
        self.complete()
        path = self.jobs / self.job_id / "media.synthetic"
        path.chmod(0o600)
        path.write_bytes(b"x" * len(FIXTURE))
        path.chmod(0o400)
        self.assertEqual(self.authority.reconcile(self.job_id)["status"], "quarantine_artifacts")
        raw, sig = fixture_grant(self.trust, int(time.time()))
        with self.assertRaises(Denied):
            self.run_fixture(raw, sig)

    def test_receipt_tamper_quarantined(self):
        self.complete()
        path = self.jobs / self.job_id / "receipt.json"
        path.chmod(0o600)
        path.write_bytes(b'{"status":"fake"}')
        path.chmod(0o400)
        self.assertEqual(self.authority.reconcile(self.job_id)["status"], "quarantine_artifacts")

    def test_result_artifact_tamper_quarantined(self):
        self.complete()
        path = self.jobs / self.job_id / "result.synthetic"
        path.chmod(0o600)
        path.write_bytes(b"false synthetic output")
        path.chmod(0o400)
        self.assertEqual(self.authority.reconcile(self.job_id)["status"], "quarantine_artifacts")

    def test_extra_artifact_quarantined(self):
        self.complete()
        job = self.jobs / self.job_id
        job.chmod(0o700)
        (job / "unexpected").write_bytes(b"synthetic")
        job.chmod(0o500)
        self.assertEqual(self.authority.reconcile(self.job_id)["status"], "quarantine_artifacts")

    def test_symlink_artifact_quarantined(self):
        self.complete()
        job = self.jobs / self.job_id
        job.chmod(0o700)
        (job / "media.synthetic").unlink()
        (job / "media.synthetic").symlink_to(self.ledger)
        job.chmod(0o500)
        self.assertEqual(self.authority.reconcile(self.job_id)["status"], "quarantine_artifacts")

    def test_hardlink_artifact_quarantined(self):
        self.complete()
        job = self.jobs / self.job_id
        with tempfile.TemporaryDirectory(prefix="kh-link-") as tmp:
            os.link(job / "media.synthetic", Path(tmp) / "fixture")
            self.assertEqual(self.authority.reconcile(self.job_id)["status"], "quarantine_artifacts")

    def test_unsafe_root_permissions_denied(self):
        root = self.root / "authority"
        root.chmod(0o755)
        try:
            with self.assertRaises(Denied):
                self.run_fixture()
        finally:
            root.chmod(0o700)
        self.assert_unused()

    def test_replaced_lock_denied(self):
        lock = self.root / "authority" / "lock"
        old = lock.with_name("old-lock")
        lock.rename(old)
        lock.touch(mode=0o600)
        old.unlink()
        with self.assertRaises(Denied):
            self.run_fixture()
        self.assert_unused()

    def test_unsafe_file_mode_denied(self):
        self.ledger.chmod(0o644)
        with self.assertRaises(Denied):
            self.run_fixture()
        self.assert_unused()

    def test_wrong_signature(self):
        self.deny_unused(sig=b"\x00" * 32)

    def test_expired_grant(self):
        raw, sig = self.grant(issued_at=int(time.time()) - 120, expires_at=int(time.time()) - 1)
        self.deny_unused(raw, sig)

    def test_wrong_audience(self):
        self.deny_unused(*self.grant(audience=str(uuid.uuid4())))

    def test_wrong_scope(self):
        self.deny_unused(*self.grant(scope="not_offline_fixture"))

    def test_noncanonical(self):
        raw = self.raw + b" "
        sig = hmac.digest(self.trust.key, raw, "sha256")
        self.deny_unused(raw, sig)

    def test_duplicate_field(self):
        raw = self.raw[:-1] + b',"version":1}'
        self.deny_unused(raw, hmac.digest(self.trust.key, raw, "sha256"))

    def test_extra_field(self):
        self.deny_unused(*self.grant(extra=True))

    def test_oversized_grant(self):
        raw = b"x" * (MAX_GRANT + 1)
        self.deny_unused(raw, hmac.digest(self.trust.key, raw, "sha256"))

    def test_invalid_types(self):
        self.deny_unused(*self.grant(version=True))
        self.deny_unused(*self.grant(size_bytes=True))

    def test_input_digest_or_size_denied(self):
        self.deny_unused(*self.grant(fixture_sha256=digest(b"other")))
        self.deny_unused(*self.grant(size_bytes=len(FIXTURE) + 1))
        self.deny_unused(media=b"not the fixed fixture")

    def test_dependency_digest_denied(self):
        evidence = dict(DEPENDENCIES, **{"processor.synthetic": b"changed"})
        self.deny_unused(evidence=evidence)

    def test_dependency_membership_denied(self):
        evidence = dict(DEPENDENCIES)
        evidence.pop("runtime.synthetic")
        self.deny_unused(evidence=evidence)
        self.deny_unused(evidence=dict(DEPENDENCIES, unexpected=b"x"))

    def test_dependency_policy_pin_denied(self):
        self.deny_unused(*self.grant(policy_sha256="0" * 64))

    def test_restrictive_and_permissive_umask(self):
        for mask in (0o000, 0o022, 0o077):
            old = os.umask(mask)
            try:
                raw, sig = fixture_grant(self.trust, int(time.time()))
                result = self.run_fixture(raw, sig)
                job = self.jobs / result["job_id"]
                self.assertEqual(stat.S_IMODE(job.stat().st_mode), 0o500)
                self.assertTrue(all(stat.S_IMODE(p.stat().st_mode) == 0o400 for p in job.iterdir()))
                self.assertEqual(stat.S_IMODE(self.ledger.stat().st_mode), 0o600)
                self.assertEqual(stat.S_IMODE(self.anchor.stat().st_mode), 0o600)
            finally:
                os.umask(old)

    def test_bounded_ledger_refuses_new_job(self):
        self.complete()
        raw, sig = fixture_grant(self.trust, int(time.time()))
        before = self.ledger.read_bytes(), self.anchor.read_bytes()
        with patch("fixture.MAX_JOBS", 1):
            with self.assertRaisesRegex(Denied, "ledger_capacity_denied"):
                self.run_fixture(raw, sig)
        self.assertEqual(before, (self.ledger.read_bytes(), self.anchor.read_bytes()))

    def test_reinitialize_existing_authority_denied(self):
        with self.assertRaises(Denied):
            initialize(self.fd)
        self.assert_unused()

    def test_expiry_before_completion_quarantines(self):
        now = int(time.time())
        raw, sig = fixture_grant(self.trust, now)
        job_id = json.loads(raw)["job_id"]
        with patch("fixture.time.time", side_effect=[now, now + 120]):
            with self.assertRaisesRegex(Denied, "expiry_denied"):
                self.run_fixture(raw, sig)
        self.assertEqual(self.authority.reconcile(job_id)["status"], "quarantine_reserved")


if __name__ == "__main__":
    unittest.main(verbosity=2)
