"""Offline, standalone authority fixture; never called by the Harvester CLI.

Only fixed synthetic bytes and simulated dependency evidence are accepted.
The trusted fixture caller owns the private parent, anchor, lock and ephemeral
HMAC key; no real authority, worker process, media parser, network, or native
dependency attestation is implemented here. A same-UID authority compromise or
joint rollback of ledger and anchor across new authority instances/restarts
remains outside this fixture's threat model. A live instance remembers the
highest observed sequence, digest and append-only record identities; this is not
an independent durable anchor. A synthetic keyed seal authenticates the pair
only against parties without the ephemeral key, not against replay of old pairs.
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
MAX_JSON_DEPTH = 16
FIXTURE = b"HartBeat OS synthetic offline handoff bytes v1\n"
SCOPE = "offline_synthetic_authority_v1"
BUILD = "rc2-standalone-fixture-model-phase4b"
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
ARTIFACT_CAPS = {"handoff.json": MAX_RECEIPT, "media.synthetic": MAX_INPUT,
                 "result.synthetic": MAX_INPUT, "receipt.json": MAX_RECEIPT}


class Denied(Exception):
    """Only bounded, fixed reason codes are emitted."""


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
        text = raw.decode("ascii")
        # Bound syntactic nesting before invoking the platform JSON parser;
        # quoted brackets and escaped quotes do not count as structure.
        depth, quoted, escaped = 0, False, False
        for ch in text:
            if quoted:
                if escaped:
                    escaped = False
                elif ch == chr(92):
                    escaped = True
                elif ch == '"':
                    quoted = False
            elif ch == '"':
                quoted = True
            elif ch in "[{":
                depth += 1
                require(depth <= MAX_JSON_DEPTH, "record_depth_denied")
            elif ch in "]}":
                depth -= 1
                require(depth >= 0, "record_invalid")
        value = json.loads(text, object_pairs_hook=pairs,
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
    # Do not broaden permissions on an existing or unexpected entry.
    with childdir(parent, name) as fd:
        os.fsync(fd)
    os.fsync(parent)


def check_directory_creation_mode(parent):
    """No process-global umask mutation or job staging before reservation.

    Probe only a fresh empty directory in the trusted private, locked root.
    A leftover probe after interruption fails the normal exact-tree check.
    The fixture caller must keep its process umask stable during admission.
    """
    probe = ".directory-mode-probe"
    os.mkdir(probe, 0o700, dir_fd=parent)
    try:
        st = os.stat(probe, dir_fd=parent, follow_symlinks=False)
        require(stat.S_ISDIR(st.st_mode) and st.st_uid == os.geteuid()
                and stat.S_IMODE(st.st_mode) == 0o700,
                "directory_creation_mode_denied")
    finally:
        os.rmdir(probe, dir_fd=parent)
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
    """Trusted in-memory fixture configuration, not a key custody boundary.

    Never serialize, log or export this object; the caller can access its key.
    """
    audience: str
    key: bytes = dataclasses.field(repr=False)
    parent_identity: tuple
    authority_identity: tuple
    anchor_identity: tuple
    jobs_identity: tuple
    lock_identity: tuple
    policy_sha256: str

    def __reduce_ex__(self, protocol):
        raise TypeError("fixture trust serialization denied")


def check_expiry(grant, now):
    require(type(now) is int and type(grant["issued_at"]) is int
            and type(grant["expires_at"]) is int
            and 0 <= grant["issued_at"] <= now < grant["expires_at"]
            and 0 < grant["expires_at"] - grant["issued_at"] <= MAX_TTL,
            "expiry_denied")


def authenticate(trust, raw, signature, now):
    # HMAC is symmetric: this synthetic verifier can also sign. No real
    # issuer/verifier separation or operator key custody is established.
    require(type(raw) is bytes and 0 < len(raw) <= MAX_GRANT, "record_size_denied")
    require(type(signature) is bytes and len(signature) == 32
            and hmac.compare_digest(signature, hmac.digest(trust.key, raw, "sha256")),
            "fixture_authentication_denied")
    grant = decode(raw, MAX_GRANT)
    require(set(grant) == GRANT_FIELDS and type(grant["version"]) is int
            and grant["version"] == 1 and grant["scope"] == SCOPE
            and grant["audience"] == trust.audience
            and uid(grant["job_id"]) and uid(grant["nonce"]), "scope_denied")
    check_expiry(grant, now)
    require(grant["fixture_sha256"] == digest(FIXTURE)
            and type(grant["size_bytes"]) is int and grant["size_bytes"] == len(FIXTURE)
            and grant["policy_sha256"] == trust.policy_sha256, "fixture_binding_denied")
    return grant


def anchor_record(trust, ledger, raw):
    # A distinct domain prevents using the synthetic grant MAC as an anchor MAC.
    payload = {"version": 2, "audience": trust.audience,
               "sequence": ledger["sequence"], "ledger_sha256": digest(raw)}
    payload["mac_sha256"] = hmac.digest(
        trust.key, b"KH-fixture-anchor-v2\x00" + canonical(payload), "sha256").hex()
    return canonical(payload)


def initialize(parent):
    # Exclusive creation is fail-closed; concurrent setup must never overwrite
    # or clean up another initializer's state. Partial setup is not recoverable.
    try:
        return _initialize(parent)
    except FileExistsError:
        raise Denied("initialization_conflict") from None
    except OSError:
        raise Denied("initialization_io_denied") from None


def _initialize(parent):
    """One explicit, exclusive setup inside an already-private fixture parent.

    No reopen or missing-state repair is allowed here. A different authority
    has a different audience/key; copying this authority's files does not
    create a second trusted root.
    """
    require(os.getuid() == os.geteuid() and os.geteuid() != 0, "nonroot_required")
    parent_st = dircheck(parent, 0o700)
    require(not names(parent, 2), "initialization_requires_empty_parent")
    check_directory_creation_mode(parent)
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
        # Accessed under the pinned authority lock only; never persisted.
        self._high_water = None

    def observation(self, ledger, raw):
        # Immutable bounded snapshot; no references into the mutable ledger.
        # Previously observed records must remain an exact ordered prefix,
        # with only reserved -> complete allowed and all identity fields fixed.
        rows = tuple((canonical({k: v for k, v in row.items()
                                 if k not in ("state", "receipt_sha256")}),
                      row["state"], row["receipt_sha256"])
                     for row in ledger["records"])
        current = (ledger["sequence"], digest(raw), rows)
        previous = self._high_water
        if previous is not None:
            require(current[0] > previous[0] or current == previous,
                    "authority_high_water_denied")
            require(len(rows) >= len(previous[2]), "authority_record_history_denied")
            for old, new in zip(previous[2], rows):
                require(old[0] == new[0] and
                        (old == new or (old[1] == "reserved" and new[1] == "complete")),
                        "authority_record_history_denied")
        return current

    def observe(self, ledger, raw):
        self._high_water = self.observation(ledger, raw)

    @contextlib.contextmanager
    def locked(self):
        try:
            require(os.getuid() == os.geteuid() and os.geteuid() != 0,
                    "nonroot_required")
            try:
                parent_st = dircheck(self.parent, 0o700)
            except Denied:
                raise Denied("authority_parent_context_denied") from None
            require(identity(parent_st) == self.trust.parent_identity,
                    "authority_parent_identity_denied")
            try:
                parent_names = names(self.parent, 2)
            except Denied:
                raise Denied("authority_parent_tree_denied") from None
            require(parent_names == {"authority", "anchor"},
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
                    # Distinguish interrupted records from unrelated tree excess;
                    # never open, remove or retry pending records.
                    for directory, pending in ((auth, "ledger.json.pending"),
                                               (anchor, "anchor.json.pending")):
                        try:
                            os.stat(pending, dir_fd=directory, follow_symlinks=False)
                        except FileNotFoundError:
                            pass
                        else:
                            raise Denied("authority_pending_record_denied")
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
        # Explicit ledger byte budget; read_file still independently checks size,
        # ownership, mode, identity and single-link regular-file semantics.
        st = os.stat("ledger.json", dir_fd=auth, follow_symlinks=False)
        require(st.st_size <= MAX_LEDGER, "ledger_budget_denied")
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
        for row in ledger["records"]:
            if row["state"] == "reserved" and row["job_id"] in actual:
                self.check_reserved(jobs, row["job_id"])
        self.observe(ledger, raw)
        return ledger

    def check_reserved(self, jobs, job_id):
        # Inspect metadata only. Incomplete files are never opened as evidence,
        # and a reserved job is never trusted, resumed, or marked complete.
        st = os.stat(job_id, dir_fd=jobs, follow_symlinks=False)
        mode = stat.S_IMODE(st.st_mode)
        require(stat.S_ISDIR(st.st_mode) and st.st_uid == os.geteuid()
                and mode in (0o700, 0o500), "reserved_directory_denied")
        with childdir(jobs, job_id, mode) as job:
            require(identity(os.fstat(job)) == identity(st), "reserved_directory_denied")
            found = names(job, len(ARTIFACT_CAPS))
            require(found <= set(ARTIFACT_CAPS), "reserved_tree_denied")
            for name in found:
                item = os.stat(name, dir_fd=job, follow_symlinks=False)
                require(stat.S_ISREG(item.st_mode) and item.st_uid == os.geteuid()
                        and item.st_nlink == 1
                        and stat.S_IMODE(item.st_mode) in (0o600, 0o400)
                        and 0 <= item.st_size <= ARTIFACT_CAPS[name],
                        "reserved_artifact_denied")

    def commit(self, auth, anchor, ledger):
        ledger["sequence"] += 1
        raw = canonical(ledger)
        require(len(raw) <= MAX_LEDGER, "ledger_budget_denied")
        current = self.observation(ledger, raw)
        replace_record(auth, "ledger.json", raw)
        # If interrupted before the separately stored anchor is committed,
        # all later admission/recovery fails closed. Operator reconciliation
        # would need a separately authorized trusted procedure.
        replace_record(anchor, "anchor.json", anchor_record(self.trust, ledger, raw))
        self._high_water = current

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

    def run_fixture(self, raw, signature, media, dependency_evidence):
        """One bounded operation. No resume function, URLs, or worker dispatch."""
        require(os.getuid() == os.geteuid() and os.geteuid() != 0,
                "nonroot_required")
        require(type(media) is bytes and len(media) <= MAX_INPUT and media == FIXTURE,
                "synthetic_media_only")
        # Reject unauthenticated inputs without parsing or taking the lock.
        grant = authenticate(self.trust, raw, signature, int(time.time()))
        with self.locked() as (auth, anchor, jobs, ledger):
            check_expiry(grant, int(time.time()))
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
            check_directory_creation_mode(jobs)
            check_expiry(grant, int(time.time()))
            row = {k: grant[k] for k in ("job_id", "nonce", "fixture_sha256",
                                          "size_bytes", "policy_sha256")}
            row.update(grant_sha256=gh, state="reserved", receipt_sha256="")
            ledger["records"].append(row)
            self.commit(auth, anchor, ledger)
            mkdir(jobs, row["job_id"])
            with childdir(jobs, row["job_id"]) as job:
                handoff = self.expected_handoff(row)
                write_new(job, "handoff.json", handoff, 0o400)
                write_new(job, "media.synthetic", media, 0o400)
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
            self.commit(auth, anchor, ledger)
            return {"status": "verified_synthetic_fixture", "job_id": row["job_id"],
                    "receipt_sha256": row["receipt_sha256"], "network_enabled": False}

    def reconcile(self, job_id):
        """Read-only; never completes, retries, repairs or rewrites evidence."""
        require(uid(job_id), "job_id_denied")
        loaded = False
        try:
            with self.locked() as (_, _, jobs, ledger):
                loaded = True
                row = next((r for r in ledger["records"] if r["job_id"] == job_id), None)
                require(row is not None, "unknown_job")
                if row["state"] == "reserved":
                    return {"status": "quarantine_reserved", "job_id": job_id}
                try:
                    value = self.inspect(jobs, row)
                except (Denied, OSError):
                    return {"status": "quarantine_artifacts", "job_id": job_id}
                # Same-component synthetic byte consistency, not independent verification.
                return {"status": "verified_synthetic_fixture", "job_id": job_id,
                        "receipt_sha256": value, "network_enabled": False}
        except Denied as exc:
            # Only authority-level load failures become a quarantine status.
            # Busy, invalid parent identity and invalid caller context are
            # distinct denials; never represent an unreadable state as success.
            if loaded or str(exc) in ("authority_busy", "nonroot_required",
                                      "authority_parent_identity_denied",
                                      "authority_parent_context_denied",
                                      "authority_io_denied"):
                raise
            return {"status": "quarantine_authority_inconsistent",
                    "reason": str(exc), "job_id": job_id, "network_enabled": False}
