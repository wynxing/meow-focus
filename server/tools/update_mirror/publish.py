#!/usr/bin/env python3
"""Publish previously verified official APK + SHA256 assets into the HTTPS mirror.

Run only on a trusted operator machine with a private writable staging directory.
The destination should be operator-owned, readable by the API service, never writable
by the API process. No repository credentials or signing keys are needed.
"""
import argparse
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import tempfile

BASE = "https://106.53.215.72/updates"
TAG = re.compile(r"v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)")
MAX_SIZE = 200 * 1024 * 1024


def version(tag):
    match = TAG.fullmatch(tag)
    if not match:
        raise ValueError("not a stable tag")
    return tuple(int(n) for n in match.groups())


def digest(path):
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def validate(apk, checksum):
    size = apk.stat().st_size
    if not 0 < size <= MAX_SIZE or not 0 < checksum.stat().st_size <= 1024:
        raise ValueError("invalid asset size")
    match = re.fullmatch(r"([0-9a-fA-F]{64})[ \t]+\*?" + re.escape(apk.name) + r"\r?\n?", checksum.read_text())
    if not match or digest(apk) != match[1].lower():
        raise ValueError("APK checksum mismatch")
    return size


def publish(root, source, tag):
    root.mkdir(parents=True, exist_ok=True)
    # Serialize publishers on the Linux mirror host so parallel releases cannot
    # race the monotonic latest check and atomically replace a newer pointer.
    with (root / ".publish.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        return _publish_locked(root, source, tag)


def _publish_locked(root, source, tag):
    v = version(tag)
    apk_name = f"meow-focus-{tag}-android.apk"
    checksum_name = apk_name + ".sha256.txt"
    apk, checksum = source / apk_name, source / checksum_name
    size = validate(apk, checksum)
    latest = root / "latest.json"
    if latest.exists() and version(json.loads(latest.read_text())["tag_name"]) > v:
        raise ValueError("refusing to roll mirror back")
    target = root / tag
    if target.exists():
        if target.is_symlink() or not target.is_dir():
            raise ValueError("invalid destination")
        validate(target / apk_name, target / checksum_name)
        if digest(apk) != digest(target / apk_name):
            raise ValueError("refusing to overwrite an immutable version")
    else:
        with tempfile.TemporaryDirectory(prefix=".staging-", dir=root) as stage:
            release = Path(stage) / tag
            release.mkdir(mode=0o755)
            for path in (apk, checksum):
                dest = release / path.name
                shutil.copyfile(path, dest)
                dest.chmod(0o644)
            validate(release / apk_name, release / checksum_name)
            release.rename(target)
    metadata = {
        "tag_name": tag,
        "draft": False,
        "prerelease": False,
        "assets": [
            {"name": n, "state": "uploaded", "size": (target / n).stat().st_size,
             "browser_download_url": f"{BASE}/{tag}/{n}"}
            for n in (apk_name, checksum_name)
        ],
    }
    if metadata["assets"][0]["size"] != size:
        raise ValueError("unexpected staged size")
    # Latest is moved only after the version directory exists and its contents
    # pass integrity checks.
    fd, tmp = tempfile.mkstemp(prefix=".latest-", dir=root)
    try:
        with os.fdopen(fd, "w") as stream:
            json.dump(metadata, stream, indent=2)
            stream.write("\n")
            stream.flush()
            os.fsync(stream.fileno())
        os.chmod(tmp, 0o644)
        os.replace(tmp, latest)
    finally:
        if os.path.exists(tmp):
            os.unlink(tmp)
    return metadata


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, required=True)
    parser.add_argument("--source", type=Path, required=True)
    parser.add_argument("--tag", required=True)
    args = parser.parse_args()
    print(json.dumps(publish(args.root, args.source, args.tag), indent=2))
