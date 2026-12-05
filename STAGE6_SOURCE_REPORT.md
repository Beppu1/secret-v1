# Stage 6 source report — 2026-11-28 checkpoint

**Evidence availability:** `source_archive/` and `workspace_processed/` are intentionally Git-ignored to avoid publishing copyrighted source assets and extracted binaries. Paths below identify evidence retained in the local verified audit workspace; this PR contains the narrative findings, not those game-content files or derived binary dumps.

## Gate summary

| Gate | Current status | Finding |
|---|---|---|
| **S1 — Drive acquisition and byte checks** | **VERIFIED** | All 75 Drive files match the local archive by relative path, size, and MD5 (22,344,286 bytes). Rechecked at this checkpoint. |
| **S2 — Embedded-content audit** | **PARTIAL / NOT COMPLETE** | The 80 `SCRF` payloads parse as score-reference/index tables under a local schema and direct byte checks; they are not Lingo source. Raw Lnam/LctX/XTRl, Shape fields, selected metadata, and the two linked PFR1 fonts now have targeted audits, but script linkage, sound decoding, score semantics, font-renderer equivalence, and other proprietary content remain unresolved. |
| **S3 — Source identity and variant** | **WORKING VARIANT SELECTED; BUILD/LOCALE UNKNOWN** | Per the user, carry `Finished/habbo.dir` and the Finished CCTs it references into remaining S3/S4 work. This selection is not proof of the target Habbo build or locale. Drive folder creation-time status remains **UNKNOWN** and is excluded from period inference. |
| **S4 — Source-to-current-target comparison** | **INITIAL DIAGNOSTICS ONLY / NOT COMPLETE** | Source bitmap dimensions and candidate atlas pixels/registration were checked; the separate Volter PFR1-to-atlas check is inconclusive. Exact and matte-normalized pixel hits do not sign off mapping, normalization, registration equivalence, composite art, offsets, animation, behavior, or room-level coverage. |
| **Stage 6.0 damage assessment** | **NOT STARTED** | Source gates are not complete. No room code, product asset, or game behavior was changed in this pass. |

Google Drive remains the sole source of game-content evidence. ProjectorRays and LibreShockwave are tools only. The second decoder operated on a manifest-verified copy under `workspace_processed/`; the originals in `source_archive/google_drive_source/` were not edited. Earlier room-work observations and historical port-report claims are not accepted as evidence for this redo. Existing product files were examined only as the current comparison target.

## S1 — Drive acquisition and reconciliation

**Status: VERIFIED for file transfer and byte-level inventory.**

- The supplied Drive folder lists 38 root entries (37 files plus `Finished/`) and 38 files inside `Finished/`: **75 files** total, **22,344,286 payload bytes**.
- The local source tree has an exact relative-path set match. All 75 file sizes and Drive MD5s match; local SHA-256 values are recorded. A fresh read-only recheck on 2026-11-28 found **zero mismatches** in both the source archive and the LibreShockwave working copy.
- Drive reports `modified_time` 2005-05-17 for all 75 files. This is Drive metadata, not proof of the target client build or period.
- Drive folder creation-time status: **UNKNOWN**, per user direction. It is not used as client-period evidence.
- The source contains 36 `.cst`, 36 `.cct`, two `.dir`, and one `.dcr` files; all begin with `XFIR`.

Evidence:

- Drive/local size, MD5, and SHA-256 manifest (`source_archive/google_drive_source_manifest.tsv`)
- Per-file inventory (`source_archive/google_drive_inventory.tsv`)
- Directory tree (`source_archive/google_drive_tree.txt`)

## S2 — Containers and embedded content

**Status: outer parsing and partial asset extraction complete; semantic audit remains open.** A clean container parse is not evidence that all embedded data has been interpreted.

### ProjectorRays baseline — retained

The verified `projectorrays@1.1.1` run covered all 75 files after checking each against the S1 manifest. ProjectorRays accepted 75/75 with zero parse exceptions and extracted **32,568 chunks**, **14,629 JSON-serializable chunk records**, and **14,252 cast-member records**. `dumpScripts()` returned zero script contexts, Lingo scripts, Lingo characters, and bytecode characters.

