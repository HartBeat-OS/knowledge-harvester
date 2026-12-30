"""Portable verifier unit tests; synthetic ZIP only, not native Harvester output."""
import hashlib
import json
import tempfile
import unittest
import uuid
import zipfile
from pathlib import Path

from integrated_fixture import digest, verify_archive


class ArchiveVerifierTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name).resolve()
        self.id = str(uuid.uuid4())
        self.job = self.root / ("job-" + self.id)
        self.package = self.job / "HartBeat_OS_Knowledge_Harvester_Library" / "Local Fixture" / "AI Knowledge Package"
        self.package.mkdir(parents=True)
        self.archive = self.package / "AI-Knowledge-Feed-Package.zip"
        self.media = self.root / "media.mp4"
        self.media.write_bytes(b"mock input")
        (self.package.parent / "video.mp4").write_bytes(self.media.read_bytes())
        self.emitted = self.root / "emitted.json"
        self.entries = {
            "knowledge-package.md": b"fixture",
            "transcript.md": b"Knowledge Harvester creates a knowledge package. Genie is ready.",
            "transcript-timestamped.srt": b"1\n00:00:00,000 --> 00:00:03,000\nKnowledge Harvester\n",
            "transcript-status.txt": b"TRANSCRIPT_CREATED_FROM_LOCAL_AUDIO",
            "Snapshots/001.jpg": b"mock frame",
            "snapshot-index.json": json.dumps({"snapshots": [{"file": "Snapshots/001.jpg"}]}).encode(),
            "snapshot-ocr.json": json.dumps([{"file": "Snapshots/001.jpg", "text": ["GENIE READY"]}]).encode(),
        }

    def create(self, bad_digest=False):
        files = [{"path": name, "bytes": len(data), "sha256": hashlib.sha256(data).hexdigest()}
                 for name, data in self.entries.items()]
        if bad_digest:
            files[0]["sha256"] = "0" * 64
        manifest = {"formatVersion": 2, "harvesterVersion": "1.8.5", "harvesterBuild": "10911",
                    "profile": "compact", "cueQuality": [{"fixture": True}], "files": files}
        with zipfile.ZipFile(self.archive, "w") as z:
            for name, data in self.entries.items():
                z.writestr(name, data)
            z.writestr("manifest.json", json.dumps(manifest))
        receipt = {"status": "complete", "code": "verified_archive", "schema_version": 1,
                   "job_id": self.id, "missing_evidence": [], "archive_path": str(self.archive),
                   "archive_sha256": digest(self.archive)}
        for path in (self.emitted, self.job / "result.json"):
            path.write_text(json.dumps(receipt))
        return receipt

    def verify(self, receipt):
        return verify_archive(self.root, self.id, receipt, self.emitted, self.media)

    def test_valid_contract(self):
        archive, count = self.verify(self.create())
        self.assertEqual(archive, self.archive)
        self.assertEqual(count, len(self.entries))

    def test_wrong_speech(self):
        self.entries["transcript.md"] = b"wrong"
        with self.assertRaisesRegex(RuntimeError, "speech_content_missing"):
            self.verify(self.create())

    def test_wrong_ocr(self):
        self.entries["snapshot-ocr.json"] = json.dumps([{"file": "Snapshots/001.jpg", "text": ["other"]}]).encode()
        with self.assertRaisesRegex(RuntimeError, "ocr_expected_text_missing"):
            self.verify(self.create())

    def test_wrong_manifest_hash(self):
        with self.assertRaisesRegex(RuntimeError, "manifest_digest"):
            self.verify(self.create(bad_digest=True))

    def test_changed_staged_input(self):
        receipt = self.create()
        (self.package.parent / "video.mp4").write_bytes(b"changed")
        with self.assertRaisesRegex(RuntimeError, "staged_source_changed"):
            self.verify(receipt)

    def test_changed_archive(self):
        receipt = self.create()
        with self.archive.open("ab") as out:
            out.write(b"changed")
        with self.assertRaisesRegex(RuntimeError, "cli_archive_not_verified"):
            self.verify(receipt)


if __name__ == "__main__":
    unittest.main(verbosity=2)
