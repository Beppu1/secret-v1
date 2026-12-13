#!/usr/bin/env python3
"""
Build the v7 "Habbo details" figurecreator window art from the English reference capture.

The capture (docs/reference/figurecreator_en_reference.png) is the real client upscaled by
17/15 with nearest-neighbour (solved from duplicated rows/columns: 1.1335 on both axes,
phase x=0.55, y=0.95). Downsampling with that exact mapping recovers native pixels; at
native size the title grid, close button, field caps and content corners match ui_chrome
atlas sprites, and the part box matches `char_part_viewer` (43x41).

Output: src/shared/Assets/FigureCreatorPack.luau (SpriteCodec RLE atlas)
  fc_window   305x375  window with empty slots (no avatar, thumbnails, colours, text, radio dot)
  fc_radio_dot  6x6    the selected-radio dot (boy ring minus girl ring)

Usage: python3 tools/build_figurecreator_pack.py [reference.png] [out.luau]
"""
import base64
import os
import struct
import sys

import numpy as np
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "docs/reference/figurecreator_en_reference.png")
OUT = sys.argv[2] if len(sys.argv) > 2 else os.path.join(ROOT, "src/shared/Assets/FigureCreatorPack.luau")

SCALE = 17 / 15
PHASE_X, PHASE_Y = 0.55, 0.95
WIN_X, WIN_Y, WIN_W, WIN_H = 39, 6, 305, 375  # window rect in the native image

BG = (239, 239, 239)
STRIPE = (189, 189, 189)
WHITE = (255, 255, 255)
ROW_PITCH = 43
STRIPE_Y, STRIPE_H = 153, 26
THUMB_X, COLOR_X, SLOT_Y, SLOT = 41, 230, 149, 33
CONTENT = (11, 30, 293, 368)  # x0, y0, x1, y1 inner content well (window coords, exclusive)
AVATAR_CLEAR = (96, 140, 208, 368)
GIRL_RING, BOY_RING, RING = (172, 66), (226, 66), 12
ARROW_XS, ARROW_Y, ARROW_W, ARROW_H = (19, 76, 208, 265), 155, 20, 24


def native(ref):
    def pick(n, phase):
        first = {}
        for x in range(n):
            i = int(np.floor((x - phase) / SCALE))
            if i >= 0:
                first.setdefault(i, x)
        return [first[i] for i in sorted(first)]

    return ref[np.ix_(pick(ref.shape[0], PHASE_Y), pick(ref.shape[1], PHASE_X))]


def outside_mask(win):
    black = win[:, :, :3].sum(axis=2) < 60
    h, w = black.shape
    out = np.zeros((h, w), bool)
    stack = [(y, x) for x in range(w) for y in (0, h - 1)] + [(y, x) for y in range(h) for x in (0, w - 1)]
    while stack:
        y, x = stack.pop()
        if 0 <= y < h and 0 <= x < w and not out[y, x] and not black[y, x]:
            out[y, x] = True
            stack += [(y + 1, x), (y - 1, x), (y, x + 1), (y, x - 1)]
    return out


def stripe_rows():
    rows = set()
    for k in range(5):
        rows.update(range(STRIPE_Y + k * ROW_PITCH, STRIPE_Y + k * ROW_PITCH + STRIPE_H))
    return rows


def denoise_content(win):
    # The content well is flat #EFEFEF (ui_chrome content_tm matches it exactly) and the stripes
    # flat #BDBDBD; isolated lighter speckles there are capture noise. Arrow stipple is a
    # stipple is real texture, so the arrow buttons are skipped.
    x0, y0, x1, y1 = CONTENT
    src = win.copy()
    keep = np.zeros(win.shape[:2], bool)
    for k in range(5):
        for ax in ARROW_XS:
            keep[ARROW_Y + k * ROW_PITCH:ARROW_Y + k * ROW_PITCH + ARROW_H, ax:ax + ARROW_W] = True
    for base, noise in ((BG, [(247, 247, 247), (255, 255, 255)]), (STRIPE, [(207, 207, 207), (179, 179, 179)])):
        for y in range(y0, y1):
            for x in range(x0, x1):
                if keep[y, x] or tuple(src[y, x, :3]) not in noise:
                    continue
                nb = src[y - 1:y + 2, x - 1:x + 2, :3].reshape(-1, 3)
                if (nb == np.array(base)).all(axis=1).sum() >= 6:
                    win[y, x, :3] = base


