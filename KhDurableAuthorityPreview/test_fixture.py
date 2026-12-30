"""Bounded portable tests: no network, real signing key, or media parsing."""
import concurrent.futures
import contextlib
import errno
import fcntl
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

import fixture
from fixture import (Authority, Denied, DEPENDENCIES, FIXTURE,
                     MAX_GRANT, MAX_INPUT, MAX_TTL, SCOPE, canonical, digest,
                     initialize)


class Interrupted(Exception):
    """Only tests inject this simulated crash; authority has no fault API."""


def fixture_grant(trust, now, *, job_id=None, nonce=None):
    grant = {"version": 1, "scope": SCOPE, "audience": trust.audience,
             "job_id": job_id or str(uuid.uuid4()), "nonce": nonce or str(uuid.uuid4()),
             "fixture_sha256": digest(FIXTURE), "size_bytes": len(FIXTURE),
             "policy_sha256": trust.policy_sha256, "issued_at": now,
             "expires_at": now + MAX_TTL}
    raw = canonical(grant)
    return raw, hmac.digest(trust.key, raw, "sha256")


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

    def run_fixture(self, raw=None, sig=None, media=FIXTURE, evidence=None, *, fault=""):
        args = (self.raw if raw is None else raw,
                self.sig if sig is None else sig, media,
                dict(DEPENDENCIES) if evidence is None else evidence)
        if fault in ("before_anchor", "before_final_anchor"):
            original = fixture.replace_record
            anchor_count = 0
            def interrupted(parent, name, value):
                nonlocal anchor_count
                if name == "anchor.json":
                    anchor_count += 1
                    if anchor_count == (1 if fault == "before_anchor" else 2):
                        raise Interrupted(fault)
                original(parent, name, value)
            with patch("fixture.replace_record", side_effect=interrupted):
                return self.authority.run_fixture(*args)
        if fault == "after_reserve":
            original = self.authority.commit
            def interrupted(*params):
                original(*params)
                raise Interrupted(fault)
            with patch.object(self.authority, "commit", side_effect=interrupted):
                return self.authority.run_fixture(*args)
        if fault == "after_handoff":
            original = fixture.write_new
            def interrupted(parent, name, value, mode):
                original(parent, name, value, mode)
                if name == "media.synthetic":
                    raise Interrupted(fault)
            with patch("fixture.write_new", side_effect=interrupted):
                return self.authority.run_fixture(*args)
        self.assertEqual(fault, "")
        return self.authority.run_fixture(*args)

    def assert_unused(self):
        self.assertEqual(json.loads(self.ledger.read_bytes())["records"], [])
        self.assertEqual(list(self.jobs.iterdir()), [])

    def deny_unused(self, reason, raw=None, sig=None, **opts):
        before = (self.ledger.read_bytes(), self.anchor.read_bytes())
        with self.assertRaisesRegex(Denied, "^" + reason + "$"):
            self.run_fixture(raw, sig, **opts)
        self.assert_unused()
        self.assertEqual(before, (self.ledger.read_bytes(), self.anchor.read_bytes()))

    def assert_authority_quarantine(self, reason):
        before = {p: p.read_bytes() for p in (self.ledger, self.anchor) if p.exists()}
        result = self.authority.reconcile(self.job_id)
        self.assertEqual(result, {"status": "quarantine_authority_inconsistent",
                                  "reason": reason, "job_id": self.job_id,
                                  "network_enabled": False})
        self.assertEqual(before, {p: p.read_bytes() for p in (self.ledger, self.anchor) if p.exists()})

    def assert_replay_denied(self):
        with self.assertRaisesRegex(Denied, "^grant_consumed_reconcile_only$"):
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
            with self.assertRaisesRegex(Denied, "^grant_consumed_reconcile_only$"):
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
        with self.assertRaisesRegex(Denied, "^grant_consumed_reconcile_only$"):
            self.run_fixture(raw, sig)

    def test_distinct_nonce_same_job_denied(self):
        self.complete()
        raw, sig = self.grant(nonce=str(uuid.uuid4()))
        with self.assertRaisesRegex(Denied, "^grant_consumed_reconcile_only$"):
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
                with self.assertRaisesRegex(Denied, "^fixture_authentication_denied$"):
                    Authority(fd, different).run_fixture(self.raw, self.sig, FIXTURE, dict(DEPENDENCIES))
                with self.assertRaisesRegex(Denied, "^authority_parent_identity_denied$"):
                    Authority(fd, self.trust).run_fixture(self.raw, self.sig, FIXTURE, dict(DEPENDENCIES))
            finally:
                os.close(fd)
        self.assert_unused()

    def test_copied_root_cannot_replay(self):
        self.complete()
        with tempfile.TemporaryDirectory(prefix="kh-copy-fixture-") as other:
            for node in self.root.iterdir():
                shutil.copytree(node, Path(other) / node.name)
            copied_job = Path(other) / "authority/jobs" / self.job_id
            fd = os.open(other, os.O_RDONLY | os.O_DIRECTORY)
            try:
                with self.assertRaisesRegex(Denied, "^authority_parent_identity_denied$"):
                    Authority(fd, self.trust).run_fixture(self.raw, self.sig, FIXTURE, dict(DEPENDENCIES))
            finally:
                os.close(fd)
                copied_job.chmod(0o700)
        self.assert_replay_denied()

    def test_interrupted_reservation_consumed(self):
        with self.assertRaisesRegex(Interrupted, "^after_reserve$"):
            self.run_fixture(fault="after_reserve")
        before = (self.ledger.read_bytes(), self.anchor.read_bytes())
        self.assertEqual(self.authority.reconcile(self.job_id)["status"], "quarantine_reserved")
        self.assert_replay_denied()
        self.assertEqual(before, (self.ledger.read_bytes(), self.anchor.read_bytes()))
        self.assertEqual(list(self.jobs.iterdir()), [])

    def test_interrupted_handoff_not_resumed(self):
        with self.assertRaisesRegex(Interrupted, "^after_handoff$"):
            self.run_fixture(fault="after_handoff")
        self.assertEqual(self.authority.reconcile(self.job_id)["status"], "quarantine_reserved")
        self.assert_replay_denied()
        self.assertEqual({p.name for p in (self.jobs / self.job_id).iterdir()},
                         {"handoff.json", "media.synthetic"})

    def test_interrupted_ledger_anchor_admission_quarantined(self):
        with self.assertRaisesRegex(Interrupted, "^before_anchor$"):
            self.run_fixture(fault="before_anchor")
        self.assert_authority_quarantine("ledger_anchor_mismatch")
        with self.assertRaisesRegex(Denied, "^ledger_anchor_mismatch$"):
            self.run_fixture()
        self.assertEqual(list(self.jobs.iterdir()), [])

    def test_interrupted_completion_anchor_quarantined(self):
        with self.assertRaisesRegex(Interrupted, "^before_final_anchor$"):
            self.run_fixture(fault="before_final_anchor")
        self.assert_authority_quarantine("ledger_anchor_mismatch")
        with self.assertRaisesRegex(Denied, "^ledger_anchor_mismatch$"):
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
        with self.assertRaisesRegex(Denied, "^ledger_anchor_mismatch$"):
            self.run_fixture()

    def test_anchor_rollback_detected(self):
        old = self.anchor.read_bytes()
        self.complete()
        self.anchor.write_bytes(old)
        self.assert_authority_quarantine("ledger_anchor_mismatch")

    def test_missing_anchor_denied_no_auto_repair(self):
        self.anchor.unlink()
        with self.assertRaisesRegex(Denied, "^authority_tree_denied$"):
            self.run_fixture()
        self.assert_authority_quarantine("authority_tree_denied")
        self.assertFalse(self.anchor.exists())

    def test_pending_record_denied(self):
        p = self.ledger.with_name("ledger.json.pending")
        p.write_bytes(b"interrupted")
        p.chmod(0o600)
        with self.assertRaisesRegex(Denied, "^tree_budget_denied$"):
            self.run_fixture()
        self.assert_authority_quarantine("tree_budget_denied")
        self.assertEqual(p.read_bytes(), b"interrupted")

    def test_missing_completed_job_denied(self):
        self.complete()
        job = self.jobs / self.job_id
        job.chmod(0o700)
        shutil.rmtree(job)
        self.assert_authority_quarantine("job_tree_denied")

    def test_media_tamper_quarantined(self):
        self.complete()
        path = self.jobs / self.job_id / "media.synthetic"
        path.chmod(0o600)
        path.write_bytes(b"x" * len(FIXTURE))
        path.chmod(0o400)
        self.assertEqual(self.authority.reconcile(self.job_id)["status"], "quarantine_artifacts")
        raw, sig = fixture_grant(self.trust, int(time.time()))
        with self.assertRaisesRegex(Denied, "^handoff_binding_denied$"):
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
        with tempfile.TemporaryDirectory(prefix="kh-link-", dir=self.tmp.name + "/../") as tmp:
            os.link(job / "media.synthetic", Path(tmp) / "fixture")
            self.assertEqual(self.authority.reconcile(self.job_id)["status"], "quarantine_artifacts")

    def test_unsafe_root_permissions_denied(self):
        root = self.root / "authority"
        root.chmod(0o755)
        try:
            with self.assertRaisesRegex(Denied, "^private_directory_denied$"):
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
        with self.assertRaisesRegex(Denied, "^lock_identity_denied$"):
            self.run_fixture()
        self.assert_unused()

    def test_unsafe_file_mode_denied(self):
        self.ledger.chmod(0o644)
        with self.assertRaisesRegex(Denied, "^private_file_denied$"):
            self.run_fixture()
        self.assert_unused()

    def test_wrong_signature(self):
        self.deny_unused("fixture_authentication_denied", sig=b"\x00" * 32)

    def test_expired_grant(self):
        raw, sig = self.grant(issued_at=int(time.time()) - 120, expires_at=int(time.time()) - 1)
        self.deny_unused("expiry_denied", raw, sig)

    def test_wrong_audience(self):
        self.deny_unused("scope_denied", *self.grant(audience=str(uuid.uuid4())))

    def test_wrong_scope(self):
        self.deny_unused("scope_denied", *self.grant(scope="not_offline_fixture"))

    def test_noncanonical(self):
        raw = self.raw + b" "
        sig = hmac.digest(self.trust.key, raw, "sha256")
        self.deny_unused("noncanonical", raw, sig)

    def test_duplicate_field(self):
        raw = self.raw[:-1] + b',"version":1}'
        self.deny_unused("duplicate_field", raw, hmac.digest(self.trust.key, raw, "sha256"))

    def test_extra_field(self):
        self.deny_unused("scope_denied", *self.grant(extra=True))

    def test_oversized_grant(self):
        raw = b"x" * (MAX_GRANT + 1)
        self.deny_unused("record_size_denied", raw, hmac.digest(self.trust.key, raw, "sha256"))

    def test_invalid_types(self):
        self.deny_unused("scope_denied", *self.grant(version=True))
        self.deny_unused("fixture_binding_denied", *self.grant(size_bytes=True))

    def test_input_digest_or_size_denied(self):
        self.deny_unused("fixture_binding_denied", *self.grant(fixture_sha256=digest(b"other")))
        self.deny_unused("fixture_binding_denied", *self.grant(size_bytes=len(FIXTURE) + 1))
        self.deny_unused("synthetic_media_only", media=b"not the fixed fixture")

    def test_dependency_digest_denied(self):
        evidence = dict(DEPENDENCIES, **{"processor.synthetic": b"changed"})
        self.deny_unused("dependency_digest_denied", evidence=evidence)

    def test_dependency_membership_denied(self):
        evidence = dict(DEPENDENCIES)
        evidence.pop("runtime.synthetic")
        self.deny_unused("dependency_membership_denied", evidence=evidence)
        self.deny_unused("dependency_membership_denied", evidence=dict(DEPENDENCIES, unexpected=b"x"))

    def test_dependency_policy_pin_denied(self):
        self.deny_unused("fixture_binding_denied", *self.grant(policy_sha256="0" * 64))
        changed = dict(DEPENDENCIES, **{"processor.synthetic": b"changed identity"})
        with patch("fixture.DEPENDENCIES", changed):
            self.deny_unused("policy_pin_denied", evidence=changed)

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
            with self.assertRaisesRegex(Denied, "^ledger_capacity_denied$"):
                self.run_fixture(raw, sig)
        self.assertEqual(before, (self.ledger.read_bytes(), self.anchor.read_bytes()))

    def test_reinitialize_existing_authority_denied(self):
        with self.assertRaisesRegex(Denied, "^initialization_requires_empty_parent$"):
            initialize(self.fd)
        self.assert_unused()

    def test_expiry_before_completion_quarantines(self):
        now = int(time.time())
        raw, sig = fixture_grant(self.trust, now)
        job_id = json.loads(raw)["job_id"]
        # Advance only after staging, not on a fragile count of clock calls.
        original = self.authority.inspect
        clock = [now]
        def inspect(*args):
            result = original(*args)
            clock[0] = now + MAX_TTL
            return result
        with patch("fixture.time.time", side_effect=lambda: clock[0]), \
             patch.object(self.authority, "inspect", side_effect=inspect):
            with self.assertRaisesRegex(Denied, "^expiry_denied$"):
                self.run_fixture(raw, sig)
        self.assertEqual(self.authority.reconcile(job_id)["status"], "quarantine_reserved")


    def test_owner_restricting_umask_denied_before_reserve(self):
        for mask in (0o100, 0o200, 0o400, 0o700):
            with self.subTest(mask=mask):
                old = os.umask(mask)
                try:
                    self.deny_unused("directory_creation_mode_denied")
                finally:
                    os.umask(old)
        self.complete()

    def test_owner_restricting_umask_initialization_denied(self):
        with tempfile.TemporaryDirectory(prefix="kh-mode-") as tmp:
            fd = os.open(tmp, os.O_RDONLY | os.O_DIRECTORY)
            try:
                old = os.umask(0o700)
                try:
                    with self.assertRaisesRegex(Denied, "^directory_creation_mode_denied$"):
                        initialize(fd)
                    self.assertEqual(os.listdir(fd), [])
                finally:
                    os.umask(old)
            finally:
                os.close(fd)

    def test_unauthenticated_input_does_not_parse_or_lock(self):
        with patch("fixture.decode") as decoder, patch.object(self.authority, "locked") as lock:
            self.deny_unused("fixture_authentication_denied", b"not JSON", b"0" * 32)
            decoder.assert_not_called()
            lock.assert_not_called()

    def test_grant_type_and_signature_length_denied(self):
        for raw, sig, expected in (
            ("not bytes", self.sig, "record_size_denied"),
            (b"", self.sig, "record_size_denied"),
            (self.raw, b"", "fixture_authentication_denied"),
            (self.raw, b"0" * 31, "fixture_authentication_denied"),
            (self.raw, "not bytes", "fixture_authentication_denied"),
        ):
            with self.subTest(reason=expected):
                self.deny_unused(expected, raw, sig)

    def test_signed_nonfinite_or_deep_json_denied(self):
        for raw, expected in (
            (b'{"x":NaN}', "nonfinite"),
            (b'{"x":' + b"[" * 1500 + b"0" + b"]" * 1500 + b"}", "record_depth_denied"),
        ):
            self.deny_unused(expected, raw, hmac.digest(self.trust.key, raw, "sha256"))

    def test_json_depth_ignores_quoted_brackets_and_escaped_quotes(self):
        obj = {"text": "[{" * 40 + '"quote"' + chr(92) + "]}" * 40}
        self.assertEqual(fixture.decode(canonical(obj), MAX_GRANT), obj)
        raw = b'{"x":'
        self.deny_unused("record_invalid", raw, hmac.digest(self.trust.key, raw, "sha256"))

    def test_signed_bad_version_denied(self):
        self.deny_unused("scope_denied", *self.grant(version=2))

    def test_grant_ttl_future_and_boundary_denied(self):
        now = int(time.time())
        with patch("fixture.time.time", return_value=now):
            for changes in (
                {"issued_at": now, "expires_at": now + MAX_TTL + 1},
                {"issued_at": now + 1, "expires_at": now + MAX_TTL},
                {"issued_at": now - 1, "expires_at": now},
            ):
                self.deny_unused("expiry_denied", *self.grant(**changes))

    def test_expiry_after_lock_denied_before_reservation(self):
        now = int(time.time())
        raw, sig = fixture_grant(self.trust, now)
        clock = [now]
        ordinary = self.authority.locked
        @contextlib.contextmanager
        def delayed():
            with ordinary() as locked:
                clock[0] = now + MAX_TTL
                yield locked
        with patch("fixture.time.time", side_effect=lambda: clock[0]), \
             patch.object(self.authority, "locked", side_effect=delayed):
            self.deny_unused("expiry_denied", raw, sig)

    def test_lock_busy_is_exact_and_read_only(self):
        fd = os.open(self.root / "authority" / "lock", os.O_RDWR | os.O_NOFOLLOW)
        try:
            fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
            before = time.monotonic()
            self.deny_unused("authority_busy")
            self.assertLess(time.monotonic() - before, 4)
        finally:
            os.close(fd)

    def test_live_authority_rejects_joint_rollback(self):
        old = (self.ledger.read_bytes(), self.anchor.read_bytes())
        self.complete()
        job = self.jobs / self.job_id
        job.chmod(0o700)
        shutil.rmtree(job)
        self.ledger.write_bytes(old[0])
        self.anchor.write_bytes(old[1])
        self.assert_authority_quarantine("authority_high_water_denied")
        with self.assertRaisesRegex(Denied, "^authority_high_water_denied$"):
            self.run_fixture()
        self.assertEqual(old, (self.ledger.read_bytes(), self.anchor.read_bytes()))

    def test_live_authority_rejects_equal_sequence_conflict(self):
        self.complete()
        ledger = json.loads(self.ledger.read_bytes())
        ledger["records"][0]["nonce"] = str(uuid.uuid4())
        raw = canonical(ledger)
        self.ledger.write_bytes(raw)
        self.anchor.write_bytes(fixture.anchor_record(self.trust, ledger, raw))
        self.assert_authority_quarantine("authority_high_water_denied")
        with self.assertRaisesRegex(Denied, "^authority_high_water_denied$"):
            self.run_fixture()

    def test_concurrent_distinct_grants_preserve_sequence(self):
        grants = [self.raw, fixture_grant(self.trust, int(time.time()))[0]]
        def attempt(raw):
            fd = os.open(self.root, os.O_RDONLY | os.O_DIRECTORY)
            try:
                sig = hmac.digest(self.trust.key, raw, "sha256")
                return Authority(fd, self.trust).run_fixture(raw, sig, FIXTURE, dict(DEPENDENCIES))
            finally:
                os.close(fd)
        with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
            results = list(pool.map(attempt, grants))
        self.assertEqual([r["status"] for r in results], ["verified_synthetic_fixture"] * 2)
        ledger = json.loads(self.ledger.read_bytes())
        self.assertEqual(ledger["sequence"], 4)
        self.assertEqual(len(ledger["records"]), 2)
        for result in results:
            self.assertEqual(self.authority.reconcile(result["job_id"]), result)

    def test_reserved_entry_not_directory_denied(self):
        with self.assertRaisesRegex(Interrupted, "^after_reserve$"):
            self.run_fixture(fault="after_reserve")
        job = self.jobs / self.job_id
        job.write_bytes(b"not a directory")
        self.assert_authority_quarantine("reserved_directory_denied")
        with self.assertRaisesRegex(Denied, "^reserved_directory_denied$"):
            self.run_fixture()

    def test_reserved_directory_mode_denied(self):
        with self.assertRaisesRegex(Interrupted, "^after_handoff$"):
            self.run_fixture(fault="after_handoff")
        job = self.jobs / self.job_id
        job.chmod(0o755)
        self.assert_authority_quarantine("reserved_directory_denied")

    def test_reserved_junk_denied(self):
        with self.assertRaisesRegex(Interrupted, "^after_handoff$"):
            self.run_fixture(fault="after_handoff")
        job = self.jobs / self.job_id
        (job / "unexpected").write_bytes(b"test")
        self.assert_authority_quarantine("reserved_tree_denied")
        self.assertEqual((job / "unexpected").read_bytes(), b"test")

    def test_reserved_artifact_size_denied_without_reading(self):
        with self.assertRaisesRegex(Interrupted, "^after_reserve$"):
            self.run_fixture(fault="after_reserve")
        job = self.jobs / self.job_id
        job.mkdir(mode=0o700)
        artifact = job / "media.synthetic"
        artifact.write_bytes(b"x" * (MAX_INPUT + 1))
        artifact.chmod(0o600)
        self.assert_authority_quarantine("reserved_artifact_denied")
        self.assertEqual(artifact.stat().st_size, MAX_INPUT + 1)

    def test_reserved_artifacts_not_read_as_evidence(self):
        with self.assertRaisesRegex(Interrupted, "^after_handoff$"):
            self.run_fixture(fault="after_handoff")
        ordinary = fixture.read_file
        def guarded(parent, name, cap, mode):
            self.assertIn(name, ("ledger.json", "anchor.json"))
            return ordinary(parent, name, cap, mode)
        with patch("fixture.read_file", side_effect=guarded):
            self.assertEqual(self.authority.reconcile(self.job_id)["status"],
                             "quarantine_reserved")

    def test_interrupted_directory_probe_denied_without_cleanup(self):
        probe = self.jobs / ".directory-mode-probe"
        probe.mkdir(mode=0o700)
        with self.assertRaisesRegex(Denied, "^job_tree_denied$"):
            self.run_fixture()
        self.assert_authority_quarantine("job_tree_denied")
        self.assertTrue(probe.is_dir())
        self.assertEqual(json.loads(self.ledger.read_bytes())["records"], [])

    def test_reserved_artifact_symlink_denied(self):
        with self.assertRaisesRegex(Interrupted, "^after_reserve$"):
            self.run_fixture(fault="after_reserve")
        job = self.jobs / self.job_id
        job.mkdir(mode=0o700)
        (job / "media.synthetic").symlink_to(self.ledger)
        self.assert_authority_quarantine("reserved_artifact_denied")

    def test_replaced_anchor_or_jobs_identity_denied(self):
        for rel, reason in (("anchor", "authority_root_identity_denied"),
                            ("authority/jobs", "jobs_identity_denied")):
            with self.subTest(rel=rel):
                path = self.root / rel
                with tempfile.TemporaryDirectory(prefix="kh-replace-") as tmp:
                    old = Path(tmp) / "old"
                    path.rename(old)
                    shutil.copytree(old, path)
                    try:
                        with self.assertRaisesRegex(Denied, "^" + reason + "$"):
                            self.run_fixture()
                        self.assert_authority_quarantine(reason)
                    finally:
                        shutil.rmtree(path)
                        old.rename(path)
        self.assert_unused()

    def test_extra_parent_entry_denied(self):
        (self.root / "extra").write_bytes(b"synthetic")
        with self.assertRaisesRegex(Denied, "^tree_budget_denied$"):
            self.run_fixture()
        self.assert_authority_quarantine("tree_budget_denied")

    def test_interrupted_record_write_quarantines_without_repair(self):
        ordinary = fixture.write_new
        def interrupted(parent, name, raw, mode):
            ordinary(parent, name, raw, mode)
            if name == "ledger.json.pending":
                raise OSError(errno.ENOSPC, "synthetic fixture write failure")
        with patch("fixture.write_new", side_effect=interrupted):
            with self.assertRaisesRegex(Denied, "^authority_io_denied$"):
                self.run_fixture()
        pending = self.ledger.with_name("ledger.json.pending")
        before = pending.read_bytes()
        self.assert_authority_quarantine("tree_budget_denied")
        with self.assertRaisesRegex(Denied, "^tree_budget_denied$"):
            self.run_fixture()
        self.assertEqual(before, pending.read_bytes())

    def test_test_fault_and_signer_not_authority_api(self):
        self.assertFalse(hasattr(fixture, "fixture_grant"))
        self.assertFalse(hasattr(fixture, "FAULTS"))
        with self.assertRaises(TypeError):
            self.authority.run_fixture(self.raw, self.sig, FIXTURE,
                                       dict(DEPENDENCIES), fault="after_reserve")
        self.assert_unused()

    def test_unknown_job_stays_distinct_from_authority_quarantine(self):
        with self.assertRaisesRegex(Denied, "^unknown_job$"):
            self.authority.reconcile(self.job_id)
        self.assert_unused()


if __name__ == "__main__":
    unittest.main(verbosity=2)
