# Fallback room-source report

**Purpose:** record what the byte-verified fallback casts do establish, and what they do not establish for the current public-room runtime models.

## Acquisition and inventory boundaries

The connected Drive fallback root is `1GI2UeDIpjkGqGCq5_G5xal33Tpucq0r8`; its `Finished/` folder is `19gF0p4TRKZwGLG6TqdkITfdOCxHO8gsH`, and the sibling `release7/` folder is `1y51n1hCjj4DwXeTzHV6kDTIfYAfvwQ-6`.

- Root plus `Finished/`: 75 downloaded files, 22,344,286 bytes. Every local file passed Drive size and MD5 checks; records are in `source_archive/fallback_drive/acquired_files.tsv` and `verified_files.tsv`.
- The five source casts used below have Director version 1858. Root/`Finished` duplicates for the source-room casts are byte-identical and carry the MD5s recorded below.
- `release7/` has 55 immediate folder entries. Direct-file queries for the 20 room-specific folders and the shared `hh_room` / `hh_shared` folders returned 101 rows across 18 folders. Four room-folder queries returned no rows (`hh_room_den`, `hh_room_disco`, `hh_room_floorlobbies`, and `hh_room_theater_valentine`); that is **not** proof those folders are empty. Folder-only queries returned no immediate child folders for the 20 room-specific IDs, but the overall 55-folder recursive inventory is still incomplete. The fallback folder IDs and per-query notes remain in the conversation's Drive results; the primary archive's complete 389-file report is separate in `SOURCE_REPORT.md`.
- Per-folder result counts for the returned room-related rows: `hh_room_bar` 1, `hh_room_cinema` 1, `hh_room_gamehall` 2, `hh_room_hallway` 2, `hh_room_lobby` 2, `hh_room_park` 5, `hh_room_picnic` 5, `hh_room_pool` 17, `hh_room_private` 4, `hh_room_space_cafe` 1, `hh_room_terrace` 10, `hh_room_theater` 1, theater easter 1, halloween 1, xmas 2, and `hh_room_tv_studio_general` 1. The last is a zero-byte script. The unresolved four folders above are deliberately not assigned a count of zero.
- Shared direct-folder results: `hh_room` 27 and `hh_shared` 18. These are script/engine source, not extra room-map files.

## Verified template evidence

Across all scanned fallback casts, the parser found 17 unique source-member `.room` templates: these eight public-room candidates, `cr_kitchen`, and private-room `model_a` through `model_h`. Only the eight public-room candidates below are tracked in this report and `PublicRoomSourceEvidence.luau`; the other nine were not treated as public-room instances. A local inspection renderer used each template's own member names, bitmap registration points, declared `locH`/`locV`, ink/blend, palette references, and `<rect>` bounds. The renderer is an inspection aid, not the Director runtime; it does not validate the original room visualizer's complete sorting, script behavior, external-cast resolution, or pixel equality against the game's output.

| Source cast | Cast MD5 | Template member | Embedded date text | Elements | Elements drawn by inspection renderer | Current runtime mapping |
|---|---|---|---|---:|---:|---|
| `hh_room_cinema.cct` | `ec0ee49ae10c09828990b2ca48d0b338` | `cinema_a.room` | `12.01.2004 / 15:21` | 16 | 15 | UNKNOWN |
| `hh_room_park.cct` | `03e0a697b31f6c6e33f04526372f4c71` | `park_a.room` | `26.8.2003 / 13:19` | 51 | 43 | UNKNOWN |
| `hh_room_park.cct` | same | `park_b.room` | `26.8.2003 / 13:19` | 7 | 2 | UNKNOWN |
| `hh_room_pool.cct` | `f70bc7ad81a480a69c2375776f10904d` | `pool_a.room` | `12.1.2004 / 16:13` | 31 | 27 | UNKNOWN |
| `hh_room_pool.cct` | same | `pool_b.room` | `23.10.2003 / 10:13` | 27 | 24 | UNKNOWN |
| `hh_room_pool.cct` | same | `pool_tower.room` | `23.10.2003 / 10:13` | 7 | 6 | UNKNOWN |
| `hh_room_terrace.cct` | `58743456b6f6e603d6f2ba45353d05dd` | `md_a.room` | `3/10/04 / 16:02` | 34 | 28 | UNKNOWN |
| `hh_room_theater.cct` | `c317233a047f7f05a7ee27e63dd8fb11` | `theater.room` | `11.11.2004 / 15:15` | 14 | 12 | UNKNOWN |

Dates are kept as literal embedded text; no date locale is inferred. `roomdata` stores source drawing offsets/factors, and `<rect>` bounds store template extents. These fields do **not** directly define the current runtime heightmap, tile walkability, elevations, door tile, or server movement rules.

## Visual and asset inspection

- All eight templates produced an image from source bitmap members. The images are in the ignored workspace directory `source_archive/fallback_tools/room_source_inspection/rendered_room_templates/`; the machine-readable inspection result is `render_report.json` there.
- For these eight public-room templates, the inspection drew 157 of 187 listed elements. Across all 17 scanned templates (including the nine excluded kitchen/private templates), the renderer reported 395/426 drawn, 14 missing-member references, two non-bitmap members, 15 decode failures, and one dimension mismatch. Unrendered elements include intentional click areas, one-pixel advertisement placeholders, non-bitmap masks, members absent from the single room cast, and members that the current parser could not decode. In particular, the park templates reference bus/kiosk members absent from the inspected room cast, and the terrace template references two members absent from its inspected cast. These remain unresolved cross-cast dependencies, not proof the assets do not exist.
- One declared pool bitmap dimension differs by one pixel from the decoded member (`vaihtokoppi maski`: template 52×59, member 53×59). This is an inspection discrepancy to resolve, not a corrected source value.
- No pixels have been compared to `RealV7Pack_*`, `RealV7AtlasMeta`, or the procedural room renderer. No fallback image has been accepted into runtime, packed for Roblox, or uploaded.

## Relationship to current runtime public models

`src/shared/Config/RoomModels.luau` still contains later-era public heightmap/door candidates. The existence of source templates does not automatically match them:

- `public_welcome_lounge`: no verified matching template in the acquired fallback casts.
- `public_cafe`: no café-named template was verified. `cinema_a` is not accepted as a café mapping.
- `public_terrace`: both `pool_a` (from `hh_room_pool`) and `md_a` (from `hh_room_terrace`) are source-template candidates; neither is mapped to this runtime ID. Existing heightmap and door remain unverified.
- `public_club_massiva`: no `bar_a` `.room` template was verified in the acquired fallback set. The primary script archive has a `bar_b` class file, which does not define the current map/door.
- `public_theatredrome`: a source template named `theater` exists, but its target room alias, build, tile geometry, and door are not proven to match this runtime ID.

The runtime room strings, item placements, NPC identities/greetings, user capacities, and room rules remain prototype data unless separately tied to source. This report does not validate them. No source-template-to-runtime-model assignment is recorded in `PublicRoomSourceEvidence.luau`.

## Still unknown / next source work

- Target build, locale, exact public-room roster, room-name aliases, and source-to-runtime mapping.
- Tile occupancy, elevations, door coordinates/orientation, source walkability, and server rules for each candidate room.
- Cross-cast dependency resolution for missing bitmap members; source-pixel comparison against current project atlases; full Director rendering semantics.
- Complete recursive inventory of all 55 fallback `release7/` folders. The four no-result room-folder queries remain unresolved, and no claim is made that the whole fallback tree is empty/complete.
- Source-backed mission/profile text and mission-specific acceptance cases; no new strings or mission rules are inferred here.
