"""Fixed fixtures only. Never runs or imports a live transport."""
import os
import resource
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from boundary import acquire, reconcile
from fixtures import SOURCE, Transport, approval

def main():
    if len(sys.argv) != 3:
        return 2
    mode, root = sys.argv[1:]
    # Actual OS per-process limits exercised by the fixture; neither disk quota
    # nor an OS network sandbox. No platform-specific live control asserted.
    resource.setrlimit(resource.RLIMIT_FSIZE, (4096, 4096))
    resource.setrlimit(resource.RLIMIT_CPU, (2, 2))
    resource.setrlimit(resource.RLIMIT_NOFILE, (64, 64))
    resource.setrlimit(resource.RLIMIT_CORE, (0, 0))
    if mode == "success":
        a = approval()
        r = acquire(root, SOURCE, a, Transport())
        return 0 if (r["status"] == "complete_synthetic"
                     and reconcile(root, a.job_id) == "complete_synthetic_verified") else 1
    if mode == "oversize":
        fd = os.open("size-fixture.bin", os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
        try:
            os.write(fd, b"x" * 4096)
            # Must fail or receive SIGXFSZ; cannot extend above ceiling.
            os.write(fd, b"x")
        finally:
            os.close(fd)
        return 3
    if mode == "tree":
        # Fixed descendant writes only a benign test marker if not terminated.
        subprocess.Popen([sys.executable, "-I", "-B", "-c",
                          "import time; time.sleep(1.5); open('descendant-survived','x').close()"],
                         stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                         stderr=subprocess.DEVNULL, close_fds=True)
        Path("descendant-started").touch(exist_ok=False)
    if mode in ("tree", "stall"):
        time.sleep(30)
        return 0
    return 2

if __name__ == "__main__":
    sys.exit(main())
