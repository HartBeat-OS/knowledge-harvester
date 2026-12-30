"""Offline, standalone authority fixture; never called by the Harvester CLI.

Only fixed synthetic bytes and simulated dependency evidence are accepted.
The trusted fixture caller owns the private parent, anchor, lock and ephemeral
HMAC key; no real authority, worker process, media parser, network, or native
dependency attestation is implemented here. A same-UID authority compromise or
joint rollback of ledger and anchor is outside this fixture's threat model.
"""
import contextlib
import dataclasses
import errno
import fcntl
import hashlib
import hmac
import json
import os
import re
import secrets
import stat
import time
import uuid

MAX_GRANT = 4096
MAX_LEDGER = 65536
MAX_RECEIPT = 8192
MAX_JOBS = 32
MAX_INPUT = 1024
MAX_TTL = 120
FIXTURE = b"HartBeat OS synthetic offline handoff bytes v1\n"
SCOPE = "offline_synthetic_authority_v1"
BUILD = "rc2-standalone-fixture-model"
DEPENDENCIES = {
    "processor.synthetic": b"synthetic processor identity v1",
    "verifier.synthetic": b"synthetic verifier identity v1",
    "model.synthetic": b"synthetic model identity v1",
    "runtime.synthetic": b"synthetic runtime identity v1",
}
SHA = re.compile(r"[0-9a-f]{64}\Z")
GRANT_FIELDS = {"version", "scope", "audience", "job_id", "nonce", "fixture_sha256",
                "size_bytes", "policy_sha256", "issued_at", "expires_at"}
RECORD_FIELDS = {"job_id", "nonce", "grant_sha256", "fixture_sha256", "size_bytes",
                 "policy_sha256", "state", "receipt_sha256"}
FAULTS = {"", "after_reserve", "after_handoff", "before_anchor", "before_final_anchor"}


class Denied(Exception):
    """Only bounded, fixed reason codes are emitted."""


class Interrupted(Exception):
    """Explicit test-only interruption; never a successful result."""


def require(ok, reason):
    if not ok:
        raise Denied(reason)


def digest(raw):
    return hashlib.sha256(raw).hexdigest()


def canonical(value):
    return json.dumps(value, sort_keys=True, separators=(",", ":"), ensure_ascii=True,
                      allow_nan=False).encode("ascii")


def pairs(items):
    out = {}
    for key, value in items:
        require(key not in out, "duplicate_field")
        out[key] = value
    return out


def decode(raw, cap):
    require(type(raw) is bytes and 0 < len(raw) <= cap, "record_size_denied")
    try:
        value = json.loads(raw.decode("ascii"), object_pairs_hook=pairs,
                           parse_constant=lambda _: require(False, "nonfinite"))
        require(type(value) is dict and canonical(value) == raw, "noncanonical")
        return value
    except (ValueError, TypeError, UnicodeError, RecursionError, OverflowError):
        raise Denied("record_invalid") from None


def uid(value):
    try:
        return type(value) is str and str(uuid.UUID(value)) == value
    except (ValueError, TypeError, AttributeError):
        return False


def sha(value):
    return type(value) is str and SHA.fullmatch(value) is not None


def policy_digest():
    return digest(canonical({"build": BUILD, "dependencies": {
        name: digest(raw) for name, raw in DEPENDENCIES.items()
    }, "scope": SCOPE, "network_enabled": False}))


def verify_dependency_evidence(evidence, pin):
    # This accepts fixed synthetic *bytes*, not versions, PATH, or a claim
    # supplied by a worker. Native binary/dylib verification is a later gate.
    require(type(evidence) is dict and set(evidence) == set(DEPENDENCIES),
            "dependency_membership_denied")
    require(all(type(raw) is bytes and len(raw) <= MAX_INPUT
                and hmac.compare_digest(digest(raw), digest(DEPENDENCIES[name]))
                for name, raw in evidence.items()), "dependency_digest_denied")
    require(sha(pin) and hmac.compare_digest(pin, policy_digest()),
            "policy_pin_denied")


def identity(st):
    return (st.st_dev, st.st_ino)


def dircheck(fd, mode):
    st = os.fstat(fd)
    require(stat.S_ISDIR(st.st_mode) and st.st_uid == os.geteuid()
            and stat.S_IMODE(st.st_mode) == mode, "private_directory_denied")
    return st


