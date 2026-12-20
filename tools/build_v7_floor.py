"""Audit legacy sprite aliases and import missing private-room floor objects."""

import argparse
import base64
import csv
import io
import re
import zipfile
from collections import defaultdict
from pathlib import Path

from build_v7_supplement import ASSETS, decode
from pack_public_room_previews import encode_spritecodec_atlas
from PIL import Image, ImageDraw

# Local display names and pricing. The client cast does not contain the server shop.
EXTRA = {
    "bar_basic": ("Pura Minibar", "Pura", "dispenser", 5),
    "bartable_armas": ("Lodge Bar Table", "Lodge", "table", 5),
    "basket": ("Easter Basket", "Deco", "plant", 3),
    "bed_budget": ("Budget Double Bed", "Pura", "bed", 5),
    "bed_budgetb": ("Budget Double Bed B", "Pura", "bed", 5),
    "bed_budgetb_one": ("Budget Single Bed B", "Pura", "bed", 3),
    "bed_trad": ("Traditional Double Bed", "Pura", "bed", 6),
    "bed_trad_one": ("Traditional Single Bed", "Pura", "bed", 4),
    "birdie": ("Easter Chick", "Deco", "plant", 2),
    "bunny": ("Easter Bunny", "Deco", "plant", 3),
    "column_polyfon": ("Mode Column", "Mode", "divider", 3),
    "easterduck": ("Easter Duck", "Deco", "plant", 2),
    "heart": ("Valentine Heart", "Love", "plant", 3),
    "menorah": ("Menorah", "Deco", "lamp", 4),
    "plant_cruddy": ("Wilted Plant", "Plants", "plant", 1),
    "pudding": ("Christmas Pudding", "Deco", "plant", 3),
    "rare_stand": ("Display Stand", "Rares", "divider", 25),
    "rare_xmas_screen": ("Christmas Screen", "Rares", "divider", 25),
    "skullcandle": ("Skull Candle", "Deco", "lamp", 3),
    "smooth_table_polyfon": ("Smooth Mode Table", "Mode", "table", 5),
    "spyro": ("Spyro", "Deco", "plant", 3),
    "statue": ("Statue", "Deco", "plant", 5),
    "triplecandle": ("Triple Candle", "Deco", "lamp", 3),
    "turkey": ("Roast Turkey", "Deco", "plant", 3),
    "xmasduck": ("Christmas Duck", "Deco", "plant", 2),
}
for key, label, count in [
    ("deadduck", "Dead Duck", 3),
    ("ham", "Christmas Ham", 2),
    ("house", "Gingerbread House", 2),
    ("present_gen", "Wrapped Present", 7),
    ("prize", "Prize", 3),
    ("tree", "Christmas Tree", 5),
]:
    for i in range(count):
        suffix = (
            str(i + 1)
            if key in ("tree", "prize")
            else str(i or "")
            if key == "present_gen"
            else str(i + 1 if i else "")
        )
        if key + suffix == "tree2":
            continue  # icon and props only
        EXTRA[key + suffix] = (
            f"{label} {i + 1}",
            "Plants" if key == "tree" else "Deco",
            "plant",
            3,
        )
for color, label in [("r", "Red"), ("w", "White")]:
    for group, title in [("candle", "Candle"), ("candleset", "Candle Set")]:
        for variant in ["", "2"]:
            EXTRA[color + group + variant] = (
                (label + " " + title + " " + variant).strip(),
                "Deco",
                "lamp",
                2,
            )


def keyed(z, path):
    im = Image.open(io.BytesIO(z.read(path))).convert("RGBA")
    # Director matte ink removes only white connected to an outside edge.
    pad = Image.new("RGBA", (im.width + 2, im.height + 2), "white")
    pad.paste(im, (1, 1))
    ImageDraw.floodfill(pad, (0, 0), (0, 0, 0, 0))
    return pad.crop((1, 1, im.width + 1, im.height + 1))


