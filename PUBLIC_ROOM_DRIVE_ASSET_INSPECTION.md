# Public-room Drive thumbnail inspection

## Scope and provenance

- User-provided folder: [Habborator dump assets on Drive](https://drive.google.com/drive/folders/1xhfMrI0-laamRKEz0OMmFMW6Cjm66Uvv?usp=drive_link), folder ID `1xhfMrI0-laamRKEz0OMmFMW6Cjm66Uvv`.
- The live `https://www.habborator.org/dump/index.html` page was **not fetched** because `habborator.org` is outside the workspace's outbound-host allowlist. This is an inspection of the Drive copy only; page context, metadata, and completeness were not independently verified.
- Drive reported **228 direct items** for the folder, but the unfiltered response body was truncated by the connector. I used name-filtered queries for `welcome`, `cafe`/`ole`, `club`/`massiva`, `lido`/`pool`/`terrace`, `theater`/`cinema`, and `public`/`lobby`; this is not a full audit of all 228 items.
- Downloaded **34 selected GIFs**: 27 whose filenames appear related to the five current public-room prototype names, plus six lobby thumbnails and one cinema thumbnail kept as unmapped comparators. All 34 local byte lengths and MD5s match the values returned by Drive. The local SHA-256s, Drive IDs, dimensions, frame counts, and MD5 results are in the ignored workspace manifest `source_archive/habborator_public_room_thumbnails/asset_manifest.tsv`; the image bytes are stored alongside it.
- All selected files are **108×73, one-frame GIF thumbnails**, not full-resolution room atlases or map files. Names such as `old`, `new`, `coke`, and `maintenance` are retained literally; they do not prove dates, chronology, locale, or variant semantics.
- Ten 4× nearest-neighbor PNGs under `source_archive/habborator_public_room_thumbnails/inspection_zoom/` were made only to inspect small details; they are derivatives, not source files, and are not counted in the 34-file checksum manifest.

## What the thumbnails look like

These are visual observations of the small previews only. Names are candidate search terms, not accepted source-to-runtime mappings.

| Prototype label | Chosen Navigator reference (appearance only) | Other inspected candidates | Thumbnail-level observation and selection reason |
|---|---|---|---|
| Welcome Lounge | `room_welcome_th.gif` | Nearby `room_lobby_*` thumbnails remain unmapped | Wood-toned interior with a counter/reception-like fixture, lounge cluster and seating; selected as a broad warm-lobby cue. |
| Cafe Ole | `room_ole_old_th.gif` | `room_cafe_th.gif` | `room_ole_old` has red seating/rugs and tables; `room_cafe` is a sparse, neutral open room. The choice is based on visible seating, not the `old` suffix or an identity claim. |
| Habbo Lido | `room_lido_1_th.gif` | 17 other `room_lido_*_th.gif` previews | Outdoor garden/deck with a pool edge, selected over the distinct white/blue indoor-pool preview as a broad outdoor poolside cue. The 18 images are not a proven chronological series. |
| Club Massiva | `room_club_th.gif` | `room_massiva_1_th.gif`, `room_massiva_2_th.gif` | The chosen image shows a dark interior with red columns, cyan screens, sofas and open floor. The two separately named Massiva images instead show different blue- and green-toned interiors; none is confirmed as this runtime room. |
| Theatredrome | `room_theater_th.gif` | `room_theater_old_th.gif`, `room_theater_sign_1_th.gif` | Small auditorium with rows of seats and a raised stage/sign area; chosen as a broad auditorium cue, not a confirmed identity. |

The original GIFs and full checksum manifest remain under the ignored local `source_archive/` directory, so this report does not link to files that will be absent from a clean checkout. The selected five 108×73 frames are embedded in `PublicRoomPreviewPack.luau` for the Navigator reference cards; they are not live-room captures or scene art.

### Unmapped comparators

Six files named `room_lobby_1_snow_th.gif`, `room_lobby_1_th.gif`, `room_lobby_2_th.gif`, `room_lobby_3_th.gif`, `room_lobby_4_th.gif`, and `room_lobby_old_th.gif` show separate lobby/corridor-like interiors. `room_cinema_old_th.gif` shows a cinema seating layout. They are **not** assigned to any of the five runtime prototypes.

## Prototype decision

The repository has five functional public-room prototypes: maps in `RoomModels.luau`, room seeds/NPCs in `RoomManager.luau`, and tests for seed counts and drink/bot interactions. The selected five GIFs are now embedded in `PublicRoomPreviewPack.luau` and shown in the Navigator detail card as **reference-only thumbnails**. The remaining inspected images are not included in the runtime pack. The current standalone Luau suite passes **90/90** tests; that verifies project behavior and pack metadata, not historical authenticity.

The existing prototype maps, door coordinates, furniture positions, and seed placements remain unchanged. The 108×73 previews contain no tile, door, walkability, or furnishing-coordinate data; they do not verify the runtime maps, exact furniture placement, build, locale, or stable room IDs. The selected image-to-prototype associations are presentation choices only, not source-to-runtime mappings. No pixel comparison against project atlases was performed, and the reference GIFs are not drawn into the live room scene. Their embedded atlas uses the project's existing EditableImage pipeline; no Roblox asset upload ID is required for this small reference use.

### Validation

- `.tools/bin/luau tests/run_tests.luau`: **90 passed, 0 failed**.
- `.tools/venv/bin/python tools/pack_public_room_previews.py --check`: passed against the selected source GIFs and local Drive checksum manifest.
- The Studio-emulator smoke booted server and client and passed the new Navigator assertion for the 108×73 `REFERENCE_ONLY` image and fit mode. The broader smoke then stopped at its click-to-tile movement assertion: it expected the avatar at `(-96, 134)` after clicking tile `(3, 6)`, but observed `(-288, 198)` (the current `(2, 11)` spawn). This task did not change room geometry or movement; that smoke result remains unresolved and is not counted as a full smoke pass.

See `PUBLIC_ROOMS_LEDGER.md`, `MISSING_ASSETS.md`, and `FALLBACK_ROOM_SOURCE_REPORT.md` for the remaining source gates.
