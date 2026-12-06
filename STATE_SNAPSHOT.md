# State snapshot — public rooms (2026-12-06)

All earlier completion claims are treated as UNVERIFIED. This snapshot is rebuilt from the files present in a fresh clone of `main` at `e404d5f`, plus the access probe saved in `evidence/session_2026-12-06/source_access_probe.log`.

## Source availability in this session

| Source | State this session | Evidence |
|---|---|---|
| `source_archive/` (primary `release7` scripts, fallback `.cct` casts, Drive thumbnails) | NOT PRESENT. The directory is listed in `.gitignore` and was never committed, so it did not survive the earlier container. | probe log, `.gitignore` line 2 |
| Primary Drive `1zOyzttbVZt2amP8dcGRRxmP6hFTK7Bkn` | BLOCKED (proxy CONNECT 403); no Google Drive connector attached to this session | probe log |
| Fallback Drive `1GI2UeDIpjkGqGCq5_G5xal33Tpucq0r8` | BLOCKED (proxy CONNECT 403) | probe log |
| MediaFire `exported-v7.zip` | BLOCKED (proxy CONNECT 403) | probe log |
| GitHub `Quackster/habbo_src` (pinned and master) | BLOCKED (HTTP 403; outside this session's repository scope) | probe log |
| Project files folder | Empty | probe log |

Consequence: no original file is readable in this session. Under rule 1 (real data only) and rule 2 (no fabrication), no room data, sprite, coordinate or timing can be added or re-verified until sources are restored. Nothing below was changed in this session.

## Per-room state

"Game today" = what the repository implements. "Sources" = what earlier sessions recorded as found (cannot be re-checked now). "Gap" = what blocks VERIFIED.

| Source cast | Game today | Sources (per earlier ledgers, unre-proven) | Gap | Status |
|---|---|---|---|---|
| `hh_room_bar` | No runtime room mapped. `pub_club_massiva` / `public_club_massiva` exists as a prototype map not tied to this cast | Primary `bar_b` class script only | Template, map, art, objects, entry, capacity, every DoD item | MISSING |
| `hh_room_cinema` | None mapped | `cinema_a.room` template in fallback cast (16 elements) | Runtime alias, walkable map, door, art pack, every DoD item | PARTIAL SOURCE |
| `hh_room_den` | None | Primary script is zero bytes | Everything | MISSING |
| `hh_room_disco` | None | One primary script | Everything except script | MISSING |
| `hh_room_floorlobbies` | None | Six primary scripts | Maps, art, frames, entry | MISSING |
| `hh_room_gamehall` | None | Two primary scripts | Everything except scripts | MISSING |
| `hh_room_hallway` | None | Two primary scripts | Everything except scripts | MISSING |
| `hh_room_lobby` | None mapped; `pub_welcome_lounge` is a prototype not tied to this cast | Two primary scripts | Everything except scripts | MISSING |
| `hh_room_park` | None mapped | `park_a`, `park_b` templates (51 and 7 elements) | Runtime alias, map, door, cross-cast assets, every DoD item | PARTIAL SOURCE |
| `hh_room_picnic` | None | Five primary scripts | Everything except scripts | MISSING |
| `hh_room_pool` | None mapped; `pub_sun_terrace` prototype not tied to it | `pool_a`, `pool_b`, `pool_tower` templates | Runtime alias, water/elevation map, door, sprite timing, rules, every DoD item | PARTIAL SOURCE |
| `hh_room_space_cafe` | None mapped; `pub_cafe_ole` prototype not tied to it | One primary script | Everything except script | MISSING |
| `hh_room_terrace` | None mapped | `md_a` template (34 elements) | Runtime alias, map, door, two missing members, every DoD item | PARTIAL SOURCE |
| `hh_room_theater` | None mapped; `pub_theatredrome` prototype not tied to it | `theater` template (14 elements) | Runtime alias, map, door, show protocol, every DoD item | PARTIAL SOURCE |
| `hh_room_theater_easter` | None | One primary script | Everything except script | MISSING |
| `hh_room_theater_halloween` | None | One primary script | Everything except script | MISSING |
| `hh_room_theater_valentine` | None | One primary script | Everything except script | MISSING |
| `hh_room_theater_xmas` | None | Two primary scripts | Everything except scripts | MISSING |
| `hh_room_tv_studio_general` | None | Primary script is zero bytes | Everything | MISSING |

Counts: VERIFIED 0, IMPLEMENTED-UNVERIFIED 0 (source-mapped), PARTIAL SOURCE 5, MISSING 14, BLOCKED (this session, all 19 by source access).

## Runtime prototypes (not source-mapped)

`pub_welcome_lounge`, `pub_cafe_ole`, `pub_sun_terrace`, `pub_club_massiva`, `pub_theatredrome` in `src/server/Room/RoomManager.luau`, with maps in `src/shared/Config/RoomModels.luau` lines 777–1057. None is linked to a source template. Status: IMPLEMENTED-UNVERIFIED. Under rule 6 these remain candidates for removal once source-backed rooms replace them; they were not removed in this session because removal without replacements would leave the client with no public room.

## Asset manifest

`ASSET_MANIFEST.tsv` has a header row and zero asset rows. Existing `RealV7Pack_*` atlases have no recorded source comparison (see `MISSING_ASSETS.md`).

## To resume

Restore any one of: the `source_archive/` directory (upload to project files or attach as a private repo/release asset), a Google Drive connector with access to the two Drive folders, or network access to the listed hosts. Then run the DoD per room starting with `hh_room_pool`, `hh_room_park`, `hh_room_terrace`, `hh_room_theater`, `hh_room_cinema` (the casts with templates).