The cast inventory contains **392 type-11 Script members**—196 per root/Finished set. All have `script_id=0` and empty source text. The ProjectorRays inventory and `KEY*` maps across the 75 Drive files expose **zero `Lscr` chunks and zero `Lscr` references**, alongside three `LctX` and three `Lnam` chunks. This means no direct Lingo bytecode is exposed in the parsed inventory; it does not prove scripts are absent from an original client, excluded dependency, or unparsed proprietary resource. The two `.dir` files contain **80 raw `SCRF` chunks** (40 each; **90,372 bytes** total). A narrow read-only decode, using the locally available `Shockky` `ScoreReferenceResource` parser source as a field-schema reference and cross-checking each payload against its Drive-file slice, identifies these as score-reference/index tables rather than Lingo source. Exact runtime linkage and any relationship between these tables and the 392 Script members remain unverified.

All 80 `SCRF` payloads have a 24-byte header followed by six-byte `(short number, int castMapPtrId)` entries; the primary entry count agrees with the length-derived count in every chunk (14,742 records total), and all observed nonempty tables follow the same sequential pair pattern. The second 32-bit header word is `1` rather than `0` in the four empty tables at sections 26 and 27 (root and Finished); the format-reference parser reads but ignores that word. The `KEY*` maps in the two `.dir` files map `SCRF` sections 26–65 to cast IDs 1024–1063. These are index/reference records, not decompiled code.

| Member / chunk category | Count across the supplied set | Current interpretation |
|---|---:|---|
| Bitmap cast members / `BITD` chunks | 12,382 | Raw chunks retained by ProjectorRays; decoded to PNG by LibreShockwave, but not visually signed off. |
| Text cast members / `STXT` chunks | 940 | Text decoded by LibreShockwave; content has not been reviewed exhaustively. |
| Palette members / `CLUT` chunks | 512 | Palette tables exported; pixel/palette equivalence not signed off. |
| Sound members | 6 | Three unique sounds duplicated across root/Finished; `sndH`/`sndS` sample payloads are nonempty, but no successful audio decode. |
| Shape members | 16 | Raw Shape-specific fields and source-byte slices were audited (17-byte records; five unique payloads); rendering and flag/color semantics remain unresolved. |
| Script members | 392 | No direct `Lscr` chunks/KEY references in the parsed 75-file inventory; all members have `script_id=0` and empty source text. Script presence/semantics remain unresolved beyond that source-bound finding. |
| Type-15 Xtra members | 4 | Root/Finished copies of interface members `v`/`vb`; linked XMED records identify two Volter PFR1 fonts, but renderer/product-atlas equivalence is unresolved. |
| `SCRF` chunks in the two `.dir` files | 80 / 90,372 bytes | Decoded as `(short number, int castMapPtrId)` score-reference/index records under the local parser schema; runtime linkage is not verified. |

Other ProjectorRays chunk totals include 3,584 `Thum`, 138 `ALFA`, six `snd ` (zero payload bytes), six `sndH` (600 bytes), and six `sndS` (374,440 bytes). The common archive-signature scan found no ZIP/RAR/7z/gzip/bzip2/xz/zstd/CAB/CPIO/LZIP/TAR signatures; this limited scan does not establish that proprietary payloads are understood.

ProjectorRays reserialization is not source-preserving: 74 rewrites passed only a chunk-count/key-set reparse check, while **81 chunk payloads differ**. The `Finished/temp0000.dcr` rewrite is quarantined because its original 6,874-byte `ILS ` chunk was lost/replaced in the rewrite. Never substitute ProjectorRays rewrites for the Drive originals.

Canonical ProjectorRays evidence remains under `workspace_processed/projectorrays_decompile_verified/` (`workspace_processed/projectorrays_decompile_verified/`), including summary (`workspace_processed/projectorrays_decompile_verified/summary.md`), per-file results (`workspace_processed/projectorrays_decompile_verified/file_manifest.tsv`), chunk inventory (`workspace_processed/projectorrays_decompile_verified/chunk_inventory.tsv`), cast-member inventory (`workspace_processed/projectorrays_decompile_verified/cast_member_inventory.tsv`), and archive-signature scan (`workspace_processed/projectorrays_decompile_verified/archive_signature_scan.json`).

