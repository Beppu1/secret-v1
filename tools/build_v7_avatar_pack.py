#!/usr/bin/env python3
"""
Build the `avatars` sprite atlas pages from the original Release 7 people casts
(hh_people_1.cct + hh_people_2.cct, release7_20050726), covering EVERY figure part model
those casts ship instead of the earlier starter subset.

Decoding follows Director's own rules (checked against the shockwave-imager / DirPlayer
decoder that produced the previous atlas, tools/port_v7_assets.mjs Atlas 5):
  - bitmap info from the CASt specific data: rect, regpoint, depth, palette id
  - palette id -3 = Director grayscale (index i -> 255 - i), -1 = System Mac,
    >= 0 = the cast's own palette member (hh_people_1: "skin")
  - BITD is PackBits RLE; 32-bit rows are channel-planar (A, R, G, B) when compressed

Drawing matches the previous atlas so the renderers keep working unchanged:
  - members `h_<act>_<part>_<model>_<dir>_<frame>`; hh_people_2 wins over hh_people_1
  - ink 41 with a white bgColor (grayscale base, tinted at runtime with ImageColor3 = multiply),
    eyes ink 36 (every white pixel keyed out), shadow ink 8 at blend 20; inks 8/36/41 also key
    out the background (palette index 0, or white for 32-bit) connected to the edges
  - directions 4..6 are the client's mirrored copies of 2..0 (Human Class EX pFlipList); `lay`
    and the shadow are mirrored by AvatarView itself, so only their native members are kept
  - anchor (ax, ay) is relative to the avatar's foot point: regX + 32, regY - 10

Usage: build_v7_avatar_pack.py <hh_people_1.cct> <hh_people_2.cct>
Writes src/shared/Assets/RealV7Pack_Avatars*.luau and src/shared/Assets/AvatarAtlasMeta.luau.

       build_v7_avatar_pack.py --small <hh_people_small_1.cct> <hh_people_small_2.cct>
Builds the `avatars_small` atlas (members `sh_*`) that Human Class EX uses when the room's
factorx is 32 (`human.size.32`). Small mode also resolves the cast's `memberalias.index`, and its
anchors are exact to the client for the root point (screenLoc + (factorx/2 - 1, -8)):
  - Bodypart Class EX draws a part at canvas (-regX, H - regY - 10) + pLocFix(-1, 2), and the canvas
    regpoint is (0, H + offset). `human.canvas.sh` is not in any acquired source; its offset is taken
    as -10 (same as `h`), the only value that puts the small shoes on the bottom row of the small
    shadow exactly as -10 does for the large figure.
  - a flipped canvas mirrors around its regpoint (W, ...); W = factorx because the shadow is moved
    by pXFactor when flipped (Human Class EX), so mirrored anchors use W = 32.
Writes src/shared/Assets/RealV7Pack_AvatarsSmall*.luau and src/shared/Assets/AvatarSmallAtlasMeta.luau.
"""
import base64
import os
import re
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import extract_cct as X  # noqa: E402

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ASSETS = os.path.join(REPO, "src", "shared", "Assets")

MEMBER_RE = re.compile(r"^h_([a-z]{3})_([a-z]{2})_(\d{3})_(\d)_(\d+)$")
# Actions AvatarView draws (AvatarView.resolveAvatarSpriteKey) plus `srp`, which the casts ship.
ACTIONS = {"std", "wlk", "sit", "lay", "wav", "spk", "eyb", "sml", "sad", "agr", "srp", "crr", "drk"}
PAGE = 1024
PAD = 1

RAMP = [0xEE, 0xDD, 0xBB, 0xAA, 0x88, 0x77, 0x55, 0x44, 0x22, 0x11]


