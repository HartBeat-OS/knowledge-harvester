"""Fixed OS-enforced offline probe, never a generic command runner.

This proves reachability denial for this fixture child and ordinary descendant.
It is not filesystem, IPC, credential, arbitrary-code or production isolation.
"""
import errno
import os
import shutil
import socket
import subprocess
import sys
from pathlib import Path


def probe(port):
    try:
        with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as sock:
            sock.settimeout(0.5)
            return sock.connect_ex(("127.0.0.1", port)) != 0
    except OSError as exc:
        # A denied socket creation also demonstrates outbound restriction.
        if exc.errno in (errno.EPERM, errno.EACCES, errno.ENETUNREACH, errno.EHOSTUNREACH):
            return True
        raise


def isolated_probe(port):
    if type(port) is not int or not 1024 <= port <= 65535:
        raise ValueError("fixture_port_only")
    script = str(Path(__file__).resolve())
    cmd = [sys.executable, "-I", "-B", script, "--probe-tree", str(port)]
    if sys.platform == "linux":
        unshare = shutil.which("unshare", path="/usr/bin:/bin")
        if not unshare:
            return "containment_unavailable"
        prefix = [unshare, "--user", "--map-current-user", "--net", "--"]
        outer = os.readlink("/proc/self/ns/net")
    elif sys.platform == "darwin":
        if not os.path.isfile("/usr/bin/sandbox-exec"):
            return "containment_unavailable"
        prefix = ["/usr/bin/sandbox-exec", "-p", "(version 1) (allow default) (deny network*)"]
        outer = "-"
    else:
        return "containment_unavailable"
    try:
        result = subprocess.run(prefix + cmd + [outer], env={"LC_ALL": "C"},
                                stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                                stderr=subprocess.PIPE, close_fds=True, timeout=4)
    except (OSError, subprocess.TimeoutExpired):
        return "containment_unavailable"
    if result.returncode == 0 and result.stdout == b"OFFLINE_PROBE_DENIED\n":
        return "denied"
    return "containment_unavailable_or_failed"


if __name__ == "__main__":
    if len(sys.argv) == 3 and sys.argv[1] == "--probe-child":
        sys.exit(0 if probe(int(sys.argv[2])) else 1)
    if len(sys.argv) != 4 or sys.argv[1] != "--probe-tree":
        sys.exit(2)
    port = int(sys.argv[2])
    if sys.platform == "linux" and os.readlink("/proc/self/ns/net") == sys.argv[3]:
        sys.exit(2)
    if not probe(port):
        sys.exit(1)
    rc = subprocess.run([sys.executable, "-I", "-B", str(Path(__file__).resolve()),
                         "--probe-child", str(port)], env={"LC_ALL": "C"},
                        stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                        stderr=subprocess.DEVNULL, close_fds=True, timeout=2).returncode
    if rc != 0:
        sys.exit(1)
    print("OFFLINE_PROBE_DENIED")
