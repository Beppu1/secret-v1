#!/usr/bin/env python3
"""
Build the v7 "Habbo details" figurecreator window art from the English reference capture.

The capture (docs/reference/figurecreator_en_reference.png) is the real client upscaled by
17/15 with nearest-neighbour (solved from duplicated rows/columns: 1.1335 on both axes,
phase x=0.55, y=0.95). Downsampling with that exact mapping recovers native pixels; at
native size the title grid, close button, field caps and content corners match ui_chrome
atlas sprites, and the part box matches `char_part_viewer` (43x41).

Below the capture (it is cut at native row 374) the window continues as the original layout
says: habbo_basic.window around reg_namepage.window (284x365 at client offset 10,29), so the
frame is 405 rows and its bottom pieces are hh_interface window.bottom.*. The Cancel / Done /
Next / Back buttons are button3.element (button.c.* pieces, "vb" 9, marginH 11, marginV 3)
sized by Common Button Class (#adjust: left edge of the last char + 9 + 2 * 11). Page 2 is
reg_info_update.window: the content.* well, alert_note (hh_interface) and reg_check
(hh_registrat). Labels use the project's Volter atlas with two corrections read off the capture
title (bold "e" bottom row 4 px wide, bold space 4 px).

Output: src/shared/Assets/FigureCreatorPack.luau (SpriteCodec RLE atlas); prints the rects for
RealV7AtlasMeta.figure_creator.
  fc_window      305x405  page 1 with empty slots (no avatar, thumbnails, colours, text, radio dot)
  fc_page2       305x405  page 2 background
  fc_btn_<key>_up/down    cancel / done / next / back buttons, 18 tall
  fc_checkbox_off/on, fc_pagenum_1 (empty field), fc_pagenum_2 ("2/2"), fc_radio_dot

Usage: python3 tools/build_figurecreator_pack.py [reference.png] [out.luau] [hh_interface.cct] [hh_registrat.cct]
"""
import base64
import os
import re
import struct
import sys

import numpy as np
from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_v7_avatar_pack as AV  # noqa: E402
import extract_cct as X  # noqa: E402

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

# Original casts (release7): hh_interface for window/button art, hh_registrat for page 2 art.
IFACE_CAST = sys.argv[3] if len(sys.argv) > 3 else "/tmp/casts/hh_interface.cct"
REG_CAST = sys.argv[4] if len(sys.argv) > 4 else "/tmp/casts/hh_registrat.cct"
IFACE_MEMBERS = [
    "window.bottom.left", "window.bottom.middle", "window.bottom.right",
    "button.c.left.active", "button.c.middle.active", "button.c.right.active",
    "button.c.left.pressed", "button.c.middle.pressed", "button.c.right.pressed",
    "button.checkbox.off", "button.checkbox.on", "alert_note",
    "content.top.left", "content.top.middle", "content.top.right",
    "content.middle.left", "content.middle.middle", "content.middle.right",
    "content.bottom.left", "content.bottom.middle", "content.bottom.right",
]
# habbo_basic.window merged with reg_namepage.window (rect 284x365): client area starts at (10, 29),
# so the frame is 29 + 365 + 11 = 405 rows. Rows 0..373 come from the capture (row 374 is its cut).
CLIENT_LEFT, CLIENT_TOP, CLIENT_H = 10, 29, 365
CAPTURE_ROWS = 374
FULL_H = 405
FRAME_RIGHT_X = 293  # window.middle.right / bottom.right column; its outline lands on x=303
FRAME, FRAME_DARK = (102, 149, 167), (52, 94, 110)
HIGHLIGHT = {0: (122, 169, 179), 1: (120, 175, 197)}  # the capture alternates the highlight by row
# button3.element (model 3): button.c pieces, font "vb" 9, black, #adjust, marginH 11, marginV 3.
BUTTON_H, BUTTON_MARGIN_H, BUTTON_MARGIN_V = 18, 11, 3
TEXT_CAPS_OFFSET = 3
# English labels for the keys cancel / done / next / back (external_texts).
BUTTON_LABELS = {"cancel": "Cancel", "done": "Done", "next": "Next", "back": "Back"}
# page_num field: 70x14, bgColor #6394A5, text #EEEEEE "vb", centred.
PAGE_NUM_W, PAGE_NUM_H, PAGE_NUM_BG = 70, 14, (0x63, 0x94, 0xA5)
# reg_info_update.window content pieces (member, locH, locV, width, height), page coordinates.
INFO_UPDATE_PIECES = [
    ("content.top.left", 0, 0, 6, 6), ("content.top.middle", 6, 0, 271, 6), ("content.top.right", 277, 0, 6, 6),
    ("content.middle.left", 0, 6, 6, 330), ("content.middle.middle", 6, 6, 271, 331),
    ("content.middle.right", 277, 6, 7, 330),
    ("content.bottom.left", 0, 334, 6, 7), ("content.bottom.middle", 6, 334, 271, 7),
    ("content.bottom.right", 277, 334, 7, 7),
]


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


