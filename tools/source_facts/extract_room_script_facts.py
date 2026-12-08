#!/usr/bin/env python3
"""Extract structured, line-cited facts from decompiled Lingo room-cast scripts.

Usage: python3 -I extract_room_script_facts.py <release_dir> <out_dir> <source_label>

Reads every file in <release_dir>/hh_room_* (and shared engine casts are skipped),
writes one <cast>.script_facts.json per cast. Facts are short tokens (member names,
sprite ids, numbers, packet names) with file, line and file SHA-256 -- not script bodies.
Nothing is inferred: a value appears only if the regex matched it in the source line.
"""
import hashlib, json, os, re, sys

PATTERNS = {
    "member_ref": re.compile(r'getmemnum\(\s*"([^"]*)"(\s*&)?'),
    "member_ref_member": re.compile(r'member\(\s*"([^"]*)"'),
    "member_name_prop": re.compile(r'#MemberName\]\s*=\s*"([^"]*)"'),
    "sprite_id": re.compile(r'getSprById\(\s*"([^"]*)"(\s*&)?'),
    "packet_send": re.compile(r'\.send\(\s*"([A-Z_0-9]+)"\s*(?:,\s*(.*))?\)\s*$'),
    "move_target": re.compile(r'\.send\(\s*"MOVE"\s*,\s*\[#short:\s*(-?\d+)\s*,\s*#short:\s*(-?\d+)\s*\]'),
    "int_list": re.compile(r'^\s*(\w+)\s*=\s*\[(\s*-?\d+(?:\s*,\s*-?\d+)*\s*)\]\s*$'),
    "threshold": re.compile(r'\bif\s+(p\w+)\s*(>=|>|<=|<|=)\s*(-?\d+)\s+then'),
    "create_object": re.compile(r'createObject\(\s*([^,]+?)\s*,\s*\[?"([^"]+)"'),
    "handler": re.compile(r'^on\s+(\w+)'),
    "register_event": re.compile(r'registerProcedure\(\s*(?:\w+\s*,\s*)?#(\w+)\s*,[^,]+,\s*#(\w+)\s*\)'),
    "move_expr": re.compile(r'\.send\(\s*"MOVE"\s*,\s*(?!\[#short:\s*-?\d+\s*,\s*#short:\s*-?\d+\s*\])(.+)\)\s*$'),
    "prop_assign_int": re.compile(r'tProps\[#(\w+)\]\s*=\s*(-?\d+)\s*$'),
    "repeat_ids": re.compile(r'repeat with \w+ in \[(\s*"[^"]*"(?:\s*,\s*"[^"]*")*\s*)\]'),
    "repeat_range": re.compile(r'repeat with (\w+) = (-?\d+) to (-?\d+)'),
}

def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        h.update(f.read())
    return h.hexdigest()

def facts_for_file(path, rel):
    out = []
    with open(path, "r", encoding="latin-1") as f:
        lines = f.read().split("\n")
    for i, line in enumerate(lines, 1):
        for kind, rx in PATTERNS.items():
            if kind == "move_expr" and PATTERNS["move_target"].search(line):
                continue  # numeric MOVE already recorded as move_target
            for m in rx.finditer(line):
                g = m.groups()
                if kind in ("member_ref", "sprite_id"):
                    val = {"name": g[0], "concatenated_suffix": bool(g[1])}
                elif kind == "packet_send":
                    val = {"packet": g[0], "args": (g[1] or "").strip()}
                elif kind == "move_target":
                    val = {"x": int(g[0]), "y": int(g[1])}
                elif kind == "int_list":
                    val = {"var": g[0], "values": [int(x) for x in g[1].split(",")]}
                elif kind == "threshold":
                    val = {"var": g[0], "op": g[1], "value": int(g[2])}
                elif kind == "create_object":
                    val = {"id": g[0].strip(), "class": g[1]}
                elif kind == "move_expr":
                    val = {"args_expr": g[0].strip()}
                elif kind == "register_event":
                    val = {"proc": g[0], "event": g[1]}
                elif kind == "prop_assign_int":
                    val = {"prop": g[0], "value": int(g[1])}
                elif kind == "repeat_ids":
                    val = {"ids": re.findall(r'"([^"]*)"', g[0])}
                elif kind == "repeat_range":
                    val = {"var": g[0], "from": int(g[1]), "to": int(g[2])}
                else:
                    val = {"value": g[0]}
                out.append({"kind": kind, "file": rel, "line": i, "match": m.group(0).strip(), **val})
    return out

def main():
    release_dir, out_dir, label = sys.argv[1], sys.argv[2], sys.argv[3]
    os.makedirs(out_dir, exist_ok=True)
    casts = sorted(d for d in os.listdir(release_dir) if d.startswith("hh_room_") and d != "hh_room_private")
    for cast in casts:
        cdir = os.path.join(release_dir, cast)
        files, facts = [], []
        for name in sorted(os.listdir(cdir)):
            p = os.path.join(cdir, name)
            rel = f"{cast}/{name}"
            size = os.path.getsize(p)
            files.append({"file": rel, "bytes": size, "sha256": sha256(p), "empty": size == 0})
            if size:
                facts.extend(facts_for_file(p, rel))
        doc = {"source": label, "cast": cast, "files": files, "facts": facts}
        with open(os.path.join(out_dir, f"{cast}.script_facts.json"), "w") as f:
            json.dump(doc, f, indent=1, sort_keys=False)
            f.write("\n")
        print(f"{cast}\tfiles={len(files)}\tempty={sum(x['empty'] for x in files)}\tfacts={len(facts)}")

if __name__ == "__main__":
    main()
