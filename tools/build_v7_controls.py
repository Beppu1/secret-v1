"""Compile v7 window chrome and button states from the audited ZIP."""

import argparse
import base64
import hashlib
import io
import itertools
import re
import zipfile

from build_v7_supplement import ASSETS, decode, encode_spritecodec_atlas
from PIL import Image, ImageDraw, ImageOps

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("export", type=str)
args = parser.parse_args()
with open(args.export, "rb") as stream:
    if (
        hashlib.sha256(stream.read()).hexdigest()
        != "07764cd350edb78515d61421f5444f4f4dcf6e66e0e332d4b0a8de8f7bf219b1"
    ):
        raise ValueError("Expected the audited exported-v7.zip")
archive = zipfile.ZipFile(args.export)
files = {
    p.split("_bitmap_")[-1][:-4]: p for p in archive.namelist() if p.endswith(".png")
}


def sprite(name, matte=True):
    im = Image.open(io.BytesIO(archive.read(files[name]))).convert("RGBA")
    if matte:
        im.putdata(
            [
                (0, 0, 0, 0) if p[:3] == (255, 255, 255) else p
                for p in (
                    im.get_flattened_data()
                    if hasattr(im, "get_flattened_data")
                    else im.getdata()
                )
            ]
        )
    return im


def source(name):
    return archive.read(
        next(p for p in archive.namelist() if p.endswith("_text_" + name + ".txt"))
    ).decode("latin1")


images = {}
for model, letter in [(1, "a"), (2, "b"), (3, "c"), (5, "e"), (6, "d")]:
    lines = [
        l for l in source(f"button{model}.element").splitlines() if "#members" in l
    ]
    for line, state in zip(lines, ["up", "down"], strict=True):
        members = re.findall(r'#member:\s*"([^"]+)"', line)
        for side, key in zip("lmr", members, strict=True):
            tile = sprite(key)
            if side == "r" and members[0] == key:
                assert "fliph" in line.lower()
                tile = ImageOps.mirror(tile)
            images[f"{letter}_{state}_{side}"] = tile

for prefix, key in [
    ("small", "catalog.smallbutton"),
    ("page", "ctlg.button2"),
    ("trophy", "ctlg.button3"),
    ("arrow", "ctlg.button"),
]:
    for side in ["left", "right"]:
        for state in ["active", "pressed"]:
            images[f"{prefix}_{side}_{state}"] = sprite(f"{key}.{side}.{state}")

for suffix in ["pr", "gr", "src", "own", "fav"]:
    images["default_" + suffix] = sprite("nav_ico_def_" + suffix)
cap = sprite("nav_rw_lf")
for i in range(1, 5):
    assert (
        sprite(f"nav_rw_lf{i}").getchannel("A").tobytes()
        == cap.getchannel("A").tobytes()
    )
white = Image.new("RGBA", cap.size, "white")
white.putalpha(cap.getchannel("A"))
images["row_cap"] = white


def composite_piece(layer, d):
    x, y, w, h = [int(d[k]) for k in ("locH", "locV", "width", "height")]
    tile = sprite(d["member"], d["ink"] == "36").resize(
        (w, h), Image.Resampling.NEAREST
    )
    if d.get("flipH") == "1":
        tile = ImageOps.mirror(tile)
        x -= w
    if d.get("flipV") == "1":
        tile = ImageOps.flip(tile)
        y -= h
    blend = int(d.get("blend", 100))
    if blend < 100:
        tile.putalpha(tile.getchannel("A").point(lambda a: round(a * blend / 100)))
    layer.alpha_composite(tile, (x, y))