def decode_8bit(data, info_bytes, bitd, pal_list):
    """8-bit member -> RGBA (AV.decode skips 1x1 members, which are real pieces here)."""
    info = AV.bitmap_info(info_bytes)
    w, h = info["w"], info["h"]
    assert info["depth"] == 8, info
    pitch = info["pitch"] or (w + (w & 1))
    raw = data[bitd["data_offset"]:bitd["data_offset"] + bitd["size"]]
    px = X.decompress_packbits(raw) if len(raw) < pitch * h else raw
    px = bytes(px[:pitch * h]).ljust(pitch * h, b"\0")
    if info["pal"] == -3:
        pal = AV.GRAYSCALE
    elif info["pal"] >= 0 and pal_list:
        pal = pal_list[0] + [(0, 0, 0)] * (256 - len(pal_list[0]))
    else:
        pal = AV.SYSTEM_MAC
    img = np.zeros((h, w, 4), np.uint8)
    for y in range(h):
        for x in range(w):
            img[y, x] = pal[px[y * pitch + x]] + (255,)
    return img


def load_members(cast_path, names):
    """Decode the named bitmap members of a v7 cast with Director's palette rules."""
    data = open(cast_path, "rb").read()
    chunks, _, _ = X.parse_xfir(data)
    mmap = X.parse_mmap(data, chunks)
    keys = X.parse_key_star(data, chunks)
    res = {}
    for ci, mid, tag in keys:
        if ci in mmap and tag in ("BITD", "CLUT"):
            res.setdefault(mid, {})[tag] = mmap[ci]
    offset_to_idx = {e["data_offset"]: i for i, e in mmap.items()}
    palettes, found = {}, {}
    for c in chunks:
        if c["tag"] != "CASt":
            continue
        m = data[c["offset"]:c["offset"] + c["size"]]
        mtype, spec_len, common_len = struct.unpack(">III", m[:12])
        cid = offset_to_idx.get(c["offset"])
        spec = m[12:12 + spec_len]
        name = ""
        for pos in range(max(8, len(spec) - 80), len(spec) - 1):
            n = spec[pos]
            if 1 <= n <= 60 and pos + 1 + n <= len(spec) and all(32 <= b < 127 for b in spec[pos + 1:pos + 1 + n]):
                name = spec[pos + 1:pos + 1 + n].decode("ascii")
                break
        if mtype == 4 and "CLUT" in res.get(cid, {}):
            e = res[cid]["CLUT"]
            palettes[name] = X.parse_clut(data, e["data_offset"], e["size"])
        elif mtype == 1 and name in names and "BITD" in res.get(cid, {}):
            found[name] = (m[12 + spec_len:12 + spec_len + common_len], res[cid]["BITD"])
    # Interface members point at the cast's own "interface palette"; registration art at System Mac.
    pal_list = [palettes["interface palette"]] if "interface palette" in palettes else []
    out = {}
    for name in names:
        info, bitd = found[name]
        img = decode_8bit(data, info, bitd, pal_list)
        # Every element here is drawn with ink 36 (background transparent): white is keyed out.
        img[(img[:, :, :3] == 255).all(axis=2), 3] = 0
        out[name] = img
    return out


