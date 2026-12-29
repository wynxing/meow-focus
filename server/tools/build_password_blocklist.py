"""Build a bounded maintained password denylist for the MeowFocus v2 policy.

Provide the two public SecLists source files from the exact revision below.
Never print passwords or copy the source corpus into Git. Keep the resulting
file within the systemd LoadCredential budget for the deployed service.
"""
import argparse
import hashlib
import json
import re
from pathlib import Path

REVISION = "6b02d1ce413399616075bc5f47705ca097e29bf6"
SOURCES = (
    ("100k-most-used-passwords-NCSC.txt",
     "c2e5696882c603b76bb67a47ee970897e5a76fc4c3f5547abe3d0ca340c576e0"),
    ("Pwdb_top-1000000.txt",
     "e9a88f67aafe65496682dc374559ee714e978bee50314767494c3e37a18c9fc8"),
)
MAX_BYTES = 940_000


def read_verified(path, expected):
    data = path.read_bytes()
    if hashlib.sha256(data).hexdigest() != expected:
        raise SystemExit("Public source hash mismatch")
    return data.decode("utf-8").splitlines()


def eligible(value):
    return (8 <= len(value) <= 128 and len(value.encode("utf-8")) <= 512
            and "\x00" not in value and re.search(r"[a-zA-Z]", value)
            and re.search(r"[0-9]", value))


def build(ncsc, pwdb):
    rows = {}
    size = 0

    def add(value):
        nonlocal size
        if not eligible(value):
            return True
        key = value.lower()
        if key in rows:
            return True
        entry_size = len(value.encode("utf-8")) + 1
        if size + entry_size > MAX_BYTES:
            return False
        rows[key] = value
        size += entry_size
        return True

    # Preserve all still-eligible entries from the old denylist. Entries that
    # do not satisfy v2's local checks need not consume credential budget.
    for line in ncsc:
        if not add(line):
            raise SystemExit("NCSC entries exceed size budget")
    for line in pwdb:
        if len(line) >= 15 and not add(line):
            raise SystemExit("Existing long-password entries exceed size budget")
    old_count = len(rows)
    # Then add the highest ranked eligible shorter passwords until the cap.
    for line in pwdb:
        if not add(line):
            break
    result = ("\n".join(rows.values()) + "\n").encode("utf-8")
    assert len(result) <= MAX_BYTES and len(rows) >= 100
    return result, old_count, len(rows)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("ncsc", type=Path)
    parser.add_argument("pwdb", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    data, old_count, new_count = build(
        read_verified(args.ncsc, SOURCES[0][1]),
        read_verified(args.pwdb, SOURCES[1][1]),
    )
    # Do not overwrite a deployed source file by mistake.
    with args.output.open("xb") as file:
        file.write(data)
    print(json.dumps({"source_commit": REVISION,
                      "sources": [{"name": n, "sha256": h} for n, h in SOURCES],
                      "old_policy_eligible_entries_retained": old_count,
                      "v2_entries": new_count, "bytes": len(data),
                      "sha256": hashlib.sha256(data).hexdigest()}, indent=2))


if __name__ == "__main__":
    main()
