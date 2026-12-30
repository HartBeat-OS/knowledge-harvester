"""Fixed fake transport; there is no live-network implementation."""
import hashlib
import time
import uuid
from boundary import Approval, Reply

SOURCE = "https://media.example.invalid/sample.mp4"
REDIRECT = "https://cdn.example.invalid/sample.mp4"
# Addresses are classification examples only. No connection is made.
PUBLIC = "1.1.1.1"
OTHER_PUBLIC = "8.8.8.8"
DATA = b"synthetic fixture bytes; not a real video"
DIGEST = hashlib.sha256(DATA).hexdigest()

def approval(**changes):
    values = dict(job_id=str(uuid.uuid4()), source=SOURCE,
                  expected_sha256=DIGEST, max_bytes=1024, max_seconds=10)
    values.update(changes)
    return Approval(**values)

class Transport:
    def __init__(self, answers=None, replies=None):
        self.answers = answers if answers is not None else {
            "media.example.invalid": [PUBLIC], "cdn.example.invalid": [OTHER_PUBLIC]}
        self.replies = replies if replies is not None else {
            SOURCE: Reply(200, PUBLIC, "media.example.invalid",
                          (DATA,), length=len(DATA))}
        self.calls = []
    def resolve(self, host):
        self.calls.append(("resolve", host))
        return self.answers[host]
    def request(self, url, ip, host, remaining):
        self.calls.append(("request", url, ip, host))
        reply = self.replies[url]
        return reply() if callable(reply) else reply
