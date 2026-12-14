# Public Rooms Ledger

Status key: `IMPLEMENTED-UNVERIFIED`, `PARTIAL SOURCE`, `VERIFIED`, `DEVIATION`, `MISSING`, `UNKNOWN`, `PLATFORM LIMITATION`, `PENDING UPLOAD`, `BLOCKED`.

## Runtime public rooms (Dec 2026 audit)

Seven public rooms remain. Each has a v7 room cast (sprites + `roomdata`) **and** the original server model with the same name
(Kepler `tools/kepler.sql` `rooms_models`, MD5 `91ff9f1e58108bff07077e650451fa89`), which supplies the heightmap and door.
Every map was projected through its template's `roomdata` (Room Geometry Class `getScreenCoordinate`) onto the v7 art; tiles land on the floor art and the door on the entrance.

| Room | Model ID | Template / server model | Door (x, y, z, dir) | People | Walkable reach from door |
|---|---|---|---|---|---|
| Habbo Lido | `public_terrace` | `pool_a` | 2, 25, 7, 2 | small | 605 deck tiles; 262 water tiles need the Lido trigger (not implemented) |
| Lido B | `public_pool_b` | `pool_b` | 9, 21, 7, 1 | small | 333 deck tiles; 327 water tiles need the Lido trigger |
| The Park | `public_park_a` | `park_a` | 2, 15, 0, 0 | small | 664 / 664 |
| The Infobus | `public_park_b` | `park_b` | 11, 2, 0, 6 | big (factorx 64) | 66 / 66 |
| Rooftop Rumble | `public_sun_terrace` | `md_a` | 3, 4, 7, 2 | small | 395; 11 Wobble Squabble bridge tiles need the paalu trigger |
| Cinema | `public_cinema` | `cinema_a` | 20, 27, 1, 0 | small | 491 / 491 |
| Theatredrome | `public_theatredrome` | `theater` | 20, 27, 0, 0 | small | 437 / 437 |

