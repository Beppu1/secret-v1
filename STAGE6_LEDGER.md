# Stage 6 Ledger

Raw Drive assets and derived extraction outputs remain in the Git-ignored local audit workspace; no game-content binaries are part of this PR. Paths below are evidence references for that workspace.

## Current checkpoint — 2026-11-28

- **Branch:** `arena/41cd6fa9-hablox-v1` (active).
- **Current gate:** S1 is verified; S2 is partially decoded but **NOT COMPLETE**. The 80 `SCRF` chunks parse as score-reference/index tables; targeted raw audits now cover Lnam/LctX/XTRl, Shape fields, selected metadata, and linked PFR1 font payloads. Script linkage, sound decoding, score semantics, Shape rendering/flags, PFR1 renderer-to-atlas equivalence, and other embedded semantics remain open. The user-selected S3/S4 working variant is `Finished/habbo.dir`; target build and locale remain **UNKNOWN**; S4 is still diagnostic only. Stage 6.0 has **not** started.
- **Hard source constraint:** Google Drive is the sole game-content source. The original 75-file copy in `source_archive/google_drive_source/` remains byte-verified and unedited. LibreShockwave operated only on a manifest-verified copy. ProjectorRays outputs are retained.
- **User decisions:** carry `Finished/habbo.dir` and the Finished CCTs it references into remaining S3/S4 work; do not interpret this selection as proof of build or locale; leave Drive folder creation-time status **UNKNOWN** and do not use it as period evidence.

## Gate ledger

| Gate / workstream | Status | Recorded result |
|---|---|---|
| S1 transfer/path/size/MD5 | **VERIFIED** | 75 files, exact relative-path set, 22,344,286 bytes, all sizes and Drive MD5s match. See manifest (`source_archive/google_drive_source_manifest.tsv`), inventory (`source_archive/google_drive_inventory.tsv`), and tree (`source_archive/google_drive_tree.txt`). |
| S2 outer containers | **PARSED** | ProjectorRays parsed 75/75 with zero parse exceptions. LibreShockwave's probe parsed 75/75 with zero skips/failures. The two tools report different chunk totals; the difference is reconciled in decoder reconciliation (`workspace_processed/libreshockwave_runs/decoder_reconciliation.json`). |
| S2 bitmaps/text/palettes | **PARTIAL** | LibreShockwave emitted 12,382 valid PNGs, 940 STXT text files, and 512 palette tables across root + Finished outputs. PNG CRC and RGBA data checks passed. This is not visual/semantic sign-off. |
| S2 scripts / `SCRF` | **PARTIAL / BLOCKING** | The parsed 75-file inventory contains zero `Lscr` chunks and zero `KEY*` references to `Lscr`; 392 Script-type cast members still have `script_id=0` and empty source text. This is not proof scripts are absent from an original client or unparsed resource. The 80 `SCRF` chunks / 90,372 bytes were narrowly decoded as score-reference/index tables: `(short number, int castMapPtrId)` entries match the locally available `Shockky.ScoreReferenceResource` schema and Drive slices. Runtime linkage and any relationship to Script members remain unverified. See script presence census (`workspace_processed/libreshockwave_runs/script_chunk_presence.json`). |
| S2 sound/shapes/other chunks | **PARTIAL / NOT COMPLETE** | Six linked `snd ` payloads are zero bytes; `sndH`/`sndS` remain separate raw chunks, and no sample decode was completed. Sixteen Shape members have 17-byte raw-specific records across five payloads with source-slice checks, but no rendering or flag/color sign-off. Four type-15 members are Xtras `v`/`vb`, linking two PFR1 XMED fonts (`Volter_400_000` / `Volter_700_000`, 224 outline glyphs each, no embedded bitmaps). Local 9px raster comparison to the current atlas is inconclusive: 2/188 nonempty printable-ASCII masks and 147/188 advances match; original Director/Xtra renderer equivalence and five extended symbols remain unresolved. VWSC score/timeline and other proprietary semantics are open. |
| S3 working variant | **SELECTED** | `Finished/habbo.dir`, MD5 `7a3c864cfb737d97981cd260e161b495`, is the user-selected working movie. Its 38 external MCsL references resolve by leaf to 37 unique files in the Drive tree. The graph uses root `.cst` casts plus Finished `hh_furni_special.cct` and `fuse_client.cct`; `fuse_client.cct` is listed twice. See reference graph (`workspace_processed/libreshockwave_runs/finished_movie_cast_references.tsv`). |
| S3 target build/locale | **UNKNOWN** | Director version 1858 and the 12-byte raw `VERS` value `00 02 00 01 00 0a 00 00 00 00 00 bc` are not decoded to a Habbo build ID; `FXmp` is a Director MX 2004 font-mapping table. UK-associated assets are present, but target locale remains **UNKNOWN**. STXT date tags are asset metadata only. Drive folder creation-time status is **UNKNOWN** by user direction. |
| S4 source-to-target mapping | **PARTIAL / NOT SIGNED OFF** | All 6,595 selected-source bitmap PNG dimensions match inline CASt rectangles. Sprite tests find 48 exact rectangles/49 candidates and 267 white-matte diagnostic rectangles/322 candidates; 34 rectangles overlap, 281 match under either test, and 1,528 target rectangles remain unmatched under both. Exact anchors agree for 48/49 candidates; the exception is `ui_chrome/content_ml` (`interface.cst` member 70, source `(3,0)` vs target `(0,0)`). Matte-diagnostic anchors agree for 119/322 candidates. These tests do not establish mappings, accepted normalization, registration equivalence, composites, animation, behavior, or room-level coverage. The local 9px PFR1/font-atlas comparison is also inconclusive. See sprite comparison (`workspace_processed/libreshockwave_runs/current_atlas_drive_comparison.json`), registration audit (`workspace_processed/libreshockwave_runs/current_atlas_registration_audit.json`), font comparison (`workspace_processed/libreshockwave_runs/volter_pfr_to_atlas_comparison.json`), and cast variant reconciliation (`workspace_processed/libreshockwave_runs/cast_variant_content_reconciliation.json`). |
| Stage 6.0 damage assessment | **NOT STARTED** | Blocked until applicable S2–S4 source gates are complete. |
| Room code/assets | **UNCHANGED** | No room code or product assets were edited. Prior room-work findings remain unverified for this redo. |

