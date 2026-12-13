#!/usr/bin/env python3
"""
Extract cast members (bitmaps, text, palettes) from Macromedia Director CCT/CXT files.
Uses mmap chunk for correct resource mapping and .room templates for bitmap dimensions.
"""
import struct
import json
import sys
import os
import re
import zlib


def parse_xfir(data):
    """Parse XFIR (little-endian RIFX) chunk list for quick scanning."""
    magic = data[:4]
    if magic not in (b'XFIR', b'RIFX'):
        raise ValueError(f"Unknown magic: {magic}")
    be = magic == b'RIFX'
    endian = '>' if be else '<'

    offset = 12
    chunks = []
    while offset < len(data) - 8:
        tag_raw = data[offset:offset+4]
        tag = tag_raw.decode('ascii', errors='replace') if be else tag_raw[::-1].decode('ascii', errors='replace')
        size = struct.unpack(endian + 'I', data[offset+4:offset+8])[0]
        chunks.append({
            'tag': tag, 'size': size,
            'offset': offset + 8, 'idx': len(chunks),
        })
        offset += 8 + size
        if size % 2 == 1:
            offset += 1
    return chunks, endian, be


def parse_mmap(data, chunks):
    """Parse mmap to build mmap_index -> {tag, size, data_offset}."""
    entries = {}
    for c in chunks:
        if c['tag'] == 'mmap':
            mm = data[c['offset']:c['offset']+c['size']]
            hdr_sz = struct.unpack('<H', mm[0:2])[0]
            entry_sz = struct.unpack('<H', mm[2:4])[0]
            count_alloc = struct.unpack('<I', mm[4:8])[0]
            for i in range(count_alloc):
                eo = hdr_sz + i * entry_sz
                if eo + entry_sz > len(mm):
                    break
                etag = mm[eo:eo+4][::-1].decode('ascii', errors='replace')
                esz = struct.unpack('<I', mm[eo+4:eo+8])[0]
                eoff = struct.unpack('<I', mm[eo+8:eo+12])[0]
                if esz > 0 and eoff > 0:
                    entries[i] = {'tag': etag, 'size': esz, 'data_offset': eoff + 8}
            break
    return entries


def parse_key_star(data, chunks):
    """Parse KEY* resource map. Returns [(mmap_idx, cast_id, tag), ...]."""
    entries = []
    for c in chunks:
        if c['tag'] == 'KEY*':
            kd = data[c['offset']:c['offset']+c['size']]
            used = struct.unpack('<I', kd[8:12])[0]
            pos = 12
            for _ in range(used):
                if pos + 12 > c['size']:
                    break
                ci = struct.unpack('<I', kd[pos:pos+4])[0]
                mid = struct.unpack('<I', kd[pos+4:pos+8])[0]
                tag = kd[pos+8:pos+12][::-1].decode('ascii', errors='replace')
                entries.append((ci, mid, tag))
                pos += 12
            break
    return entries


def parse_cast_members(data, chunks, key_entries, mmap_entries=None):
    """Parse CASt chunks to get member names, types, and bitmap dimensions from common section."""
    type_map = {
        0: 'Null', 1: 'Bitmap', 2: 'FilmLoop', 3: 'Field',
        4: 'Palette', 6: 'Script', 7: 'RichText', 8: 'Transition',
        11: 'Palette', 12: 'Text',
    }

    # Build reverse lookup from data_offset to mmap index
    offset_to_mmap = {}
    if mmap_entries:
        for idx, e in mmap_entries.items():
            offset_to_mmap[e['data_offset']] = idx

    cast_chunks = [c for c in chunks if c['tag'] == 'CASt']
    members = {}

    for slot, cc in enumerate(cast_chunks):
        o = cc['offset']
        s = cc['size']
        m = data[o:o+s]
        if len(m) < 12:
            continue
        mem_type = struct.unpack('>I', m[0:4])[0]
        spec_len = struct.unpack('>I', m[4:8])[0]
        common_len = struct.unpack('>I', m[8:12])[0]

        name = ''
        spec = m[12:12+spec_len]
        for pos in range(max(8, len(spec) - 80), len(spec) - 1):
            nlen = spec[pos]
            if 1 <= nlen <= 60 and pos + 1 + nlen <= len(spec):
                candidate = spec[pos+1:pos+1+nlen]
                if all(32 <= b < 127 for b in candidate):
                    name = candidate.decode('ascii')
                    break

        cast_id = offset_to_mmap.get(o, slot)
        entry = {
            'name': name,
            'type': type_map.get(mem_type, f'Type_{mem_type}'),
            'type_id': mem_type,
            'cast_id': cast_id,
            'slot': slot,
        }

        if mem_type == 1 and common_len >= 24:
            common = m[12+spec_len:12+spec_len+common_len]
            entry['cast_height'] = struct.unpack('>H', common[6:8])[0]
            entry['cast_width'] = struct.unpack('>H', common[8:10])[0]
            entry['cast_bit_depth'] = common[23]
            if common_len >= 22:
                entry['regY'] = struct.unpack('>h', common[18:20])[0]
                entry['regX'] = struct.unpack('>h', common[20:22])[0]

        members[cast_id] = entry
    return members, cast_chunks[0]['offset'] if cast_chunks else 0