Removed (Dec 2026, owner's decision): Welcome Lounge (`newbie_lobby`, cast `hh_room_nlobby` not in v7), Cafe Ole (`hh_room_cafe` not in v7),
Club Massiva (`bar_a`, no `hh_room_bar.cct` available), Diving Tower (`pool_tower` template has no server model).

Known v7 behaviours kept as-is: Room Geometry `getWorldCoordinate` cannot pick theater's front seat row (y=18, z1) or the md_a bridge
because a lower tile is drawn at the same spot; pool_a water tiles (z1..2) run past the bottom of the Lido window.

## Gate status

- Scope is the public-room-specific primary directories enumerated in `source_archive/primary_release7_probe/direct_child_counts.tsv`.
- `hh_room` and `hh_room_private` are shared/private engine casts, not assumed room instances.
- Room-name mapping and target build/locale remain `UNKNOWN` until original-cast references and navigator/resource data support them.
- Runtime public models are linked to their templates in `PublicRoomSourceEvidence.luau` (`SPRITES_AND_MODEL:<template>`); see the table above.
- The byte-verified fallback contains eight `.room` templates across cinema, park, pool, terrace, and theater casts. These provide source sprite placements and `roomdata` transforms, not a proven runtime alias, occupancy heightmap, door, or server rule. Target build and locale remain `UNKNOWN`.
- The user-provided Drive dump has 27 small preview GIFs whose names are candidate search labels for the five prototypes (plus 7 unmapped lobby/cinema comparators). All 34 inspected images are 108×73 single-frame thumbnails with verified Drive MD5s. Five were selected by visible content for Navigator reference cards and embedded in `PublicRoomPreviewPack.luau`; this display association is not a source-to-runtime alias. No thumbnail verifies room geometry or a runtime model. See `PUBLIC_ROOM_DRIVE_ASSET_INSPECTION.md`.
- No room is `VERIFIED` until tile/object/pixel checks and two independent passes are recorded.

## Fallback template checkpoint

| Fallback cast | MD5 | Embedded template(s) | Embedded date text | Elements / inspection-rendered |
|---|---|---|---|---:|
| `hh_room_cinema.cct` | `ec0ee49ae10c09828990b2ca48d0b338` | `cinema_a` | `12.01.2004 / 15:21` | 16 / 15 |
| `hh_room_park.cct` | `03e0a697b31f6c6e33f04526372f4c71` | `park_a`, `park_b` | `26.8.2003 / 13:19` | 51 / 43; 7 / 2 |
| `hh_room_pool.cct` | `f70bc7ad81a480a69c2375776f10904d` | `pool_a`, `pool_b`, `pool_tower` | `12.1.2004 / 16:13`; `23.10.2003 / 10:13` | 31 / 27; 27 / 24; 7 / 6 |
| `hh_room_terrace.cct` | `58743456b6f6e603d6f2ba45353d05dd` | `md_a` | `3/10/04 / 16:02` | 34 / 28 |
| `hh_room_theater.cct` | `c317233a047f7f05a7ee27e63dd8fb11` | `theater` | `11.11.2004 / 15:15` | 14 / 12 |

The unrendered entries include non-visual/click areas, placeholder pixels, decode failures, and cross-cast references. The generated previews and detailed report are under the ignored `source_archive/fallback_tools/room_source_inspection/rendered_room_templates/`. Rendering was not compared against the Director runtime or current Roblox/project atlases. See `FALLBACK_ROOM_SOURCE_REPORT.md` for inventory scope and discrepancies.

## Room-by-room checkpoint

| Candidate source room | Status | Source files | Tile mismatches before/after | Source-template render | Pixel-diff | Passes | Open items |
|---|---|---|---|---:|---:|---:|---|
| `hh_room_bar` | MISSING | Primary `hh_room_bar/...bar_b Class.ls`; no `bar_a.room` template found in acquired fallback casts | N/A / N/A | None verified | UNVERIFIED | 0 | Room alias, map, art, object positions/footprints, entry, capacity |
| `hh_room_cinema` | PARTIAL SOURCE | Primary `cinema_a` class script; fallback `hh_room_cinema.cct` `cinema_a.room` (MD5 `ec0ee49ae10c09828990b2ca48d0b338`) | N/A / N/A | 15 / 16 visual elements drawn in inspection renderer | UNVERIFIED | 0 | Runtime room mapping, walkable map, door, source-to-atlas pixel comparison, objects, entry, capacity |
| `hh_room_den` | MISSING | `hh_room_den/Cast External MovieScript 18.ls` (zero bytes); fallback child query returned no rows (not proof of emptiness) | N/A / N/A | None verified | UNVERIFIED | 0 | Source script empty; all room data unknown; resolve fallback listing |
| `hh_room_disco` | MISSING | `hh_room_disco/Cast External ParentScript 3 - malja_bar_b Class.ls`; fallback child query returned no rows (not proof of emptiness) | N/A / N/A | None verified | UNVERIFIED | 0 | Map, assets, room mapping, interactions, entry, capacity; resolve fallback listing |
| `hh_room_floorlobbies` | MISSING | `hh_room_floorlobbies/` (6 primary scripts); fallback child query returned no rows (not proof of emptiness) | N/A / N/A | None verified | UNVERIFIED | 0 | Lobby variants, source map/art/frames/timing, entry; resolve fallback listing |
| `hh_room_gamehall` | MISSING | `hh_room_gamehall/` (2 scripts) | N/A / N/A | None verified | UNVERIFIED | 0 | Map, assets, game rules/server authority, entry, capacity |
| `hh_room_hallway` | MISSING | `hh_room_hallway/` (2 scripts) | N/A / N/A | None verified | UNVERIFIED | 0 | Map, assets, routing/entry/exit |
| `hh_room_lobby` | MISSING | `hh_room_lobby/` (2 scripts) | N/A / N/A | None verified | UNVERIFIED | 0 | Map, assets, navigator mapping, entry/capacity |
| `hh_room_park` | PARTIAL SOURCE | 5 primary scripts; fallback `hh_room_park.cct` has `park_a.room` and `park_b.room` (MD5 `03e0a697b31f6c6e33f04526372f4c71`) | N/A / N/A | 45 / 58 visual elements drawn in inspection renderer | UNVERIFIED | 0 | Runtime room mapping, walkable map, door, cross-cast bus/kiosk assets, pixel comparison, entry, capacity |
| `hh_room_picnic` | MISSING | `hh_room_picnic/` (5 scripts) | N/A / N/A | None verified | UNVERIFIED | 0 | Map, assets, object placement/interactions, entry |
| `hh_room_pool` | PARTIAL SOURCE | 17 primary scripts; fallback `hh_room_pool.cct` has `pool_a`, `pool_b`, `pool_tower` (MD5 `f70bc7ad81a480a69c2375776f10904d`) | N/A / N/A | 57 / 65 visual elements drawn in inspection renderer | UNVERIFIED | 0 | Runtime room mapping, walkable map, door, unresolved sprite dependencies, exact swim/diving rules, pixel comparison, audio, entry/capacity |
| `hh_room_space_cafe` | MISSING | `hh_room_space_cafe/` (1 primary script); no café-named fallback template verified | N/A / N/A | None verified | UNVERIFIED | 0 | Map, art, object placement/interactions, runtime alias, entry |
| `hh_room_terrace` | PARTIAL SOURCE | 10 primary scripts; fallback `hh_room_terrace.cct` has `md_a.room` (MD5 `58743456b6f6e603d6f2ba45353d05dd`) | N/A / N/A | 28 / 34 visual elements drawn in inspection renderer | UNVERIFIED | 0 | Runtime room mapping, walkable map, door, unresolved sprite dependencies, source-to-atlas pixel comparison, objects, entry |
| `hh_room_theater` | PARTIAL SOURCE | 1 primary script; fallback `hh_room_theater.cct` has `theater.room` (MD5 `c317233a047f7f05a7ee27e63dd8fb11`) | N/A / N/A | 12 / 14 visual elements drawn in inspection renderer | UNVERIFIED | 0 | Runtime room mapping, walkable map, door, pixel comparison, show protocol, screen content, entry, capacity |
| `hh_room_theater_easter` | MISSING | `hh_room_theater_easter/` (1 script) | N/A / N/A | None verified | UNVERIFIED | 0 | Map, assets, event mapping and behavior |
| `hh_room_theater_halloween` | MISSING | `hh_room_theater_halloween/` (1 script) | N/A / N/A | None verified | UNVERIFIED | 0 | Map, assets, event mapping and behavior |
| `hh_room_theater_valentine` | MISSING | `hh_room_theater_valentine/` (1 primary script); fallback child query returned no rows (not proof of emptiness) | N/A / N/A | None verified | UNVERIFIED | 0 | Map, bear sprites/frames/timing, event mapping; resolve fallback listing |
| `hh_room_theater_xmas` | MISSING | `hh_room_theater_xmas/` (2 scripts) | N/A / N/A | None verified | UNVERIFIED | 0 | Map, assets, event mapping and behavior |
| `hh_room_tv_studio_general` | MISSING | `hh_room_tv_studio_general/Cast External MovieScript 9.ls` (zero bytes) | N/A / N/A | None verified | UNVERIFIED | 0 | Source script empty; all room data unknown |

`None verified` means no matching template was registered from the acquired/inspected fallback set; it is not proof that an unresolved Drive folder is empty or that no template exists elsewhere. Zero-result folder queries are noted per row.

## Current runtime model relationship

The repository already contains five public-model maps and server-side prototype content. This table records their source status; `IMPLEMENTED-UNVERIFIED` means existing runtime behavior, not source acceptance or work completed in this audit.

| Stable runtime room ID | Current model ID | Fallback-source relationship | Status |
|---|---|---|---|
| `pub_welcome_lounge` | `public_welcome_lounge` | No matching fallback room template verified | IMPLEMENTED-UNVERIFIED |
| `pub_cafe_ole` | `public_cafe` | No café-named template verified; `cinema_a` is not assigned as a café | IMPLEMENTED-UNVERIFIED |
| `pub_sun_terrace` | `public_terrace` | `pool_a` and `md_a` are source-template candidates; neither is mapped to this model | IMPLEMENTED-UNVERIFIED |
| `pub_club_massiva` | `public_club_massiva` | No `bar_a` room template verified; the primary `bar_b` script does not define this map/door | IMPLEMENTED-UNVERIFIED |
| `pub_theatredrome` | `public_theatredrome` | A `theater` visual template exists, but runtime alias and geometry are unresolved | IMPLEMENTED-UNVERIFIED |

Existing prototype placements, bot dialogue, display strings, capacities, and rules are not validated by these source templates. No pixel equality against the runtime atlases has been demonstrated. A cast directory or a similarly named template is not proof of a target-era room name or runnable room.
