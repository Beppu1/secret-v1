#!/usr/bin/env python3
"""Build the public-room sprite packs exactly as the v7 Shockwave client draws them.

Source of truth (all decompiled from the v7 client / room casts):
  * Visualizer Instance Class.buildVisual  - one sprite per template element:
        loc   = elem.locH/locV + rect[1]/rect[2]          (pLocX/pLocY start at the layout #rect origin)
        locZ  = integer(elem.locZ) + pLocZ, or pLocZ + i - 1 when the element has no #locZ
        width/height/blend/ink/flipH from the element, color black / bgColor white by default.
    The element's #palette is not read for .room files, so every bitmap uses its own CASt palette.
  * Room Interface Class.showRoom          - Room Geometry offsetx/offsety = roomdata as is, offsetz = pLocZ,
    so tiles live in the same stage frame as the sprites (no rect shift).
  * Room class scripts (pool_a/pool_b/md_a/park_a/cinema_a Class, AnimSprite Class, Water Ripple Effects
    Class) - the state after prepare(): curtains locZ - 2000, splash sprites hidden, the water member image
    filled with rgb(0, 153, 153) and drawn through its Mask ink at the template blend.

Director ink semantics used for the bake:
    0 Copy            whole rectangle opaque
    7 Not Ghost       only used on click-area pixels; drawn like Matte (as dirplayer-rs does) -> invisible here
    8 Matte           white pixels connected to the edge (4-way flood fill) are transparent
    9 Mask            the next cast member is the mask (black = opaque)
   32 Blend           copy at the sprite blend (only used on splash sprites that start hidden)
   36 Bg Transparent  every pixel equal to the bgColor (white) is transparent
Blend 0 sprites are invisible click areas and are not drawn.

Usage:  python3 tools/build_public_room_v7.py <dir with hh_room_*.cct> <out dir> [--png <dir>]
"""
import os
import re
import struct
import sys
import base64

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import extract_cct as E  # noqa: E402

STAGE_W, STAGE_H = 720, 540
CASTS = ["hh_paalu", "hh_room_pool", "hh_room_park", "hh_room_park_general", "hh_room_terrace", "hh_room_cinema", "hh_room_theater"]
TEMPO = 30  # Core Thread Class: puppetTempo(getIntVariable("system.tempo", 30))

# template name -> (pack name, casts searched by getmemnum, in order)
ROOMS = {
    "pool_a": ("pool_a", ["hh_room_pool"]),
    "pool_b": ("pool_b", ["hh_room_pool"]),
    "park_a": ("park_a", ["hh_room_park", "hh_room_park_general"]),
    "park_b": ("park_b", ["hh_room_park", "hh_room_park_general"]),
    # md_a Class.construct: initThread("paalu.index") -> hh_paalu (Wobble Squabble poles, ticket box, highscore)
    "md_a": ("terrace", ["hh_room_terrace", "hh_paalu"]),
    "cinema_a": ("cinema", ["hh_room_cinema"]),
    "theater": ("theater", ["hh_room_theater"]),
}

PUBLIC_ITEMS = {}
# queue_tile2 members are only cast as queue_tile2_<part>_0_1_1_<dir>_0 (with #dimensions [1, 1]); Ryan's reference
# shots of the Park and Lido B show the arrows in their walk direction, so the 1x1 dimension name is used.
DIMENSIONS = {"queue_tile2": (1, 1)}
RAMP = [0xEE, 0xDD, 0xBB, 0xAA, 0x88, 0x77, 0x55, 0x44, 0x22, 0x11]