def filecheck(fd, mode, cap):
    st = os.fstat(fd)
    require(stat.S_ISREG(st.st_mode) and st.st_uid == os.geteuid()
            and stat.S_IMODE(st.st_mode) == mode and st.st_nlink == 1
            and 0 <= st.st_size <= cap, "private_file_denied")
    return st


@contextlib.contextmanager
def childdir(parent, name, mode=0o700):
    fd = os.open(name, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=parent)
    try:
        dircheck(fd, mode)
        yield fd
    finally:
        os.close(fd)


def mkdir(parent, name):
    os.mkdir(name, 0o700, dir_fd=parent)
    # Parent is a trusted private directory; create under normal POSIX umask.
    with childdir(parent, name) as fd:
        os.fchmod(fd, 0o700)
        os.fsync(fd)
    os.fsync(parent)


def names(fd, cap):
    found = set()
    with os.scandir(fd) as entries:
        for entry in entries:
            found.add(entry.name)
            require(len(found) <= cap, "tree_budget_denied")
    return found


def read_file(parent, name, cap, mode):
    fd = os.open(name, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=parent)
    try:
        before = filecheck(fd, mode, cap)
        chunks = bytearray()
        while len(chunks) <= cap:
            data = os.read(fd, min(8192, cap + 1 - len(chunks)))
            if not data:
                break
            chunks.extend(data)
        after = filecheck(fd, mode, cap)
        named = os.stat(name, dir_fd=parent, follow_symlinks=False)
        require(identity(before) == identity(named) == identity(after)
                and before.st_size == after.st_size == len(chunks) <= cap
                and before.st_mtime_ns == after.st_mtime_ns
                and before.st_ctime_ns == after.st_ctime_ns,
                "changed_file_denied")
        return bytes(chunks)
    finally:
        os.close(fd)


def write_new(parent, name, raw, mode):
    fd = os.open(name, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW,
                 0o600, dir_fd=parent)
    try:
        # Explicit final mode, even with permissive process umask.
        with os.fdopen(fd, "wb", closefd=False) as out:
            out.write(raw)
            out.flush()
        os.fchmod(fd, mode)
        os.fsync(fd)
    finally:
        os.close(fd)
    os.fsync(parent)


def replace_record(parent, name, raw):
    # A leftover pending file is a quarantine condition, not an implicit retry.
    pending = name + ".pending"
    write_new(parent, pending, raw, 0o600)
    os.replace(pending, name, src_dir_fd=parent, dst_dir_fd=parent)
    os.fsync(parent)


@dataclasses.dataclass(frozen=True)
class FixtureTrust:
    """Trusted in-memory fixture configuration, not persisted in a job."""
    audience: str
    key: bytes = dataclasses.field(repr=False)
    parent_identity: tuple
    authority_identity: tuple
    anchor_identity: tuple
    jobs_identity: tuple
    lock_identity: tuple
    policy_sha256: str


def authenticate(trust, raw, signature, now):
    grant = decode(raw, MAX_GRANT)
    require(set(grant) == GRANT_FIELDS and type(grant["version"]) is int
            and grant["version"] == 1 and grant["scope"] == SCOPE
            and grant["audience"] == trust.audience
            and uid(grant["job_id"]) and uid(grant["nonce"]), "scope_denied")
    require(type(signature) is bytes and len(signature) == 32
            and hmac.compare_digest(signature, hmac.digest(trust.key, raw, "sha256")),
            "fixture_authentication_denied")
    require(type(now) is int and type(grant["issued_at"]) is int
            and type(grant["expires_at"]) is int
            and 0 <= grant["issued_at"] <= now < grant["expires_at"]
            and 0 < grant["expires_at"] - grant["issued_at"] <= MAX_TTL,
            "expiry_denied")
    require(grant["fixture_sha256"] == digest(FIXTURE)
            and type(grant["size_bytes"]) is int and grant["size_bytes"] == len(FIXTURE)
            and grant["policy_sha256"] == trust.policy_sha256, "fixture_binding_denied")
    return grant