## Important variant detail

The selected `Finished/habbo.dir` is not a blanket selection of every file under `Finished/`. Its MCsL list references root `entry.cst` and root `furni_special.cst`, plus `Finished/hh_furni_special.cct` and `Finished/fuse_client.cct`. It does **not** reference `Finished/hh_entry_uk.cct` or `Finished/hh_entry_uk2.cct`. There are 34 byte-identical root/Finished cast pairs; `entry.cst` and `furni_special.cst` are the two non-identical root candidates. `Finished/hh_entry_uk.cct` is non-identical and not referenced by the selected movie. See cast-pair inventory (`workspace_processed/libreshockwave_runs/cast_variant_pairs.tsv`).

The existing HotelView comments/old port report cite `hh_entry_uk`/UK content, so that mapping is now a **source-mapping discrepancy to investigate**, not accepted evidence. No implementation change was made.

## Targeted cast comparison

- `entry.cst` vs `Finished/hh_entry_uk.cct`: same 46-member inventory; visible bitmap difference only at member 15 (`Habbo UK tower`); raw `Thum`/`BITD` differences at members 14–15.
- `entry.cst` vs `Finished/hh_entry_uk2.cct`: same 46-member inventory; visible bitmap difference only at member 15; nine raw `BITD`/`Thum` differences.
- `hotelview.cst` vs `Finished/hh_entry_uk2.cct`: exact source MD5 and matching 46 member records, 72 raw chunks, and 36 decoded output groups.
- `furni_special.cst` vs `Finished/hh_furni_special.cct`: same 490 member records and 462 decoded output groups; Finished raw chunks match, while root has 74 additional `Thum` chunks.

These comparisons do not prove target build/locale or change the selected `Finished/habbo.dir` working variant.

## Stop condition / next action

Do not start Stage 6.0 or room work. The latest targeted audits are complete, but S2 remains open because Script members/runtime linkage, audio decoding, score semantics, Shape rendering/flags, and other embedded categories are unresolved; `SCRF` layout is interpreted but runtime linkage is not validated. The local PFR1 parser recognizes the two linked font resources but its 9px raster/advance comparison does not sign off target-font equivalence. S3 build/locale remain unknown; S4 is still diagnostic only. The focused `SCRF` decode used the locally available `Shockky.ScoreReferenceResource` source only as a schema reference, not as a third whole-file decoder. Any additional third-party full-file decoder still needs user direction. Continue only within the supplied Drive source and verified copies, preserving all original bytes and ProjectorRays outputs.

## Evidence locations

- Main narrative: [Stage 6 source report](STAGE6_SOURCE_REPORT.md).
- ProjectorRays canonical output: `workspace_processed/projectorrays_decompile_verified/` (`workspace_processed/projectorrays_decompile_verified/`).
- LibreShockwave copy and outputs: `workspace_processed/libreshockwave_input_copy/` (`workspace_processed/libreshockwave_input_copy/`), `workspace_processed/libreshockwave_root_output/` (`workspace_processed/libreshockwave_root_output/`), and `workspace_processed/libreshockwave_finished_output/` (`workspace_processed/libreshockwave_finished_output/`).
- Second-decoder run logs and summaries: `workspace_processed/libreshockwave_runs/` (`workspace_processed/libreshockwave_runs/`).
- `SCRF` decode: summary (`workspace_processed/libreshockwave_runs/scrf_structure.json`), per-chunk rows (`workspace_processed/libreshockwave_runs/scrf_structure.tsv`), and decoded entries (`workspace_processed/libreshockwave_runs/scrf_decoded_entries.tsv`).
- Script payload census: summary (`workspace_processed/libreshockwave_runs/script_chunk_presence.json`) and per-file rows (`workspace_processed/libreshockwave_runs/script_chunk_presence.tsv`).
- Empty-WAV investigation: sound reconciliation (`workspace_processed/libreshockwave_runs/sound_handling_reconciliation.json`) and source/raw chunk inventory (`workspace_processed/libreshockwave_runs/sound_raw_inventory.tsv`).
- All-file chunk-counter reconciliation (`workspace_processed/libreshockwave_runs/chunk_count_reconciliation.json`) and cast variant output comparison (`workspace_processed/libreshockwave_runs/cast_variant_content_reconciliation.json`).
- Source-byte reconciliation (`workspace_processed/libreshockwave_runs/source_chunk_byte_reconciliation.json` / `.tsv`); targeted raw metadata (`script_and_metadata_audit.json`), Shape (`shape_cast_audit.json` / `.tsv`), Xtra/XMED (`xtra_xmed_audit.json` / `.tsv`), and VWSC (`vwsc_score_audit.json`) findings.
- PFR1 structural probe and 9px raster output (`pfr1_probe.txt`, `pfr1_render_probe.tsv`), plus per-glyph font-to-atlas comparison (`volter_pfr_to_atlas_comparison.json`).
- S4 geometry/registration (`current_atlas_registration_audit.json`, `current_atlas_registration_matches.tsv`, and `selected_source_bitmap_geometry.tsv`).
