#!/usr/bin/env python3
"""Write a per-file SHA-256 inventory of a release directory and per-folder counts.

Usage: python3 -I inventory_release.py <release_dir> <out_tsv>
"""
import hashlib, os, sys
from collections import Counter

release_dir, out = sys.argv[1], sys.argv[2]
rows, counts, empty = [], Counter(), []
for root, _, files in os.walk(release_dir):
    for n in files:
        p = os.path.join(root, n)
        rel = os.path.relpath(p, release_dir)
        data = open(p, "rb").read()
        rows.append((rel, len(data), hashlib.sha256(data).hexdigest()))
        counts[rel.split(os.sep)[0]] += 1
        if not data:
            empty.append(rel)
rows.sort()
with open(out, "w") as f:
    f.write("path\tbytes\tsha256\n")
    for r in rows:
        f.write(f"{r[0]}\t{r[1]}\t{r[2]}\n")
print(f"folders={len(counts)} files={len(rows)} bytes={sum(r[1] for r in rows)} zero_byte={len(empty)}")
for e in sorted(empty):
    print(f"zero_byte\t{e}")
rc = {k: v for k, v in counts.items() if k.startswith('hh_room_')}
print(f"hh_room_* folders={len(rc)} files={sum(rc.values())}")