def fill(win, x, y, w, h, color):
    win[y:y + h, x:x + w, :3] = color


def build():
    ref = np.array(Image.open(SRC).convert("RGB"))
    nat = native(ref)
    win = np.zeros((WIN_H, WIN_W, 4), np.uint8)
    win[:, :, :3] = nat[WIN_Y:WIN_Y + WIN_H, WIN_X:WIN_X + WIN_W]
    win[:, :, 3] = 255
    win[outside_mask(win)] = 0

    dot = np.zeros((6, 6, 4), np.uint8)
    bx, by = BOY_RING
    gx, gy = GIRL_RING
    boy = win[by:by + RING, bx:bx + RING, :3].astype(int)
    girl = win[gy:gy + RING, gx:gx + RING, :3].astype(int)
    ink = (boy.sum(axis=2) < 60) & (girl.sum(axis=2) >= 60)
    ink[:3, :] = ink[9:, :] = False
    ink[:, :3] = ink[:, 9:] = False
    dot[ink[3:9, 3:9]] = (0, 0, 0, 255)

    denoise_content(win)
    win[by:by + RING, bx:bx + RING] = win[gy:gy + RING, gx:gx + RING]

    stripes = stripe_rows()
    ax0, ay0, ax1, ay1 = AVATAR_CLEAR
    for y in range(ay0, ay1):
        win[y, ax0:ax1, :3] = STRIPE if y in stripes else BG
    for k in range(5):
        fill(win, THUMB_X, SLOT_Y + k * ROW_PITCH, SLOT, SLOT, WHITE)
        fill(win, COLOR_X, SLOT_Y + k * ROW_PITCH, SLOT, SLOT, BG)
    # Name ("Luapa", #ABABAB) and the selected mission text bar are per-user text.
    region = win[66:80, 30:160, :3]
    region[(np.abs(region.astype(int) - 171).max(axis=2) <= 10)] = BG
    fill(win, 33, 109, 242, 10, BG)

    atlas = np.zeros((WIN_H, WIN_W + 8, 4), np.uint8)
    atlas[:, :WIN_W] = win
    atlas[0:6, WIN_W + 1:WIN_W + 7] = dot
    return atlas


def encode(img):
    h, w = img.shape[:2]
    flat = [tuple(p) for p in img.reshape(-1, 4)]
    palette, index = [], {}
    for c in flat:
        if c not in index:
            index[c] = len(palette)
            palette.append(c)
    iw = 1 if len(palette) <= 256 else 2
    out = bytearray(struct.pack("<HHHB", w, h, len(palette), iw))
    for c in palette:
        out += struct.pack("BBBB", *c)
    i = 0
    while i < len(flat):
        run = 1
        while i + run < len(flat) and flat[i + run] == flat[i] and run < 255:
            run += 1
        out.append(run)
        out += struct.pack("<H", index[flat[i]]) if iw == 2 else bytes([index[flat[i]]])
        i += run
    return bytes(out)


def main():
    atlas = build()
    b64 = base64.b64encode(encode(atlas)).decode()
    chunks = "\n".join('\t"%s",' % b64[i:i + 120] for i in range(0, len(b64), 120))
    h, w = atlas.shape[:2]
    with open(OUT, "w") as f:
        f.write(
            "--!strict\n"
            "-- Generated by tools/build_figurecreator_pack.py from docs/reference/figurecreator_en_reference.png\n"
            "-- v7 \"Habbo details\" figurecreator window (native pixels, 17/15 capture scale removed).\n"
            "local CHUNKS: { string } = {\n%s\n}\n\n"
            "return table.freeze({\n\tname = \"figure_creator\",\n\twidth = %d,\n\theight = %d,\n"
            "\tdataB64 = table.concat(CHUNKS),\n})\n" % (chunks, w, h)
        )
    Image.fromarray(atlas).save(os.environ.get("FC_PREVIEW", "/tmp/fc_atlas.png"))
    print("wrote", OUT, "%dx%d" % (w, h))


if __name__ == "__main__":
    main()
