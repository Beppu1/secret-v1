#!/usr/bin/env python3
"""Second, independent pass: count raw substrings per cast with plain str.count
(no regex, no reuse of the extractor) and compare with the extracted fact counts.

Usage: python3 -I crosscheck_fact_counts.py <release_dir> <facts_dir>
A count difference means the extractor missed or over-matched a statement form.
"""
import json, os, sys

CHECKS = {  # kind -> raw substring that every such statement contains
    "sprite_id": "getSprById(\"",
    "register_event": "registerProcedure(",
    "create_object": "createObject(",
    "move_target": "send(\"MOVE\"",  # numeric + expression forms
    "member_ref": "getmemnum(\"",
}

release_dir, facts_dir = sys.argv[1], sys.argv[2]
diffs = 0
for name in sorted(os.listdir(facts_dir)):
    if not name.endswith(".script_facts.json"):
        continue
    doc = json.load(open(os.path.join(facts_dir, name)))
    text = "".join(open(os.path.join(release_dir, f["file"]), encoding="latin-1").read() for f in doc["files"])
    row = []
    for kind, needle in CHECKS.items():
        raw = text.count(needle)
        kinds = ("move_target", "move_expr") if kind == "move_target" else (kind,)
        got = sum(1 for f in doc["facts"] if f["kind"] in kinds)
        flag = "" if raw == got else " DIFF"
        diffs += raw != got
        row.append(f"{kind}={got}/{raw}{flag}")
    print(doc["cast"] + "\t" + "\t".join(row))
print(f"TOTAL count differences={diffs}")
