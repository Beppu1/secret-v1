# Source file-type triage — primary and fallback checkpoints

## Primary Google Drive archive

`source_archive/primary_release7_probe/` has 388 files / 2,053,879 bytes including its machine-readable ledgers and notes:

| Extension | Count | Bytes | Interpretation |
|---|---:|---:|---|
| `.ls` | 383 | 1,811,935 | Decompiled Lingo scripts; logic, references, some embedded textual behavior data |
| `.tsv` | 4 | 239,764 | Acquisition and source-inventory records; not game assets |
| `.txt` | 1 | 2,180 | Crawl notes; not game assets |

No original-format bitmap, sound, Director movie/cast, standalone `.room`, `.props`, or `.window` files are in this primary archive. Animation behavior appears in Lingo, but original frame payloads and full cast/timeline data do not. The absence of `.room` files did not prove no room data existed inside binary casts; the supplemental fallback casts have now been inspected separately (see `FALLBACK_ROOM_SOURCE_REPORT.md`).

## Existing project tree (excluding `.git`)

| Extension | Count | Bytes | Interpretation |
|---|---:|---:|---|
| `.luau` | 87 | 6,019,029 | Application code and embedded RLE atlas/font payloads; payload provenance and source-pixel equality are not yet verified |
| `.ls` | 383 | 1,811,935 | Primary decompiled scripts |
| `.md` | 15 | 191,745 | Reports and project documentation |
| `.py` | 6 | 142,759 | Local tooling/tests |
| `.mjs` | 1 | 77,511 | Asset extraction/packing tool; referenced decoder source is not present in the current archive |
| `.tsv` | 4 | 239,764 | Primary acquisition/source ledgers |
| `.json` | 1 | 676 | Rojo project mapping |
| `.toml` | 2 | 248 | Lint/style configuration |
| `.txt` | 1 | 2,180 | Crawl notes |
| no extension | 1 | 329 | `.gitignore` |
| **Total** | **501** | **8,486,176** | Excludes `.git` and ignored/unavailable prior work products |

## Initial build consequence

Do not treat the existing atlas packs, current public-room heightmaps, or procedural draw paths as original room assets. The root/`Finished` fallback casts are now byte-verified, and selected embedded templates have been indexed and partially rendered. Use only those source-backed template facts; keep the runtime room mapping, walkable geometry, and pixel correspondence unresolved. A packed or uploaded sprite remains `PENDING UPLOAD` and source-unverified until its pixels are compared against the corresponding original member.

## Supplemental fallback checkpoint

The fallback root/`Finished` acquisition contains 75 verified files totaling 22,344,286 bytes. Selected casts expose eight `.room` templates across `cinema`, `park`, `pool`, `terrace`, and `theater`. The full source-to-runtime mapping and recursive inventory remain open; details and counts are in `FALLBACK_ROOM_SOURCE_REPORT.md`.

A separate user-provided Drive dump folder reported 228 direct items; its unfiltered response was truncated. Targeted queries acquired 34 selected room/lobby/cinema preview GIFs, all size/MD5-verified at 108×73 and one frame. Five selected images are embedded as Navigator reference art only; none is a full-resolution room asset or geometry source. See `PUBLIC_ROOM_DRIVE_ASSET_INSPECTION.md`.
