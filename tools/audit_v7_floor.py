"""Compare runtime furniture, direction, footprint and animation coverage with exported-v7."""

import argparse
import csv
import re
import subprocess
import zipfile
from pathlib import Path

from build_v7_floor import FRAME_LIMITS
from check_v7_transparency import ASSETS, atlas
from PIL import Image, ImageChops
from v7_cast import Cast, keyed

ROOT = ASSETS.parents[2]
TOOLS = ROOT / "tools"


def sprites():
    meta = (ASSETS / "RealV7AtlasMeta.luau").read_text()
    out = {}
    for name, file in [
        ("furni", "Furni"),
        ("furni_2", "Furni2"),
        ("furni_3", "Furni3"),
        ("furni_small", "FurniSmall"),
    ]:
        pack = atlas((ASSETS / f"RealV7Pack_{file}.luau").read_text())
        block = meta.split(name + " = freezeAtlas({", 1)[1].split("}),", 1)[0]
        for key, nums in re.findall(r'\["([^"]+)"\] = r\(([^)]+)\)', block):
            x, y, w, h, ax, ay = map(int, nums.split(","))
            out[key] = pack.crop((x, y, x + w, y + h)), ax, ay
    text = (ASSETS / "V7FloorSprites.luau").read_text()
    pack = atlas(text)
    for key, nums in re.findall(r"(\w+) = \{(x=.*?)\}", text):
        x, y, w, h, ax, ay = map(int, re.findall(r"-?\d+", nums))
        out[key] = pack.crop((x, y, x + w, y + h)), ax, ay
    return out


def equal(actual, ref, tint):
    if actual.size != ref.size:
        return False
    if tint:
        actual = ImageChops.multiply(
            actual, Image.new("RGBA", actual.size, (*map(int, tint.split(",")), 255))
        )
    return actual.tobytes() == ref.tobytes()


def audit(cast, report, luau):
    with (TOOLS / "v7_floor_classes.csv").open() as f:
        mapping = {row["sprite"]: row["class"] for row in csv.DictReader(f)}
    art = sprites()
    catalog = subprocess.check_output([luau, TOOLS / "dump_floor.luau"], text=True)
    rows = []
    failed = []
    for line in catalog.splitlines():
        id, base, category, w, h, dirs, states, interaction, tint = line.split("\t")
        name = mapping.get(base, base)
        allowed = list(map(int, dirs.split(",")))
        if cast.dimensions(name) != (int(w), int(h)):
            failed.append((id, "dimensions"))
        if [d for d in cast.directions(name) if d % 2 == 0] != allowed:
            failed.append((id, "directions"))
        icon = art[base + "_small"][0]
        f, _ = cast.resolve(name + "_small")
        iconstatus = (
            "no direct member"
            if not f
            else "match"
            if equal(icon, keyed(cast.z, f), tint)
            else "differs"
        )
        matches = total = 0
        different = []
        missing = []
        for d in allowed:
            frames = {s for l, angle, s in cast.members[name] if angle == d}
            expected = set(range(FRAME_LIMITS.get(base, 0) + 1))
            for frame in sorted(expected | frames):
                key = f"{base}_{d}_{frame}"
                if key not in art:
                    if frame in expected:
                        failed.append((id, key))
                    missing.append(f"{d}/{frame}")
                    continue
                actual, x, y = art[key]
                ref, ax, ay = cast.compose(name, d, frame)
                total += 1
                if (x, y) == (ax, ay) and equal(actual, ref, tint):
                    matches += 1
                else:
                    different.append(f"{d}/{frame}")
        rows.append(
            [
                id,
                name,
                category,
                f"{w}x{h}",
                dirs,
                tint or "baked",
                interaction,
                states,
                iconstatus,
                matches,
                total,
                " ".join(different),
                " ".join(missing),
            ]
        )
    with report.open("w", newline="") as f:
        writer = csv.writer(f, lineterminator="\n")
        writer.writerow(
            [
                "id",
                "class",
                "local category",
                "tiles",
                "directions",
                "local tint",
                "interaction",
                "local states",
                "icon vs untinted",
                "matches",
                "compared",
                "different direction/frame",
                "unmapped direction/frame",
            ]
        )
        writer.writerows(rows)
    print(
        len(rows),
        "entries,",
        sum(r[9] for r in rows),
        "of",
        sum(r[10] for r in rows),
        "untinted frame comparisons match,",
        sum(r[8] == "match" for r in rows),
        "direct icon matches,",
        sum(bool(r[12]) for r in rows),
        "entries with unmapped members",
    )
    if failed:
        raise ValueError(failed)


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("export")
    p.add_argument("--luau", default=ROOT / ".tools/bin/luau")
    p.add_argument("--report", type=Path, default=ROOT / "docs/v7-audit/floor.csv")
    args = p.parse_args()
    with zipfile.ZipFile(args.export) as z:
        audit(Cast(z), args.report, args.luau)
