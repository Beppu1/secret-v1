# V7 client changes since 539d387

[The audit](README.md) describes the original revision. Its line numbers and CSV inventories are historical.

## What changed

| Area | Behaviour and evidence |
| --- | --- |
| Public rooms | 20 additional scenes bring the total to 27. ExportRooms records the cast path, template, entry and walkable map. PublicRoomRenderer packs scenery into one or two pages per scene. Each page is released on exit. The movie runs at 24 ticks per second. |
| Navigator | Each public destination has a separate 108 × 73 preview generated from its scenery. Favourites are validated and stored in the profile. Guest categories use metadata and fall back to Others. |
| Room creation | The kiosk exposes eight layouts. Existing saved models remain loadable. Password confirmation, a pending state, reply IDs, a timeout and a server-issued room ID guard the transition to Go. The server rejects an empty password for a locked room. |
| Inventory | The Hand fetches nine items per request. The server clamps a page when the inventory shrinks. Opening a trade provides the complete shelf to its owner. Trophy dedications pass through filtering and follow the item through placement, pickup, storage and exchange. |
| Chat and Purse | Whispers use a name prefix and simulated italic bitmap text. Burst movement uses elapsed time and a queue. Transaction history has four rows per page. |
| Avatar and sound | Canvas offsets, mirrored placement, lying speech and small item poses changed. Some small frames are derived from larger art. The three extracted MP3s are in assets/v7-audio. SoundAssets supports published IDs. The build still plays fallback sounds. |

## Sources and regeneration

The supplied archive provides cast art and scripts. The walkable maps and passive object placements use the Kepler data identified in tools/data/kepler_public_items.json. That later server data is an approximation. The importer reads SQL as text and checks the expected file digest. The source URL is [Kepler SQL](https://raw.githubusercontent.com/Quackster/Kepler/master/tools/kepler.sql). The expected MD5 is 91ff9f1e58108bff07077e650451fa89.

Run from the repository root with the two inputs available. The first two commands regenerate the added rooms, their configuration and the preview and avatar supplement. The existing seven packs are inputs to the preview step.

```sh
python3 tools/build_export_rooms.py exported-v7.zip kepler.sql
python3 tools/build_v7_supplement.py exported-v7.zip
mkdir -p workspace_processed
python3 tools/build_rbxlx.py default.project.json workspace_processed/secret-v1-v7.rbxlx
.tools/bin/luau tests/run_tests.luau
python3 tools/run_studio_smoke.py workspace_processed/secret-v1-v7.rbxlx
python3 tools/run_studio_smoke.py workspace_processed/secret-v1-v7.rbxlx --v7
```

The regeneration check produced byte-identical outputs. The walkthrough now checks actual server snapshots for 20 switches and five projected Welcome Lounge destinations. The v7 scenario loads all scenes, checks image writes and release, verifies the previews and exercises delayed kiosk replies. The old prototype checks for a rug and stairs in Welcome Lounge, daily rewards and a ticket strip were retired. The test harness uses mocked Roblox services.

## Remaining differences

- Studio rendering, live filtering and persistence, device memory pressure and frame-by-frame comparison with a running original client remain unverified.
- The added rooms provide scenery and movement. Room-specific game logic, swimming, diving, Wobble Squabble, board games, seasonal variants and several other templates remain incomplete. Geometry without a matching door or reliable art was left out.
- Pets, camera and photo storage, gifting, membership renewal and campaign messaging remain incomplete. Roblox provides player identity.
- Navigator history, exact window dimensions, font outlines, some furniture states and exact avatar alignment need further comparison. See the original audit for the specific reference files. The archive alone does not establish the original live server configuration.

## UI artwork and geometry follow-up

Run `python3 tools/build_v7_controls.py /path/to/exported-v7.zip` with Pillow installed. The builder checks the archive digest and writes the 91-region controls atlas. Only the generated Luau module is needed at runtime.

| Surface | Source and rendering choices |
| --- | --- |
| Rounded controls | Five exported button element definitions supply up and down states. The caps retain their native dimensions while the centre stretches to fit the label. |
| Navigator | Five window definitions supply tab and footer artwork. Rows are 311 × 16 on an 18-pixel pitch. The Own Rooms modify button is 130 pixels wide. Removing a favourite uses 160 pixels when there is no adjacent modify action. |
| Catalogue | Exported drawer edges, empty slots, arrows, scrollbar and purchase buttons. Page contents still depend on the live item list. |
| Purse | The 337 × 240 composition separates the leather from its translucent shadow. |
| Room UI | Exported speech selector, nameplates, action buttons and Room-O-Matic controls. |

The Luau suite checks decoded sprites, transparency, mirrored ends and atlas bounds. The mock walkthroughs check UI geometry and interactions. They do not render Roblox pixels.

For visual verification, capture matching states in Studio and the original client at native scale with the same strings, room list and catalogue page. Align on the window frame and compare the RGBA crops, including pressed and disabled states. Text spacing, layering, transparency and viewport scaling still need this comparison. The trade shelf, extra room settings and responsive layouts remain client-specific.
