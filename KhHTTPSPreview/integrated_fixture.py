"""Local-only HTTPS -> verified playable MP4 -> OS-denied real processor test.

No public URLs, credentials, dependency downloads, installation, listener
outside loopback, message intake, or production entry point.
"""
import argparse
import contextlib
import grp
import hashlib
import http.server
import json
import os
import pwd
import re
import shutil
import signal
import socketserver
import ssl
import stat
import subprocess
import sys
import tempfile
import threading
import time
import uuid
import zipfile
from pathlib import Path, PurePosixPath

from frame_fixture import FRAME_PNG
from test_https_fixture import cert
from transport import FixtureApproval, ORIGIN, MAX_BYTES, Rejected, run_fixture

MAX_ARCHIVE = 32 * 1024 * 1024
MODEL_SHA256 = "1fc70f774d38eb169993ac391eea357ef47c88757ef72ee5943879b7e8e2bc69"
MAC_PROFILE = "(version 1) (allow default) (deny network*)"
SPEECH = "knowledge harvester creates a knowledge package"
PHRASE = "genie is ready"


def require(condition, reason):
    if not condition:
        raise RuntimeError(reason)


def digest(path):
    h = hashlib.sha256()
    with Path(path).open("rb") as src:
        for block in iter(lambda: src.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def new_json(path, data):
    with Path(path).open("x", encoding="utf-8") as out:
        json.dump(data, out, sort_keys=True, indent=2)
        out.write("\n")
        out.flush()
        os.fsync(out.fileno())


def load_json(path, limit=1024 * 1024):
    require(Path(path).is_file() and Path(path).stat().st_size <= limit, "invalid_json_size")
    return json.loads(Path(path).read_text())


class Handler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.0"

    def do_GET(self):
        self.server.hits.append(self.path)
        if self.path != "/video.mp4":
            self.send_error(404)
            return
        body = self.server.body
        self.send_response(200)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Content-Type", "video/mp4")
        self.end_headers()
        try:
            self.wfile.write(body)
        except OSError:
            pass

    def log_message(self, *_):
        pass


class FixtureServer(socketserver.ThreadingTCPServer):
    daemon_threads = True
    allow_reuse_address = True

    def get_request(self):
        sock, peer = super().get_request()
        sock.settimeout(2)
        if self.ctx is not None:
            try:
                sock = self.ctx.wrap_socket(sock, server_side=True)
            except BaseException:
                sock.close()
                raise
        return sock, peer


@contextlib.contextmanager
def serve(data, keypair=None):
    with FixtureServer(("127.0.0.1", 0), Handler) as server:
        server.body = data
        server.hits = []
        server.ctx = None
        if keypair is not None:
            server.ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
            server.ctx.minimum_version = ssl.TLSVersion.TLSv1_2
            server.ctx.load_cert_chain(*keypair)
        thread = threading.Thread(target=server.serve_forever, kwargs={"poll_interval": 0.02}, daemon=True)
        thread.start()
        try:
            yield server
        finally:
            server.shutdown()
            thread.join(timeout=2)


def environment(home, model=None):
    env = {"HOME": str(home), "PATH": "/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin",
           "LC_ALL": "C", "TMPDIR": str(Path(home) / "tmp")}
    if model:
        env["HARTBEAT_WHISPER_MODEL"] = str(model)
    return env


def run_fixed(cmd, cwd, env, name, *, prefix=(), seconds=20, cancel_after=None):
    """Trusted fixed caller only; external watchdog on subprocess group."""
    stdout = cwd / (name + ".out")
    stderr = cwd / (name + ".err")
    start = time.monotonic()
    status = "finished"
    with stdout.open("xb") as out, stderr.open("xb") as err:
        child = subprocess.Popen(list(prefix) + [str(x) for x in cmd], cwd=cwd, env=env,
                                 stdin=subprocess.DEVNULL, stdout=out, stderr=err,
                                 close_fds=True, start_new_session=True)
        try:
            while True:
                elapsed = time.monotonic() - start
                if cancel_after is not None and elapsed >= cancel_after:
                    status = "cancelled"
                    break
                if elapsed >= seconds:
                    status = "deadline_exceeded"
                    break
                if child.poll() is not None:
                    break
                time.sleep(0.02)
        finally:
            if child.poll() is None:
                try:
                    os.killpg(child.pid, signal.SIGKILL)
                except ProcessLookupError:
                    pass
            child.wait(timeout=5)
    return status, child.returncode, stdout


def succeeded(result, label):
    require(result[:2] == ("finished", 0), label + "_failed: " + str(result[:2]) + "; inspect private .err")
    return result[2]


def isolation_prefix():
    if sys.platform == "darwin":
        require(Path("/usr/bin/sandbox-exec").is_file(), "macos_isolation_unavailable")
        return ("/usr/bin/sandbox-exec", "-p", MAC_PROFILE)
    if sys.platform == "linux":
        tool = shutil.which("unshare", path="/usr/bin:/bin")
        require(tool, "linux_isolation_unavailable")
        return (tool, "--user", "--map-current-user", "--net", "--")
    raise RuntimeError("unsupported_platform")


def generate_mp4(root, ffmpeg, ffprobe, wav, env, native):
    pic = root / "frame.png"
    pic.write_bytes(FRAME_PNG)
    media = root / "original.mp4"
    if native:
        audio_args = ["-i", str(wav)]
    else:
        # Linux transport/decoder proof only; no speech or transcription claim.
        audio_args = ["-f", "lavfi", "-i", "sine=frequency=440:sample_rate=16000:duration=3.8"]
    cmd = [ffmpeg, "-nostdin", "-v", "error", "-loop", "1", "-framerate", "10", "-i", str(pic)]
    cmd += audio_args + ["-t", "10", "-shortest", "-c:v", "libx264", "-threads", "2",
                         "-crf", "28", "-pix_fmt", "yuv420p", "-c:a", "aac", "-b:a", "32k",
                         "-ar", "16000", "-ac", "1", "-movflags", "+faststart", str(media)]
    succeeded(run_fixed(cmd, root, env, "encode"), "fixture_encode")
    require(0 < media.stat().st_size <= MAX_BYTES, "fixture_exceeds_transport_cap")
    probe = [ffprobe, "-v", "error", "-show_streams", "-show_format", "-of", "json", media]
    details = load_json(succeeded(run_fixed(probe, root, env, "probe"), "fixture_probe"))
    require({x["codec_type"] for x in details["streams"]} == {"audio", "video"}, "fixture_streams")
    require(0 < float(details["format"]["duration"]) <= 10.1, "fixture_duration")
    return media


def verify_acquisition(source, approval, job, result):
    persisted = load_json(job / "result.json")
    require(result == persisted, "acquisition_receipt_mismatch")
    require(result["job_id"] == approval.job_id and result["status"] == "complete_fixture"
            and result["code"] == "verified_fixture" and result["mode"] == "loopback_https_fixture"
            and result["live_network_enabled"] is False
            and result["expected_sha256"] == approval.sha256 == result["media_sha256"]
            and result["source_sha256"] == hashlib.sha256(approval.source.encode()).hexdigest()
            and result["verified_peer"] == "127.0.0.1" and result["tls_hostname"] == "fixture.test",
            "acquisition_receipt_invalid")
    media = job / "media.mp4"
    require(media.is_file() and not media.is_symlink() and not (job / "media.part").exists()
            and media.stat().st_size == source.stat().st_size == result["size_bytes"]
            and digest(media) == digest(source) == approval.sha256, "acquisition_integrity_denied")
    return media


def acquire_playable(root, source):
    jobs = root / "acquisition"
    jobs.mkdir(mode=0o700)
    crt, key = cert(root, "integration", "fixture.test")
    a = FixtureApproval(str(uuid.uuid4()), ORIGIN + "/video.mp4", digest(source))
    with serve(source.read_bytes(), (crt, key)) as server:
        port = server.server_address[1]
        result = run_fixture(jobs, a, port, crt)
        job = jobs / ("job-" + a.job_id)
        media = verify_acquisition(source, a, job, result)
        require(server.hits == ["/video.mp4"], "unexpected_acquisition_requests")
        try:
            run_fixture(jobs, a, port, crt)
        except Rejected as e:
            require(e.code == "job_exists_reconcile", "wrong_replay_denial")
        else:
            raise RuntimeError("acquisition_replay_accepted")
        cancelled = FixtureApproval(str(uuid.uuid4()), a.source, a.sha256)
        denial = run_fixture(jobs, cancelled, port, crt, cancelled=lambda: True)
        require(denial["code"] == "cancelled" and denial["status"] == "failed"
                and not (jobs / ("job-" + cancelled.job_id) / "media.mp4").exists(),
                "cancelled_acquisition_published")
        require(server.hits == ["/video.mp4"], "denied_acquisition_contacted_origin")
        # Alter only test receipt copies, never the source or accepted artifact.
        tampered = dict(result, media_sha256="0" * 64)
        try:
            verify_acquisition(source, a, job, tampered)
        except RuntimeError:
            pass
        else:
            raise RuntimeError("tampered_receipt_accepted")
    # Key is fixture-only and not needed after server shutdown.
    Path(key).unlink()
    print("PASS: playable MP4 acquired over authenticated loopback HTTPS; verified source/receipt; denied replay/cancel/tampering", flush=True)
    return media, result


@contextlib.contextmanager
def processing_isolation(root, media, ffmpeg, env, prefix):
    # Real FFmpeg, not a mock socket probe. Same command and listener:
    # reachable without profile, rejected with profile, local decode succeeds.
    with serve(media.read_bytes()) as server:
        port = server.server_address[1]
        url = "http://127.0.0.1:" + str(port) + "/video.mp4"
        remote = [ffmpeg, "-nostdin", "-v", "error", "-rw_timeout", "2000000",
                  "-i", url, "-f", "null", "-"]
        succeeded(run_fixed(remote, root, env, "baseline-ffmpeg"), "baseline_network_decode")
        require(bool(server.hits), "baseline_not_reachable")
        hits = len(server.hits)
        denied = run_fixed(remote, root, env, "denied-ffmpeg", prefix=prefix)
        require(denied[0] == "finished" and denied[1] != 0 and len(server.hits) == hits,
                "ffmpeg_network_denial_not_proven")
        local = [ffmpeg, "-nostdin", "-v", "error", "-i", media, "-f", "null", "-"]
        succeeded(run_fixed(local, root, env, "offline-ffmpeg", prefix=prefix), "isolated_local_decode")
        require(len(server.hits) == hits, "local_decode_contacted_listener")
        # Exercise the same watchdog with fixed real decoder consuming a local fixture.
        repeat = [ffmpeg, "-nostdin", "-v", "error", "-re", "-stream_loop", "-1",
                  "-i", media, "-f", "null", "-"]
        stopped = run_fixed(repeat, root, env, "cancel-ffmpeg", prefix=prefix, cancel_after=0.6, seconds=5)
        require(stopped[0] == "cancelled" and stopped[1] != 0 and len(server.hits) == hits,
                "decoder_cancellation_not_proven")
        print("PASS: actual FFmpeg loopback baseline reachable, isolated network denied, local decode and cancellation verified", flush=True)
        yield server, hits


def verify_protected(path, sha=None):
    path = Path(path)
    require(path.is_absolute() and path.resolve() == path and path.is_file(), "protected_path_invalid")
    require(path.stat().st_uid == 0 and os.access(path, os.R_OK) and not os.access(path, os.W_OK),
            "protected_file_not_read_only")
    require(all(not os.access(p, os.W_OK) for p in path.parents), "protected_parent_writable")
    if sha is not None:
        require(digest(path) == sha, "protected_cli_hash_mismatch")
    return path


def verify_archive(root, job_id, receipt, emitted, local_media):
    job = root / ("job-" + job_id)
    archive = job / "HartBeat_OS_Knowledge_Harvester_Library" / "Local Fixture" / "AI Knowledge Package" / "AI-Knowledge-Feed-Package.zip"
    require(receipt == load_json(job / "result.json") == load_json(emitted), "cli_receipt_mismatch")
    require(receipt["status"] == "complete" and receipt["code"] == "verified_archive"
            and receipt["schema_version"] == 1 and receipt["job_id"] == job_id
            and receipt["missing_evidence"] == [] and Path(receipt["archive_path"]) == archive
            and archive.resolve() == archive and archive.is_file()
            and 0 < archive.stat().st_size <= MAX_ARCHIVE
            and digest(archive) == receipt["archive_sha256"], "cli_archive_not_verified")
    with zipfile.ZipFile(archive) as z:
        info = [x for x in z.infolist() if not x.is_dir()]
        names = [x.filename for x in info]
        require(len(names) == len(set(names)) and sum(x.file_size for x in info) <= MAX_ARCHIVE
                and all(not PurePosixPath(x).is_absolute() and ".." not in PurePosixPath(x).parts for x in names)
                and z.testzip() is None, "archive_crc_or_membership")
        manifest = json.loads(z.read("manifest.json"))
        require(manifest["formatVersion"] == 2 and manifest["harvesterVersion"] == "1.8.5"
                and manifest["harvesterBuild"] == "10911" and manifest["profile"] == "compact"
                and bool(manifest["cueQuality"]), "manifest_identity")
        records = manifest["files"]
        expected = {x["path"] for x in records}
        require(len(expected) == len(records) and set(names) == expected | {"manifest.json"}, "manifest_membership")
        for entry in records:
            b = z.read(entry["path"])
            require(len(b) == entry["bytes"] and hashlib.sha256(b).hexdigest() == entry["sha256"],
                    "manifest_digest")
        transcript = " ".join(z.read("transcript.md").decode().lower().split())
        require(SPEECH in transcript and PHRASE in transcript, "speech_content_missing")
        srt = z.read("transcript-timestamped.srt").decode()
        require(re.search(r"\d{2}:\d{2}:\d{2},\d{3} --> ", srt) and "knowledge harvester" in srt.lower(),
                "timed_speech_missing")
        require("TRANSCRIPT_CREATED_FROM_LOCAL_AUDIO" in z.read("transcript-status.txt").decode(), "speech_status")
        snapshots = json.loads(z.read("snapshot-index.json"))["snapshots"]
        require(snapshots and all(x["file"] in expected for x in snapshots), "snapshot_missing")
        ocr = json.loads(z.read("snapshot-ocr.json"))
        require(any("genie ready" in " ".join(" ".join(x["text"]).lower().split()) for x in ocr), "ocr_expected_text_missing")
        require({x["file"] for x in ocr} == {x["file"] for x in snapshots}, "ocr_snapshot_mismatch")
        require(not any(x.startswith("source-video.") for x in names), "compact_media_included")
    staged = archive.parent.parent / "video.mp4"
    require(digest(staged) == digest(local_media), "staged_source_changed")
    print("PASS: complete RC2 ZIP, CRC, every manifest hash, expected speech, SRT, frames and actual OCR text", flush=True)
    return archive, len(records)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--native", nargs=4, metavar=("CLI", "MODEL", "WAV", "CLI_SHA256"))
    parser.add_argument("--linux-decoder-test", action="store_true")
    args = parser.parse_args()
    native = args.native is not None
    require(native != args.linux_decoder_test, "select_exactly_one_fixture")
    require(os.geteuid() != 0, "non_root_required")
    home = Path.home().resolve()
    if native:
        require(sys.platform == "darwin" and os.uname().machine == "arm64", "native_arm64_required")
        require(pwd.getpwuid(os.geteuid()).pw_name == "genie" and grp.getgrnam("admin").gr_gid not in os.getgroups(),
                "standard_genie_required")
        cli, model, wav, cli_sha = args.native
        require(re.fullmatch(r"[0-9a-f]{64}", cli_sha), "invalid_cli_digest")
        cli = verify_protected(cli, cli_sha)
        model = verify_protected(model, MODEL_SHA256)
        require(model.name == "ggml-large-v3-turbo.bin", "pinned_model_required")
        wav = Path(wav)
        require(wav.is_absolute() and wav.is_file() and not wav.is_symlink()
                and wav.resolve() == wav and wav.stat().st_uid == os.geteuid(), "synthetic_wav_required")
        wav_sha = digest(wav)
        ffmpeg, ffprobe = "/opt/homebrew/bin/ffmpeg", "/opt/homebrew/bin/ffprobe"
    else:
        require(sys.platform == "linux", "linux_only_decoder_mode")
        model = wav = None
        ffmpeg, ffprobe = "/usr/bin/ffmpeg", "/usr/bin/ffprobe"
    require(os.access(ffmpeg, os.X_OK) and os.access(ffprobe, os.X_OK), "existing_decoder_required")
    os.umask(0o077)
    root = Path(tempfile.mkdtemp(prefix="KH-HTTPS-Integrated.", dir=home)).resolve()
    (root / "tmp").mkdir()
    print("Private test evidence:", root, flush=True)
    env = environment(root, model)
    # Preserve Genie's actual HOME for native tool/model behavior; private TMPDIR.
    if native:
        env["HOME"] = str(home)
    prefix = isolation_prefix()
    source = generate_mp4(root, ffmpeg, ffprobe, wav, env, native)
    source_sha = digest(source)
    media, acquisition = acquire_playable(root, source)
    with processing_isolation(root, media, ffmpeg, env, prefix) as (server, hits):
        if native:
            cap = load_json(succeeded(run_fixed([cli, "capabilities"], root, env, "capabilities", prefix=prefix), "capabilities"))
            require(cap.get("automation_revision") == "rc2_offline_speech_preview"
                    and cap.get("harvester_build") == "10911" and cap.get("network_enabled") is False
                    and cap.get("unattended_ready") is False, "wrong_cli_revision")
            jobs = root / "processing"
            jobs.mkdir(mode=0o700)
            job_id = str(uuid.uuid4())
            cmd = [cli, "harvest", "--job-id", job_id, "--output-parent", jobs, "--source-file", media,
                   "--authorized-source", "--transcribe-local", "--profile", "compact"]
            print("=== Actual protected CLI under deny-network profile ===", flush=True)
            output = succeeded(run_fixed(cmd, root, env, "harvest", prefix=prefix, seconds=180), "harvest")
            receipt = load_json(output)
            archive, count = verify_archive(jobs, job_id, receipt, output, media)
            replay = run_fixed(cmd, root, env, "harvest-replay", prefix=prefix, seconds=15)
            require(replay[:2] == ("finished", 1) and load_json(replay[2])["code"] == "job_exists_reconcile_before_retry"
                    and digest(archive) == receipt["archive_sha256"]
                    and load_json(jobs / ("job-" + job_id) / "result.json") == receipt, "processing_replay_not_denied")
            require(digest(wav) == wav_sha and digest(cli) == cli_sha, "original_wav_or_cli_changed")
            require(len(server.hits) == hits, "unexpected_processing_listener_contact")
            result = {"status": "complete_native_fixture", "source_sha256": source_sha,
                      "acquisition_job_id": acquisition["job_id"], "processing_job_id": job_id,
                      "acquisition_receipt_sha256": digest(media.parent / "result.json"),
                      "processing_receipt_sha256": digest(jobs / ("job-" + job_id) / "result.json"),
                      "archive_sha256": digest(archive), "manifest_files_verified": count,
                      "cli_sha256": cli_sha, "network_enabled": False,
                      "fixture_isolation": "macos_deny_network", "unattended_ready": False}
            print("Archive:", archive, flush=True)
            print("Archive SHA256:", result["archive_sha256"], flush=True)
        else:
            result = {"status": "complete_linux_decoder_fixture", "source_sha256": source_sha,
                      "acquisition_job_id": acquisition["job_id"], "network_enabled": False,
                      "native_harvester_tested": False}
        require(digest(source) == digest(media) == source_sha, "source_not_preserved")
        new_json(root / "integration-result.json", result)
    print("=== " + ("GENIE NATIVE HTTPS TO KNOWLEDGE PACKAGE PASS" if native else
                     "LINUX HTTPS TO ISOLATED DECODER PASS (NOT NATIVE HARVESTER)") + " ===", flush=True)


if __name__ == "__main__":
    main()