def load_volter():
    """The project's Volter atlas (src/shared/Assets/RealV7Pack_VolterFont.luau) and glyph table."""
    src = open(os.path.join(ROOT, "src/shared/Assets/RealV7Pack_VolterFont.luau")).read()
    body = src.split("CHUNKS: { string } = {")[1].split("\n}")[0]
    raw = base64.b64decode("".join(re.findall(r'"([A-Za-z0-9+/=]+)"', body)))
    w, h, pc, iw = struct.unpack("<HHHB", raw[:7])
    pos = 7
    pal = [tuple(raw[pos + i * 4:pos + i * 4 + 4]) for i in range(pc)]
    pos += pc * 4
    flat, step = [], 1 + iw
    while len(flat) < w * h and pos + step <= len(raw):
        run = raw[pos]
        idx = raw[pos + 1] if iw == 1 else struct.unpack("<H", raw[pos + 1:pos + 3])[0]
        pos += step
        flat += [pal[idx]] * run
    atlas = np.array(flat[:w * h], np.uint8).reshape(h, w, 4)
    meta = open(os.path.join(ROOT, "src/shared/Assets/VolterFontMeta.luau")).read()
    bold = {}
    for m in re.finditer(r'\[(".*?"|\'.*?\')\]\s*=\s*g\((\d+), (\d+), (\d+), (\d+), (\d+)\)',
                         meta.split("local Bold")[1].split("\n}")[0]):
        bold[m.group(1)[1:-1].replace('\\"', '"')] = tuple(int(v) for v in m.groups()[1:])
    glyphs = {}
    for ch, (gx, gy, gw, gh, adv) in bold.items():
        glyphs[ch] = (atlas[gy:gy + gh, gx:gx + gw, 3] > 0, adv)
    # The English capture's title ("Habbo details", Volter Bold) shows the real `vb` member draws
    # the bold "e" with a 4-pixel bottom row and a 4-pixel space; the project font has 5 for both.
    e_mask, e_adv = glyphs["e"]
    e_mask = e_mask.copy()
    e_mask[6, 5] = False
    glyphs["e"] = (e_mask, e_adv)
    glyphs[" "] = (glyphs[" "][0], 4)
    return glyphs


def draw_text(img, glyphs, text, x, y, color):
    for ch in text:
        mask, adv = glyphs.get(ch, glyphs["?"])
        h, w = mask.shape
        region = img[y:y + h, x:x + w]
        sub = mask[:region.shape[0], :region.shape[1]]
        region[sub] = color
        x += adv


def lingo_text_width(glyphs, text):
    # Common Button Class: charPosToLoc(char.count).locH + fontSize (left edge of the last char + 9).
    return sum(glyphs.get(ch, glyphs["?"])[1] for ch in text[:-1]) + 9


def put(dst, src, x, y):
    h, w = src.shape[:2]
    a = src[:, :, 3] > 0
    dst[y:y + h, x:x + w][a] = src[a]


def to_capture_colors(img, row0):
    """Map interface-palette frame colours onto the values the capture shows for the same pixels."""
    out = img.copy()
    for y in range(out.shape[0]):
        for x in range(out.shape[1]):
            c = tuple(int(v) for v in out[y, x, :3])
            if out[y, x, 3] == 0:
                continue
            if c == (103, 148, 167):
                out[y, x, :3] = FRAME
            elif c == (121, 174, 196):
                out[y, x, :3] = HIGHLIGHT[(row0 + y) % 2]
            elif c == (52, 94, 111):
                out[y, x, :3] = FRAME_DARK
    return out


