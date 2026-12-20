"""Build scene previews and additional figure frames from the supplied export and committed packs."""

import argparse
import base64
import hashlib
import io
import re
import struct
import zipfile
from pathlib import Path

from build_v7_avatar_pack import render
from pack_public_room_previews import encode_spritecodec_atlas
from PIL import Image

ASSETS = Path(__file__).resolve().parents[1] / "src/shared/Assets"
ROOMS = {
    "pub_sun_terrace": "pool_a",
    "pub_pool_b": "pool_b",
    "pub_theatredrome": "theater",
    "pub_park_a": "park_a",
    "pub_park_b": "park_b",
    "pub_terrace_md": "terrace",
    "pub_cinema": "cinema",
}


def decode(data):
    width, height, count, index = struct.unpack_from("<HHHB", data)
    runs = struct.iter_unpack("<BB" if index == 1 else "<BH", data[7 + 4 * count :])
    rgba = b"".join(data[7 + 4 * i : 11 + 4 * i] * n for n, i in runs)
    if len(rgba) != width * height * 4:
        raise ValueError("invalid sprite length")
    return Image.frombytes("RGBA", (width, height), rgba)


def preview(room):
    source = (ASSETS / f"PublicRoom_{room}.luau").read_text()
    images = {}
    for key, chunks in re.findall(
        r'\["([^"]+)"\] = \{ w = .*?table.concat\(\{(.*?)\}\)', source, re.DOTALL
    ):
        images[key] = decode(
            base64.b64decode("".join(re.findall(r'"([^"]+)"', chunks)))
        )
    elements = []
    for line in source.split("local elements = {")[1].split("\n}")[0].splitlines():
        if "visible = true" not in line or "cloud = " in line:
            continue
        match = re.search(
            r'img = "([^"]+)", x = (-?\d+), y = (-?\d+), .*?locZ = (-?\d+), order = (\d+)',
            line,
        )
        if not match:
            raise ValueError(line)
        key, x, y, z, order = match.groups()
        elements.append((int(z), int(order), key, int(x), int(y)))
    stage = Image.new("RGBA", (720, 540), "black")
    for _, _, key, x, y in sorted(elements):
        stage.alpha_composite(images[key], (x, y))
    if len(elements) < 2:
        raise ValueError(room)
    return stage.crop((0, 0, 720, 490)).resize((108, 73), Image.Resampling.LANCZOS)


def figures(archive):
    for path in sorted(archive.namelist()):
        match = re.fullmatch(
            r"exported-v7/dcrs/hh_people_[12]/bitmaps/\d+_bitmap_h_(lsp_\w+|(?:crr|drk)_ri_(?:001|003|006)_\d_0).png",
            path,
        )
        if not match:
            continue
        key = match[1]
        image = Image.open(io.BytesIO(archive.read(path))).convert("RGBA")
        rx, ry = map(int, re.findall(rb"-?\d+", archive.read(path[:-3] + "regpoint")))
        result = render(
            (
                *image.size,
                rx,
                ry,
                list(
                    image.get_flattened_data()
                    if hasattr(image, "get_flattened_data")
                    else image.getdata()
                ),
                None,
            ),
            key.split("_")[1],
            False,
        )
        if result is None:
            continue
        w, h, pixels, ax, ay = result
        frame = Image.frombytes("RGBA", (w, h), pixels)
        if key.startswith("lsp"):
            yield key, frame, ax, ay
        else:
            # Derived half-scale fallback only. Native small sprites take precedence at runtime.
            frame = frame.resize(((w + 1) // 2, (h + 1) // 2), Image.Resampling.NEAREST)
            direction = int(key.split("_")[-2])
            if direction in (4, 5, 6):
                continue
            yield "small_" + key, frame, round(ax / 2), round(ay / 2)
            if direction <= 2:
                opposite = key[:-3] + str(6 - direction) + "_0"
                yield (
                    "small_" + opposite,
                    frame.transpose(Image.Transpose.FLIP_LEFT_RIGHT),
                    frame.width - round(ax / 2) - 2,
                    round(ay / 2),
                )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("export", type=Path)
    args = parser.parse_args()
    if (
        hashlib.sha256(args.export.read_bytes()).hexdigest()
        != "07764cd350edb78515d61421f5444f4f4dcf6e66e0e332d4b0a8de8f7bf219b1"
    ):
        raise ValueError("Expected the audited exported-v7.zip")
    config = (ASSETS.parent / "Config/ExportRooms.luau").read_text()
    ROOMS.update(re.findall(r'roomId = "(\w+)", template = "(\w+)"', config))
    entries = [
        (key, preview(room).quantize(256).convert("RGBA"), 0, 0)
        for key, room in ROOMS.items()
    ]
    with zipfile.ZipFile(args.export) as archive:
        entries.extend(figures(archive))
    atlas = Image.new("RGBA", (768, 512))
    rects = {}
    x = y = bottom = 1
    for key, image, ax, ay in entries:
        w, h = image.size
        if x + w >= atlas.width:
            x, y = 1, bottom + 1
        if y + h > atlas.height or key in rects:
            raise ValueError(key)
        atlas.paste(image, (x, y))
        rects[key] = f"table.freeze({{x={x}, y={y}, w={w}, h={h}, ax={ax}, ay={ay}}})"
        x += w + 1
        bottom = max(bottom, y + h)
    atlas = atlas.crop((0, 0, atlas.width, bottom + 1))
    binary, _ = encode_spritecodec_atlas(atlas)
    assert decode(binary).tobytes() == atlas.tobytes()
    data = base64.b64encode(binary).decode()
    lines = [
        "--!strict",
        "-- Generated by tools/build_v7_supplement.py",
        "local chunks = {",
    ]
    lines.extend(f'    "{data[i : i + 120]}",' for i in range(0, len(data), 120))
    lines.extend(
        [
            "}",
            "return table.freeze({",
            '    name = "supplement",',
            f"    width = {atlas.width}, height = {atlas.height}, dataB64 = table.concat(chunks),",
            "    rects = table.freeze({",
        ]
    )
    lines.extend(f"        {key} = {value}," for key, value in rects.items())
    lines.extend(["    }),", "})", ""])
    (ASSETS / "V7Supplement.luau").write_text("\n".join(lines))
    print(len(rects), atlas.size)


if __name__ == "__main__":
    main()
