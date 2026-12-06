#!/usr/bin/env python3
"""
Convert extracted PNGs into Roblox SpriteCodec-compatible RLE atlas packs.

Each public room gets a Luau module containing:
  - Individual sprite data as Base64-encoded RLE binary
  - A sprite registry mapping member names to their data + placement info
  - Room template metadata (geometry factors, element positions)

Binary format per sprite (matches SpriteCodec.decodeAtlas):
  [u16 LE width][u16 LE height][u16 LE paletteCount][u8 indexWidth (1 or 2)]
  [paletteCount * 4 bytes RGBA8888]
  [repeated: u8 runLen, u8/u16 LE paletteIdx]
"""
import struct
import json
import sys
import os
import base64
import zlib


def read_png(path):
    """Read a PNG file and return (width, height, pixels_rgba) using manual parsing."""
    with open(path, 'rb') as f:
        data = f.read()

    if data[:8] != b'\x89PNG\r\n\x1a\n':
        raise ValueError(f"Not a PNG: {path}")

    pos = 8
    ihdr = None
    plte = None
    trns = None
    idat_chunks = []

    while pos < len(data):
        length = struct.unpack('>I', data[pos:pos+4])[0]
        ctype = data[pos+4:pos+8]
        cdata = data[pos+8:pos+8+length]
        pos += 12 + length

        if ctype == b'IHDR':
            w = struct.unpack('>I', cdata[0:4])[0]
            h = struct.unpack('>I', cdata[4:8])[0]
            bit_depth = cdata[8]
            color_type = cdata[9]
            ihdr = (w, h, bit_depth, color_type)
        elif ctype == b'PLTE':
            plte = cdata
        elif ctype == b'tRNS':
            trns = cdata
        elif ctype == b'IDAT':
            idat_chunks.append(cdata)
        elif ctype == b'IEND':
            break

    if not ihdr:
        raise ValueError(f"No IHDR in {path}")

    w, h, bit_depth, color_type = ihdr
    raw = zlib.decompress(b''.join(idat_chunks))

    pixels = bytearray(w * h * 4)

    if color_type == 3:  # Indexed
        pal_colors = []
        if plte:
            for i in range(0, len(plte), 3):
                pal_colors.append((plte[i], plte[i+1], plte[i+2]))

        pal_alpha = []
        if trns:
            pal_alpha = list(trns)

        if bit_depth == 8:
            stride = 1 + w
        elif bit_depth == 4:
            stride = 1 + (w + 1) // 2
        elif bit_depth == 1:
            stride = 1 + (w + 7) // 8
        else:
            stride = 1 + w

        for y in range(h):
            row_start = y * stride
            filter_byte = raw[row_start]
            row_data = raw[row_start+1:row_start+stride]

            if filter_byte == 1:  # Sub
                dec = bytearray(len(row_data))
                bpp_bytes = max(1, bit_depth // 8)
                for i in range(len(row_data)):
                    left = dec[i - bpp_bytes] if i >= bpp_bytes else 0
                    dec[i] = (row_data[i] + left) & 0xFF
                row_data = bytes(dec)
            elif filter_byte == 2:  # Up
                dec = bytearray(len(row_data))
                prev_stride = (y - 1) * stride if y > 0 else -1
                for i in range(len(row_data)):
                    up = raw[prev_stride + 1 + i] if prev_stride >= 0 else 0
                    dec[i] = (row_data[i] + up) & 0xFF
                row_data = bytes(dec)
            elif filter_byte == 3:  # Average
                dec = bytearray(len(row_data))
                prev_stride = (y - 1) * stride if y > 0 else -1
                bpp_bytes = max(1, bit_depth // 8)
                for i in range(len(row_data)):
                    left = dec[i - bpp_bytes] if i >= bpp_bytes else 0
                    up = raw[prev_stride + 1 + i] if prev_stride >= 0 else 0
                    dec[i] = (row_data[i] + (left + up) // 2) & 0xFF
                row_data = bytes(dec)
            elif filter_byte == 4:  # Paeth
                dec = bytearray(len(row_data))
                prev_stride = (y - 1) * stride if y > 0 else -1
                bpp_bytes = max(1, bit_depth // 8)
                for i in range(len(row_data)):
                    left = dec[i - bpp_bytes] if i >= bpp_bytes else 0
                    up = raw[prev_stride + 1 + i] if prev_stride >= 0 else 0
                    up_left = 0
                    if i >= bpp_bytes and prev_stride >= 0:
                        up_left = raw[prev_stride + 1 + i - bpp_bytes]
                    elif prev_stride >= 0 and i < bpp_bytes:
                        up_left = 0
                    p = left + up - up_left
                    pa = abs(p - left)
                    pb = abs(p - up)
                    pc = abs(p - up_left)
                    if pa <= pb and pa <= pc:
                        pr = left
                    elif pb <= pc:
                        pr = up
                    else:
                        pr = up_left
                    dec[i] = (row_data[i] + pr) & 0xFF
                row_data = bytes(dec)

            for x in range(w):
                if bit_depth == 8:
                    idx = row_data[x] if x < len(row_data) else 0
                elif bit_depth == 4:
                    byte_pos = x // 2
                    if byte_pos < len(row_data):
                        if x % 2 == 0:
                            idx = (row_data[byte_pos] >> 4) & 0xF
                        else:
                            idx = row_data[byte_pos] & 0xF
                    else:
                        idx = 0
                elif bit_depth == 1:
                    byte_pos = x // 8
                    if byte_pos < len(row_data):
                        idx = (row_data[byte_pos] >> (7 - x % 8)) & 1
                    else:
                        idx = 0
                else:
                    idx = row_data[x] if x < len(row_data) else 0

                if idx < len(pal_colors):
                    r, g, b = pal_colors[idx]
                    a = pal_alpha[idx] if idx < len(pal_alpha) else 255
                else:
                    r, g, b, a = 0, 0, 0, 0

                off = (y * w + x) * 4
                pixels[off] = r
                pixels[off+1] = g
                pixels[off+2] = b
                pixels[off+3] = a

    elif color_type == 2:  # RGB
        stride = 1 + w * 3
        for y in range(h):
            row_start = y * stride
            row_data = raw[row_start+1:row_start+stride]
            for x in range(w):
                si = x * 3
                off = (y * w + x) * 4
                pixels[off] = row_data[si] if si < len(row_data) else 0
                pixels[off+1] = row_data[si+1] if si+1 < len(row_data) else 0
                pixels[off+2] = row_data[si+2] if si+2 < len(row_data) else 0
                pixels[off+3] = 255

    elif color_type == 6:  # RGBA
        stride = 1 + w * 4
        for y in range(h):
            row_start = y * stride
            row_data = raw[row_start+1:row_start+stride]
            for x in range(w):
                si = x * 4
                off = (y * w + x) * 4
                for c in range(4):
                    pixels[off+c] = row_data[si+c] if si+c < len(row_data) else 0

    elif color_type == 0:  # Grayscale
        stride = 1 + w
        for y in range(h):
            row_start = y * stride
            row_data = raw[row_start+1:row_start+stride]
            for x in range(w):
                v = row_data[x] if x < len(row_data) else 0
                off = (y * w + x) * 4
                pixels[off] = v
                pixels[off+1] = v
                pixels[off+2] = v
                pixels[off+3] = 255

    return w, h, bytes(pixels)


def encode_rle_sprite(w, h, rgba_pixels):
    """Encode RGBA pixels into SpriteCodec RLE binary format."""
    palette = []
    color_to_idx = {}

    for i in range(0, len(rgba_pixels), 4):
        rgba = (rgba_pixels[i], rgba_pixels[i+1], rgba_pixels[i+2], rgba_pixels[i+3])
        if rgba not in color_to_idx:
            color_to_idx[rgba] = len(palette)
            palette.append(rgba)

    index_width = 1 if len(palette) <= 256 else 2

    header = struct.pack('<HHH', w, h, len(palette))
    header += struct.pack('B', index_width)

    pal_data = b''
    for r, g, b, a in palette:
        pal_data += struct.pack('BBBB', r, g, b, a)

    indices = []
    for i in range(0, len(rgba_pixels), 4):
        rgba = (rgba_pixels[i], rgba_pixels[i+1], rgba_pixels[i+2], rgba_pixels[i+3])
        indices.append(color_to_idx[rgba])

    rle = bytearray()
    i = 0
    while i < len(indices):
        idx = indices[i]
        run = 1
        while i + run < len(indices) and indices[i + run] == idx and run < 255:
            run += 1
        rle.append(run)
        if index_width == 2:
            rle.extend(struct.pack('<H', idx))
        else:
            rle.append(idx & 0xFF)
        i += run

    return header + pal_data + bytes(rle)


def build_room_pack(room_name, extract_dir, template_path, cross_cast_dirs=None):
    """Build a complete room sprite pack from extracted data."""
    with open(template_path) as f:
        template = json.load(f)

    manifest_path = os.path.join(extract_dir, 'manifest.json')
    with open(manifest_path) as f:
        manifest = json.load(f)

    extracted_map = {}
    regpoint_map = {}
    for entry in manifest:
        if entry.get('extracted_file'):
            extracted_map[entry['name']] = os.path.join(extract_dir, entry['extracted_file'])
        if 'regX' in entry and 'regY' in entry:
            regpoint_map[entry['name']] = (entry['regX'], entry['regY'])

    if cross_cast_dirs:
        for cdir in cross_cast_dirs:
            cmanifest_path = os.path.join(cdir, 'manifest.json')
            if os.path.exists(cmanifest_path):
                with open(cmanifest_path) as f:
                    cmanifest = json.load(f)
                for entry in cmanifest:
                    if entry.get('extracted_file') and entry['name'] not in extracted_map:
                        extracted_map[entry['name']] = os.path.join(cdir, entry['extracted_file'])
                    if 'regX' in entry and 'regY' in entry and entry['name'] not in regpoint_map:
                        regpoint_map[entry['name']] = (entry['regX'], entry['regY'])

    sprites = {}
    elements = template.get('elements', [])

    for elem in elements:
        member = elem['member']
        if member in sprites:
            continue

        png_path = extracted_map.get(member)
        if not png_path or not os.path.exists(png_path):
            print(f"  SKIP {member}: no PNG", file=sys.stderr)
            continue

        try:
            w, h, rgba = read_png(png_path)
            rle_data = encode_rle_sprite(w, h, rgba)
            b64 = base64.b64encode(rle_data).decode('ascii')
            reg = regpoint_map.get(member, (w // 2, h // 2))
            sprites[member] = {
                'width': w,
                'height': h,
                'regX': reg[0],
                'regY': reg[1],
                'dataB64': b64,
                'size_bytes': len(rle_data),
            }
        except Exception as e:
            print(f"  ERROR {member}: {e}", file=sys.stderr)

    return {
        'room_name': room_name,
        'template': template,
        'sprites': sprites,
    }


def generate_luau_module(pack_data, out_path):
    """Generate a Luau module file from pack data."""
    template = pack_data['template']
    sprites = pack_data['sprites']
    room_name = pack_data['room_name']
    roomdata = template.get('roomdata', {})
    elements = template.get('elements', [])
    rect = template.get('rect')

    total_b64_chars = sum(len(s['dataB64']) for s in sprites.values())
    total_rle_bytes = sum(s['size_bytes'] for s in sprites.values())

    lines = []
    lines.append('--!strict')
    lines.append(f'-- Auto-generated public room sprite pack: {room_name}')
    lines.append(f'-- {len(sprites)} sprites, {total_rle_bytes} bytes RLE, {total_b64_chars} chars Base64')
    lines.append('')
    lines.append('local sprites: { [string]: { w: number, h: number, regX: number, regY: number, data: string } } = {')

    for name, sdata in sorted(sprites.items()):
        safe_name = name.replace(' ', '_').replace('-', '_').replace('.', '_')
        b64 = sdata['dataB64']
        rx = sdata.get('regX', sdata['width'] // 2)
        ry = sdata.get('regY', sdata['height'] // 2)
        chunk_size = 120
        if len(b64) <= chunk_size:
            lines.append(f'\t["{name}"] = {{ w = {sdata["width"]}, h = {sdata["height"]}, regX = {rx}, regY = {ry}, data = "{b64}" }},')
        else:
            lines.append(f'\t["{name}"] = {{ w = {sdata["width"]}, h = {sdata["height"]}, regX = {rx}, regY = {ry}, data = table.concat({{')
            for i in range(0, len(b64), chunk_size):
                chunk = b64[i:i+chunk_size]
                lines.append(f'\t\t"{chunk}",')
            lines.append('\t}) },')
    lines.append('}')
    lines.append('')

    lines.append('local elements: { { member: string, locH: number, locV: number, locZ: number, ink: number, blend: number, id: string, active: number } } = {')
    for elem in elements:
        if elem.get('media') != 'bitmap':
            continue
        member = elem['member']
        lines.append(f'\t{{ member = "{member}", locH = {elem.get("locH", 0)}, locV = {elem.get("locV", 0)}, '
                     f'locZ = {elem.get("locZ", 0)}, ink = {elem.get("ink", 0)}, blend = {elem.get("blend", 100)}, '
                     f'id = "{elem.get("id", "")}", active = {elem.get("active", 1)} }},')
    lines.append('}')
    lines.append('')

    lines.append('local roomdata = {')
    for k, v in sorted(roomdata.items()):
        lines.append(f'\t{k} = {v},')
    lines.append('}')
    lines.append('')

    if rect:
        lines.append(f'local rect = {{ {rect[0]}, {rect[1]}, {rect[2]}, {rect[3]} }}')
    else:
        lines.append('local rect = nil')
    lines.append('')

    lines.append('return table.freeze({')
    lines.append(f'\tname = "{room_name}",')
    lines.append('\tsprites = sprites,')
    lines.append('\telements = elements,')
    lines.append('\troomdata = roomdata,')
    lines.append('\trect = rect,')
    lines.append('})')
    lines.append('')

    with open(out_path, 'w') as f:
        f.write('\n'.join(lines))

    return len(sprites), total_rle_bytes


if __name__ == '__main__':
    if len(sys.argv) < 5:
        print(f"Usage: {sys.argv[0]} <room_name> <extract_dir> <template.json> <output.luau> [cross_cast_dir...]")
        sys.exit(1)

    room_name = sys.argv[1]
    extract_dir = sys.argv[2]
    template_path = sys.argv[3]
    out_path = sys.argv[4]
    cross_dirs = sys.argv[5:] if len(sys.argv) > 5 else None

    pack = build_room_pack(room_name, extract_dir, template_path, cross_dirs)
    count, size = generate_luau_module(pack, out_path)
    print(f"Generated {out_path}: {count} sprites, {size} bytes RLE")
