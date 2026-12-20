"""Compare shipped ink-36 sprites to the export without rebuilding the atlases."""

import argparse
import base64
import io
import re
import zipfile

from build_v7_supplement import ASSETS, decode
from PIL import Image, ImageOps


def atlas(text):
    chunks = re.findall(r'^\s*"([a-zA-Z0-9+/=]+)"', text, re.MULTILINE)
    return decode(base64.b64decode("".join(chunks), validate=True))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("export")
    args = parser.parse_args()
    meta = (ASSETS / "RealV7AtlasMeta.luau").read_text()
    chrome = atlas((ASSETS / "RealV7Pack_UIChrome.luau").read_text())
    source = (ASSETS / "V7Controls.luau").read_text()
    controls = atlas(source)
    with zipfile.ZipFile(args.export) as archive:
        files = {
            p.split("_bitmap_")[-1][:-4]: p
            for p in archive.namelist()
            if p.endswith(".png")
        }

        def check(key, member, flip=False, resident=False):
            if resident:
                match = re.search(
                    rf'\["{key}"\] = r\((\d+), (\d+), (\d+), (\d+),', meta
                )
            else:
                match = re.search(
                    r"\b"
                    + key
                    + r" = table.freeze\(\{x=(\d+), y=(\d+), w=(\d+), h=(\d+)",
                    source,
                )
            if not match:
                raise ValueError(f"Missing rectangle for {key}")
            x, y, w, h = map(int, match.groups())
            actual = (chrome if resident else controls).crop((x, y, x + w, y + h))
            ref = Image.open(io.BytesIO(archive.read(files[member]))).convert("RGBA")
            if flip:
                ref = ImageOps.flip(ref)
            if actual.size != ref.size:
                raise ValueError(
                    f"{key} dimensions {actual.size} differ from {ref.size}"
                )
            for j in range(h):
                for i in range(w):
                    expected = ref.getpixel((i, j))
                    if expected[:3] == (255, 255, 255):
                        expected = (0, 0, 0, 0)
                    value = actual.getpixel((i, j))
                    if value != expected:
                        raise ValueError(
                            f"{key} at ({i}, {j}) expected {expected}, got {value}"
                        )
            print(f"PASS {key}")

        for key, member in [
            ("icon_purse", "credits_icon"),
            ("icon_hc", "club_icon"),
            ("door_password", "door_password"),
        ]:
            check(key, member, resident=True)
        for state in ("active", "pressed", "passive"):
            for direction in ("up", "down"):
                flip = direction == "down" and state != "active"
                member = f"button.scroll.{'up' if flip else direction}.{state}"
                check(f"scroll_{direction}_{state}", member, flip)
                if state == "active":
                    check(f"scroll_{direction}", member, resident=True)
        for state in ("on", "off"):
            check("trade_check_" + state, "button.checkbox." + state)
        check("kiosk_rooms", "roommatic_room_types")
        check("kiosk_club", "roommatic_room_types_club")
        check("kiosk_checked", "button.checkbox_green.on")
        check("kiosk_unchecked", "button.checkbox_green.off")


if __name__ == "__main__":
    main()