def fixture_grant(trust, now, *, job_id=None, nonce=None):
    """Test-only signing helper using the ephemeral in-memory fixture key."""
    grant = {"version": 1, "scope": SCOPE, "audience": trust.audience,
             "job_id": job_id or str(uuid.uuid4()), "nonce": nonce or str(uuid.uuid4()),
             "fixture_sha256": digest(FIXTURE), "size_bytes": len(FIXTURE),
             "policy_sha256": trust.policy_sha256, "issued_at": now,
             "expires_at": now + MAX_TTL}
    raw = canonical(grant)
    return raw, hmac.digest(trust.key, raw, "sha256")


def anchor_record(trust, ledger, raw):
    return canonical({"version": 1, "audience": trust.audience,
                      "sequence": ledger["sequence"], "ledger_sha256": digest(raw)})


def initialize(parent):
    """One explicit, exclusive setup inside an already-private fixture parent.

    No reopen or missing-state repair is allowed here. A different authority
    has a different audience/key; copying this authority's files does not
    create a second trusted root.
    """
    require(os.getuid() == os.geteuid() and os.geteuid() != 0, "nonroot_required")
    parent_st = dircheck(parent, 0o700)
    require(not names(parent, 2), "initialization_requires_empty_parent")
    mkdir(parent, "authority")
    mkdir(parent, "anchor")
    with childdir(parent, "authority") as auth, childdir(parent, "anchor") as anchor:
        mkdir(auth, "jobs")
        write_new(auth, "lock", b"", 0o600)
        with childdir(auth, "jobs") as jobs:
            lock_st = os.stat("lock", dir_fd=auth, follow_symlinks=False)
            trust = FixtureTrust(str(uuid.uuid4()), secrets.token_bytes(32),
                                 identity(parent_st), identity(os.fstat(auth)),
                                 identity(os.fstat(anchor)), identity(os.fstat(jobs)),
                                 identity(lock_st), policy_digest())
        ledger = {"version": 1, "audience": trust.audience, "sequence": 0, "records": []}
        raw = canonical(ledger)
        write_new(auth, "ledger.json", raw, 0o600)
        write_new(anchor, "anchor.json", anchor_record(trust, ledger, raw), 0o600)
    return trust