### LibreShockwave second-decoder pass — copies only

The user authorized a second decoder only on copies of this Drive folder. LibreShockwave was built from commit `02e65e8417be1f361d6a199d5c8fa6d24de21f4f` with local zlib enabled; Qt was absent, so the debugger target was disabled. Both `libreshockwave_asset_extractor` and `libreshockwave_probe` built successfully. GCC emitted a warning in its audio converter, so audio output is not treated as validated.

The complete 75-file folder was copied to `workspace_processed/libreshockwave_input_copy/` (`workspace_processed/libreshockwave_input_copy/`) and verified against the S1 manifest before processing. The source archive was rechecked afterward and remains unchanged. LibreShockwave's recursive probe reported **75 files, 0 skipped, 0 failed, 22,344,286 bytes, 14,252 cast members, and 0 scripts**. Its asset extractor processed 37 root files and 38 `Finished/` files with zero reported per-file extraction errors; it also returned zero decompiled scripts.

| Output directory | Inputs | Cast members | PNGs | Text files | WAV files | Palettes | `raw_chunks/*.bin` files | Reported extraction errors |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `libreshockwave_root_output/` | 37 | 7,126 | 6,191 | 470 | 3 | 256 | 8,573 | 0 |
| `libreshockwave_finished_output/` | 38 | 7,126 | 6,191 | 470 | 3 | 256 | 8,499 | 0 |

Across the two outputs, all **12,382 PNGs** pass PNG signature, CRC, RGBA8 dimensions, and decompression checks; there were zero invalid PNGs and 1,880 distinct dimensions. This validates output-file structure, not source-to-target visual fidelity. The raw `.bin` figures are cast-linked output files and may include references/duplicates; they are not counts of unique source chunks.

The six exported WAV files are each 44 bytes with a zero-byte `data` segment. The empty output is explained by the extraction path, not by absence of source audio: all six linked `snd ` payloads are zero bytes, while the linked 100-byte `sndH` headers and nonempty `sndS` sample payloads are separate. LibreShockwave dispatches `snd ` to `SoundChunk`, but leaves `sndH`/`sndS` as `RawChunk`; `SoundChunk::read` returns an empty object for the zero-byte `snd ` payload, and the extractor writes a 44-byte empty WAV rather than assembling the raw chunks. All 18 source sound chunks match the Drive slices, ProjectorRays payloads, and LibreShockwave raw exports. The three unique `sndS` payloads total 187,220 bytes (374,440 bytes including the byte-identical Finished copies); candidate `sndH` length fields match the linked `sndS` byte lengths, but the sample/codec layout has not been independently decoded. Do not treat the WAV shells as audio assets. Shape raw fields are now recorded but not rendered or semantically signed off; the linked XMED fonts parse as PFR1, but their current product-atlas comparison remains inconclusive; movie-score and other proprietary payload semantics remain incomplete. Neither ProjectorRays nor LibreShockwave produced `.ls` or `.lsasm` files.

LibreShockwave's 33,473 probe chunk count differs from ProjectorRays' 32,568 by **905 net chunks**. Reconciliation: LibreShockwave counts 906 active `junk` map entries that ProjectorRays excludes, while its Afterburner loader skips the one `ILS ` resource in `Finished/temp0000.dcr` that ProjectorRays inventories: `32,568 + 906 - 1 = 33,473`. This explains the counter delta; it does not close the semantic-content gaps.

Audit artifacts:

