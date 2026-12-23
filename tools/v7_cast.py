"""Resolve exported Director floor members, chained mirror aliases and registration points."""

import io
import re
from collections import defaultdict

from PIL import Image, ImageChops, ImageDraw, ImageOps

MEMBER = re.compile(r"(.+?)_([a-z])_0_(\d+)_(\d+)_(\d+)_(\d+)$")


def keyed(z, path):
    im = Image.open(io.BytesIO(z.read(path))).convert("RGBA")
    # The 32-bit heartsofa backs carry an inverted alpha plane. Director
    # matte ink uses the RGB edge color, not the PNG alpha channel.
    if "_bitmap_heartsofa_" in path and "_6_0.png" in path:
        im.putalpha(255)
    pad = Image.new("RGBA", (im.width + 2, im.height + 2), "white")
    pad.paste(im, (1, 1))
    ImageDraw.floodfill(pad, (0, 0), (0, 0, 0, 0))
    return pad.crop((1, 1, im.width + 1, im.height + 1))


class Cast:
    def __init__(self, z):
        self.z = z
        self.files = {}
        self.aliases = {}
        self.props = {}
        self.members = defaultdict(dict)
        for f in sorted(z.namelist()):
            if not f.startswith("exported-v7/dcrs/hh_furni_"):
                continue
            if f.endswith(".png"):
                self.files[f.split("_bitmap_")[-1][:-4]] = f
            if f.endswith("memberalias.index.txt"):
                for line in z.read(f).decode("latin1").splitlines():
                    if "=" in line:
                        k, v = line.strip().split("=", 1)
                        self.aliases[k] = v.strip()
            if f.endswith(".props.txt"):
                self.props[f.split("_text_")[-1][:-10]] = z.read(f).decode("latin1")
        for key in sorted(self.files.keys() | self.aliases.keys()):
            m = MEMBER.fullmatch(key)
            if m:
                n, l, w, h, d, s = m.groups()
                self.members[n][l, int(d), int(s)] = (key, int(w), int(h))

    def resolve(self, key):
        mirror = False
        seen = set()
        while key not in self.files and key in self.aliases:
            if key in seen:
                raise ValueError(key)
            seen.add(key)
            v = self.aliases[key]
            mirror ^= v.endswith("*")
            key = v.rstrip("*")
        return self.files.get(key), mirror

    def directions(self, n):
        return sorted(
            d
            for l, d, s in self.members[n]
            if l == "a" and s == 0 and self.resolve(self.members[n][l, d, s][0])[0]
        )

    def dimensions(self, n):
        _, w, h = self.members[n]["a", self.directions(n)[0], 0]
        return w, h

    def compose(self, n, d, frame=0, rgb=None):
        parts = []
        props = self.props.get(n, "")
        for letter in sorted({l for l, _, _ in self.members[n]}):
            states = self.members[n]
            entry = states.get((letter, d, frame))
            if (
                not entry
                and frame > 0
                and (letter, d, 1) in states
                and (letter, d, 2) not in states
            ):
                entry = states[letter, d, 1]
            # IcecreamMachine Class switches A and D independently.
            if n == "rare_icecream":
                step = 0
                if letter == "a" and frame in (1, 2, 3, 4, 5, 7):
                    step = 1
                if letter == "d" and frame in (1, 2, 3, 4, 5, 6):
                    step = frame
                if letter == "d" and frame == 8:
                    step = 5
                entry = states.get((letter, d, step))
            entry = entry or states.get((letter, d, 0))
            if not entry:
                continue
            f, flip = self.resolve(entry[0])
            if not f:
                continue
            # Hcamme swaps the castNum only. Keep the orientation inherited
            # from the sprite created for frame zero (some aliases conflict).
            if n == "hcamme" and frame and (letter, d, 0) in states:
                _, flip = self.resolve(states[letter, d, 0][0])
            match = re.search(r'"' + letter + r'":\s*\[(.*?)(?=,\s*"|$)', props)
            part = match[1] if match else ""
            ink = re.search(r"#ink:\s*(\d+)", part)
            ink = int(ink[1]) if ink else 8
            if ink == 33:
                im = keyed(self.z, f)
                black = Image.new("RGBA", im.size, "black")
                black.alpha_composite(im)
                im = black
            else:
                im = keyed(self.z, f)
                if ink == 36:
                    im.putalpha(
                        ImageChops.multiply(
                            im.getchannel("A"),
                            im.convert("L").point(lambda v: 0 if v == 255 else 255),
                        )
                    )
                if ink == 41 and rgb:
                    im = ImageChops.multiply(
                        im, Image.new("RGBA", im.size, (*rgb, 255))
                    )
            blend = re.search(r"#blend:\s*(\d+)", part)
            if blend:
                im.putalpha(
                    im.getchannel("A").point(
                        lambda v, amount=int(blend[1]): round(v * amount / 100)
                    )
                )
            if im.size == (1, 1):
                continue
            x, y = [
                -int(v) for v in re.findall(rb"-?\d+", self.z.read(f[:-3] + "regpoint"))
            ]
            if flip:
                x = 64 - x - im.width
                im = ImageOps.mirror(im)
            shift = re.search(r"#locshift:\s*\[([^\]]+)\]", part)
            if shift:
                offsets = re.findall(r"point\(-?\d+,\s*-?\d+\)|0", shift[1])
                if d < len(offsets) and offsets[d] != "0":
                    dx, dy = map(int, re.findall(r"-?\d+", offsets[d]))
                    x += dx
                    y += dy
            z = re.search(r"#zshift:\s*\[([^\]]+)\]", part)
            shifts = [int(v) for v in re.findall(r"-?\d+", z[1])] if z else [0]
            depth = shifts[d % len(shifts)]
            if n == "fireplace_armas" and letter == "c":
                depth = 502
            parts.append((depth, letter, x, y, im, ink))
        if not parts:
            raise ValueError((n, d, frame))
        left = min(x for _, _, x, y, im, _ in parts)
        top = min(y for _, _, x, y, im, _ in parts)
        right = max(x + im.width for _, _, x, y, im, _ in parts)
        bottom = max(y + im.height for _, _, x, y, im, _ in parts)
        canvas = Image.new("RGBA", (right - left, bottom - top))
        for _, _, x, y, im, ink in sorted(parts):
            pos = (x - left, y - top)
            if ink == 33:
                # AddPin saturates on opaque pixels. For light spilling beyond the
                # object, encode the contribution as straight alpha over black.
                target = canvas.crop((*pos, pos[0] + im.width, pos[1] + im.height))
                added = ImageChops.add(target.convert("RGB"), im.convert("RGB"))
                r, g, b = added.split()
                alpha = ImageChops.lighter(
                    target.getchannel("A"),
                    ImageChops.lighter(r, ImageChops.lighter(g, b)),
                )
                canvas.paste(Image.merge("RGBa", (r, g, b, alpha)).convert("RGBA"), pos)
            else:
                canvas.alpha_composite(im, pos)
        return canvas, -left, -top