def button_image(pieces, glyphs, label, state):
    left = pieces["button.c.left." + state]
    mid = pieces["button.c.middle." + state]
    right = pieces["button.c.right." + state]
    tw = lingo_text_width(glyphs, label)
    w = tw + 2 * BUTTON_MARGIN_H
    img = np.zeros((BUTTON_H, w, 4), np.uint8)
    img[:, :3] = left
    img[:, 3:w - 4] = np.repeat(mid, w - 7, axis=1)
    img[:, w - 4:] = right
    img = to_capture_colors(img, 0)
    # Text image rect + rect(1, marginV, 1, marginV), centred: + width/2 - textWidth/2.
    # The Finnish scan puts the caps on button rows 6..12: the text image's caps sit 3 rows down.
    draw_text(img, glyphs, label, 1 + w // 2 - tw // 2, BUTTON_MARGIN_V + TEXT_CAPS_OFFSET, (0, 0, 0, 255))
    return img


def build_window(nat):
    win = np.zeros((WIN_H, WIN_W, 4), np.uint8)
    win[:, :, :3] = nat[WIN_Y:WIN_Y + WIN_H, WIN_X:WIN_X + WIN_W]
    win[:, :, 3] = 255
    win[outside_mask(win)] = 0
    return win


def extend_bottom(win, pieces):
    """The capture stops at row 374 (a cut, not the frame). Grow the frame to the real height:
    habbo_basic client rect bottom = 29 + 365 (reg_namepage rect), bottom pieces start one row above."""
    full = np.zeros((FULL_H, WIN_W, 4), np.uint8)
    full[:CAPTURE_ROWS] = win[:CAPTURE_ROWS]
    bottom_y = CLIENT_TOP + CLIENT_H - 1
    for y in range(CAPTURE_ROWS, bottom_y):
        full[y] = win[CAPTURE_ROWS - 2 + (y - CAPTURE_ROWS) % 2]
    full[bottom_y:] = 0
    mid = pieces["window.bottom.middle"]
    full[bottom_y:bottom_y + mid.shape[0], 12:FRAME_RIGHT_X] = to_capture_colors(
        np.repeat(mid, FRAME_RIGHT_X - 12, axis=1), bottom_y)
    put(full, to_capture_colors(pieces["window.bottom.left"], bottom_y), 1, bottom_y)
    put(full, to_capture_colors(pieces["window.bottom.right"], bottom_y), FRAME_RIGHT_X, bottom_y)
    # The capture draws the right outline two pixels wide (x 303-304) down the whole edge; keep that.
    for y in range(bottom_y, FULL_H):
        for x in range(WIN_W - 2, FRAME_RIGHT_X - 1, -1):
            if full[y, x, 3] and full[y, x, :3].sum() == 0 and full[y, x + 1, 3] == 0:
                full[y, x + 1] = (0, 0, 0, 255)
    return full


def build():
    ref = np.array(Image.open(SRC).convert("RGB"))
    nat = native(ref)
    win = build_window(nat)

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

    pieces = load_members(IFACE_CAST, IFACE_MEMBERS)
    reg = load_members(REG_CAST, ["reg_check"])
    glyphs = load_volter()
    page1 = extend_bottom(win, pieces)

    # Page 2 (reg_info_update.window): same frame, the plain content well, the note and the manager.
    page2 = page1.copy()
    for member, x, y, w, h in INFO_UPDATE_PIECES:
        src = pieces[member]
        if src.shape[:2] != (h, w):
            src = np.array(Image.fromarray(src).resize((w, h), Image.NEAREST))
        put(page2, to_capture_colors(src, CLIENT_TOP + y), CLIENT_LEFT + x, CLIENT_TOP + y)
    put(page2, pieces["alert_note"], CLIENT_LEFT + 21, CLIENT_TOP + 29)
    put(page2, reg["reg_check"], CLIENT_LEFT + 190, CLIENT_TOP + 130)

    sprites = {"fc_window": page1, "fc_page2": page2, "fc_radio_dot": dot}
    for key, label in BUTTON_LABELS.items():
        for state in ("active", "pressed"):
            sprites["fc_btn_%s_%s" % (key, "up" if state == "active" else "down")] = button_image(
                pieces, glyphs, label, state)
    sprites["fc_checkbox_off"] = pieces["button.checkbox.off"]
    sprites["fc_checkbox_on"] = pieces["button.checkbox.on"]
    for name, text in (("fc_pagenum_1", ""), ("fc_pagenum_2", "2/2")):
        img = np.zeros((PAGE_NUM_H, PAGE_NUM_W, 4), np.uint8)
        img[:, :] = PAGE_NUM_BG + (255,)
        if text:
            tw = sum(glyphs[ch][1] for ch in text)
            draw_text(img, glyphs, text, (PAGE_NUM_W - tw) // 2, TEXT_CAPS_OFFSET, (238, 238, 238, 255))
        sprites[name] = img
    return pack(sprites)


def pack(sprites):
    """Two columns: the two window pages side by side, small sprites in a third column."""
    rects = {}
    rects["fc_window"] = (0, 0)
    rects["fc_page2"] = (WIN_W + 1, 0)
    x0, y = 2 * WIN_W + 2, 0
    col_w = 0
    for key in sorted(k for k in sprites if k not in rects):
        h, w = sprites[key].shape[:2]
        rects[key] = (x0, y)
        y += h + 1
        col_w = max(col_w, w)
    atlas = np.zeros((FULL_H, x0 + col_w, 4), np.uint8)
    out = {}
    for key, (x, y) in rects.items():
        img = sprites[key]
        h, w = img.shape[:2]
        atlas[y:y + h, x:x + w] = img
        out[key] = (x, y, w, h)
    return atlas, out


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
    atlas, rects = build()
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
    for key in sorted(rects):
        x, y, rw, rh = rects[key]
        print('\t\t["%s"] = r(%d, %d, %d, %d, 0, 0),' % (key, x, y, rw, rh))


if __name__ == "__main__":
    main()