bands = []
for template, key, size in [
    ("habbo_doorbell", "bell_panel", (254, 89)),
    ("nav_gr_password", "password_panel", (343, 412)),
    ("habbo_trading", "trade_panel", (353, 190)),
    ("nav_gr_mod", "settings_panel", (343, 412)),
]:
    panel = Image.new("RGBA", size)
    for line in source(template + ".window").splitlines():
        d = dict(re.findall(r'#(\w+):\s*"?([^",\]]*)', line))
        if d.get("member", "").startswith(("content.", "nav_tb_", "field.")):
            composite_piece(panel, d)
    # Store each long run of identical rows once to fit the shared dynamic page.
    bands.append(f"        {key} = table.freeze({{")
    rebuilt = Image.new("RGBA", size)
    y = start = 0
    spans = []
    for _, rows in itertools.groupby(
        range(panel.height),
        lambda i, panel=panel: panel.crop((0, i, panel.width, i + 1)).tobytes(),
    ):
        length = len(list(rows))
        if length >= 6:
            if start < y:
                spans.append((start, y - start, y - start))
            spans.append((y, 1, length))
            start = y + length
        y += length
    if start < y:
        spans.append((start, y - start, y - start))
    for y, stored, height in spans:
        tile = panel.crop((0, y, panel.width, y + stored))
        name = next(
            (
                k
                for k, v in images.items()
                if v.size == tile.size and v.tobytes() == tile.tobytes()
            ),
            f"{key}_{y}",
        )
        images[name] = tile
        bands.append(
            f'            table.freeze({{sprite="{name}", y={y}, height={height}}}),'
        )
        rebuilt.paste(
            tile.resize((panel.width, height), Image.Resampling.NEAREST), (0, y)
        )
    assert rebuilt.tobytes() == panel.tobytes()
    bands.append("        }),")

for state in ("on", "off"):
    images["radio_" + state] = sprite("button.radio." + state)

for kind in ["pr", "gr0", "gr_own", "gr_src", "gr_fav"]:
    strip = Image.new("RGBA", (342, 413))
    card = Image.new("RGBA", strip.size)
    footer = Image.new("RGBA", strip.size)
    for line in source("nav_" + kind + ".window").splitlines():
        d = dict(re.findall(r'#(\w+):\s*"?([^",\]]*)', line))
        if not d.get("member", "").startswith(("nav_tb", "nav_sd")):
            continue
        group = d.get("id")
        if group == "nav_roomlistArea":
            layer = card
        elif group == "nav_infoArea":
            layer = footer
        elif group in (
            "nav_tb_publicRooms",
            "nav_tb_guestRooms",
            "nav_tab_srch",
            "nav_tab_own",
            "nav_tab_fav",
        ):
            layer = strip
        else:
            continue
        composite_piece(layer, d)
    assert strip.getpixel((30, 30))[3] == 255, kind
    height = {"pr": 57, "gr0": 81, "gr_own": 121, "gr_src": 121, "gr_fav": 81}[kind]
    images["tabs_" + kind] = strip.crop((0, 0, 342, height))
    if kind == "pr":
        images["nav_footer"] = footer.crop((0, 309, 342, 413))
        images["card_top"] = card.crop((0, 57, 342, 62))
        images["card_mid"] = card.crop((0, 62, 342, 63))
        images["card_bottom"] = card.crop((0, 312, 342, 317))

for state in ["active", "passive", "pressed"]:
    for part in ["up", "down", "lift"]:
        mirror = part == "down" and state != "active"
        member = "up" if mirror else part
        tile = sprite(f"button.scroll.{member}.{state}", False)
        images[f"scroll_{part}_{state}"] = ImageOps.flip(tile) if mirror else tile
for state in ["active", "pressed"]:
    images["scroll_track_" + state] = sprite("scrollbar.vertical." + state, False)

# Combine the static leather pieces at their recorded positions, retaining
# the shadow separately so its original 30 percent blend can be applied.
images["leather"] = Image.new("RGBA", (337, 240))
images["leather_shadow"] = Image.new("RGBA", (337, 240))
for line in source("purse.window").splitlines():
    d = dict(re.findall(r'#(\w+):\s*"?([^",\]]*)', line))
    if d.get("id") not in ("back", "drag", "purse_sd") or d.get("media") != "#bitmap":
        continue
    x, y, w, h = [int(d[k]) for k in ("locH", "locV", "width", "height")]
    tile = sprite(d["member"]).resize((w, h), Image.Resampling.NEAREST)
    if d.get("flipH") == "1":
        x -= w
        tile = ImageOps.mirror(tile)
    images["leather_shadow" if d["id"] == "purse_sd" else "leather"].alpha_composite(
        tile, (x, y)
    )
for key in ("left_back", "left_fwd", "left_cancel", "middle", "right"):
    images["kiosk_" + key] = sprite("buttonimage_green_" + key)
