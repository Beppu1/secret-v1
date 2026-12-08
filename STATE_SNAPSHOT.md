# STATE_SNAPSHOT.md — Public Room Audit
> Generated 2024-12-06 by automated audit of repo `secret-v1` (branch `claude/project-thread-u0zqkb`).
> Every claim below is backed by file reads and script output, not prose.

---

## 1. Source Inventory Summary

### 1a. Primary Google Drive (`release7/`)
- **383 non-empty `.ls` Lingo scripts** decompiled from Director casts.
- **Zero binary assets** — no `.cst`, `.cct`, `.dir`, `.dcr`, PNGs, palettes, or audio.
- Scripts cover ALL public room behaviors (pool_a, pool_b, park_a, park_b, md_a/terrace, cinema_a, bar_b, malja_bar_b/disco, space_cafe, lobby_a, entryhall/gamehall, hallway I/II, floorlobby_a/b/c, picnic, theater + 4 seasonal variants).
- Status: **SCRIPT-ONLY** — cannot produce visual assets.

### 1b. Fallback Google Drive (`Finished/`)
- **75 binary cast files**, byte-verified, 22.3 MB total.
- Relevant room casts found:
  | Cast File | Size | Room Templates Inside |
  |---|---|---|
  | hh_room_pool.cct | 782 KB | pool_a (31 elem), pool_b (27 elem), pool_tower (7 elem) |
  | hh_room_park.cct | 424 KB | park_a (51 elem), park_b (7 elem) |
  | hh_room_terrace.cct | 376 KB | md_a/terrace (34 elem) |
  | hh_room_cinema.cct | 281 KB | cinema_a (16 elem) |
  | hh_room_theater.cct | 246 KB | theater (14 elem) |
  | hh_room_park_general.cct | 219 KB | (park support assets) |
  | hh_room_kitchen.cct | 171 KB | (unknown — no room script in release7) |
  | hh_room.cct | 115 KB | (core room engine cast) |
  | hh_room_private.cct | 234 KB | (private room engine) |
- **NOT found in fallback:** `hh_room_bar.cct`, `hh_room_disco.cct`, `hh_room_space_cafe.cct`, `hh_room_lobby.cct`, `hh_room_gamehall.cct`, `hh_room_hallway.cct`, `hh_room_floorlobbies.cct`, `hh_room_picnic.cct`, `hh_room_den.cct`, `hh_room_tv_studio_general.cct`.
- Status: **8 room templates extractable from 5 room casts**. All others MISSING.

### 1c. habbo_src GitHub Sparse Clone (`/home/user/habbo_src_sparse/release7/`)
- Decompiled Lingo scripts only (mirrors primary Drive).
- 20 distinct `hh_room_*` directories with class scripts.
- Status: **SCRIPT-ONLY** — behavioral reference, not visual assets.

### 1d. Extracted Assets (`workspace_processed/`, `source_archive/github_release7/`)
- **Both directories are empty.** The LibreShockwave/ProjectorRays extraction from earlier sessions was stored in gitignored paths that are not carried between sessions.
- Previous extraction reportedly produced: 12,382 PNGs, 940 STXT text files, 512 palettes, 0 decompiled scripts.
- Status: **UNAVAILABLE** — must re-extract from Drive casts to proceed.

### 1e. Embedded Roblox Assets (RealV7 Packs)
- `RealV7Pack_RoomArch.luau` (608 lines) — encoded room architecture sprites (walls, floors, tiles).
- `RealV7Pack_RoomOMatic.luau` (18 lines) — Room-O-Matic atlas with 20 private room model wireframes.
- `PublicRoomPreviewPack.luau` (907 lines) — small GIF-sourced navigator thumbnails for 5 public rooms.
- `RealV7AtlasMeta.luau` (1,880 lines) — furniture sprites; zero public-room-specific scene sprites.
- Status: **Generic room architecture exists. No public-room scene art (pool tiles, park bushes, theater seats, etc.) is embedded.**

---

## 2. Shared Infrastructure Assessment