def parse_room_template(text):
    """Parse a .room template text, returning element dimensions and room metadata."""
    text = text.replace('\r', ' ').replace('\t', ' ')
    dims = {}
    elements = []
    for em in re.finditer(
        r'\[#member:\s*"([^"]+)"([^\]]*)\]',
        text
    ):
        props = em.group(2)

        def _int(key, default=0):
            m2 = re.search(r'#' + key + r':\s*(-?\d+)', props)
            return int(m2.group(1)) if m2 else default

        def _str(key, default=''):
            m2 = re.search(r'#' + key + r':\s*(?:"([^"]+)"|#(\w+))', props)
            if m2:
                return m2.group(1) or m2.group(2) or default
            return default

        el = {
            'member': em.group(1),
            'media': _str('media', 'bitmap'),
            'locH': _int('locH'),
            'locV': _int('locV'),
            'ink': _int('ink'),
            'blend': _int('blend', 100),
            'width': _int('width'),
            'height': _int('height'),
            'palette': _str('palette'),
            'locZ': _int('locZ'),
            'id': _str('id'),
            'active': _int('Active', 1),
        }
        elements.append(el)
        if el['width'] > 0 and el['height'] > 0:
            dims[el['member']] = (el['width'], el['height'], el['palette'])

    room_name = ''
    nm = re.search(r'<name>\s*"([^"]+)"', text)
    if nm:
        room_name = nm.group(1)

    rect = None
    rm = re.search(r'<rect>\s*\[(-?\d+),\s*(-?\d+),\s*(-?\d+),\s*(-?\d+)\]', text)
    if rm:
        rect = [int(rm.group(i)) for i in range(1, 5)]

    roomdata = {}
    rd = re.search(r'<roomdata>\s*\[(.*?)\]', text, re.DOTALL)
    if rd:
        for kv in re.finditer(r'#(\w+):\s*(-?\d+)', rd.group(1)):
            roomdata[kv.group(1)] = int(kv.group(2))

    return {
        'name': room_name, 'elements': elements, 'dims': dims,
        'rect': rect, 'roomdata': roomdata,
    }


def find_room_templates(data, chunks):
    """Find and parse all .room templates from STXT chunks."""
    templates = []
    for c in chunks:
        if c['tag'] == 'STXT':
            d = data[c['offset']:c['offset']+c['size']]
            if len(d) < 8:
                continue
            text_len = struct.unpack('>I', d[4:8])[0]
            if text_len > 200 and 8 + text_len <= c['size']:
                text = d[8:8+text_len].decode('latin-1', errors='replace')
                if '<room>' in text.replace('\r', ' '):
                    templates.append(parse_room_template(text))
    return templates


def parse_clut(data, offset, size):
    """Parse CLUT palette chunk. Returns [(r,g,b), ...]."""
    d = data[offset:offset+size]
    pal = []
    pos = 0
    while pos + 5 < size and len(pal) < 256:
        r = d[pos]; g = d[pos+2]; b = d[pos+4]
        pal.append((r, g, b))
        pos += 6
    return pal


def make_grayscale_palette():
    return [(i, i, i) for i in range(256)]


