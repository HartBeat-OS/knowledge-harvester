import json
import os
import tempfile
import time
import unittest
from pathlib import Path
from boundary import (Denied, Reply, acquire, canonical_url,
                      public_ipv4_answers, reconcile, MAX_CHUNK)
from fixtures import SOURCE, REDIRECT, PUBLIC, OTHER_PUBLIC, DATA, DIGEST, approval, Transport
from supervisor import supervise

class BoundaryTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="kh-acquisition-fixtures-")
        self.root = str(Path(self.temp.name).resolve())
    def tearDown(self):
        self.temp.cleanup()
    def job(self, a):
        return Path(self.root, "job-" + a.job_id)
    def assert_denied(self, code, func, *args, **kwargs):
        with self.assertRaisesRegex(Denied, "^" + code + "$"):
            func(*args, **kwargs)
    def failed(self, a, t, code, **kwargs):
        r = acquire(self.root, SOURCE, a, t, **kwargs)
        self.assertEqual((r["status"], r["code"]), ("failed", code))
        self.assertNotIn("media_sha256", r)
        self.assertEqual(json.loads((self.job(a)/"result.json").read_text()), r)
        self.assertFalse((self.job(a)/"media.mp4").exists())
        self.assertFalse((self.job(a)/"media.part").exists())
        self.assertEqual(reconcile(self.root, a.job_id), "failed_recorded")
        return r
    def test_exact_url(self):
        self.assertEqual(canonical_url(SOURCE), (SOURCE, "media.example.invalid"))
        for raw in ("http://media.example.invalid/sample.mp4", "https://user@media.example.invalid/sample.mp4",
                    "https://127.0.0.1/sample.mp4", "https://2130706433/sample.mp4",
                    "https://0x7f000001/sample.mp4", "https://[::1]/sample.mp4",
                    "https://localhost/sample.mp4", "https://media.example.invalid:443/sample.mp4",
                    "https://MEDIA.example.invalid/sample.mp4", "https://media.example.invalid./sample.mp4",
                    "https://media.example.invalid/%2e%2e/sample.mp4",
                    "https://media.example.invalid/../sample.mp4", "https://media.example.invalid/a//sample.mp4",
                    "https://media.example.invalid/sample.mp4?token=synthetic",
                    "https://media.example.invalid/sample.mp4#fragment",
                    "https://media.example.invalid/sample.mp4\n", "https://media.example.invalid\\sample.mp4",
                    "https://media.example.invalid\t/sample.mp4", " https://media.example.invalid/sample.mp4",
                    "https://média.example.invalid/sample.mp4"):
            with self.subTest(raw=raw):
                self.assert_denied("url_invalid", canonical_url, raw)
    def test_dns_denial(self):
        for address in ("127.0.0.1", "10.0.0.1", "172.16.0.1", "192.168.1.1",
                        "169.254.169.254", "100.64.0.1", "0.0.0.0", "224.0.0.1",
                        "255.255.255.255", "198.18.0.1", "192.0.2.1", "192.0.0.9",
                        "::1", "::ffff:127.0.0.1", "0177.0.0.1", "127.1", "not-an-ip"):
            with self.subTest(address=address):
                self.assert_denied("dns_denied", public_ipv4_answers, [PUBLIC, address])
        for addresses in ([], [PUBLIC]*17, PUBLIC, [None]):
            self.assert_denied("dns_denied", public_ipv4_answers, addresses)
        self.assertEqual(public_ipv4_answers([OTHER_PUBLIC,PUBLIC,PUBLIC]), (PUBLIC,OTHER_PUBLIC))
    def test_no_unapproved_source(self):
        t = Transport()
        self.assert_denied("source_not_authorized", acquire, self.root, REDIRECT, approval(), t)
        self.assertEqual(t.calls, [])
        self.assertEqual(list(Path(self.root).iterdir()), [])
    def test_bad_approval(self):
        for a in (approval(rights="live"), approval(max_bytes=0), approval(max_bytes=2**30),
                  approval(max_seconds=float("nan")), approval(max_seconds=61),
                  approval(job_id="../x"), approval(expected_sha256="bad"),
                  approval(redirects=(SOURCE,))):
            self.assert_denied("approval_invalid", acquire, self.root, SOURCE, a, Transport())
    def test_success_and_replay(self):
        t = Transport()
        a = approval()
        r = acquire(self.root, SOURCE, a, t)
        self.assertEqual(r["status"], "complete_synthetic")
        self.assertFalse(r["live_network_enabled"])
        self.assertEqual(r["media_sha256"], DIGEST)
        self.assertEqual((self.job(a)/"media.mp4").read_bytes(), DATA)
        self.assertEqual(reconcile(self.root, a.job_id), "complete_synthetic_verified")
        self.assertEqual(t.calls[-1], ("request", SOURCE, PUBLIC, "media.example.invalid"))
        old = (self.job(a)/"result.json").read_bytes()
        self.assert_denied("job_exists_reconcile", acquire, self.root, SOURCE, a, t)
        self.assertEqual((self.job(a)/"result.json").read_bytes(), old)
        (self.job(a)/"media.mp4").write_bytes(b"tampered")
        self.assertEqual(reconcile(self.root, a.job_id), "reconcile_required")
    def test_denies_mixed_dns_before_transport_request(self):
        t = Transport(answers={"media.example.invalid":[PUBLIC,"10.0.0.4"]})
        self.failed(approval(), t, "dns_denied")
        self.assertEqual(t.calls, [("resolve","media.example.invalid")])
    def test_peer_and_tls_check(self):
        for peer, host in ((OTHER_PUBLIC,"media.example.invalid"), ("127.0.0.1","media.example.invalid"),
                           (PUBLIC,"attacker.example.invalid")):
            t = Transport(replies={SOURCE:Reply(200,peer,host,(DATA,),length=len(DATA))})
            self.failed(approval(), t, "peer_or_tls_mismatch")
    def test_approved_redirect(self):
        t = Transport(replies={
            SOURCE: Reply(302,PUBLIC,"media.example.invalid",location=REDIRECT),
            REDIRECT: Reply(200,OTHER_PUBLIC,"cdn.example.invalid",(DATA,),length=len(DATA))})
        a = approval(redirects=(REDIRECT,))
        r = acquire(self.root, SOURCE, a, t)
        self.assertEqual(r["status"], "complete_synthetic")
        self.assertEqual(r["redirect_count"], 1)
        self.assertIn(("request", REDIRECT, OTHER_PUBLIC,"cdn.example.invalid"),t.calls)
    def test_denied_redirect_never_resolves_target(self):
        for target in (REDIRECT, "http://media.example.invalid/sample.mp4",
                       "https://127.0.0.1/sample.mp4","https://evil.example.invalid/sample.mp4", SOURCE):
            t = Transport(replies={SOURCE:Reply(302,PUBLIC,"media.example.invalid",location=target)})
            self.failed(approval(), t, "redirect_denied")
            self.assertEqual(len(t.calls),2)
    def test_recheck_redirect_dns(self):
        t = Transport(answers={"media.example.invalid":[PUBLIC],"cdn.example.invalid":["192.168.1.2"]},
                      replies={SOURCE:Reply(302,PUBLIC,"media.example.invalid",location=REDIRECT)})
        self.failed(approval(redirects=(REDIRECT,)),t,"dns_denied")
        self.assertEqual(t.calls[-1],("resolve","cdn.example.invalid"))
    def test_redirect_loop(self):
        t = Transport(replies={SOURCE:Reply(302,PUBLIC,"media.example.invalid",location=REDIRECT),
                               REDIRECT:Reply(302,OTHER_PUBLIC,"cdn.example.invalid",location=REDIRECT)})
        self.failed(approval(redirects=(REDIRECT,)),t,"redirect_denied")
        self.assertEqual(len(t.calls),4)
    def test_wrong_status_and_type(self):
        for status, kind in ((403,"video/mp4"),(206,"video/mp4"),(200,"text/html")):
            self.failed(approval(),Transport(replies={SOURCE:Reply(status,PUBLIC,"media.example.invalid",
                              (DATA,),length=len(DATA),content_type=kind)}),"response_denied")
    def test_declared_lengths_and_stream_limit(self):
        for length in (None,0,-1,1025,"40",True):
            self.failed(approval(),Transport(replies={SOURCE:Reply(200,PUBLIC,"media.example.invalid",
                            (DATA,),length=length)}),"size_denied")
        self.failed(approval(max_bytes=len(DATA)),Transport(replies={SOURCE:Reply(200,PUBLIC,
                    "media.example.invalid",(DATA,b"x"),length=len(DATA))}),"size_denied")
        self.failed(approval(),Transport(replies={SOURCE:Reply(200,PUBLIC,"media.example.invalid",
                            (b"x"*(MAX_CHUNK+1),),length=1)}),"chunk_denied")
        self.failed(approval(),Transport(replies={SOURCE:Reply(200,PUBLIC,"media.example.invalid",
                            (b"",),length=1)}),"chunk_denied")
    def test_integrity_failure(self):
        for length,digest in ((len(DATA)+1,DIGEST),(len(DATA),"0"*64)):
            self.failed(approval(expected_sha256=digest),Transport(replies={SOURCE:Reply(
                200,PUBLIC,"media.example.invalid",(DATA,),length=length)}),"integrity_denied")
    def test_clock_deadline(self):
        clock = [0.]
        def late():
            clock[0] = 2.
            return Reply(200,PUBLIC,"media.example.invalid",(DATA,),length=len(DATA))
        self.failed(approval(max_seconds=1),Transport(replies={SOURCE:late}),
                    "deadline_exceeded",clock=lambda:clock[0])
    def test_cancel_after_partial_write(self):
        cancel = [False]
        def chunks():
            yield DATA[:5]
            cancel[0] = True
            yield DATA[5:]
        self.failed(approval(),Transport(replies={SOURCE:Reply(200,PUBLIC,"media.example.invalid",
                    chunks(),length=len(DATA))}),"cancelled",cancelled=lambda:cancel[0])
    def test_io_failure_cleanup(self):
        def chunks():
            yield DATA[:5]
            raise OSError("synthetic detail not returned")
        self.failed(approval(),Transport(replies={SOURCE:Reply(200,PUBLIC,"media.example.invalid",
                    chunks(),length=len(DATA))}),"fixture_or_io_failure")
    def test_private_root_and_symlink(self):
        unsafe = Path(self.root,"unsafe")
        unsafe.mkdir(mode=0o755)
        unsafe.chmod(0o755)
        self.assert_denied("private_root_required",acquire,str(unsafe),SOURCE,approval(),Transport())
        alias = Path(self.root,"alias")
        alias.symlink_to(self.root,target_is_directory=True)
        self.assert_denied("private_root_required",acquire,str(alias),SOURCE,approval(),Transport())
    def test_existing_partial_requires_reconcile(self):
        a = approval()
        self.job(a).mkdir(mode=0o700)
        (self.job(a)/"media.part").write_bytes(b"partial")
        self.assertEqual(reconcile(self.root,a.job_id),"reconcile_required")
        self.assert_denied("job_exists_reconcile",acquire,self.root,SOURCE,a,Transport())
        self.assertEqual((self.job(a)/"media.part").read_bytes(),b"partial")
    def test_symlink_receipt_rejected(self):
        a = approval()
        self.job(a).mkdir(mode=0o700)
        (self.job(a)/"result.json").symlink_to("/dev/null")
        self.assertEqual(reconcile(self.root,a.job_id),"reconcile_required")
    def test_completed_receipt_with_partial_is_quarantined(self):
        a = approval()
        acquire(self.root, SOURCE, a, Transport())
        (self.job(a)/"media.part").write_bytes(b"unexpected partial")
        self.assertEqual(reconcile(self.root,a.job_id),"reconcile_required")
    def test_unsafe_job_mode_is_quarantined(self):
        a = approval()
        acquire(self.root, SOURCE, a, Transport())
        self.job(a).chmod(0o755)
        self.assertEqual(reconcile(self.root,a.job_id),"reconcile_required")
    def test_supervised_fixture(self):
        self.assertEqual(supervise(self.root,"success",seconds=5),"complete")
        receipts=list(Path(self.root).glob("job-*/result.json"))
        self.assertEqual(len(receipts),1)
        self.assertEqual(json.loads(receipts[0].read_text())["status"],"complete_synthetic")
    def test_hard_deadline(self):
        began=time.monotonic()
        self.assertEqual(supervise(self.root,"stall",seconds=0.25),"deadline_exceeded")
        self.assertLess(time.monotonic()-began,3)
    def test_hard_cancel(self):
        began=time.monotonic()
        self.assertEqual(supervise(self.root,"stall",seconds=5,
                         cancelled=lambda:time.monotonic()-began>0.25),"cancelled")
        self.assertLess(time.monotonic()-began,3)
    def test_file_limit(self):
        self.assertEqual(supervise(self.root,"oversize",seconds=5),"worker_failed")
        self.assertEqual(Path(self.root,"size-fixture.bin").stat().st_size,4096)
    def test_process_group(self):
        self.assertEqual(supervise(self.root,"tree",seconds=0.75),"deadline_exceeded")
        self.assertTrue(Path(self.root,"descendant-started").exists())
        time.sleep(1.6)
        self.assertFalse(Path(self.root,"descendant-survived").exists())
    def test_arbitrary_process_denied(self):
        with self.assertRaisesRegex(ValueError,"fixture_only"):
            supervise(self.root,"arbitrary_command")

if __name__ == "__main__":
    unittest.main(verbosity=2)