| Component | File | Status | Notes |
|---|---|---|---|
| Heightmap Parser | `src/shared/Room/HeightmapParser.luau` | IMPLEMENTED | Matches V7 `Room Geometry Class.ls` encoding: x=void, y=door, 0-9=floor, A-H=non-placeable |
| Room Geometry Builder | `src/shared/Room/RoomGeometry.luau` | IMPLEMENTED | Produces FloorTileDesc, WallSegmentDesc, StageBounds from ParsedHeightmap |
| Isometric Coord System | `src/shared/Isometric/IsoCoord.luau` | IMPLEMENTED | Screen/world conversion |
| Depth Sort Engine | `src/shared/Isometric/DepthSortEngine.luau` | IMPLEMENTED | Interleaves avatars + multi-tile stacked furni |
| Room Renderer | `src/client/Render/RoomRenderer.luau` | IMPLEMENTED | 2D stage frame, sprite pool, floor/wall view, avatar/furni views, zoom/pan |
| Floor/Wall View | `src/client/Render/FloorWallView.luau` | IMPLEMENTED | Dynamic RoomStyles + hiliter |
| Sprite Codec | `src/shared/Assets/SpriteCodec.luau` | IMPLEMENTED | Decodes RLE-encoded atlas chunks |
| Navigator UI | `src/client/UI/NavigatorWindow.luau` | IMPLEMENTED | Lists public rooms with preview thumbnails |
| Room Manager (Server) | `src/server/Room/RoomManager.luau` | IMPLEMENTED | Creates 5 public rooms at startup, manages join/leave, bot spawning |
| Room State | `src/server/Room/RoomState.luau` | IMPLEMENTED | Heightmap-based collision, user tracking |
| Occupancy / Pathing | `src/shared/Navigation/OccupancyGrid.luau` | IMPLEMENTED | Grid-based pathfinding |
| Public Room Source Evidence | `src/shared/Config/PublicRoomSourceEvidence.luau` | IMPLEMENTED | Index of 8 source templates w/ MD5s. All marked UNVERIFIED |
| Room Styles | `src/shared/Config/RoomStyles.luau` | IMPLEMENTED | Wall/floor texture definitions |
| **SHOWPROGRAM system** | — | **NOT IMPLEMENTED** | No code handles SHOWPROGRAM dispatch (pool animations, fountain frames, bus doors, etc.) |
| **Public room scene sprites** | — | **NOT IMPLEMENTED** | Pool water, park buses, cinema fountains, theater seats — none embedded |
| **Room-specific animation player** | — | **NOT IMPLEMENTED** | Curtains, splashes, elevator doors, palette animations — none exist |
| **Room template loader** | — | **NOT IMPLEMENTED** | No system to load `.room` sprite-placement data from cast templates |
| **Loading transition** | — | **PARTIAL** | Basic room loading exists; no "hotel view → room" transition animation |

---

## 3. Per-Room State Matrix

### Room Identity Mapping

The original 2005 client organized public rooms by **cast-internal template names** (e.g., `pool_a`, `park_a`, `md_a`). The current Roblox port uses **runtime IDs** (e.g., `pub_sun_terrace`, `pub_welcome_lounge`). The mapping between them is currently **unverified for all 5 implemented rooms**.

### 3a. Rooms WITH Source Templates (Fallback Casts)

#### Pool (Habbo Lido) — `pool_a`, `pool_b`, `pool_tower`
| Aspect | Current State | Source Available | Gap |
|---|---|---|---|
| Runtime ID | `pub_sun_terrace` / `public_terrace` | pool_a → ?, pool_b → ? | UNVERIFIED mapping |
| Heightmap | 47×43, multi-elevation (0-7), door at (2,25,z=7) | Embedded in `hh_room_pool.cct` | NOT COMPARED — heightmap in cct not extracted |
| Scene sprites | None | 31+27+7 elements in cct (pool tiles, water, diving boards, etc.) | MISSING — 0/65 sprites placed |
| Animations | None | pool_a: curtains, splashes, poolTeleport; pool_b: elevator door, FUSE screen, splashes | NOT IMPLEMENTED |
| Lingo scripts | Available | pool_a Class.ls, pool_b Class.ls, + 12 support scripts | BEHAVIORAL REFERENCE ONLY |
| Bot | "Lido Guide" defined in RoomManager | Source unknown | UNVERIFIED |
| Decor | 10 furni items seeded in `seedPublicSpaceDecor()` | Source templates have specific sprite placements | UNVERIFIED — seed list not compared to source |

#### Park — `park_a`, `park_b`
| Aspect | Current State | Source Available | Gap |
|---|---|---|---|
| Runtime ID | None — no park room in runtime | park_a, park_b in `hh_room_park.cct` | MISSING — no runtime room exists |
| Heightmap | None | Embedded in cct | MISSING |
| Scene sprites | None | 51+7 elements in cct (buses, kiosks, fountains, trees) | MISSING — 0/58 sprites placed |
| Animations | None | park_a: bus doors, fountain (7 frames), 5 hubu kiosks; park_b: go-away bus | NOT IMPLEMENTED |
| Lingo scripts | Available | park_a Class.ls, park_b Class.ls, Hububar Class.ls, Hubu Interface/Handler | BEHAVIORAL REFERENCE ONLY |
| Bot | None | Source unknown | MISSING |