def make_system_mac_palette():
    pal = []
    ramp = [0xFF, 0xCC, 0x99, 0x66, 0x33, 0x00]
    for r in ramp:
        for g in ramp:
            for b in ramp:
                pal.append((r, g, b))
    extra = [
        (0xFF, 0x00, 0x00), (0xFF, 0x00, 0x33), (0xFF, 0x00, 0x66),
        (0xFF, 0x00, 0x99), (0xFF, 0x00, 0xCC), (0xFF, 0x00, 0xFF),
        (0xEE, 0x00, 0x00), (0xDD, 0x00, 0x00), (0xBB, 0x00, 0x00),
        (0xAA, 0x00, 0x00), (0x88, 0x00, 0x00), (0x77, 0x00, 0x00),
        (0x55, 0x00, 0x00), (0x44, 0x00, 0x00), (0x22, 0x00, 0x00),
        (0x11, 0x00, 0x00), (0x00, 0xEE, 0x00), (0x00, 0xDD, 0x00),
        (0x00, 0xBB, 0x00), (0x00, 0xAA, 0x00), (0x00, 0x88, 0x00),
        (0x00, 0x77, 0x00), (0x00, 0x55, 0x00), (0x00, 0x44, 0x00),
        (0x00, 0x22, 0x00), (0x00, 0x11, 0x00), (0x00, 0x00, 0xEE),
        (0x00, 0x00, 0xDD), (0x00, 0x00, 0xBB), (0x00, 0x00, 0xAA),
        (0x00, 0x00, 0x88), (0x00, 0x00, 0x77), (0x00, 0x00, 0x55),
        (0x00, 0x00, 0x44), (0x00, 0x00, 0x22), (0x00, 0x00, 0x11),
        (0xEE, 0xEE, 0xEE), (0xDD, 0xDD, 0xDD), (0xBB, 0xBB, 0xBB),
        (0xAA, 0xAA, 0xAA), (0x88, 0x88, 0x88), (0x77, 0x77, 0x77),
        (0x55, 0x55, 0x55), (0x44, 0x44, 0x44), (0x22, 0x22, 0x22),
        (0x11, 0x11, 0x11),
    ]
    for c in extra:
        if len(pal) < 256:
            pal.append(c)
    while len(pal) < 256:
        pal.append((0, 0, 0))
    return pal


def decompress_packbits(bitd, max_out=0):
    """Decompress PackBits RLE data. Returns decompressed bytes."""
    out = bytearray()
    pos = 0
    while pos < len(bitd):
        if max_out and len(out) >= max_out:
            break
        ctrl = bitd[pos]; pos += 1
        if ctrl < 128:
            n = ctrl + 1
            out.extend(bitd[pos:pos+n])
            pos += n
        elif ctrl > 128:
            n = 257 - ctrl
            if pos < len(bitd):
                out.extend([bitd[pos]] * n)
                pos += 1
    return bytes(out)


def find_bitmap_dims(decompressed_size, cast_w, cast_h, bit_depth, pixels=None):
    """Find actual bitmap dimensions from decompressed BITD size.
    When pixels are provided, uses row-coherence scoring to pick the correct width.
    Returns (width, height, row_bytes) or None."""

    def calc_row_bytes(w):
        if bit_depth <= 1:
            rb = (w + 7) // 8
        elif bit_depth <= 4:
            rb = (w + 1) // 2
        elif bit_depth <= 8:
            rb = w
        elif bit_depth <= 16:
            rb = w * 2
        elif bit_depth <= 24:
            rb = w * 3
        else:
            rb = w * 4
        if rb % 2 == 1:
            rb += 1
        return rb

    rb = calc_row_bytes(cast_w)
    if rb * cast_h == decompressed_size:
        return cast_w, cast_h, rb

    if rb > 0 and decompressed_size % rb == 0:
        h = decompressed_size // rb
        if h > 0:
            return cast_w, h, rb

    candidates = []
    for w in range(2, min(cast_w + 1, decompressed_size + 1)):
        rb = calc_row_bytes(w)
        if rb == 0:
            continue
        if decompressed_size % rb == 0:
            h = decompressed_size // rb
            if h >= 2 and h <= cast_h:
                candidates.append((w, h, rb))

    if not candidates:
        return None
    if len(candidates) == 1:
        return candidates[0]

    if pixels and len(pixels) >= decompressed_size:
        best = None
        best_score = float('inf')
        for w, h, rb in candidates:
            mid_start = h // 3
            mid_end = 2 * h // 3
            wrap_diff = 0
            mid_diff = 0
            count = 0
            for y in range(mid_start, mid_end):
                rs = y * rb
                if y + 1 < h:
                    wrap_diff += abs(pixels[rs + w - 1] - pixels[(y + 1) * rb])
                    mid_x = w // 2
                    mid_diff += abs(pixels[rs + mid_x] - pixels[rs + mid_x + 1])
                    count += 1
            ratio = wrap_diff / max(mid_diff, 0.01) if count > 0 else float('inf')
            pad_penalty = 0 if w == rb else 0.001
            score = ratio + pad_penalty
            if score < best_score:
                best_score = score
                best = (w, h, rb)
        return best

    cast_aspect = cast_w / max(cast_h, 1)
    best = None
    best_score = float('inf')
    for w, h, rb in candidates:
        aspect = w / max(h, 1)
        score = abs(aspect - cast_aspect) * 100 + abs(w - cast_w) + abs(h - cast_h)
        if score < best_score:
            best_score = score
            best = (w, h, rb)
    return best