- Combined decoder reconciliation and validation results (`workspace_processed/libreshockwave_runs/decoder_reconciliation.json`)
- Root extraction summary (`workspace_processed/libreshockwave_root_output/libreshockwave_summary.tsv`)
- Finished extraction summary (`workspace_processed/libreshockwave_finished_output/libreshockwave_summary.tsv`)
- LibreShockwave root and Finished run logs (`workspace_processed/libreshockwave_runs/root_run.log`) and Finished run log (`workspace_processed/libreshockwave_runs/finished_run.log`)
- LibreShockwave probe summary (`workspace_processed/libreshockwave_runs/director_probe.log`) and per-file probe log (`workspace_processed/libreshockwave_runs/director_probe_verbose.log`)
- Decoded `SCRF` structure and source-byte reconciliation (`workspace_processed/libreshockwave_runs/scrf_structure.json`), per-chunk table (`workspace_processed/libreshockwave_runs/scrf_structure.tsv`), and 14,742 decoded entries (`workspace_processed/libreshockwave_runs/scrf_decoded_entries.tsv`)
- Script/Lscr presence census (`workspace_processed/libreshockwave_runs/script_chunk_presence.json`) and per-file inventory (`workspace_processed/libreshockwave_runs/script_chunk_presence.tsv`)
- Sound source/raw/WAV reconciliation (`workspace_processed/libreshockwave_runs/sound_handling_reconciliation.json`) and per-chunk inventory (`workspace_processed/libreshockwave_runs/sound_raw_inventory.tsv`)
- All-file counter reconciliation (`workspace_processed/libreshockwave_runs/chunk_count_reconciliation.json`) and per-file results (`workspace_processed/libreshockwave_runs/chunk_count_reconciliation.tsv`)
- Reproducible read-only audit script: analyze_stage6_followups.py (`workspace_processed/libreshockwave_runs/analyze_stage6_followups.py`)

Note: the upstream asset-extractor summary header spells the last field `terrors`; its row values are the error counts and are zero. The locally available `Shockky` parser source was inspected only as a format-schema reference; no third full-file decoder was run.

### Targeted byte, metadata, geometry, and font follow-ups

A read-only reconciliation now covers all **32,568** ProjectorRays chunk records. **32,554** conventional `mmap` payloads match their Drive source slices byte-for-byte. For the Afterburner `Finished/temp0000.dcr`, the decompressed 6,874-byte `ILS ` resource, its 11 contained resources, and the external zlib-compressed `VERS` resource (13 logical payloads total) match. The remaining `FXmp` item is a 4-byte source font-map token versus a 7,720-byte ProjectorRays expansion; equivalence was not checked. This is a source-byte audit, not a semantic-completeness claim. See `source_chunk_byte_reconciliation.json` and `.tsv` under `workspace_processed/libreshockwave_runs/`.

The formal raw metadata audit found:

- The bounded raw `Lnam` parse has 150 names in root `habbo.dir` and 160 in both `Finished/habbo.dir` and `Finished/temp0000.dcr` (the latter two payloads are identical). Do not rely on the initially exposed ProjectorRays `chunk_json` Lnam semantic fields; their direct raw parse had implausible header values.
- Three `LctX` payloads are identical (108 bytes; SHA-256 `1376fe07f4bdc2ec47a7022ea2612af01a80de6c98c3e02cc025a15a0d214975`); the inspected layout has 25 event-handler name indices set to `-1` and one item with resource index `-1`. This narrows visible Lingo linkage but does not prove scripts are absent.
- Three `XTRl` payloads are identical (631 bytes; SHA-256 `2fe10bfc047f5019e61864bee733a553c5b377230fe3bf4f1f6a4ee1764a163e`) and expose dependency strings including `Font Asset.x32` and `Font Xtra.x32`. The audited small-metadata inventory also counts `FCOL` (2), `GRID` (2), `ILS ` (1), `PUBL` (2), `Sord` (3), `VWFI` (3), and `VWLB` (3); counts do not imply semantic decoding.
- The 16 type-8 Shape members contain 17-byte Shape-specific records across five unique payloads; all available source slices match. All audited shape codes are `1`, mapped as Rectangle by both inspected local schemas. The resulting raw dimensions are `skyleft_shape` 720×54, `skyright_shape` 390×304, `box` 720×53, `exitshape` 57×57, and `dooredmask` 14×13. These are raw-field findings only: rendering and flag/color meaning are not signed off, and the separate code-4/code-8 Line mapping disagreement remains unresolved.
- The four type-15 members are root/Finished copies of interface Xtras `v` and `vb`, not unknown types. Their four XMED links are two duplicate copies each of two source payloads: `Volter_400_000` (11,562 bytes; SHA-256 `e21be91e6907ac2d9d16731e41efd99ad6ea0aa5b18741fd227e4ee37a84f49c`) and `Volter_700_000` (11,143 bytes; SHA-256 `6ed73e403a94be8d0f18b27c1b898bbc46d9e2e2cd2dd1b7c21337a427d05ec3`). The local PFR1 parser reads 224 outline glyphs and no embedded bitmaps in each. Against the current 9px `volter_font` atlas, the local LibreShockwave rasterizer yields exact binary-mask windows for **2 of 188 nonempty printable-ASCII glyphs**, and advances match for **147 of 188**; two zero-width space rectangles were excluded from pixel comparison. This strict diagnostic does not exercise Director's original Xtra renderer, baseline/hinting, or the five extended symbols, so it does not sign off target equivalence or prove the product font incorrect. Full rows are in `volter_pfr_to_atlas_comparison.json`; the source parse and raster outputs are retained alongside it.
- Three `VWSC` resources are byte-identical 64-byte payloads; framing has 20-, 4-, and 0-byte entries. The local score-parser candidate fields (zero frames and 1006 channels) remain implausible, so no score/timeline semantics are claimed.