#### Terrace (Sun Terrace / md_a)
| Aspect | Current State | Source Available | Gap |
|---|---|---|---|
| Runtime ID | `pub_sun_terrace` may also map here | md_a in `hh_room_terrace.cct` | AMBIGUOUS — pool and terrace may share runtime ID |
| Heightmap | Shares `public_terrace` model (47×43) | Embedded in cct (34 elements) | NOT COMPARED |
| Scene sprites | None | 34 elements (28 rendered): waterfalls, curtains, clouds, water ripples | MISSING — 0/34 sprites placed |
| Animations | None | md_a: 3 waterfalls (7 frame variants), curtains (auki/kiinni), clouds, FUSE screen, splash system | NOT IMPLEMENTED |
| Lingo scripts | Available | md_a Class.ls + 10 support scripts (AnimSprite, Mountain Clouds, Water Ripple Effects, etc.) | BEHAVIORAL REFERENCE ONLY |

#### Cinema — `cinema_a`
| Aspect | Current State | Source Available | Gap |
|---|---|---|---|
| Runtime ID | None — no cinema room in runtime | cinema_a in `hh_room_cinema.cct` | MISSING — no runtime room exists |
| Heightmap | None | Embedded in cct (16 elements, 15 rendered) | MISSING |
| Scene sprites | None | 16 elements (screen, seats, fountain) | MISSING — 0/16 sprites placed |
| Animations | None | Fountain animation (10 frames cycling), teleport click handler | NOT IMPLEMENTED |
| Lingo scripts | Available | cinema_a Class.ls | BEHAVIORAL REFERENCE ONLY |

#### Theater (Theatredrome)
| Aspect | Current State | Source Available | Gap |
|---|---|---|---|
| Runtime ID | `pub_theatredrome` / `public_theatredrome` | theater in `hh_room_theater.cct` | UNVERIFIED mapping |
| Heightmap | 23×30, multi-elevation (0-4), door at (20,27,z=0) | Embedded in cct (14 elements, 12 rendered) | NOT COMPARED |
| Scene sprites | None | 14 elements (stage, seats, curtains) | MISSING — 0/14 sprites placed |
| Animations | None | theater Class.ls: minimal — just showprogram with put (debug output) | NOT IMPLEMENTED |
| Lingo scripts | Available | theater Class.ls (base) + 4 seasonal variants (easter, halloween, valentine, xmas) | BEHAVIORAL REFERENCE ONLY |
| Bot | "Stage Host" defined in RoomManager | Source unknown | UNVERIFIED |
| Decor | 7 furni items seeded | Source template has specific placements | UNVERIFIED |

### 3b. Rooms WITHOUT Source Templates (Scripts Only)

These rooms have Lingo behavioral scripts but **no binary cast files** in the acquired fallback archive. Without the casts, their heightmaps, scene sprites, and room templates cannot be extracted.

| Room | Cast Directory | Script Classes | Key Behaviors | Runtime ID | Status |
|---|---|---|---|---|---|
| **Welcome Lounge** | `hh_room_lobby/` | lobby_a Class.ls, Lobby Bubble Class.ls | 10 bubble objects w/ update loop | `pub_welcome_lounge` | HEIGHTMAP+DECOR exist, scene sprites MISSING, no source cast |
| **Cafe Ole** | (unknown) | (none in release7) | (unknown) | `pub_cafe_ole` | HEIGHTMAP exists, no source scripts OR cast |
| **Club Massiva (Bar)** | `hh_room_bar/` | bar_b Class.ls | SHOWPROGRAM: show_dest sprites, palette animations (clubfloorparta/b, lattialamppu) | `pub_club_massiva` | HEIGHTMAP exists, scene sprites MISSING, no source cast |
| **Disco** | `hh_room_disco/` | malja_bar_b Class.ls | SHOWPROGRAM: palette-based floor effects (chrome_floorpalette), color fade | None | NO runtime room, no source cast |
| **Space Cafe** | `hh_room_space_cafe/` | space_cafe Class.ls | SHOWPROGRAM: flipboard, maglit, ufolamp palette animations | None | NO runtime room, no source cast |
| **Gamehall (Entry Hall)** | `hh_room_gamehall/` | entryhall Class.ls, Game Init Class.ls | Fountain animation (6 frames), fountain_ member names | None | NO runtime room, no source cast |
| **Hallway** | `hh_room_hallway/` | hallway I Class.ls, hallway II Class.ls | Palette assignment only (Hallway Palette 1/2) | None | NO runtime room, no source cast |
| **Floor Lobbies** | `hh_room_floorlobbies/` | floorlobby_a/b/c Class.ls, Floor Bubble Bottom/Top/Win Class.ls | Floor palette assignment, 23 bubble objects (3 types) | None | NO runtime room, no source cast |
| **Picnic** | `hh_room_picnic/` | picnic Class.ls, Palm Class.ls, Soda Case/Picnic Carrot/Picnic Grill Class.ls | Palm tree animation objects | None | NO runtime room, no source cast |
| **Den** | `hh_room_den/` | (1 movie script only, no class) | Unknown | None | NO runtime room, no source cast, minimal script |
| **TV Studio** | `hh_room_tv_studio_general/` | (1 movie script only, no class) | Unknown | None | NO runtime room, no source cast, minimal script |
| **Theater Variants** | `hh_room_theater_*/` | 4 seasonal theater Class.ls files | Seasonal SHOWPROGRAM overlays | None | Scripts exist but no seasonal casts |