def decode_bitd(data, offset, size, width, height, bit_depth):
    """Decode BITD chunk with PackBits RLE. Returns (pixels, row_bytes, actual_w, actual_h) or None."""
    bitd = data[offset:offset+size]
    if width <= 0 or height <= 0:
        return None
    if bit_depth == 0:
        bit_depth = 8

    if bit_depth <= 1:
        row_bytes = (width + 7) // 8
    elif bit_depth <= 4:
        row_bytes = (width + 1) // 2
    elif bit_depth <= 8:
        row_bytes = width
    elif bit_depth <= 16:
        row_bytes = width * 2
    elif bit_depth <= 24:
        row_bytes = width * 3
    else:
        row_bytes = width * 4

    if row_bytes % 2 == 1:
        row_bytes += 1

    total = row_bytes * height

    if size >= total:
        return bitd[:total], row_bytes, width, height

    # Decompress
    out = decompress_packbits(bitd)

    if len(out) >= total:
        return bytes(out[:total]), row_bytes, width, height

    # Decompressed size doesn't match CASt dimensions — bitmap is trimmed
    dims = find_bitmap_dims(len(out), width, height, bit_depth, pixels=out)
    if dims:
        actual_w, actual_h, actual_rb = dims
        actual_total = actual_rb * actual_h
        while len(out) < actual_total:
            out += b'\x00'
        return bytes(out[:actual_total]), actual_rb, actual_w, actual_h

    # Last resort: pad to expected size
    while len(out) < total:
        out += b'\x00'
    return bytes(out[:total]), row_bytes, width, height