Supporting audit outputs include `script_and_metadata_audit.json`, `shape_cast_audit.json`/`.tsv`, `xtra_xmed_audit.json`/`.tsv`, `vwsc_score_audit.json`, `pfr1_probe.txt`, `pfr1_render_probe.tsv`, and `current_atlas_registration_audit.json` under `workspace_processed/libreshockwave_runs/`. Only the two linked XMED font resources were passed to the existing local PFR1 parser/rasterizer; no third full-file decoder was run.

## S3 — Selected source variant, references, and identity

**Working variant selected by the user: `Finished/habbo.dir` and the Finished CCTs that this movie references.** This is a source-selection decision only; it does not establish a Habbo client build or locale.

- Root `habbo.dir`: 125,558 bytes, MD5 `59720a281e0533059b3ccf77285708de`.
- Selected `Finished/habbo.dir`: 126,818 bytes, MD5 `7a3c864cfb737d97981cd260e161b495`.
- ProjectorRays' `MCsL` record for the selected movie has 39 entries: one internal entry and **38 external references**. Those resolve by file leaf to **37 unique files** in the supplied Drive tree; `fuse_client.cct` is referenced twice under two cast aliases. The reference graph consists of root `.cst` files plus `Finished/hh_furni_special.cct` and `Finished/fuse_client.cct`.
- The selected movie references root `entry.cst` and root `furni_special.cst`, as well as the Finished special-furniture and fuse CCTs. It does **not** reference `Finished/hh_entry_uk.cct` or `Finished/hh_entry_uk2.cct`; `hotelview.cst` is the referenced root cast. The root `habbo.dir` has two unresolved path leaves (`hh_furni_special[1].cst` and `fuse_client[1].cst`); the selected Finished movie's corresponding CCT leaves are present.
- 34 root `.cst` / Finished `.cct` cast pairs are byte-identical by MD5. For those pairs, LibreShockwave's decoded asset outputs are byte-identical after excluding source-path-bearing `file_info.tsv` and `manifest.tsv`. The two non-identical root casts are `entry.cst` and `furni_special.cst`; the two unpaired Finished CCTs are `hh_entry_uk.cct` and `hh_furni_special.cct`. The selected movie uses `entry.cst` (not `hh_entry_uk.cct`) and references both `furni_special.cst` and `hh_furni_special.cct`.

See the selected movie's cast-reference graph (`workspace_processed/libreshockwave_runs/finished_movie_cast_references.tsv`) and root/Finished cast-pair inventory (`workspace_processed/libreshockwave_runs/cast_variant_pairs.tsv`).