---

## 4. Current Runtime Rooms (5 Implemented)

All five currently exist in `RoomManager.luau` and are created at server startup. Their actual state:

| Runtime ID | Display Name | Model ID | Heightmap Size | Door | Bots | Seed Decor Items | Scene Sprites | Animations | Verified? |
|---|---|---|---|---|---|---|---|---|---|
| `pub_welcome_lounge` | Welcome Lounge | `public_welcome_lounge` | 22×28 | (2,11,0) dir=2 | Frank | 8 items | 0 | 0 | UNVERIFIED |
| `pub_cafe_ole` | Cafe Ole | `public_cafe` | 20×32 | (14,29,0) dir=0 | Barista Chloe | 12 items | 0 | 0 | UNVERIFIED |
| `pub_sun_terrace` | Habbo Lido | `public_terrace` | 43×47 | (2,25,7) dir=2 | Lido Guide | 10 items | 0 | 0 | UNVERIFIED |
| `pub_club_massiva` | Club Massiva | `public_club_massiva` | 19×34 | (5,1,7) dir=4 | DJ Max | 15 items | 0 | 0 | UNVERIFIED |
| `pub_theatredrome` | Theatredrome | `public_theatredrome` | 23×30 | (20,27,0) dir=0 | Stage Host | 7 items | 0 | 0 | UNVERIFIED |

**All 5 rooms labeled UNVERIFIED because:**
1. Heightmaps are described as "later-era candidates" in code comments — not derived from source `.room` templates.
2. No scene sprites are placed (rooms render as bare floor/wall geometry only).
3. No SHOWPROGRAM animations exist.
4. Bot definitions are not traced to source data.
5. Seed decor items are not compared against source templates.

---

## 5. Blocking Issues

### BLOCKER-1: Binary Asset Extraction Required
The fallback Drive casts (`hh_room_pool.cct`, `hh_room_park.cct`, etc.) contain the room templates and scene sprites, but the extracted results from prior sessions are not available. **Re-extraction is required before any room can gain scene sprites or verified heightmaps.**

Action needed: Download the 5 room cast files from Drive, run LibreShockwave/ProjectorRays extraction, catalog all PNGs and `.room` template data.

### BLOCKER-2: Missing Room Casts
10+ rooms have no binary cast in the acquired archive: bar, disco, space_cafe, lobby, gamehall, hallway, floorlobbies, picnic, den, tv_studio. Without their casts, these rooms cannot have source-verified heightmaps or scene sprites. The MediaFire archive (which may contain them) is blocked by environment network policy.

### BLOCKER-3: Cast-to-Runtime Mapping Unknown
The relationship between source template names (pool_a, md_a, cinema_a) and runtime room IDs (pub_sun_terrace, pub_welcome_lounge) is documented as UNKNOWN in `PublicRoomSourceEvidence.luau`. This must be established from source evidence before rooms can be built.

---

## 6. Work Order

Based on source availability, the implementation order is:

1. **Re-extract assets** from the 5 available room casts (BLOCKER-1)
2. **Pool rooms** (pool_a, pool_b, pool_tower) — richest source: 65 elements, most scripts
3. **Park rooms** (park_a, park_b) — 58 elements, bus/fountain animations
4. **Terrace** (md_a) — 34 elements, waterfalls and curtains
5. **Cinema** (cinema_a) — 16 elements, fountain
6. **Theater** — 14 elements, simplest behavior
7. **Rooms without casts** — Welcome Lounge, Cafe Ole, Club Massiva (heightmaps exist but unverified; no scene sprites possible without casts)
8. **Fully missing rooms** — disco, space_cafe, gamehall, hallway, floorlobbies, picnic, den, tv_studio (blocked on acquiring their binary casts)

---

## 7. Decisions Inherited

| ID | Decision | Status |
|---|---|---|
| D001 | Treat primary archive as script-only | CONFIRMED by this audit |
| D002 | Fallback Drive is supplemental evidence only | CONFIRMED — it is the SOLE source of binary assets |
| D003 | `Finished/habbo.dir` is working build candidate; build/locale UNKNOWN | UNCHANGED |
| D004 | Track each room-specific directory; don't collapse variants | CONFIRMED |
| D005 | Missing data stays absent — no hand-authored fills | CONFIRMED |
| D006 | Keep 2D Roblox GUI architecture as reversible rendering host | CONFIRMED |
| D007 | Drive GIFs are reference thumbnails only | CONFIRMED |