def system_mac():
    pal = []
    for i in range(215):
        pal.append(((5 - i // 36) * 51, (5 - (i % 36) // 6) * 51, (5 - i % 6) * 51))
    pal += [(v, 0, 0) for v in RAMP] + [(0, v, 0) for v in RAMP] + [(0, 0, v) for v in RAMP] + [(v, v, v) for v in RAMP]
    pal.append((0, 0, 0))
    return pal


GRAYSCALE = [(255 - i,) * 3 for i in range(256)]
SYSTEM_MAC = system_mac()


def load_cast(path, member_re=None):
    member_re = member_re or MEMBER_RE
    data = open(path, "rb").read()
    chunks, _, _ = X.parse_xfir(data)
    mmap = X.parse_mmap(data, chunks)
    keys = X.parse_key_star(data, chunks)
    res = {}
    for ci, mid, tag in keys:
        if ci in mmap and tag in ("BITD", "CLUT"):
            res.setdefault(mid, {})[tag] = mmap[ci]
    offset_to_idx = {e["data_offset"]: i for i, e in mmap.items()}
    bitmaps, palettes = {}, []
    for c in chunks:
        if c["tag"] != "CASt":
            continue
        m = data[c["offset"]:c["offset"] + c["size"]]
        mtype, spec_len, common_len = struct.unpack(">III", m[:12])
        cid = offset_to_idx.get(c["offset"])
        info_bytes = m[12 + spec_len:12 + spec_len + common_len]
        name = ""
        spec = m[12:12 + spec_len]
        for pos in range(max(8, len(spec) - 80), len(spec) - 1):
            n = spec[pos]
            if 1 <= n <= 60 and pos + 1 + n <= len(spec) and all(32 <= b < 127 for b in spec[pos + 1:pos + 1 + n]):
                name = spec[pos + 1:pos + 1 + n].decode("ascii")
                break
        if mtype == 4 and "CLUT" in res.get(cid, {}):
            e = res[cid]["CLUT"]
            palettes.append(X.parse_clut(data, e["data_offset"], e["size"]))
        elif mtype == 1 and member_re.match(name) and "BITD" in res.get(cid, {}):
            bitmaps[name] = (info_bytes, res[cid]["BITD"])
    return data, bitmaps, palettes


def bitmap_info(b):
    raw_pitch, top, left, bottom, right = struct.unpack(">Hhhhh", b[:10])
    reg_y, reg_x = struct.unpack(">hh", b[18:22])
    use_alpha = bool(b[22] & 0x10)
    if raw_pitch & 0x8000:
        depth = b[23]
        palette_id = struct.unpack(">h", b[26:28])[0] - 1
    else:
        depth, palette_id = 1, 0
    return {
        "w": right - left, "h": bottom - top, "pitch": raw_pitch & 0x3FFF,
        "regX": reg_x - left, "regY": reg_y - top, "depth": depth, "pal": palette_id, "alpha": use_alpha,
    }


def decode(data, info_bytes, bitd, palettes):
    """Returns (w, h, regX, regY, argb list of (r,g,b,a), index plane or None)."""
    info = bitmap_info(info_bytes)
    w, h, depth = info["w"], info["h"], info["depth"]
    if w <= 1 and h <= 1:
        return None  # 1x1 placeholders mean "nothing in this frame"
    pitch = info["pitch"] or ((w * depth + 7) // 8 + (((w * depth + 7) // 8) & 1))
    raw = data[bitd["data_offset"]:bitd["data_offset"] + bitd["size"]]
    expected = pitch * h
    compressed = len(raw) < expected
    px = X.decompress_packbits(raw) if compressed else raw
    px = bytes(px[:expected]).ljust(expected, b"\0")
    pixels, indices = [], None
    if depth == 8:
        pal_id = info["pal"]
        if pal_id == -3:
            pal = GRAYSCALE
        elif pal_id >= 0 and palettes:
            pal = palettes[0] + [(0, 0, 0)] * (256 - len(palettes[0]))
        else:
            pal = SYSTEM_MAC
        indices = []
        for y in range(h):
            row = px[y * pitch:y * pitch + w]
            for i in row:
                indices.append(i)
                pixels.append(pal[i] + (255,))
    elif depth == 32:
        for y in range(h):
            o = y * pitch
            for x in range(w):
                if compressed:
                    a, r, g, b = px[o + x], px[o + w + x], px[o + 2 * w + x], px[o + 3 * w + x]
                else:
                    a, r, g, b = px[o + 4 * x:o + 4 * x + 4]
                pixels.append((r, g, b, a if info["alpha"] else 255))
    else:
        raise ValueError(f"unsupported depth {depth}")
    return w, h, info["regX"], info["regY"], pixels, indices


def edge_matte(w, h, pixels, indices):
    def is_bg(i):
        return indices[i] == 0 if indices is not None else pixels[i][:3] == (255, 255, 255)

    out = bytearray(w * h)
    stack = []
    for x in range(w):
        stack += [(x, 0), (x, h - 1)]
    for y in range(h):
        stack += [(0, y), (w - 1, y)]
    while stack:
        x, y = stack.pop()
        if not (0 <= x < w and 0 <= y < h):
            continue
        i = y * w + x
        if out[i] or not is_bg(i):
            continue
        out[i] = 1
        stack += [(x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)]
    return out


def render(decoded, part, flip, half=32, exact_flip=False):
    """Draw one member the way the client does; returns trimmed (w, h, rgba bytes, ax, ay) or None."""
    w, h, reg_x, reg_y, pixels, indices = decoded
    ink = 36 if part == "ey" else (8 if part == "sd" else 41)
    blend = 0.2 if part == "sd" else 1.0
    matte = edge_matte(w, h, pixels, indices)
    out = [None] * (w * h)
    for i, (r, g, b, a) in enumerate(pixels):
        if matte[i] or a == 0:
            continue
        if ink == 36 and (r, g, b) == (255, 255, 255):
            continue
        out[i] = (r, g, b, round(a * blend))
    xs = [i % w for i, p in enumerate(out) if p is not None]
    ys = [i // w for i, p in enumerate(out) if p is not None]
    if not xs:
        return None
    x0, x1, y0, y1 = min(xs), max(xs), min(ys), max(ys)
    tw, th = x1 - x0 + 1, y1 - y0 + 1
    rgba = bytearray(tw * th * 4)
    for ty in range(th):
        for tx in range(tw):
            sx = x0 + tx
            p = out[(y0 + ty) * w + sx]
            if p is None:
                continue
            dx = (tw - 1 - tx) if flip else tx
            rgba[(ty * tw + dx) * 4:(ty * tw + dx) * 4 + 4] = bytes(p)
    if flip and exact_flip:
        ax = x1 - reg_x - half - 1
    elif flip:
        # Mirrored sprite: turned around its regpoint and moved one 64 px tile right (Human Class EX).
        ax = (w - reg_x - 32) - (w - 1 - x1)
    else:
        ax = (reg_x + half) - x0
    ay = (reg_y - 10) - y0
    return tw, th, bytes(rgba), ax, ay


class Shelf:
    def __init__(self):
        self.rgba = bytearray(PAGE * PAGE * 4)
        self.free = [(PAD, PAD, PAGE - 2 * PAD, PAGE - 2 * PAD)]
        self.rects = {}
        self.max_y = PAD

    def add(self, key, w, h, rgba, ax, ay):
        pw, ph = w + PAD, h + PAD
        best, best_short, best_y = -1, 1 << 30, 1 << 30
        for i, (fx, fy, fw, fh) in enumerate(self.free):
            if pw <= fw and ph <= fh:
                short = min(fw - pw, fh - ph)
                if fy < best_y - 40 or (abs(fy - best_y) <= 40 and short < best_short):
                    best, best_short, best_y = i, short, fy
        if best < 0:
            return False
        ox, oy = self.free[best][:2]
        for y in range(h):
            d = ((oy + y) * PAGE + ox) * 4
            self.rgba[d:d + w * 4] = rgba[y * w * 4:(y + 1) * w * 4]
        nxt = []
        for fx, fy, fw, fh in self.free:
            if ox >= fx + fw or ox + pw <= fx or oy >= fy + fh or oy + ph <= fy:
                nxt.append((fx, fy, fw, fh))
                continue
            if ox > fx:
                nxt.append((fx, fy, ox - fx, fh))
            if ox + pw < fx + fw:
                nxt.append((ox + pw, fy, fx + fw - ox - pw, fh))
            if oy > fy:
                nxt.append((fx, fy, fw, oy - fy))
            if oy + ph < fy + fh:
                nxt.append((fx, oy + ph, fw, fy + fh - oy - ph))
        self.free = [a for i, a in enumerate(nxt) if not any(
            i != j and a[0] >= b[0] and a[1] >= b[1] and a[0] + a[2] <= b[0] + b[2] and a[1] + a[3] <= b[1] + b[3]
            for j, b in enumerate(nxt))]
        self.max_y = max(self.max_y, oy + h + PAD)
        self.rects[key] = (ox, oy, w, h, ax, ay)
        return True


def encode_rle(w, h, rgba):
    pal_index, pal = {(0, 0, 0, 0): 0}, [(0, 0, 0, 0)]
    idx = []
    for i in range(w * h):
        p = tuple(rgba[i * 4:i * 4 + 4])
        if p[3] == 0:
            idx.append(0)
            continue
        if p not in pal_index:
            pal_index[p] = len(pal)
            pal.append(p)
        idx.append(pal_index[p])
    two = len(pal) > 255
    out = bytearray(struct.pack("<HHHB", w, h, len(pal), 2 if two else 1))
    for p in pal:
        out += bytes(p)
    i = 0
    while i < len(idx):
        v, run = idx[i], 1
        while i + run < len(idx) and idx[i + run] == v and run < 255:
            run += 1
        out.append(run)
        out += struct.pack("<H", v) if two else bytes([v])
        i += run
    return out, len(pal)


def load_aliases(path):
    """`memberalias.index` field text: one `alias=member` per line (resolved by getmemnum)."""
    data = open(path, "rb").read()
    chunks, _, _ = X.parse_xfir(data)
    mmap = X.parse_mmap(data, chunks)
    keys = X.parse_key_star(data, chunks)
    offset_to_idx = {e["data_offset"]: i for i, e in mmap.items()}
    out = {}
    for c in chunks:
        if c["tag"] != "CASt":
            continue
        m = data[c["offset"]:c["offset"] + c["size"]]
        if struct.unpack(">I", m[:4])[0] != 3:
            continue
        cid = offset_to_idx.get(c["offset"])
        for ci, mid, tag in keys:
            if mid == cid and tag == "STXT" and ci in mmap:
                e = mmap[ci]
                raw = data[e["data_offset"]:e["data_offset"] + e["size"]]
                head, length = struct.unpack(">II", raw[:8])
                for line in raw[head:head + length].decode("latin-1").replace("\n", "\r").split("\r"):
                    if "=" in line:
                        a, b = line.split("=", 1)
                        out[a.strip()] = b.strip()
    return out


def main():
    small = len(sys.argv) == 4 and sys.argv[1] == "--small"
    if not small and len(sys.argv) != 3:
        sys.exit(__doc__)
    paths = sys.argv[2:4] if small else sys.argv[1:3]
    member_re = re.compile(r"^sh_([a-z]{3})_([a-z]{2})_(\d{3})_(\d)_(\d+)$") if small else MEMBER_RE
    half = 16 if small else 32
    casts = [load_cast(p, member_re) for p in paths]
    members = {}  # hh_people_2 overrides hh_people_1 (castlib search order)
    for data, bitmaps, palettes in casts:
        for name, (info, bitd) in bitmaps.items():
            members[name] = (data, info, bitd, palettes)
    if small:
        aliases = {}
        for p in paths:
            aliases.update(load_aliases(p))
        for alias, target in aliases.items():
            if member_re.match(alias) and alias not in members and target in members:
                members[alias] = members[target]

    wanted = {}
    for name in members:
        act, part, model, d, f = member_re.match(name).groups()
        if act not in ACTIONS:
            continue
        d = int(d)
        if 4 <= d <= 6:
            # The client draws dirs 4..6 into a buffer that it then mirrors as a whole. The
            # renderers here draw each part on its own, so these keys hold the mirrored dir 2..0
            # member (same rule as the previous atlas), never the cast's native 4..6 members.
            continue
        wanted[f"{act}_{part}_{model}_{d}_{f}"] = (name, part, False)
        if d <= 2 and act != "lay" and part != "sd":
            wanted[f"{act}_{part}_{model}_{6 - d}_{f}"] = (name, part, True)

    decoded_cache, sprites, empty = {}, [], []
    for key, (name, part, flip) in sorted(wanted.items()):
        if name not in decoded_cache:
            data, info, bitd, palettes = members[name]
            decoded_cache[name] = decode(data, info, bitd, palettes)
        dec = decoded_cache[name]
        r = render(dec, part, flip, half, exact_flip=small) if dec else None
        if r is None:
            empty.append(key)
            continue
        sprites.append((key,) + r)
    sprites.sort(key=lambda s: (-s[2], -s[1], s[0]))

    pages = []
    for key, w, h, rgba, ax, ay in sprites:
        if not any(p.add(key, w, h, rgba, ax, ay) for p in pages):
            pages.append(Shelf())
            if not pages[-1].add(key, w, h, rgba, ax, ay):
                sys.exit(f"sprite too large: {key}")

    base = "avatars_small" if small else "avatars"
    module_base = "RealV7Pack_AvatarsSmall" if small else "RealV7Pack_Avatars"
    source = ("Release 7 hh_people_small_1.cct + hh_people_small_2.cct" if small
              else "Release 7 hh_people_1.cct + hh_people_2.cct (release7_20050726)")
    names = [base if i == 0 else f"{base}_{i + 1}" for i in range(len(pages))]
    for i, page in enumerate(pages):
        height = min(PAGE, page.max_y)
        enc, ncol = encode_rle(PAGE, height, page.rgba[:PAGE * height * 4])
        b64 = base64.b64encode(bytes(enc)).decode()
        module = module_base if i == 0 else f"{module_base}{i + 1}"
        lines = [
            "--!strict",
            f"-- Auto-generated by tools/build_v7_avatar_pack.py: {names[i]} ({PAGE}x{height}, {ncol} colors, {len(enc)} raw RLE bytes)",
            f"-- Source: {source}",
            "",
            "local CHUNKS: { string } = {",
        ]
        lines += [f'\t"{b64[o:o + 12000]}",' for o in range(0, len(b64), 12000)]
        lines += ["}", "", "return table.freeze({", f'\tname = "{names[i]}",', f"\twidth = {PAGE},",
                  f"\theight = {height},", "\tdataB64 = table.concat(CHUNKS),", "})", ""]
        open(os.path.join(ASSETS, module + ".luau"), "w").write("\n".join(lines))
        print(f"{module}: {len(page.rects)} sprites, {PAGE}x{height}, {ncol} colors")

    meta = [
        "--!strict",
        "-- Auto-generated by tools/build_v7_avatar_pack.py from the Release 7 people casts.",
        "-- r(x, y, w, h, ax, ay): rect on the atlas page; (ax, ay) = foot point inside the sprite.",
        "",
        "type Rect = { x: number, y: number, w: number, h: number, ax: number, ay: number }",
        "",
        "local function r(x: number, y: number, w: number, h: number, ax: number, ay: number): Rect",
        "\treturn table.freeze({ x = x, y = y, w = w, h = h, ax = ax, ay = ay })",
        "end",
        "",
        "return table.freeze({",
    ]
    for i, page in enumerate(pages):
        meta.append(f"\t{names[i]} = table.freeze({{")
        for key in sorted(page.rects):
            meta.append(f"\t\t{key} = r({', '.join(str(v) for v in page.rects[key])}),")
        meta.append("\t}),")
    meta += ["})", ""]
    meta_name = "AvatarSmallAtlasMeta.luau" if small else "AvatarAtlasMeta.luau"
    open(os.path.join(ASSETS, meta_name), "w").write("\n".join(meta))
    print(f"total {len(sprites)} sprites on {len(pages)} page(s); {len(empty)} members drew nothing: {empty[:12]}")


if __name__ == "__main__":
    main()
