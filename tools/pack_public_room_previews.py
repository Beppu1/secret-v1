#!/usr/bin/env python3
"""Pack the selected Drive room thumbnails as a small in-game reference atlas.

Requires Pillow. Source GIFs stay under the ignored source_archive/ directory;
this script only writes the generated Luau SpriteCodec pack in src/shared/Assets.
These are Navigator reference images, not room maps or authenticated room captures.
"""

from __future__ import annotations

import argparse
import base64
import csv
import hashlib
import io
import struct
import sys
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
SOURCE_DIR = ROOT / "source_archive" / "habborator_public_room_thumbnails"
OUTPUT = ROOT / "src" / "shared" / "Assets" / "PublicRoomPreviewPack.luau"
IMAGE_WIDTH = 108
IMAGE_HEIGHT = 73
PREVIEWS = (
    "room_welcome_th.gif",
    "room_ole_old_th.gif",
    "room_lido_1_th.gif",
    "room_club_th.gif",
    "room_theater_th.gif",
)


def read_manifest() -> dict[str, dict[str, str]]:
    path = SOURCE_DIR / "asset_manifest.tsv"
    if not path.is_file():
        raise FileNotFoundError(f"Missing checksum manifest: {path}")
    with path.open(encoding="utf-8", newline="") as stream:
        rows = csv.DictReader(stream, delimiter="\t")
        return {row["filename"]: row for row in rows}


def make_atlas() -> Image.Image:
    manifest = read_manifest()
    atlas = Image.new("RGBA", (IMAGE_WIDTH * len(PREVIEWS), IMAGE_HEIGHT), (0, 0, 0, 0))
    for index, filename in enumerate(PREVIEWS):
        path = SOURCE_DIR / filename
        if not path.is_file():
            raise FileNotFoundError(f"Missing source preview: {path}")
        source_bytes = path.read_bytes()
        record = manifest.get(filename)
        if record is None or record["verification"] != "PASS":
            raise ValueError(f"No passing Drive verification record for {filename}")
        digest = hashlib.md5(source_bytes).hexdigest()
        sha256 = hashlib.sha256(source_bytes).hexdigest()
        if digest != record["drive_md5"] or digest != record["local_md5"]:
            raise ValueError(f"Drive/local MD5 mismatch for {filename}")
        if sha256 != record["local_sha256"]:
            raise ValueError(f"Local SHA-256 mismatch for {filename}")
        if len(source_bytes) != int(record["drive_size_bytes"]) or len(source_bytes) != int(record["local_size_bytes"]):
            raise ValueError(f"Drive/local size mismatch for {filename}")
        with Image.open(io.BytesIO(source_bytes)) as source:
            if source.n_frames != 1:
                raise ValueError(f"Expected one frame for {filename}, got {source.n_frames}")
            image = source.convert("RGBA")
        if image.size != (IMAGE_WIDTH, IMAGE_HEIGHT):
            raise ValueError(f"Unexpected dimensions for {filename}: {image.size}")
        if record["width"] != str(IMAGE_WIDTH) or record["height"] != str(IMAGE_HEIGHT):
            raise ValueError(f"Manifest dimensions do not match selected preview {filename}")
        atlas.paste(image, (index * IMAGE_WIDTH, 0))
    return atlas


def encode_spritecodec_atlas(image: Image.Image) -> tuple[bytes, int]:
    palette: list[tuple[int, int, int, int]] = []
    palette_lookup: dict[tuple[int, int, int, int], int] = {}
    indices: list[int] = []

    for rgba in struct.iter_unpack("BBBB", image.tobytes()):
        color = tuple(rgba)
        index = palette_lookup.get(color)
        if index is None:
            index = len(palette)
            if index >= 65535:
                raise ValueError("SpriteCodec supports at most 65,535 palette colors")
            palette_lookup[color] = index
            palette.append(color)
        indices.append(index)

    index_width = 1 if len(palette) <= 256 else 2
    if index_width == 1:
        index_format = "<BB"
    else:
        index_format = "<BH"

    encoded = bytearray(struct.pack("<HHHB", image.width, image.height, len(palette), index_width))
    encoded.extend(bytes(channel for color in palette for channel in color))

    run_index = indices[0]
    run_length = 1
    for index in indices[1:]:
        if index == run_index and run_length < 255:
            run_length += 1
            continue
        encoded.extend(struct.pack(index_format, run_length, run_index))
        run_index = index
        run_length = 1
    encoded.extend(struct.pack(index_format, run_length, run_index))
    return bytes(encoded), len(palette)


def generate_luau() -> str:
    atlas = make_atlas()
    binary, palette_count = encode_spritecodec_atlas(atlas)
    data_b64 = base64.b64encode(binary).decode("ascii")
    chunks = [data_b64[i : i + 120] for i in range(0, len(data_b64), 120)]

    lines = [
        "--!strict",
        "-- Generated reference-only atlas from five size/MD5-verified Drive GIFs.",
        "-- See PUBLIC_ROOM_DRIVE_ASSET_INSPECTION.md; these are not room captures or geometry.",
        f"-- SpriteCodec atlas: {atlas.width}x{atlas.height}, {palette_count} RGBA colors.",
        "local chunks: { string } = {",
    ]
    lines.extend(f'\t"{chunk}",' for chunk in chunks)
    lines.extend(
        [
            "}",
            "",
            "return table.freeze({",
            '\tname = "public_room_previews",',
            f"\twidth = {atlas.width},",
            f"\theight = {atlas.height},",
            "\tdataB64 = table.concat(chunks),",
            "})",
            "",
        ]
    )
    return "\n".join(lines)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="fail if the checked-in pack is stale")
    args = parser.parse_args()
    generated = generate_luau()
    if args.check:
        existing = OUTPUT.read_text(encoding="utf-8") if OUTPUT.exists() else ""
        if existing != generated:
            print(f"Stale public-room preview pack: run {sys.executable} {Path(__file__).relative_to(ROOT)}", file=sys.stderr)
            return 1
        print("Public-room preview pack matches the selected source GIFs.")
        return 0

    OUTPUT.write_text(generated, encoding="utf-8")
    print(f"Wrote {OUTPUT.relative_to(ROOT)} ({OUTPUT.stat().st_size:,} bytes).")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
