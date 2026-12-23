"""Audit legacy sprite aliases and import missing private-room floor objects."""

import argparse
import base64
import csv
import re
import zipfile
from pathlib import Path

from build_v7_supplement import ASSETS, decode
from pack_public_room_previews import encode_spritecodec_atlas
from PIL import Image
from v7_cast import Cast, keyed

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


# Server-supplied tints are absent. Keep the existing catalog swatches
# on the original grayscale ink-41 rug and table layers.
RESTORED = {
    "heartsofa",
    "bed_armas_one",
    "bed_armas_two",
    "bed_budget_one",
    "bed_polyfon",
    "bed_polyfon_girl",
    "bed_polyfon_girl_one",
    "bed_polyfon_one",
    "bed_silo_one",
    "bed_silo_two",
    "bench_lego",
    "carpet_armas",
    "carpet_legocourt",
    "carpet_polar",
    "carpet_soft",
    "carpet_standard",
    "hc_dsk",
    "hc_tbl",
    "rare_hammock",
    "table_plasto_round",
    "table_polyfon_small",
    "tile",
    "tile_red",
    "tile_yell",
    "tv_luxus",
    "wood_tv",
    "wooden_screen",
}
SWATCHES = {
    "classic_rug_red": (184, 38, 38),
    "rug_blue": (76, 132, 202),
    "rug_green": (80, 158, 87),
    "roller_blue": (62, 132, 238),
    "roller_red": (230, 62, 62),
    "roller_green": (71, 179, 76),
    "roller_purple": (152, 72, 213),
    "fan_red": (216, 54, 54),
    "fan_blue": (58, 141, 224),
    "dragon_lamp": (198, 40, 34),
    "dragon_lamp_jade": (43, 156, 71),
    "dragon_lamp_blue": (54, 130, 217),
}
FRAME_LIMITS = {
    "bar_basic": 1,
    "mode_minibar": 1,
    "lodge_minibar": 1,
    "purity_fridge": 1,
    "cola_machine": 1,
    "ice_cream_maker": 8,
    "holodice": 7,
    "hc_dice_master": 7,
    "rubber_duck": 1,
    "habbo_cake": 4,
    "trophy_football": 1,
    "mode_fireplace": 10,
    "lodge_fireplace": 9,
    "wood_tv": 20,
    "plasma_tv": 16,
    "red_tv": 7,
    "birdbath_grey": 3,
    "snow_globe": 4,
    "hc_tub": 3,
    "hockey_light": 4,
    "fan_blue": 3,
    "fan_red": 3,
    "dragon_lamp": 4,
    "dragon_lamp_blue": 4,
    "dragon_lamp_jade": 4,
    "amber_lamp": 6,
    "hc_oil_lamp": 4,
    "lodge_lantern": 4,
    "loo_seat": 1,
    "loo_seat_yellow": 1,
    "loo_seat_pink": 1,
    "bubble_bath": 1,
    "hc_study_desk": 1,
    "roller_blue": 2,
    "roller_red": 2,
    "roller_green": 2,
    "roller_purple": 2,
    "hc_imperial_tele": 1,
    "tele_loo": 1,
    "tele_phonebox": 1,
    "tele_wardrobe": 1,
    "rcandle": 4,
    "wcandle": 4,
    "skullcandle": 4,
    "rcandleset": 3,
    "wcandleset": 3,
    "triplecandle": 1,
    "menorah": 3,
    "tree4": 1,
    "tree5": 1,
    "birdie": 3,
}


# Category associations inferred from the corresponding holiday casts.
for key, (title, category, shape, price) in EXTRA.items():
    if key.startswith("present_gen"):
        category = "Gifts"
    elif key in {"birdie", "bunny", "easterduck", "basket"}:
        category = "Easter"
    elif key.startswith("deadduck") or key == "skullcandle":
        category = "Halloween"
    elif key.startswith(("tree", "ham", "house")) or key in {
        "xmasduck",
        "pudding",
        "turkey",
        "rare_xmas_screen",
    }:
        category = "Christmas"
    EXTRA[key] = (title, category, shape, price)


def category_art(z):
    assets = {}
    for f in z.namelist():
        if not f.startswith("exported-v7/dcrs/") or not f.endswith(".png"):
            continue
        if f.split("/")[2] not in ("hh_patch_uk", "hh_cat_gfx_all"):
            continue
        key = f.split("_bitmap_")[-1][:-4]
        assets[key] = f
    out = {}
    for kind, teaser in {
        "gifts": "presents_teaser1",
        "pura": "pura_teaser1",
        "xmas": "xmas_teaser",
        "halloween": "halloween_teaser",
        "easter": "easter_teaser1",
    }.items():
        for key, source in [
            (f"cat_hdr_{kind}", f"catalog_{kind}_headline1"),
            (f"cat_teaser_{kind}", f"catalog_{teaser}"),
        ]:
            im = keyed(z, assets[source])
            out[key] = (im, im.width // 2, im.height // 2)
    return out


def build(z):
    cast = Cast(z)
    icons = cast.files
    classes = set(cast.members)
    with Path(__file__).with_name("v7_floor_classes.csv").open() as file:
        legacy = dict(csv.reader(file.read().splitlines()[1:]))
    catalog = ASSETS.parent / "Furniture" / "FurniCatalog.luau"
    ids = re.findall(r'defId = "(\w+)"', catalog.read_text())
    assert set(ids) == legacy.keys() and len(ids) == len(legacy), (
        "update v7_floor_classes.csv"
    )
    assert not legacy.keys() & EXTRA.keys(), "duplicate catalog id"
    assert not set(legacy.values()) & EXTRA.keys(), "duplicate cast class"
    mapped = set(legacy.values()) | EXTRA.keys() | {"club_sofa"}  # alias of md_sofa
    assert classes == mapped, classes ^ mapped
    images = category_art(z)
    rows = []
    for name, (title, category, shape, price) in sorted(EXTRA.items()):
        dirs = cast.directions(name)
        w, h = cast.dimensions(name)
        for d in dirs:
            im, ax, ay = cast.compose(name, d)
            images[f"{name}_{d}_0"] = (im, ax, ay)
            for frame in range(1, FRAME_LIMITS.get(name, 0) + 1):
                images[f"{name}_{d}_{frame}"] = cast.compose(name, d, frame)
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
    # Unscaled floor art for legacy entries with incorrect dimensions,
    # missing orientations or scripted TV and fireplace frames.
    meta = (ASSETS / "RealV7AtlasMeta.luau").read_text()
    for id, name in legacy.items():
        # Color variants use the same neutral member in the catalog, Hand
        # and room. A baked pink pod would contaminate every tint.
        if id.startswith("plasto_"):
            icon = keyed(z, icons[name + "_small"])
            images[id + "_small"] = (icon, icon.width // 2, icon.height // 2)
        for d in cast.directions(name):
            key = f"{id}_{d}_0"
            if (
                not id.startswith("plasto_")
                and name not in RESTORED
                and id not in FRAME_LIMITS
                and f'["{key}"]' in meta
            ):
                continue
            for frame in range(FRAME_LIMITS.get(id, 0) + 1):
                images[f"{id}_{d}_{frame}"] = cast.compose(
                    name, d, frame, SWATCHES.get(id)
                )
    # CPU-only buffer. RealV7SpriteCache uploads individual rectangles.
    atlas = Image.new("RGBA", (1024, 8192))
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