def write_png(path, pixels, w, h, bpp, row_bytes, palette=None):
    """Write PNG from raw pixel data."""
    def chunk(ctype, cdata):
        c = ctype + cdata
        return struct.pack('>I', len(cdata)) + c + struct.pack('>I', zlib.crc32(c) & 0xffffffff)

    buf = b'\x89PNG\r\n\x1a\n'

    if bpp <= 8 and palette:
        buf += chunk(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 3, 0, 0, 0))
        plte = b''.join(bytes(c) for c in palette[:256])
        while len(plte) < 768:
            plte += b'\x00\x00\x00'
        buf += chunk(b'PLTE', plte)
        # Mark palette index 0 (Director background color) as fully transparent
        buf += chunk(b'tRNS', b'\x00')
        rows = b''
        for y in range(h):
            rows += b'\x00'
            rs = y * row_bytes
            if bpp == 8:
                row = pixels[rs:rs+w]
                if len(row) < w:
                    row += b'\x00' * (w - len(row))
                rows += row
            elif bpp == 1:
                for x in range(w):
                    bi = rs + x // 8
                    rows += bytes([(pixels[bi] >> (7 - x % 8)) & 1] if bi < len(pixels) else [0])
            elif bpp == 4:
                for x in range(w):
                    bi = rs + x // 2
                    if bi < len(pixels):
                        rows += bytes([(pixels[bi] >> 4) & 0xf] if x % 2 == 0 else [pixels[bi] & 0xf])
                    else:
                        rows += b'\x00'
        buf += chunk(b'IDAT', zlib.compress(rows))
    elif bpp == 16:
        buf += chunk(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 2, 0, 0, 0))
        rows = b''
        for y in range(h):
            rows += b'\x00'
            rs = y * row_bytes
            for x in range(w):
                po = rs + x * 2
                if po + 1 < len(pixels):
                    v = struct.unpack('>H', pixels[po:po+2])[0]
                    rows += bytes([((v >> 10) & 0x1f) * 255 // 31, ((v >> 5) & 0x1f) * 255 // 31, (v & 0x1f) * 255 // 31])
                else:
                    rows += b'\x00\x00\x00'
        buf += chunk(b'IDAT', zlib.compress(rows))
    elif bpp in (24, 32):
        ct = 2 if bpp == 24 else 6
        buf += chunk(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, ct, 0, 0, 0))
        bppb = bpp // 8
        rows = b''
        for y in range(h):
            rows += b'\x00'
            rs = y * row_bytes
            row = pixels[rs:rs+w*bppb]
            if len(row) < w * bppb:
                row += b'\x00' * (w * bppb - len(row))
            rows += row
        buf += chunk(b'IDAT', zlib.compress(rows))
    else:
        buf += chunk(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 0, 0, 0, 0))
        rows = b''
        for y in range(h):
            rows += b'\x00'
            rs = y * row_bytes
            row = pixels[rs:rs+w]
            if len(row) < w:
                row += b'\x00' * (w - len(row))
            rows += row
        buf += chunk(b'IDAT', zlib.compress(rows))

    buf += chunk(b'IEND', b'')
    with open(path, 'wb') as f:
        f.write(buf)
    return True


MEMBER_RESOURCE_TAGS = ("BITD", "CLUT", "STXT", "THUM", "ALFA")