The selected movie parses as Director version `1858` (the ProjectorRays mapping corresponds to Director file-format version 10.0), with a 640×480 stage and tempo 30; these are not a Habbo build ID. `Finished/habbo.dir` contains a 12-byte `VERS` payload (`00 02 00 01 00 0a 00 00 00 00 00 bc`) that remains uninterpreted, and its `FXmp` contains a Director MX 2004 font-mapping table/copyright. Neither establishes a Habbo build. The selected graph includes `uk_patch.cst`, and root `entry.cst` has UK-labelled assets, which indicates UK-associated content but does not prove the target locale. Text-export `<date>` tags were observed between 2002-12-17 and 2005-02-16; they are asset metadata, not an authoritative compile/build date. Drive modification dates, the `v7 Unprotected` path label, cast filenames, and embedded authoring text are not used to infer the target build/locale. Drive folder creation-time status remains **UNKNOWN**. **Habbo build UNKNOWN; target locale UNKNOWN.** See source identity diagnostics (`workspace_processed/libreshockwave_runs/source_identity_probe.json`).

### Targeted cast-variant comparison

Read-only SHA-256 comparisons grouped LibreShockwave's bitmap/text/palette/sound outputs by member ID, type, and name; raw chunks were compared separately. These diagnostics show exactly where the unreferenced `hh_entry_uk` candidates differ, but do not establish the correct locale or replace the user's selected `entry.cst` reference.

| Root cast | Finished comparison cast | Member metadata | Decoded visible outputs | Raw-chunk differences |
|---|---|---|---|---|
| `entry.cst` | `hh_entry_uk.cct` | All 46 member records match | Only member 15 (`Habbo UK tower`) bitmap differs | 3 entries on each side: member 14 `Thum`, member 15 `BITD` and `Thum` |
| `entry.cst` | `hh_entry_uk2.cct` | All 46 member records match | Only member 15 (`Habbo UK tower`) bitmap differs | 9 entries on each side: member 15 `BITD`/`Thum`, plus `Thum` at members 16, 17, and 21–25 |
| `hotelview.cst` | `hh_entry_uk2.cct` | All 46 member records and source bytes match | All 36 bitmap/text/palette/sound output groups match | All 72 raw chunk outputs match |
| `furni_special.cst` | `hh_furni_special.cct` | All 490 member records match | All 462 bitmap/text/palette/sound output groups match | Finished's 495 raw chunks match; root has 74 additional `Thum` chunks |

Full hashed output and raw-chunk details: cast-variant content reconciliation (`workspace_processed/libreshockwave_runs/cast_variant_content_reconciliation.json`). The variants remain content comparisons only; selection of `Finished/habbo.dir` and its referenced `entry.cst` remains in effect, and build/locale remain **UNKNOWN**.

## S4 — Initial comparison against current product assets

**Status: partial diagnostics only; not an S4 sign-off.** Read-only comparisons used bitmap PNGs decoded from the selected `Finished/habbo.dir` reference set and current atlas crops in `src/shared/Assets/`. The selected reference set has 37 unique cast files and 6,595 decoded bitmap outputs; all output PNG dimensions match their inline CASt rectangles. The ten bitmap-sprite atlas groups contain 1,809 sprite rectangles. The separate Volter font atlas, whose glyph rectangles live in `VolterFontMeta.luau`, was also subjected to a targeted printable-ASCII PFR1/raster comparison (reported separately; not included in the sprite counts).

| Existing atlas group | Sprite rectangles | Exact RGBA | White-matte diagnostic | Overlap | Matched under either | Unmatched under both |
|---|---:|---:|---:|---:|---:|---:|
| `avatars` | 829 | 0 | 144 | 0 | 144 | 685 |
| `cat_pages` | 58 | 8 | 14 | 3 | 19 | 39 |
| `furni` | 102 | 0 | 1 | 0 | 1 | 101 |
| `furni_2` | 126 | 0 | 2 | 0 | 2 | 124 |
| `furni_3` | 206 | 0 | 9 | 0 | 9 | 197 |
| `furni_small` | 188 | 0 | 0 | 0 | 0 | 188 |
| `hotel_view` | 21 | 0 | 6 | 0 | 6 | 15 |
| `room_arch` | 43 | 0 | 3 | 0 | 3 | 40 |
| `room_o_matic` | 33 | 0 | 0 | 0 | 0 | 33 |
| `ui_chrome` | 203 | 40 | 88 | 31 | 97 | 106 |
| **Total** | **1,809** | **48** | **267** | **34** | **281** | **1,528** |

