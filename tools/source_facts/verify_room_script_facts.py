#!/usr/bin/env python3
"""Verify every committed script fact against the source tree.

Usage: python3 -I verify_room_script_facts.py <release_dir> <facts_dir>

For each fact: the cited file's SHA-256 must equal the recorded one, and the recorded
`match` text must occur on the cited line. Prints one line per cast and a total, and
exits non-zero on any mismatch.
"""
import hashlib, json, os, sys

def main():
    release_dir, facts_dir = sys.argv[1], sys.argv[2]
    bad = total = 0
    for name in sorted(os.listdir(facts_dir)):
        if not name.endswith(".script_facts.json"):
            continue
        doc = json.load(open(os.path.join(facts_dir, name)))
        hashes, lines = {}, {}
        for f in doc["files"]:
            p = os.path.join(release_dir, f["file"])
            data = open(p, "rb").read()
            hashes[f["file"]] = hashlib.sha256(data).hexdigest()
            lines[f["file"]] = data.decode("latin-1").split("\n")
            if hashes[f["file"]] != f["sha256"] or len(data) != f["bytes"]:
                print(f"MISMATCH file {f['file']}")
                bad += 1
        ok = 0
        for fact in doc["facts"]:
            total += 1
            src = lines[fact["file"]]
            if fact["line"] <= len(src) and fact["match"] in src[fact["line"] - 1]:
                ok += 1
            else:
                bad += 1
                print(f"MISMATCH fact {fact['file']}:{fact['line']} {fact['kind']}")
        print(f"{doc['cast']}\tfiles={len(doc['files'])}\tfacts={len(doc['facts'])}\tfacts_matched={ok}")
    print(f"TOTAL facts={total} mismatches={bad}")
    sys.exit(1 if bad else 0)

if __name__ == "__main__":
    main()