def extract_cct(filepath, outdir):
    """Extract all members from a CCT file."""
    with open(filepath, 'rb') as f:
        data = f.read()

    os.makedirs(outdir, exist_ok=True)
    chunks, endian, be = parse_xfir(data)
    mmap_entries = parse_mmap(data, chunks)
    key_entries = parse_key_star(data, chunks)
    members, base_id = parse_cast_members(data, chunks, key_entries, mmap_entries)

    # Build cast_id -> mmap-based resources
    cast_res = {}
    for ci, mid, tag in key_entries:
        # mmap indices >= 1024 are ordinary member ids in large casts (hh_people_1 has
        # 1673 members); only cast-level resources (CAS*, Lctx, ...) must be skipped.
        if mid >= 1024 and tag not in MEMBER_RESOURCE_TAGS:
            continue
        if ci in mmap_entries:
            cast_res.setdefault(mid, {})[tag] = mmap_entries[ci]

    # Find .room templates
    templates = find_room_templates(data, chunks)
    room_dims = {}
    for t in templates:
        room_dims.update(t['dims'])

    # Build palette name -> palette data
    palettes_by_name = {}
    for cast_id, mem in members.items():
        if mem['type'] == 'Palette':
            res = cast_res.get(cast_id, {})
            # Palette data may be in a CLUT resource or inline
            # Check for CLUT
            # Actually, palette cast members might store their palette data directly
            pass

    # Also parse CLUTs from mmap
    for ci, mid, tag in key_entries:
        if tag == 'CLUT' and ci in mmap_entries:
            e = mmap_entries[ci]
            pal = parse_clut(data, e['data_offset'], e['size'])
            if mid in members:
                palettes_by_name[members[mid]['name']] = pal

    # Also scan for CLUT chunks directly in case some aren't in KEY*
    for c in chunks:
        if c['tag'] == 'CLUT':
            pal = parse_clut(data, c['offset'], c['size'])
            # Store by chunk index for later lookup
            # We'll match by name from KEY*

    # Extract all STXT text
    texts = {}
    for cast_id, mem in members.items():
        if mem['type'] in ('Field', 'Text', 'RichText'):
            res = cast_res.get(cast_id, {})
            stxt = res.get('STXT')
            if stxt:
                d = data[stxt['data_offset']:stxt['data_offset']+stxt['size']]
                if len(d) >= 8:
                    text_len = struct.unpack('>I', d[4:8])[0]
                    if text_len > 0 and 8 + text_len <= stxt['size']:
                        texts[cast_id] = d[8:8+text_len].decode('latin-1', errors='replace')

    grayscale_pal = make_grayscale_palette()
    system_mac_pal = make_system_mac_palette()

    manifest = []
    bmp_count = txt_count = 0

    for cast_id in sorted(members.keys()):
        mem = members[cast_id]
        entry = dict(mem)
        res = cast_res.get(cast_id, {})

        if mem['type'] == 'Bitmap':
            dims = room_dims.get(mem['name'])
            if dims:
                w, h, pal_name = dims
            else:
                w = mem.get('cast_width', 0)
                h = mem.get('cast_height', 0)
                pal_name = ''

            bitd_res = res.get('BITD')
            if bitd_res and w > 0 and h > 0:
                bpp = mem.get('cast_bit_depth', 8) or 8

                # Select palette
                pal = grayscale_pal
                if pal_name == 'grayscale':
                    pal = grayscale_pal
                elif pal_name == 'systemMac':
                    pal = system_mac_pal
                elif pal_name in palettes_by_name:
                    pal = palettes_by_name[pal_name]
                elif palettes_by_name:
                    pal = next(iter(palettes_by_name.values()))

                result = decode_bitd(data, bitd_res['data_offset'], bitd_res['size'], w, h, bpp)
                if result:
                    pixels, rb, actual_w, actual_h = result
                    safe = (mem['name'] or f'member_{mem["slot"]}').replace('/', '_').replace('\\', '_').replace(' ', '_')
                    fname = f'{safe}.png'
                    fpath = os.path.join(outdir, fname)
                    if write_png(fpath, pixels, actual_w, actual_h, bpp, rb, palette=pal):
                        entry['extracted_file'] = fname
                        entry['width'] = actual_w
                        entry['height'] = actual_h
                        entry['cast_display_width'] = w
                        entry['cast_display_height'] = h
                        entry['bit_depth'] = bpp
                        if actual_w != w or actual_h != h:
                            entry['trimmed'] = True
                        bmp_count += 1

        if cast_id in texts:
            entry['text_content'] = texts[cast_id]
            txt_count += 1

        manifest.append(entry)

    # Save room templates
    for i, t in enumerate(templates):
        tpath = os.path.join(outdir, f'room_template_{t["name"] or i}.json')
        with open(tpath, 'w') as f:
            json.dump(t, f, indent=2)

    # Save all extracted text
    for cast_id, text in texts.items():
        mem = members[cast_id]
        safe = (mem['name'] or f'text_{cast_id}').replace('/', '_').replace('\\', '_').replace(' ', '_')
        tpath = os.path.join(outdir, f'{safe}.txt')
        with open(tpath, 'w') as f:
            f.write(text)

    with open(os.path.join(outdir, 'manifest.json'), 'w') as f:
        json.dump(manifest, f, indent=2)

    return manifest, bmp_count, txt_count, templates


if __name__ == '__main__':
    if len(sys.argv) < 3:
        print(f"Usage: {sys.argv[0]} <input.cct> <output_dir>")
        sys.exit(1)

    manifest, bitmaps, texts, templates = extract_cct(sys.argv[1], sys.argv[2])
    print(f"Extracted {bitmaps} bitmaps, {texts} text members, {len(manifest)} total")
    if templates:
        for t in templates:
            print(f"  Room template: \"{t['name']}\" with {len(t['elements'])} elements")
            if t.get('rect'):
                print(f"    rect={t['rect']} roomdata={t.get('roomdata',{})}")
    print()
    for m in manifest:
        line = f"  [{m.get('cast_id','?'):>3}] {m['type']:10s}"
        if m.get('width'):
            line += f" {m['width']:4d}x{m['height']:<4d} {m.get('bit_depth',0):2d}bpp"
        if m.get('name'):
            line += f' "{m["name"]}"'
        if m.get('extracted_file'):
            line += f" -> {m['extracted_file']}"
        if m.get('text_content'):
            tc = m['text_content'].replace('\r', '\\r').replace('\n', '\\n')
            line += f" text='{tc[:60]}'"
        print(line)