The per-atlas table counts unique target rectangles; candidate-row counts differ where multiple source bitmaps share a crop. The geometry/registration follow-up confirms all 6,595 source bitmap PNG dimensions match their inline CASt rectangles (zero mismatches). Exact pixels identify 48 rectangles across 49 source candidates; 48 candidates have equal source-local registration and target atlas anchor. The exception is `ui_chrome/content_ml`, source `interface.cst` member 70 (`dropdown.middle.left`): source-local registration `(3,0)`, target anchor `(0,0)`, delta `(-3,0)`. The white-matte diagnostic identifies 267 rectangles across 322 candidates, of which 119 candidates have equal anchors. Anchor comparisons remain diagnostic only; a differing anchor is not normalized or corrected, and pixel identity does not establish placement equivalence.

The separate font comparison parses `Volter_400_000` and `Volter_700_000` from linked PFR1 XMED but, using the local LibreShockwave rasterizer at nominal height 9, yields exact binary-mask windows for only 2/188 nonempty printable-ASCII target glyphs and matching advances for 147/188. The toolchain does not reproduce/validate the original Director/Xtra rendering, hinting, baseline, or extended-symbol path; the poor strict match therefore blocks equivalence sign-off but does not prove the product atlas is incorrect. Full rows are in `volter_pfr_to_atlas_comparison.json` and `xtra_xmed_audit.json`.

The white-matte test is diagnostic only, not an approved normalization, and may overlap exact matches. Unmatched crops may be composites, recolored/tinted, cropped, transformed, or absent from the selected reference set; they are not labelled incorrect without a defined mapping/normalization. No visual review, semantic anchor/offset/alpha equivalence, animation, score/timing, interactions, audio, room geometry, or room-behavior comparison was completed. The sprite comparison script and results are preserved at `workspace_processed/libreshockwave_runs/compare_current_asset_packs.py` and `current_atlas_drive_comparison.json`; geometry/registration results are in `analyze_stage6_s4_registration.py`, `current_atlas_registration_audit.json`, `current_atlas_registration_matches.tsv`, and `selected_source_bitmap_geometry.tsv` under the same audit directory.

A specific source-mapping gap is now recorded: the existing `HotelView.luau` comments and historical port report cite `hh_entry_uk`/UK assets, while the user-selected `Finished/habbo.dir` references `entry.cst` and does not reference `Finished/hh_entry_uk.cct`. The non-identical `entry.cst` and `hh_entry_uk.cct` have not been reconciled against the current HotelView atlas. Historical “1:1”/locale claims are not accepted as source evidence for this redo. No implementation change was made.

## Stop condition and next work

- S1 is complete.
- S2 remains open: `SCRF` decodes as score-reference/index tables, but its runtime linkage is not validated; the parsed 75-file inventory exposes no `Lscr` chunks or `Lscr` KEY references, while the 392 Script cast members remain without source/bytecode. Sound samples are still undecoded; Shape fields have not been rendered or semantically signed off; VWSC score/timeline semantics, PFR1 renderer equivalence, and other proprietary chunks remain unresolved. This does not establish that scripts are absent from an original client or an unparsed resource.
- S3 carries the user-selected Finished movie/reference graph forward, while target build and locale remain UNKNOWN. Folder creation-time status remains UNKNOWN and excluded from period inference.
- S4 now includes bitmap geometry/registration and a targeted PFR1-to-font-atlas diagnostic, but source-to-product mapping, renderer equivalence, composites, offsets, animation, behavior, and room-level coverage remain incomplete.
- **Do not start the 6.0 damage assessment or room work** until applicable source gates are complete. No room code or product assets were changed in this pass.
- The `SCRF` work was a focused read-only field decode against Drive bytes, using the locally available `Shockky.ScoreReferenceResource` source as a format-schema reference; that implementation was inspected, not executed as a third whole-file decoder. Any additional third-party full-file decoder for remaining script/audio/other semantic gaps still requires user direction; the targeted PFR1 parse used the already-available local library only on linked XMED copies. Preserve the original source and verified working copy.
