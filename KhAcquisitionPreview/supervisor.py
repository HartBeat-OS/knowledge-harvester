"""A local, fixed-fixture process supervisor, not an arbitrary process launcher."""
import os
import signal
import subprocess
import sys
import time
from pathlib import Path
from boundary import open_private_root

_ALLOWED = {"success", "stall", "oversize", "tree"}
def supervise(root, scenario, seconds=3.0, cancelled=lambda: False):
    if scenario not in _ALLOWED or type(seconds) not in (int, float) or not 0 < seconds <= 10:
        raise ValueError("fixture_only")
    fd = open_private_root(root)
    os.close(fd)
    worker = str(Path(__file__).resolve().with_name("fixture_worker.py"))
    # No inherited provider keys, proxies, PATH, command-string input, or stdin.
    env = {"LC_ALL": "C", "PYTHONDONTWRITEBYTECODE": "1"}
    started = time.monotonic()
    if cancelled():
        return "cancelled"
    child = subprocess.Popen([sys.executable, "-I", "-B", worker, scenario, root],
                             cwd=root, env=env, stdin=subprocess.DEVNULL,
                             stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                             start_new_session=True, close_fds=True)
    try:
        while True:
            # Check deadline/cancel before reporting completion.
            if cancelled():
                result = "cancelled"
                break
            if time.monotonic() - started >= seconds:
                result = "deadline_exceeded"
                break
            # Only fixed fixture workers are accepted. The tree fixture leader
            # stays alive until killed, so its normal descendants share its group.
            code = child.poll()
            if code is not None:
                return "complete" if code == 0 else "worker_failed"
            time.sleep(0.01)
    except BaseException:
        try:
            os.killpg(child.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
        child.wait(timeout=2)
        raise
    try:
        os.killpg(child.pid, signal.SIGKILL)
    except ProcessLookupError:
        pass
    child.wait(timeout=2)
    return result