class Authority:
    def __init__(self, parent, trust):
        self.parent = parent  # caller-owned descriptor; no user-supplied filesystem path
        self.trust = trust

    @contextlib.contextmanager
    def locked(self):
        try:
            require(os.getuid() == os.geteuid() and os.geteuid() != 0,
                    "nonroot_required")
            require(identity(dircheck(self.parent, 0o700)) == self.trust.parent_identity,
                    "authority_parent_identity_denied")
            require(names(self.parent, 2) == {"authority", "anchor"},
                    "authority_parent_tree_denied")
            with childdir(self.parent, "authority") as auth, childdir(self.parent, "anchor") as anchor:
                require(identity(dircheck(auth, 0o700)) == self.trust.authority_identity
                        and identity(dircheck(anchor, 0o700)) == self.trust.anchor_identity,
                        "authority_root_identity_denied")
                fd = os.open("lock", os.O_RDWR | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=auth)
                try:
                    require(identity(filecheck(fd, 0o600, 0)) == self.trust.lock_identity,
                            "lock_identity_denied")
                    end = time.monotonic() + 2
                    while True:
                        try:
                            fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
                            break
                        except OSError as exc:
                            if exc.errno not in (errno.EAGAIN, errno.EACCES):
                                raise
                            require(time.monotonic() < end, "authority_busy")
                            time.sleep(0.01)
                    require(names(auth, 3) == {"lock", "ledger.json", "jobs"}
                            and names(anchor, 1) == {"anchor.json"}, "authority_tree_denied")
                    with childdir(auth, "jobs") as jobs:
                        require(identity(dircheck(jobs, 0o700)) == self.trust.jobs_identity,
                                "jobs_identity_denied")
                        ledger = self.load(auth, anchor, jobs)
                        yield auth, anchor, jobs, ledger
                finally:
                    os.close(fd)
        except OSError:
            raise Denied("authority_io_denied") from None

    def load(self, auth, anchor, jobs):
        raw = read_file(auth, "ledger.json", MAX_LEDGER, 0o600)
        ledger = decode(raw, MAX_LEDGER)
        require(set(ledger) == {"version", "audience", "sequence", "records"}
                and type(ledger["version"]) is int and ledger["version"] == 1
                and ledger["audience"] == self.trust.audience
                and type(ledger["sequence"]) is int
                and type(ledger["records"]) is list and len(ledger["records"]) <= MAX_JOBS,
                "ledger_schema_denied")
        seal = read_file(anchor, "anchor.json", MAX_RECEIPT, 0o600)
        require(hmac.compare_digest(seal, anchor_record(self.trust, ledger, raw)),
                "ledger_anchor_mismatch")
        ids, nonces, grants = set(), set(), set()
        for row in ledger["records"]:
            require(type(row) is dict and set(row) == RECORD_FIELDS
                    and uid(row["job_id"]) and uid(row["nonce"])
                    and sha(row["grant_sha256"]) and row["fixture_sha256"] == digest(FIXTURE)
                    and type(row["size_bytes"]) is int and row["size_bytes"] == len(FIXTURE)
                    and row["policy_sha256"] == self.trust.policy_sha256
                    and row["state"] in ("reserved", "complete")
                    and ((row["state"] == "reserved" and row["receipt_sha256"] == "")
                         or (row["state"] == "complete" and sha(row["receipt_sha256"])))
                    and row["job_id"] not in ids and row["nonce"] not in nonces
                    and row["grant_sha256"] not in grants, "ledger_record_denied")
            ids.add(row["job_id"])
            nonces.add(row["nonce"])
            grants.add(row["grant_sha256"])
        require(ledger["sequence"] == len(ids) + sum(r["state"] == "complete" for r in ledger["records"]),
                "ledger_sequence_denied")
        # A crash may leave an incomplete reservation with no job directory.
        # Unexpected roots or missing completed records cannot be accepted.
        actual = names(jobs, MAX_JOBS)
        require(actual <= ids and {r["job_id"] for r in ledger["records"]
                                  if r["state"] == "complete"} <= actual, "job_tree_denied")
        return ledger

    def commit(self, auth, anchor, ledger, interrupted=False):
        ledger["sequence"] += 1
        raw = canonical(ledger)
        require(len(raw) <= MAX_LEDGER, "ledger_budget_denied")
        replace_record(auth, "ledger.json", raw)
        # If interrupted before the separately stored anchor is committed,
        # all later admission/recovery fails closed. Operator reconciliation
        # would need a separately authorized trusted procedure.
        if interrupted:
            raise Interrupted("fixture_interruption_before_anchor")
        replace_record(anchor, "anchor.json", anchor_record(self.trust, ledger, raw))

    @staticmethod
    def expected_handoff(row):
        return canonical({k: row[k] for k in ("job_id", "nonce", "grant_sha256",
                                               "fixture_sha256", "size_bytes", "policy_sha256")})

    @staticmethod
    def synthetic_result(media):
        # No media parser: output is a small deterministic evidence canary.
        return b"synthetic-result-v1:" + digest(media).encode("ascii")

    @staticmethod
    def expected_result(row, handoff, artifact):
        # No real package: this receipt binds the actual synthetic output bytes.
        return canonical({"version": 1, "job_id": row["job_id"],
                          "grant_sha256": row["grant_sha256"],
                          "input_sha256": row["fixture_sha256"],
                          "handoff_sha256": digest(handoff),
                          "policy_sha256": row["policy_sha256"],
                          "artifact": "result.synthetic",
                          "artifact_sha256": digest(artifact),
                          "artifact_size_bytes": len(artifact),
                          "status": "verified_synthetic_fixture",
                          "public_harvesting": False})

    def inspect(self, jobs, row):
        with childdir(jobs, row["job_id"], 0o500) as job:
            require(names(job, 4) == {"handoff.json", "media.synthetic", "result.synthetic", "receipt.json"},
                    "handoff_tree_denied")
            handoff = read_file(job, "handoff.json", MAX_RECEIPT, 0o400)
            media = read_file(job, "media.synthetic", MAX_INPUT, 0o400)
            artifact = read_file(job, "result.synthetic", MAX_INPUT, 0o400)
            receipt = read_file(job, "receipt.json", MAX_RECEIPT, 0o400)
            require(handoff == self.expected_handoff(row)
                    and media == FIXTURE and len(media) == row["size_bytes"]
                    and digest(media) == row["fixture_sha256"]
                    and artifact == self.synthetic_result(media)
                    and receipt == self.expected_result(row, handoff, artifact),
                    "handoff_binding_denied")
            require(digest(receipt) == row["receipt_sha256"], "receipt_digest_denied")
            return digest(receipt)

    def run_fixture(self, raw, signature, media, dependency_evidence, *, fault=""):
        """One bounded operation. No resume function, URLs, or worker dispatch."""
        require(fault in FAULTS, "fixture_fault_denied")
        require(type(media) is bytes and len(media) <= MAX_INPUT and media == FIXTURE,
                "synthetic_media_only")
        # Authenticate and validate all input before writing a reservation.
        with self.locked() as (auth, anchor, jobs, ledger):
            grant = authenticate(self.trust, raw, signature, int(time.time()))
            verify_dependency_evidence(dependency_evidence, grant["policy_sha256"])
            # Do not admit new work if a prior completed artifact is inconsistent.
            for previous in ledger["records"]:
                if previous["state"] == "complete":
                    self.inspect(jobs, previous)
            gh = digest(raw)
            require(all(r["job_id"] != grant["job_id"] and r["nonce"] != grant["nonce"]
                        and r["grant_sha256"] != gh for r in ledger["records"]),
                    "grant_consumed_reconcile_only")
            require(len(ledger["records"]) < MAX_JOBS, "ledger_capacity_denied")
            row = {k: grant[k] for k in ("job_id", "nonce", "fixture_sha256",
                                          "size_bytes", "policy_sha256")}
            row.update(grant_sha256=gh, state="reserved", receipt_sha256="")
            ledger["records"].append(row)
            self.commit(auth, anchor, ledger, fault == "before_anchor")
            if fault == "after_reserve":
                raise Interrupted("fixture_interruption_after_reserve")
            mkdir(jobs, row["job_id"])
            with childdir(jobs, row["job_id"]) as job:
                handoff = self.expected_handoff(row)
                write_new(job, "handoff.json", handoff, 0o400)
                write_new(job, "media.synthetic", media, 0o400)
                if fault == "after_handoff":
                    raise Interrupted("fixture_interruption_after_handoff")
                # Verify exact inputs before simulating any processing.
                require(names(job, 2) == {"handoff.json", "media.synthetic"}
                        and read_file(job, "handoff.json", MAX_RECEIPT, 0o400) == handoff
                        and read_file(job, "media.synthetic", MAX_INPUT, 0o400) == FIXTURE,
                        "preprocessing_binding_denied")
                artifact = self.synthetic_result(media)
                write_new(job, "result.synthetic", artifact, 0o400)
                write_new(job, "receipt.json", self.expected_result(row, handoff, artifact), 0o400)
                os.fchmod(job, 0o500)
                os.fsync(job)
            os.fsync(jobs)
            row["receipt_sha256"] = digest(self.expected_result(row, handoff, artifact))
            # Re-open and verify the sealed output; no completion without readback.
            require(self.inspect(jobs, row) == row["receipt_sha256"],
                    "receipt_readback_denied")
            require(int(time.time()) < grant["expires_at"], "expiry_denied")
            row["state"] = "complete"
            self.commit(auth, anchor, ledger, fault == "before_final_anchor")
            return {"status": "verified_synthetic_fixture", "job_id": row["job_id"],
                    "receipt_sha256": row["receipt_sha256"], "network_enabled": False}

    def reconcile(self, job_id):
        """Read-only reconciliation; never completes or retries a reservation."""
        require(uid(job_id), "job_id_denied")
        with self.locked() as (_, _, jobs, ledger):
            row = next((r for r in ledger["records"] if r["job_id"] == job_id), None)
            require(row is not None, "unknown_job")
            if row["state"] == "reserved":
                return {"status": "quarantine_reserved", "job_id": job_id}
            try:
                value = self.inspect(jobs, row)
            except (Denied, OSError):
                return {"status": "quarantine_artifacts", "job_id": job_id}
            return {"status": "verified_synthetic_fixture", "job_id": job_id,
                    "receipt_sha256": value, "network_enabled": False}