for key in ("top", "mid", "btm"):
    images["paper_" + key] = sprite("catalog_bg_content_" + key, key != "mid")
drawer = Image.new("RGBA", (142, 413))
for line in source("habbo_catalogue.window").splitlines():
    d = dict(re.findall(r'#(\w+):\s*"?([^",\]]*)', line))
    if not d.get("member", "").startswith(("window.", "grid.")):
        continue
    x, y, w, h = [int(d[k]) for k in ("locH", "locV", "width", "height")]
    tile = sprite(d["member"], d["ink"] == "36")
    if d["member"] == "grid.top.middle":
        for offset in range(0, w, tile.width):
            drawer.alpha_composite(tile, (x - 301 + offset, y - 14))
    else:
        drawer.alpha_composite(
            tile.resize((w, h), Image.Resampling.NEAREST), (x - 301, y - 14)
        )
images["drawer_top"] = drawer.crop((0, 0, 142, 23))
images["drawer_mid"] = drawer.crop((0, 23, 142, 24))
images["drawer_bottom"] = drawer.crop((0, 401, 142, 413))
# Ink 8 has a connected exterior matte. Preserve the enclosed white keyline.
nameplate = sprite("info_name_bg", False)
for corner in [(0, 0), (161, 0), (0, 18), (161, 18)]:
    ImageDraw.floodfill(nameplate, corner, (0, 0, 0, 0))
images["empty_slot"] = sprite("catalog_bg_icon_slot2")
images["info_name"] = nameplate
images["info_text"] = sprite("info_stand_txt_bg")
images["room_bar"] = sprite("alapalkki_bg", False)


def dropmenu(height):
    corner = sprite("dropdown.top.left")
    left = sprite("dropdown.middle.left", False)
    top = left.transpose(Image.Transpose.ROTATE_270)
    panel = sprite("dropdown.middle.middle", False).resize((72, height))
    for x in [0, 66]:
        for y in [0, height - 6]:
            tile = corner if x == 0 else ImageOps.mirror(corner)
            panel.paste(tile if y == 0 else ImageOps.flip(tile), (x, y))
        edge = left if x == 0 else ImageOps.mirror(left)
        panel.paste(edge.resize((6, height - 12), Image.Resampling.NEAREST), (x, 6))
    panel.paste(top.resize((60, 6), Image.Resampling.NEAREST), (6, 0))
    panel.paste(
        ImageOps.flip(top).resize((60, 6), Image.Resampling.NEAREST), (6, height - 6)
    )
    return panel


images["dropmenu"] = dropmenu(17)
images["dropmenu"].alpha_composite(sprite("dropdown.arrowImage"), (54, 1))
images["choices"] = dropmenu(53)
atlas = Image.new("RGBA", (768, 1024))
x = y = bottom = 1
rects = []
for key, image in sorted(images.items(), key=lambda entry: -entry[1].height):
    w, h = image.size
    if x + w >= atlas.width:
        x, y = 1, bottom + 1
    assert y + h < atlas.height
    atlas.paste(image, (x, y))
    rects.append(
        f"        {key} = table.freeze({{x={x}, y={y}, w={w}, h={h}, ax=0, ay=0}}),"
    )
    x += w + 1
    bottom = max(bottom, y + h)
atlas = atlas.crop((0, 0, atlas.width, bottom + 1))
binary, _ = encode_spritecodec_atlas(atlas)
assert decode(binary).tobytes() == atlas.tobytes()
data = base64.b64encode(binary).decode()
lines = ["--!strict", "-- Generated by tools/build_v7_controls.py", "local chunks = {"]
lines.extend(f'    "{data[i : i + 120]}",' for i in range(0, len(data), 120))
lines += [
    "}",
    "return table.freeze({",
    '    name = "controls",',
    f"    width = {atlas.width}, height = {atlas.height}, dataB64 = table.concat(chunks),",
    "    bands = table.freeze({",
    *bands,
    "    }),",
    "    rects = table.freeze({",
    *rects,
    "    }),",
    "})",
    "",
]
(ASSETS / "V7Controls.luau").write_text("\n".join(lines))
print(len(images), atlas.size)