def build(z):
    layers = defaultdict(lambda: defaultdict(list))
    icons = {}
    classes = set()
    for f in sorted(z.namelist()):
        if not f.startswith("exported-v7/dcrs/hh_furni_") or not f.endswith(".png"):
            continue
        key = f.split("_bitmap_")[-1][:-4]
        if "/hh_furni_small/" in f:
            icons[key] = f
            continue
        m = re.fullmatch(r"(.+?)_([a-z])_\d+_(\d+)_(\d+)_(\d+)_(\d+)", key)
        if not m:
            continue
        name, letter, w, h, d, state = m.groups()
        classes.add(name)
        if name not in EXTRA or state != "0":
            continue
        im = keyed(z, f)
        if im.size == (1, 1):
            continue
        x, y = [-int(v) for v in re.findall(rb"-?\d+", z.read(f[:-3] + "regpoint"))]
        layers[name][int(d)].append((letter, x, y, im, int(w), int(h)))
    with Path(__file__).with_name("v7_floor_classes.csv").open() as file:
        legacy = dict(csv.reader(file.read().splitlines()[1:]))
    catalog = ASSETS.parent / "Furniture" / "FurniCatalog.luau"
    ids = re.findall(r'defId = "(\w+)"', catalog.read_text())
    assert set(ids) == legacy.keys() and len(ids) == len(legacy), (
        "update v7_floor_classes.csv"
    )
    assert not legacy.keys() & EXTRA.keys(), "duplicate catalog id"
    assert not set(legacy.values()) & EXTRA.keys(), "duplicate cast class"
    mapped = set(legacy.values()) | EXTRA.keys()
    assert classes == mapped, classes ^ mapped
    images = {}
    rows = []
    for name, (title, category, shape, price) in sorted(EXTRA.items()):
        dirs = sorted(layers[name])
        assert dirs, name
        for d in dirs:
            parts = sorted(layers[name][d])
            _, _, _, _, w, h = parts[0]
            if name.endswith("_one"):
                w = 1  # Single beds share the double bed canvas.
            x0 = min(p[1] for p in parts)
            y0 = min(p[2] for p in parts)
            im = Image.new(
                "RGBA",
                (
                    max(x + b.width for _, x, y, b, *_ in parts) - x0,
                    max(y + b.height for _, x, y, b, *_ in parts) - y0,
                ),
            )
            for _, x, y, bit, *_ in parts:
                im.alpha_composite(bit, (x - x0, y - y0))
            images[f"{name}_{d}_0"] = (im, -x0, -y0)
        if name + "_small" in icons:
            icon = keyed(z, icons[name + "_small"])
        else:
            icon = im.copy()
            icon.thumbnail((32, 32), Image.Resampling.NEAREST)
        images[name + "_small"] = (icon, icon.width // 2, icon.height // 2)
        rows.append(
            f'    {{id="{name}", name="{title}", category="{category}", shape="{shape}", price={price}, width={w}, length={h}, dirs=table.freeze({{{", ".join(map(str, dirs))}}})}},'
        )
    header = "--!strict\n-- Generated by tools/build_v7_floor.py\n"
    (catalog.parent / "V7FloorObjects.luau").write_text(
        header + "return table.freeze({\n" + "\n".join(rows) + "\n})\n"
    )
    atlas = Image.new("RGBA", (1024, 1024))
    x = y = 1
    bottom = 0
    rects = []
    for key, (im, ax, ay) in sorted(images.items(), key=lambda e: -e[1][0].height):
        if x + im.width >= atlas.width:
            x, y = 1, bottom + 2
        bottom = max(bottom, y + im.height)
        assert bottom < atlas.height and im.getbbox(), key
        atlas.paste(im, (x, y))
        rects.append(
            f"        {key} = {{x={x}, y={y}, w={im.width}, h={im.height}, ax={ax}, ay={ay}}},"
        )
        x += im.width + 2
    atlas = atlas.crop((0, 0, atlas.width, bottom + 1))
    binary, _ = encode_spritecodec_atlas(atlas)
    assert decode(binary).tobytes() == atlas.tobytes()
    data = base64.b64encode(binary).decode()
    chunks = "\n".join(f'    "{data[i : i + 120]}",' for i in range(0, len(data), 120))
    (ASSETS / "V7FloorSprites.luau").write_text(
        header
        + "local chunks = {\n"
        + chunks
        + '\n}\nreturn table.freeze({\n    name = "floor_objects",\n'
        + f"    width = {atlas.width}, height = {atlas.height}, dataB64 = table.concat(chunks),\n    rects = table.freeze({{\n"
        + "\n".join(rects)
        + "\n    }),\n})\n"
    )
    print(
        len(classes),
        "floor classes,",
        len(legacy),
        "legacy sprites,",
        len(rows),
        "new objects,",
        len(images),
        "new sprites",
    )


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("export")
    with zipfile.ZipFile(parser.parse_args().export) as z:
        build(z)