def system_mac():
    pal = [((5 - i // 36) * 51, (5 - (i % 36) // 6) * 51, (5 - i % 6) * 51) for i in range(215)]
    pal += [(v, 0, 0) for v in RAMP] + [(0, v, 0) for v in RAMP] + [(0, 0, v) for v in RAMP] + [(v, v, v) for v in RAMP]
    pal.append((0, 0, 0))
    return pal


GRAYSCALE = [(255 - i,) * 3 for i in range(256)]
SYSTEM_MAC = system_mac()


def unpack_bits(b, need):
    out = bytearray()
    i = 0
    while i < len(b) and len(out) < need:
        c = b[i]
        i += 1
        if c < 128:
            out += b[i:i + c + 1]
            i += c + 1
        elif c > 128:
            if i < len(b):
                out += bytes([b[i]]) * (257 - c)
                i += 1
    return bytes(out)


class Cast:
    def __init__(self, path):
        self.name = os.path.splitext(os.path.basename(path))[0]
        d = self.data = open(path, "rb").read()
        self.chunks, _, _ = E.parse_xfir(d)
        mmap = E.parse_mmap(d, self.chunks)
        keys = E.parse_key_star(d, self.chunks)
        res = {}
        for ci, mid, tag in keys:
            if ci in mmap:
                res.setdefault(mid, {})[tag] = mmap[ci]
        order = []
        for c in self.chunks:
            if c["tag"] == "CAS*":
                b = d[c["offset"]:c["offset"] + c["size"]]
                order = [struct.unpack(">I", b[i:i + 4])[0] for i in range(0, len(b), 4)]
        self.members = {}
        for num, mi in enumerate(order, 1):
            if mi == 0 or mi not in mmap:
                continue
            e = mmap[mi]
            m = d[e["data_offset"]:e["data_offset"] + e["size"]]
            typ, ilen, slen = struct.unpack(">III", m[:12])
            info = m[12:12 + ilen]
            spec = m[12 + ilen:12 + ilen + slen]
            mem = {"num": num, "type": typ, "name": self._name(info), "spec": spec, "res": res.get(mi, {})}
            if typ == 1:
                raw_pitch, top, left, bottom, right = struct.unpack(">Hhhhh", spec[:10])
                reg_y, reg_x = struct.unpack(">hh", spec[18:22])
                mem.update(w=right - left, h=bottom - top, regX=reg_x - left, regY=reg_y - top,
                           pitch=raw_pitch & 0x3FFF, alpha=bool(spec[22] & 0x10) if len(spec) > 22 else False)
                if raw_pitch & 0x8000 and len(spec) >= 28:
                    mem["bpp"] = spec[23]
                    mem["clutLib"], mem["clutId"] = struct.unpack(">hh", spec[24:28])
                else:
                    mem["bpp"], mem["clutLib"], mem["clutId"] = 1, 0, 0
            self.members[num] = mem
        self.byname = {}
        for n in sorted(self.members):
            self.byname.setdefault(self.members[n]["name"], n)
        # Resource Manager reads each cast's `memberalias.index` field: name=target, `*` = flipped.
        self.aliases = {}
        t = self.field("memberalias.index")
        for line in (t or "").split("\n"):
            if "=" in line:
                k, v = line.strip().split("=", 1)
                self.aliases[k] = (v.rstrip("*"), v.endswith("*"))

    def field(self, name):
        n = self.byname.get(name)
        if n is None or self.members[n]["type"] != 3 or "STXT" not in self.members[n]["res"]:
            return None
        e = self.members[n]["res"]["STXT"]
        b = self.data[e["data_offset"]:e["data_offset"] + e["size"]]
        hl, tl = struct.unpack(">II", b[:8])
        return b[hl:hl + tl].decode("latin1").replace("\r", "\n")

    @staticmethod
    def _name(info):
        if len(info) < 20:
            return ""
        off = struct.unpack(">I", info[0:4])[0]
        cnt = struct.unpack(">H", info[off:off + 2])[0]
        offs = [struct.unpack(">I", info[off + 2 + 4 * i:off + 6 + 4 * i])[0] for i in range(cnt + 1)]
        base = off + 2 + 4 * (cnt + 1)
        if cnt >= 2:
            s = info[base + offs[1]:base + offs[2]]
            if s:
                return s[1:1 + s[0]].decode("latin1")
        return ""

    def palette(self, m):
        cid = m["clutId"]
        if cid > 0:
            pm = self.members[cid]
            e = pm["res"]["CLUT"]
            pal = E.parse_clut(self.data, e["data_offset"], e["size"])
            return pal + [(0, 0, 0)] * (256 - len(pal)), "%s:%s" % (self.name, pm["name"])
        if cid - 1 == -1:
            return SYSTEM_MAC, "systemMac"
        if cid - 1 == -3:
            return GRAYSCALE, "grayscale"
        raise ValueError("unsupported builtin palette %d" % (cid - 1))

    def decode(self, m):
        """-> (rgb uint8 HxWx3, alpha uint8 HxW or None, index HxW or None, palette name)"""
        w, h, bpp = m["w"], m["h"], m["bpp"]
        e = m["res"]["BITD"]
        raw = self.data[e["data_offset"]:e["data_offset"] + e["size"]]
        pitch = m["pitch"] or ((w * bpp + 15) // 16) * 2
        need = w * 4 * h if bpp == 32 else pitch * h
        compressed = len(raw) < need
        if not compressed and len(raw) == need and len(unpack_bits(raw, need)) == need and w * h <= 4:
            # 1x1 / 4x1 placeholders: both readings fit. These members are click areas and empty
            # shadow layers (park_hubukiosk_a_0_4_0 = hubu_kiosk_1..5, dew_blend, ad_pixel, *_b_0_x_0);
            # the run-length reading (all white) is the one that keeps them invisible in the room.
            compressed = True
        px = unpack_bits(raw, need) if compressed else raw
        px = bytes(px[:need]).ljust(need, b"\0")
        a = np.frombuffer(px, dtype=np.uint8)
        if bpp == 8:
            pal, pname = self.palette(m)
            idx = a.reshape(h, pitch)[:, :w]
            rgb = np.array(pal, dtype=np.uint8)[idx]
            return rgb, None, idx, pname
        if bpp == 1:
            bits = np.unpackbits(a.reshape(h, pitch), axis=1)[:, :w]
            rgb = np.where(bits[..., None] == 1, 0, 255).astype(np.uint8).repeat(3, axis=2)
            return rgb, None, bits, "1bit"
        if bpp == 16:
            if compressed:
                rows = a.reshape(h, 2, w)
                v = (rows[:, 0, :].astype(np.uint16) << 8) | rows[:, 1, :]
            else:
                v = a.reshape(h, pitch)[:, :2 * w].reshape(h, w, 2)
                v = (v[..., 0].astype(np.uint16) << 8) | v[..., 1]
            r = ((v >> 10) & 31) * 255 // 31
            g = ((v >> 5) & 31) * 255 // 31
            b = (v & 31) * 255 // 31
            return np.stack([r, g, b], axis=2).astype(np.uint8), None, None, "direct16"
        if bpp == 32:
            if compressed:
                rows = a.reshape(h, 4, w)
                al, r, g, b = rows[:, 0], rows[:, 1], rows[:, 2], rows[:, 3]
            else:
                q = a.reshape(h, w, 4)
                al, r, g, b = q[..., 0], q[..., 1], q[..., 2], q[..., 3]
            self.raw_alpha = al
            return np.stack([r, g, b], axis=2), (al if m["alpha"] else None), None, "direct32"
        raise ValueError("bpp %d" % bpp)


def edge_matte(white):
    """4-way flood fill of `white` pixels from the image border -> bool mask of transparent pixels."""
    h, w = white.shape
    out = np.zeros((h, w), dtype=bool)
    stack = [(x, 0) for x in range(w)] + [(x, h - 1) for x in range(w)] + \
            [(0, y) for y in range(h)] + [(w - 1, y) for y in range(h)]
    while stack:
        x, y = stack.pop()
        if x < 0 or y < 0 or x >= w or y >= h or out[y, x] or not white[y, x]:
            continue
        out[y, x] = True
        stack += [(x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)]
    return out


def parse_template(text):
    text = text.replace("\r", "\n")
    name = re.search(r'<name>\s*"([^"]+)"', text).group(1)
    els = []
    for m in re.finditer(r"\[(#member:[^\]]*)\]", text):
        props = {}
        for kv in re.finditer(r'#(\w+):\s*("[^"]*"|#\w+|-?[\d.]+)', m.group(1)):
            v = kv.group(2)
            if v.startswith('"'):
                v = v[1:-1]
            elif not v.startswith("#"):
                v = float(v) if "." in v else int(v)
            props[kv.group(1)] = v
        els.append(props)
    rect = [int(x) for x in re.search(r"<rect>\s*\[([^\]]*)\]", text).group(1).split(",")]
    roomdata = {}
    rd = re.search(r"<roomdata>\s*\[(.*?)\]\s*</roomdata>", text, re.S)
    if rd:
        for kv in re.finditer(r"#(\w+):\s*(-?\d+)", rd.group(1)):
            roomdata[kv.group(1)] = int(kv.group(2))
    return {"name": name, "elements": els, "rect": rect, "roomdata": roomdata}


def find_templates(casts):
    out = {}
    for c in casts.values():
        for ch in c.chunks:
            if ch["tag"] != "STXT":
                continue
            b = c.data[ch["offset"]:ch["offset"] + ch["size"]]
            try:
                hl, tl = struct.unpack(">II", b[:8])
                t = b[hl:hl + tl].decode("latin1")
            except Exception:
                continue
            if "<room>" in t:
                tp = parse_template(t)
                out[tp["name"]] = tp
    return out


class Baker:
    def __init__(self, casts, search):
        self.casts = casts
        self.search = search
        self.images = {}  # key -> (rgba HxWx4)
        self.log = []

    def member(self, name):
        for cn in self.search:
            c = self.casts[cn]
            if name in c.byname:
                return c, c.members[c.byname[name]]
        return None, None

    def resolve(self, name):
        """getmemnum: a real member, else a memberalias.index line (`*` = mirrored). -> (name, flipped) or None"""
        c, m = self.member(name)
        if m is not None and m["type"] == 1:
            return name, False
        for cn in self.search:
            al = self.casts[cn].aliases
            if name in al:
                target, flip = al[name]
                if self.member(target)[1] is not None:
                    return target, flip
        return None

    def props(self, cls):
        for cn in self.search:
            c = self.casts[cn]
            t = c.field(cls + ".props")
            if t is not None:
                return parse_props(t)
        return {}

    def bake(self, name, ink, blend, width=None, height=None, flip=False, fill=None):
        """-> (key, regX, regY, w, h) of the drawn image (after stretch/flip) or None."""
        c, m = self.member(name)
        if m is None:
            return None
        if m["type"] != 1:
            raise ValueError("non-bitmap member %s" % name)
        rgb, alpha, idx, pname = c.decode(m)
        h, w = rgb.shape[:2]
        if fill is not None:
            rgb = np.zeros_like(rgb)
            rgb[...] = fill
            alpha = None
        white = np.all(rgb == 255, axis=2)
        a = np.full((h, w), 255, dtype=np.uint8)
        if alpha is not None:
            a = alpha.copy()
        if ink == 0:
            pass
        elif ink == 7 and m["bpp"] == 32:
            # Not Ghost on a 32-bit member keys on the alpha channel (dirplayer-rs use_alpha_matte for ink 7).
            # The pools' ClickArea pixel is ARGB 00000000, so these click areas draw nothing.
            a = c.raw_alpha.copy()
        elif ink in (7, 8):
            if alpha is None:
                a[edge_matte(white)] = 0
        elif ink == 36:
            if alpha is None:
                a[white] = 0
        elif ink == 9:
            mm = c.members.get(m["num"] + 1)
            mrgb, malpha, _, _ = c.decode(mm)
            # The mask is aligned on the regpoints (vesimask1 is 489x217 against vesi1's 489x216).
            dx, dy = mm["regX"] - m["regX"], mm["regY"] - m["regY"]
            full = np.full((h, w, 3), 255, dtype=np.uint8)
            sy0, sx0 = max(dy, 0), max(dx, 0)
            ty0, tx0 = max(-dy, 0), max(-dx, 0)
            ch = min(h - ty0, mrgb.shape[0] - sy0)
            cw = min(w - tx0, mrgb.shape[1] - sx0)
            full[ty0:ty0 + ch, tx0:tx0 + cw] = mrgb[sy0:sy0 + ch, sx0:sx0 + cw]
            # Mask ink: black opaque, white transparent, greys partial.
            a = (255 - full.mean(axis=2)).astype(np.uint8)
            self.log.append("mask %s uses member %d %s %dx%d" % (name, mm["num"], mm["name"], mm["w"], mm["h"]))
        elif ink == 32:
            pass
        elif ink == 33:
            # Add Pin: dst = min(255, dst + src); bgColor (white) pixels are skipped. Resolved against the
            # room's own backdrop in build_room (Roblox GUI has no additive blend).
            a[white] = 0
        else:
            raise ValueError("unhandled ink %d on %s" % (ink, name))
        if blend < 100:
            a = (a.astype(np.uint16) * blend // 100).astype(np.uint8)
        rgba = np.dstack([rgb, a])
        rx, ry = m["regX"], m["regY"]
        tw, th = width or w, height or h
        if (tw, th) != (w, h):
            # Director stretches the sprite rect; the regpoint scales with it.
            xs = (np.arange(tw) * w // tw)
            ys = (np.arange(th) * h // th)
            rgba = rgba[ys][:, xs]
            rx = rx * tw // w
            ry = ry * th // h
            self.log.append("stretch %s %dx%d -> %dx%d" % (name, w, h, tw, th))
        if flip:
            rgba = rgba[:, ::-1]
            rx = tw - rx
        key = "%s|i%d|b%d|%dx%d%s%s" % (name, ink, blend, tw, th, "|f" if flip else "", "|fill" if fill else "")
        self.images[key] = rgba
        return key, rx, ry, tw, th, pname


def parse_props(t):
    """`.props` field: ["a": [#ink: 36], "b": [#zshift: [100, ...]]] -> {part: {ink, blend, zshift}} (first key wins)."""
    out = {}
    for pm in re.finditer(r'"(\w+)":\s*\[(.*?)\](?=\s*(?:,\s*"|\]\s*$))', t.strip(), re.S):
        part, body = pm.group(1), pm.group(2)
        d = {}
        for km in re.finditer(r"#(\w+):\s*(\[[^\]]*\]|-?\d+)", body):
            k, v = km.group(1), km.group(2)
            if k in d:
                continue
            d[k] = [int(x) for x in v.strip("[]").split(",")] if v.startswith("[") else int(v)
        out[part] = d
    return out


def passive_objects(baker, items, roomdata, log):
    """Passive Object Class.solveMembers + updateLocation for the server's OBJECTS list (id class x y h dir)."""
    fx, fy, fh = roomdata["factorx"], roomdata["factory"], roomdata["factorh"]
    ox, oy = roomdata["offsetx"], roomdata["offsety"]
    correct_locz = fx != 32
    out = []

    def lingo_int(v):
        return int(np.floor(v + 0.5)) if v >= 0 else -int(np.floor(-v + 0.5))

    for it in items:
        cls, x, y, h = it["sprite"], it["x"], it["y"], int(it["z"])
        d = it["rotation"] % 8
        sh = lingo_int((x - y) * (fx * 0.5) + ox)
        sv = lingo_int((y + x) * fy * 0.5 + oy - h * fh)
        sz = 1000 * (x + y + 1)
        props = baker.props(cls)
        tmp = [d, d, d]
        parts = []
        j, ch = 1, ord("a")
        dims = DIMENSIONS.get(cls)
        while True:
            found = None
            while True:
                base = "%s_%s_0" % (cls, chr(ch))
                if dims:
                    base += "_%d_%d" % dims
                dd = tmp[j - 1] if j <= 3 else tmp[0]
                r = baker.resolve("%s_%d_0" % (base, dd))
                if r is None:
                    r = baker.resolve("%s_0_0" % base)
                if r is None and j == 1:
                    tmp = [t + 1 for t in tmp]
                    if tmp[0] == 8:
                        break
                    continue
                found = r
                break
            if found is None:
                break
            part = chr(ch)
            pp = props.get(part, {})
            zs = pp.get("zshift")
            pd = d if j <= 3 else None
            if zs is None:
                z = 0
            else:
                idx = pd if (pd is not None and len(zs) > pd) else 0
                z = zs[idx]
            parts.append((found, pp.get("ink", 8), pp.get("blend", 100), z, part))
            ch += 1
            j += 1
        if not parts:
            log.append("object %s (%d,%d) dir %d: no members, not drawn" % (cls, x, y, d))
            continue
        sd = baker.resolve("%s_sd_%d" % (cls, d)) or baker.resolve("%s_sd" % cls)
        if sd is not None:
            sp = props.get("sd", {})
            bl = sp.get("blend", 100)
            parts.append((sd, sp.get("ink", 8), 20 if bl == 100 else bl, -4000, "sd"))
        for (name, flip), ink, blend, z, part in parts:
            res = baker.bake(name, ink, blend, None, None, flip)
            key, rx, ry, w, hh, pname = res
            locz = sz + z + (h * 1000 if correct_locz else 0)
            lx = sh + (fx if flip else 0)
            out.append({"id": "obj%d_%s" % (it["id"], part), "member": name, "img": key, "x": lx - rx, "y": sv - ry,
                        "w": w, "h": hh, "locZ": locz, "visible": True, "palette": pname, "ink": ink, "blend": blend,
                        "object": cls})
    return out


def room_state(tname):
    """What the room class does in construct/prepare before the first frame is shown."""
    s = {"hidden": set(), "locZDelta": {}, "fill": {}, "anims": {}, "member": {}}
    if tname in ("pool_b", "md_a"):
        # FUSE screen Class.construct copies fuse_screen_logo into the fuse_screen image (sprite `cam1`).
        # The live camera crop of the room is not reproduced; the screen keeps the logo.
        s["member"]["cam1"] = "fuse_screen_logo"
    if tname == "pool_a":
        s["locZDelta"] = {"curtains1": -2000, "curtains2": -2000}
        s["hidden"] = {"Splash0"}
        s["fill"] = {"vesi1": (0, 153, 153)}
    elif tname == "pool_b":
        s["hidden"] = {"Splash0", "Splash1", "Splash2"}
        s["fill"] = {"vesi2": (0, 153, 153)}
    elif tname == "md_a":
        s["locZDelta"] = {"curtains1": -2000, "curtains2": -2000}
        s["hidden"] = {"Splash0"}
        s["fill"] = {"vesi1": (0, 153, 153)}
        # md_a Class.prepare: every other frame each waterfall shows dew_putous<i>_<random(7)>
        # Mountain Clouds Class: Single Cloud objects drive sprites pilvi1..4 (start x 200, 330, 490, 630).
        for f, sx in enumerate([200, 330, 490, 630], 1):
            s["anims"]["pilvi%d" % f] = {"kind": "cloud", "startX": sx, "members": ["dew_pilvi%d" % k for k in range(1, 6)]}
        for i in (1, 2, 3):
            s["anims"]["putous %d" % i] = {"kind": "random", "members": ["dew_putous%d_%d" % (i, k) for k in range(1, 8)],
                                           "everyFrames": 2, "noRepeat": False}
    elif tname == "park_a":
        # park_a Class.update: every 3rd frame pick a different frame from park_fountain1..7
        s["anims"]["fountain"] = {"kind": "random", "members": ["park_fountain%d" % k for k in range(1, 8)],
                                  "everyFrames": 3, "noRepeat": True}
    elif tname == "cinema_a":
        s["anims"]["fountain"] = {"kind": "random", "members": ["fount%d" % k for k in range(1, 11)],
                                  "everyFrames": 3, "noRepeat": True}
    return s


def build_room(casts, templates, tname):
    pack, search = ROOMS[tname]
    tp = templates[tname]
    rect = tp["rect"]
    baker = Baker(casts, search)
    st = room_state(tname)
    elements, missing, skipped = [], [], []
    hiliter = None
    for i, el in enumerate(tp["elements"], 1):
        name = el["member"]
        eid = el.get("id", "")
        ink = int(el.get("ink", 0))
        blend = int(el.get("blend", 100))
        locz = (int(el["locZ"]) if "locZ" in el else i - 1) + st["locZDelta"].get(eid, 0)
        if el.get("media") == "#shape":
            # dooredmask: a white #shape on Background Transparent ink = nothing drawn
            skipped.append((name, eid, "shape colour %s on ink %d" % (el.get("color"), ink)))
            continue
        if blend == 0:
            skipped.append((name, eid, "blend 0 (click area)"))
            continue
        name = st["member"].get(eid, name)
        res = baker.bake(name, ink, blend, el.get("width"), el.get("height"), bool(el.get("flipH", 0)),
                         st["fill"].get(eid))
        if res is None:
            missing.append((name, eid))
            continue
        key, rx, ry, w, h, pname = res
        x = int(el["locH"]) + rect[0] - rx
        y = int(el["locV"]) + rect[1] - ry
        if eid == "hiliter":
            hiliter = {"img": key, "regX": rx, "regY": ry, "locZ": locz, "order": i}
            continue
        rgba = baker.images[key]
        if rgba[..., 3].max() == 0:
            skipped.append((name, eid, "no visible pixels after ink %d" % ink))
            del baker.images[key]
            continue
        visible = eid not in st["hidden"]
        entry = {"id": eid, "member": name, "img": key, "x": x, "y": y, "w": w, "h": h, "locZ": locz,
                 "order": i, "visible": visible, "palette": pname, "ink": ink, "blend": blend}
        anim = st["anims"].get(eid)
        if anim and anim.get("kind") == "cloud":
            frames = []
            for mn in anim["members"]:
                k2, rx2, ry2, w2, h2, _ = baker.bake(mn, ink, blend)
                frames.append({"img": k2, "regX": rx2, "regY": ry2, "w": w2, "h": h2})
            entry["cloud"] = {"startX": anim["startX"], "frames": frames}
            anim = None
        if anim:
            frames = []
            for mn in anim["members"]:
                r2 = baker.bake(mn, ink, blend, None, None, bool(el.get("flipH", 0)))
                k2, rx2, ry2, w2, h2, _ = r2
                frames.append({"img": k2, "x": int(el["locH"]) + rect[0] - rx2, "y": int(el["locV"]) + rect[1] - ry2,
                               "w": w2, "h": h2})
            entry["anim"] = {"everyFrames": anim["everyFrames"], "noRepeat": anim["noRepeat"], "frames": frames}
        elements.append(entry)
    n0 = len(tp["elements"])
    objs = passive_objects(baker, PUBLIC_ITEMS.get(tname, []), tp["roomdata"], baker.log)
    for k, o in enumerate(objs):
        o["order"] = n0 + 1 + k  # passive object sprites are reserved after the template's channels
        if baker.images[o["img"]][..., 3].max() == 0:
            continue
        elements.append(o)
    # Add Pin sprites (theater `light`): Director adds the sprite's non-white pixels to whatever is drawn
    # below it. Roblox has no additive blend, and an opaque pre-baked patch would hide every avatar that walks
    # under it (the theater stage). Addition distributes over alpha compositing, so the light is added to
    # each static element it overlaps instead, and the Add Pin sprite itself is dropped.
    # Exact for static art except where a channel clamps at 255; avatars are not lit (no additive blend).
    for e in [e for e in elements if e["ink"] == 33]:
        elements.remove(e)
        light = baker.images[e["img"]]
        lh, lw = light.shape[:2]
        add = np.zeros((STAGE_H, STAGE_W, 3), dtype=np.int32)
        lmask = light[..., 3] > 0
        ys, xs = np.nonzero(lmask)
        sy, sx = ys + e["y"], xs + e["x"]
        ok = (sy >= 0) & (sy < STAGE_H) & (sx >= 0) & (sx < STAGE_W)
        add[sy[ok], sx[ok]] = light[ys[ok], xs[ok], :3]
        lit = 0
        for o in elements:
            if (o["locZ"], o["order"]) > (e["locZ"], e["order"]):
                continue
            targets = [o] + (o["anim"]["frames"] if "anim" in o else []) + (
                o["cloud"]["frames"] if "cloud" in o else [])
            for t in targets:
                if "cloud" in o:
                    continue  # clouds move; none sit under the theater light
                img = baker.images[t["img"]]
                h, w = img.shape[:2]
                patch = add[max(t["y"], 0):max(t["y"] + h, 0), max(t["x"], 0):max(t["x"] + w, 0)]
                if patch.size == 0 or not patch.any():
                    continue
                full = np.zeros((h, w, 3), dtype=np.int32)
                y0, x0 = max(-t["y"], 0), max(-t["x"], 0)
                full[y0:y0 + patch.shape[0], x0:x0 + patch.shape[1]] = patch
                outimg = img.copy()
                vis = outimg[..., 3] > 0
                outimg[..., :3] = np.where(vis[..., None], np.minimum(255, img[..., :3].astype(np.int32) + full),
                                           img[..., :3]).astype(np.uint8)
                key = "%s|lit|%s" % (t["img"], e["member"])
                if key in baker.images and not np.array_equal(baker.images[key], outimg):
                    key = "%s|lit|%s|%s|%d" % (t["img"], e["member"], o.get("id", ""), o["order"])
                baker.images[key] = outimg
                t["img"] = key
                lit += 1
        baker.log.append("add pin %s (locZ %d) added into %d static sprites below it" % (e["member"], e["locZ"], lit))
    return {"name": tname, "pack": pack, "rect": rect, "roomdata": tp["roomdata"], "elements": elements,
            "hiliter": hiliter, "images": baker.images, "missing": missing, "skipped": skipped, "log": baker.log}


def encode_rle(rgba):
    h, w = rgba.shape[:2]
    flat = rgba.reshape(-1, 4)
    pal_index, pal = {(0, 0, 0, 0): 0}, [(0, 0, 0, 0)]
    idx = []
    for p in map(tuple, flat.tolist()):
        if p[3] == 0:
            idx.append(0)
            continue
        j = pal_index.get(p)
        if j is None:
            j = pal_index[p] = len(pal)
            pal.append(p)
        idx.append(j)
    two = len(pal) > 255
    out = bytearray(struct.pack("<HHHB", w, h, len(pal), 2 if two else 1))
    for p in pal:
        out += bytes(p)
    i, n = 0, len(idx)
    while i < n:
        v, run = idx[i], 1
        while i + run < n and idx[i + run] == v and run < 255:
            run += 1
        out.append(run)
        out += struct.pack("<H", v) if two else bytes([v])
        i += run
    return bytes(out)


def lua_str(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


def write_pack(room, out_dir):
    used = set(e["img"] for e in room["elements"])
    for e in room["elements"]:
        for f in e.get("anim", {}).get("frames", []) + e.get("cloud", {}).get("frames", []):
            used.add(f["img"])
    if room["hiliter"]:
        used.add(room["hiliter"]["img"])
    keys = sorted(used)
    lines = ["--!strict", "-- GENERATED by tools/build_public_room_v7.py from the v7 room casts. Do not edit.",
             "-- Template `%s`. Positions are v7 stage pixels (720x540): element loc + layout rect origin - regpoint." % room["name"],
             "-- Images are baked with the Director ink, blend, stretch and flip of the element that uses them.",
             "", "local images = {"]
    for k in keys:
        rgba = room["images"][k]
        b64 = base64.b64encode(encode_rle(rgba)).decode()
        chunks = [b64[i:i + 4000] for i in range(0, len(b64), 4000)]
        lines.append("\t[%s] = { w = %d, h = %d, data = table.concat({" % (lua_str(k), rgba.shape[1], rgba.shape[0]))
        for ch in chunks:
            lines.append("\t\t%s," % lua_str(ch))
        lines.append("\t}) },")
    lines.append("}")
    lines.append("")
    lines.append("local elements = {")
    for e in room["elements"]:
        s = "\t{ id = %s, member = %s, img = %s, x = %d, y = %d, w = %d, h = %d, locZ = %d, order = %d, visible = %s" % (
            lua_str(e["id"]), lua_str(e["member"]), lua_str(e["img"]), e["x"], e["y"], e["w"], e["h"], e["locZ"], e["order"],
            "true" if e["visible"] else "false")
        if "anim" in e:
            a = e["anim"]
            fr = ", ".join("{ img = %s, x = %d, y = %d, w = %d, h = %d }" % (lua_str(f["img"]), f["x"], f["y"], f["w"], f["h"])
                           for f in a["frames"])
            s += ", anim = { everyFrames = %d, noRepeat = %s, frames = { %s } }" % (
                a["everyFrames"], "true" if a["noRepeat"] else "false", fr)
        if "cloud" in e:
            cl = e["cloud"]
            fr = ", ".join("{ img = %s, regX = %d, regY = %d, w = %d, h = %d }" % (lua_str(f["img"]), f["regX"], f["regY"], f["w"], f["h"])
                           for f in cl["frames"])
            s += ", cloud = { startX = %d, frames = { %s } }" % (cl["startX"], fr)
        lines.append(s + " },")
    lines.append("}")
    lines.append("")
    rd = ", ".join("%s = %d" % (k, v) for k, v in sorted(room["roomdata"].items()))
    h = room["hiliter"]
    lines.append("return {")
    lines.append("\tname = %s," % lua_str(room["name"]))
    lines.append("\tformat = 2,")
    lines.append("\tstageWidth = %d," % STAGE_W)
    lines.append("\tstageHeight = %d," % STAGE_H)
    lines.append("\ttempo = %d," % TEMPO)
    lines.append("\trect = { %s }," % ", ".join(str(v) for v in room["rect"]))
    lines.append("\troomdata = { %s }," % rd)
    if h:
        lines.append("\thiliter = { img = %s, regX = %d, regY = %d, locZ = %d, order = %d }," % (
            lua_str(h["img"]), h["regX"], h["regY"], h["locZ"], h["order"]))
    lines.append("\timages = images,")
    lines.append("\telements = elements,")
    lines.append("}")
    path = os.path.join(out_dir, "PublicRoom_%s.luau" % room["pack"])
    with open(path, "w") as f:
        f.write("\n".join(lines) + "\n")
    return path


def composite(room, include_hidden=False):
    """Static stage composite (first animation frame), for evidence images."""
    canvas = np.zeros((STAGE_H, STAGE_W, 3), dtype=np.float32)
    for e in sorted(room["elements"], key=lambda e: (e["locZ"], e["order"])):
        if (not e["visible"] or "cloud" in e) and not include_hidden:
            continue
        rgba = room["images"][e["img"]].astype(np.float32)
        x, y = e["x"], e["y"]
        h, w = rgba.shape[:2]
        x0, y0, x1, y1 = max(x, 0), max(y, 0), min(x + w, STAGE_W), min(y + h, STAGE_H)
        if x0 >= x1 or y0 >= y1:
            continue
        src = rgba[y0 - y:y1 - y, x0 - x:x1 - x]
        al = src[..., 3:4] / 255.0
        canvas[y0:y1, x0:x1] = canvas[y0:y1, x0:x1] * (1 - al) + src[..., :3] * al
    return np.rint(canvas).astype(np.uint8)


def main():
    src, out = sys.argv[1], sys.argv[2]
    png_dir = None
    if "--png" in sys.argv:
        png_dir = sys.argv[sys.argv.index("--png") + 1]
        os.makedirs(png_dir, exist_ok=True)
    only = None
    if "--only" in sys.argv:
        only = sys.argv[sys.argv.index("--only") + 1].split(",")
    import json
    PUBLIC_ITEMS.update(json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "data",
                                                     "kepler_public_items.json")))["items"])
    casts = {n: Cast(os.path.join(src, n + ".cct")) for n in CASTS}
    templates = find_templates(casts)
    for tname in ROOMS:
        if only and tname not in only:
            continue
        room = build_room(casts, templates, tname)
        path = write_pack(room, out)
        print("== %s -> %s (%d elements, %d images, %d bytes)" % (
            tname, os.path.basename(path), len(room["elements"]), len(room["images"]), os.path.getsize(path)))
        for m in room["missing"]:
            print("   MISSING member %s (id %s)" % m)
        for s in room["skipped"]:
            print("   not drawn: %s id=%s: %s" % s)
        for l in room["log"]:
            print("   " + l)
        if png_dir:
            from PIL import Image
            Image.fromarray(composite(room)).save(os.path.join(png_dir, "%s_v7.png" % tname))


if __name__ == "__main__":
    main()
