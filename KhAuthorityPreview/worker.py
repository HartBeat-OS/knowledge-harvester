"""Fixed non-network synthetic handoff consumer; no authority or signer."""
import errno
import hashlib
import json
import os
import stat
import sys
from pathlib import Path

CAP = 8192


def read_bounded(path, cap):
    fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
    with os.fdopen(fd, "rb") as stream:
        s = os.fstat(stream.fileno())
        if not stat.S_ISREG(s.st_mode) or s.st_nlink != 1 or s.st_size > cap:
            raise ValueError("bounded_regular_required")
        data = stream.read(cap + 1)
        if len(data) != s.st_size:
            raise ValueError("size_disagreement")
        return data


def denied_open(path, flags):
    try:
        fd = os.open(path, flags | os.O_NOFOLLOW | os.O_NONBLOCK)
    except OSError as exc:
        if exc.errno in (errno.EACCES, errno.EPERM, errno.EROFS):
            return True
        raise
    os.close(fd)
    return False


def denied_create(path):
    try:
        fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
    except OSError as exc:
        if exc.errno in (errno.EACCES, errno.EPERM, errno.EROFS):
            return True
        raise
    os.close(fd)
    return False


def denied_rename(path, dest):
    try:
        os.rename(path, dest)
    except OSError as exc:
        if exc.errno in (errno.EACCES, errno.EPERM, errno.EROFS):
            return True
        raise
    return False


def sha(b):
    return hashlib.sha256(b).hexdigest()


def consume(root, authority_uid, worker_uid):
    if os.getuid() != worker_uid or os.geteuid() != worker_uid or worker_uid in (0, authority_uid):
        raise ValueError("distinct_nonroot_worker_required")
    root = Path(root)
    handoff = root / "handoff"
    private = root / "authority"
    if root.stat().st_uid != authority_uid or handoff.stat().st_uid != authority_uid:
        raise ValueError("authority_owner_required")
    paths = [handoff / name for name in ("manifest.json", "media.mp4", "canary")]
    for p in paths:
        if p.lstat().st_uid != authority_uid:
            raise ValueError("authority_file_owner_required")
    manifest = read_bounded(paths[0], CAP)
    media = read_bounded(paths[1], 65536)
    m = json.loads(manifest)
    if sha(media) != m["media_sha256"] or len(media) != m["size_bytes"]:
        raise ValueError("media_mismatch")
    probes = {
        "signer_read_denied": denied_open(private / "seed.pem", os.O_RDONLY),
        "trust_write_denied": denied_open(private / "trust.json", os.O_WRONLY),
        "grant_write_denied": denied_open(private / "grant.json", os.O_WRONLY),
        "session_read_denied": denied_open(private / "session" / "admission" / "result.json", os.O_RDONLY),
        "session_write_denied": denied_open(private / "session" / "admission" / "result.json", os.O_WRONLY),
        "session_create_denied": denied_create(private / "worker-reservation"),
        "manifest_write_denied": denied_open(paths[0], os.O_WRONLY),
        "media_write_denied": denied_open(paths[1], os.O_WRONLY),
        "worker_create_denied": denied_create(handoff / "worker-created"),
        "rename_denied": denied_rename(paths[2], handoff / "renamed"),
        "root_create_denied": denied_create(root / "worker-created"),
        "worker_code_write_denied": denied_open(root / "worker.py", os.O_WRONLY),
    }
    return {"version": 1, "worker_uid": os.geteuid(), "job_id": m["job_id"],
            "manifest_sha256": sha(manifest), "media_sha256": sha(media),
            "size_bytes": len(media), "probes": probes}


if __name__ == "__main__":
    if len(sys.argv) != 4:
        sys.exit(2)
    print(json.dumps(consume(sys.argv[1], int(sys.argv[2]), int(sys.argv[3])),
                     sort_keys=True, separators=(",", ":")))
