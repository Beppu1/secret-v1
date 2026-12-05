# Primary `release7` Google Drive Source Report

**Status:** Phase 0 source inventory and acquisition reconciliation are complete. The public-room implementation gate remains closed: the target-era public-room roster, source-to-room mapping, and per-room acceptance evidence still need review. No room is marked **VERIFIED** by this report.

**Source:** Google Drive folder `release7`, ID `1zOyzttbVZt2amP8dcGRRxmP6hFTK7Bkn`.

## Inventory reconciliation

A fresh root listing returned 55 immediate folders. Direct-child listings were reconciled in three non-overlapping parent groups; each returned without a continuation token. Separate folder-only queries returned no nested folders.

| Parent group | Folders | Listed files | Non-empty files archived and verified | Zero-byte files |
|---|---:|---:|---:|---:|
| Core/system and shared casts, including `hh_room` | 17 | 236 | 234 | 2 |
| Room-specific `hh_room_*` casts | 20 | 65 | 61 | 4 |
| Regional `hh_entry_*` casts | 18 | 88 | 88 | 0 |
| **Total** | **55** | **389** | **383** | **6** |

All 389 listed objects are accounted for in `source_archive/primary_release7_probe/direct_children.tsv`. The 383 non-empty `.ls` files are archived under `source_archive/primary_release7_probe/` and appear in `acquired_files.tsv`. Every archived file passed a local byte-size check against Drive metadata and a Drive MD5 check; local SHA-256 values are also recorded. The verified archive totals **1,811,935 bytes**. The six empty objects have Drive size `0` and the MD5 of empty content; they are inventory entries, not missing non-empty downloads.

The older, unsaved enumeration that reported 393 files is superseded by the current reconciled listing of 389. Because the old listing was not persisted, this correction does not establish that four particular Drive objects were deleted. The current count reconciles exactly as 383 verified non-empty files plus six known zero-byte files. The 1,811,935-byte total also matches the older environment inventory's byte total; this is a consistency check, not independent proof of release provenance.

### Zero-byte inventory

The six zero-byte Drive objects are recorded in `download_blockers.tsv`:

- `hh_interface`: `Cast External ParentScript 122.ls` (`17GdMPh0Zj0qUa056PhA78JzqQj8gDs7r`) and `Cast External ParentScript 94.ls` (`1JqljMKjhE2HMb_8x6RQb3fyeDpg3L6fe`). These are the two user-designated IDs; **do not retry their downloads**.
- `hh_room_den`: `Cast External MovieScript 18.ls` (`1EtJWNLO1uhf4iMKZ-aC4r1YVqhXlepN_`).
- `hh_room_tv_studio_general`: `Cast External MovieScript 9.ls` (`1EC_yUHRuTARIc-SPlVFuGeluKJ21Ql9W`).
- `hh_room_private`: `Cast External MovieScript 44.ls` (`1AqMEwJrqhgJqVmtQDBXYJ8kiYOGlV90b`) and `Cast External ParentScript 26.ls` (`1VKxbW8gNzmRlVXrap_3S89S52m3G0GAP`).

The other two files in `hh_room_private` are non-empty and have now been archived and verified.

## Regional entry casts

All 18 regional entry folders are represented in the complete listing and have all listed files archived and verified:

| Folder | Files | Folder | Files | Folder | Files |
|---|---:|---|---:|---|---:|
| `hh_entry_at` | 6 | `hh_entry_au` | 4 | `hh_entry_ca` | 5 |
| `hh_entry_ch` | 6 | `hh_entry_de` | 4 | `hh_entry_dk` | 5 |
| `hh_entry_es` | 4 | `hh_entry_fi` | 2 | `hh_entry_fr` | 4 |
| `hh_entry_it` | 5 | `hh_entry_jp` | 8 | `hh_entry_nl` | 6 |
| `hh_entry_no` | 6 | `hh_entry_pl` | 5 | `hh_entry_se` | 5 |
| `hh_entry_sg` | 5 | `hh_entry_uk` | 4 | `hh_entry_us` | 4 |
| **Total** | **88** |  |  |  |  |

## Source provenance and limits

- The Drive folder is named `release7`, but no independent build identifier, locale manifest, or release attestation has been established. A static scan found only generic `build`/`release` wording and references to the runtime key `client.version.id`; it did not identify a concrete client build or locale value.
- This archive contains decompiled Lingo `.ls` scripts. It does not provide the Shockwave binary cast resources (`.cst`/`.dcr` bitmap members and palettes), or external text/configuration resources such as `external_variables.txt`, `external_texts.txt`, and `figuredata.txt`. Those remain separate source gaps, not inferred from script presence.
- The historical Stage 6 working-copy audit verified 75 files, but its relationship to this primary Drive `release7` source remains unestablished. Do not treat it as a substitute for this inventory or as provenance proof.

## Public-room gate

The primary listing contains the general `hh_room` engine cast and 20 room-specific `hh_room_*` casts. Their presence does not by itself prove that a room model, map, door position, or public-space roster matches the intended 2005–2006 target. Existing model comments already flag some geometry as later-era candidate data.

Since the primary crawl, a separate fallback investigation acquired and byte-verified root/`Finished` casts and found eight public-room visual templates. A user-provided Drive dump was also inspected: 34 selected 108×73 single-frame room/lobby/cinema preview GIFs passed size and MD5 checks; five visible-content selections now appear only as reference thumbnails in the Navigator. The partial results and remaining gaps are documented in `FALLBACK_ROOM_SOURCE_REPORT.md`, `PUBLIC_ROOM_DRIVE_ASSET_INSPECTION.md`, `PUBLIC_ROOMS_LEDGER.md`, and `MISSING_ASSETS.md`. The ledger tracks the source-directory roster and five runtime candidates, but the exact target roster/build/locale, source-to-runtime aliases, walkable maps, doors, and tile geometry remain unverified. No fallback template is mapped to a runtime model and no room is marked VERIFIED. The fallback acquisition does not change the primary archive inventory or establish that the fallback `release7/` tree is recursively complete.

This prototype phase adds a separate embedded 540×73 atlas containing five 108×73 Drive reference thumbnails for the Navigator detail card, and labels the selected public-room descriptions as prototypes with unverified maps/identity. It does not change runtime heightmaps, door coordinates, furnishing positions, bot spawns, or source evidence. The preview-image association is presentation-only; the thumbnail is not drawn into the live room scene. Continue to keep unresolved source fields explicitly unknown until source-backed geometry, pixel checks, and independent review passes are complete.

## Reproducibility artifacts

All are under `source_archive/primary_release7_probe/`:

- `direct_children.tsv` — reconciled file-level listing, including Drive ID, parent folder, size, MD5, acquisition state, and local SHA-256 where available.
- `direct_child_counts.tsv` — all 55 Drive parent folders and their direct-file counts.
- `download_blockers.tsv` — the six known zero-byte files and their dispositions.
- `crawl_notes.txt` — query groups, totals, count correction, and crawl cautions.
- `acquired_files.tsv` — per-file archive verification manifest.
