# Missing and unverified public-room data

This register distinguishes missing source material from existing project data that has not been proven to match it. It will be updated as source archives are decoded.

| Scope | Status | Missing/unverified item | Evidence / where searched | Needed to close |
|---|---|---|---|---|
| Primary source | MISSING (primary only) | Original bitmap/sprite members, palettes, registration points, and animation-frame payloads | `source_archive/primary_release7_probe/` contains only `.ls`, `.tsv`, `.txt`; no original cast containers or image files | Byte-verified original CCT/CST casts, plus a decoder and source-to-extraction audit |
| Primary source | MISSING (primary only) | Original sound payloads | Same primary archive has no audio/cast binaries | Source sound chunks, codec/decoder evidence, and a validated output comparison |
| Primary source / fallback | PARTIAL SOURCE | Public-room `.room` templates and their relationship to current runtime maps | Primary `release7` is script-only; byte-verified fallback casts contain eight embedded `.room` templates for cinema, park, pool, terrace, and theater | Resolve source room names to target-era runtime IDs, derive no walkable grid from art alone, recover cross-cast references, and verify exact geometry/door semantics |
| All rooms | UNKNOWN | Target build, locale, exact 2005 room roster, and room-name-to-cast mapping | Primary folder is named `release7`; no independent manifest/build marker identified | Reconciled original directory/cast references, navigator data, and/or dated target-era capture |
| Existing project atlas packs | UNVERIFIED / NOT AUTHORIZED FOR PUBLIC-ROOM USE YET | `src/shared/Assets/RealV7Pack_*.luau`, `RealV7AtlasMeta.luau`, and `VolterFontMeta.luau` | Files are processed embedded data; their cited source is not archived in the primary source folder, and no zero-pixel source comparison is present in this branch | Compare each relied-on sprite against a byte-verified original cast member; otherwise omit from room rendering |
| Public-room geometry | PARTIAL SOURCE / NOT ACCEPTED | Embedded templates provide drawing bounds, sprite placement, and `roomdata` factors for selected casts; they do not directly provide tile occupancy, walkability, door coordinates, or server rules. The 108×73 Drive thumbnails add visual context only. | `FALLBACK_ROOM_SOURCE_REPORT.md`, `PUBLIC_ROOM_DRIVE_ASSET_INSPECTION.md`, `PublicRoomSourceEvidence.luau`; current `RoomModels.luau` public maps remain unverified candidates | Source-backed room alias, geometry semantics, door/entry data, and comparison against runtime models; keep unresolved fields unknown |
| Habborator room-preview GIFs | ACQUIRED / REFERENCE ONLY | 34 selected Drive thumbnails were byte-verified; five visually selected 108×73 thumbnails are embedded solely for Navigator reference cards. The 29 remaining inspected files stay in the ignored archive. None is a full room asset or geometry source. | `PUBLIC_ROOM_DRIVE_ASSET_INSPECTION.md`; `PublicRoomPreviewPack.luau`, `PublicRoomPreviewMeta.luau`; ignored `source_archive/habborator_public_room_thumbnails/asset_manifest.tsv` | Full-resolution room assets, tile/door/layout data, target build/locale, and verified runtime mapping; the embedded reference thumbnails do not need Roblox upload IDs |
| Roblox delivery | PENDING UPLOAD | Roblox asset IDs for verified original/extracted atlases | No verified full-resolution source atlas has been approved or uploaded; the room-reference thumbnail atlas is embedded locally and does not fill this gap. `AssetManifest.luau` CDN IDs remain blank. | Verified upload-ready sheets, followed by user upload and IDs recorded in `ASSET_MANIFEST.tsv` |

## Room-specific register

Selected fallback casts have now been decoded and rendered as partial inspection previews. Five candidate folders have source templates (`cinema`, `park`, `pool`, `terrace`, `theater`), but no template is accepted as the map for a current runtime public-room ID. The `.room` element list is source-backed visual placement, not a walkable tile grid or door/server specification. `hh_room_den` and `hh_room_tv_studio_general` have zero-byte primary scripts; their script bodies cannot be recovered from those files. A zero-result fallback folder query is not proof of an empty folder.

| Primary source directory | Status | Missing now |
|---|---|---|
| `hh_room_bar` | MISSING | Primary source has a `bar_b` class script; no `bar_a.room` template was found in the acquired fallback casts. Room alias, map, original art, object positions/footprints, capacity, and entry remain unknown |
| `hh_room_cinema` | PARTIAL SOURCE / UNMAPPED | `cinema_a.room` source placements exist; runtime model alias, tile occupancy, door, entry/capacity, and source-to-atlas pixel match remain unknown |
| `hh_room_den` | MISSING | Non-empty room behavior, layout/map, original room art; primary script is zero bytes and fallback child query returned no rows (not proof of emptiness) |
| `hh_room_disco` | MISSING | Layout/map, original room art, exact object positions/footprints, capacity and entry data; fallback child query returned no rows (not proof of emptiness) |
| `hh_room_floorlobbies` | MISSING | Per-lobby layouts, original art/frames, frame timing and entry data; fallback child query returned no rows (not proof of emptiness) |
| `hh_room_gamehall` | MISSING | Layout/map, original room art, exact game interactions/capacity/server rules |
| `hh_room_hallway` | MISSING | Layout/map, original room art, exact routing/entry/exit data |
| `hh_room_lobby` | MISSING | Layout/map, original room art, exact public roster/door data |
| `hh_room_park` | PARTIAL SOURCE / UNMAPPED | `park_a.room` and `park_b.room` placements exist; eight references in the selected cast did not resolve, cross-cast dependencies and runtime tile/door mapping remain open |
| `hh_room_picnic` | MISSING | Layout/map, original room art, exact object placement/interaction data |
| `hh_room_pool` | PARTIAL SOURCE / UNMAPPED | `pool_a`, `pool_b`, and `pool_tower` templates exist; water walkability, elevations, target runtime model, entry/door, source sprite timing, and exact interaction/server rules remain open |
| `hh_room_space_cafe` | MISSING | No café-named template was verified in the acquired fallback casts; layout/map, original art, object placement/interaction data, runtime alias, and entry remain unknown |
| `hh_room_terrace` | PARTIAL SOURCE / UNMAPPED | `md_a.room` placements exist; two referenced members were absent from the inspected cast, runtime alias, walkability, door/entry and atlas pixel match remain unknown |
| `hh_room_theater` | PARTIAL SOURCE / UNMAPPED | `theater.room` visual placements exist; runtime alias, tile/door map, pixel match, show protocol, screen content, and entry remain unknown |
| `hh_room_theater_easter` | MISSING | Layout/map, original room art, event assets and behavior/data |
| `hh_room_theater_halloween` | MISSING | Layout/map, original room art, event assets and behavior/data |
| `hh_room_theater_valentine` | MISSING | Layout/map, original room art, event assets/frames/timing and behavior/data; fallback child query returned no rows (not proof of emptiness) |
| `hh_room_theater_xmas` | MISSING | Layout/map, original room art, event assets and behavior/data |
| `hh_room_tv_studio_general` | MISSING | Non-empty room behavior, layout/map, original room art; primary script object is zero bytes |

This register tracks current source status, not runtime coverage. `PARTIAL SOURCE / UNMAPPED` means visual template placements exist, but they have not been mapped to runtime geometry or accepted as a room. A row may move to `IMPLEMENTED-UNVERIFIED` only after a source-backed data field is implemented; `VERIFIED` still requires the user's full evidence and independent two-pass criteria.
