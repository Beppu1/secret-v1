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

Run `python3 tools/build_v7_controls.py /path/to/exported-v7.zip` with Pillow installed. The builder checks the archive digest and writes the 118-region controls atlas and refreshes the affected regions of the resident UI chrome atlas. Both generated Luau modules are used at runtime.

| Surface | Source and rendering choices |
| --- | --- |
| Rounded controls | Five exported button element definitions supply up and down states. The caps retain their native dimensions while the centre stretches to fit the label. |
| Navigator | Five window definitions supply tab and footer artwork. Rows are 311 × 16 on an 18-pixel pitch. The Own Rooms modify button is 130 pixels wide. Removing a favourite uses 160 pixels when there is no adjacent modify action. |
| Catalogue | Exported drawer edges, empty slots, arrows, scrollbar and purchase buttons. Page contents still depend on the live item list. |
| Purse | The 337 × 240 composition separates the leather from its translucent shadow. |
| Room UI | Exported speech selector, nameplates, action buttons and Room-O-Matic controls. |

The Luau suite checks decoded sprites, transparency, mirrored ends and atlas bounds. The mock walkthroughs check UI geometry and interactions. They do not render Roblox pixels.

For visual verification, capture matching states in Studio and the original client at native scale with the same strings, room list and catalogue page. Align on the window frame and compare the RGBA crops, including pressed and disabled states. Text spacing, layering, transparency and viewport scaling still need this comparison. The moderation list and responsive layouts remain client-specific.


## Dialogs and text after #66

| Source in exported-v7 | Implemented content |
| --- | --- |
| `habbo_trading.window` | 353 × 190 panel, partner on the left, local player on the right, 34 × 34 slots at 42 × 54 pitch, 12 × 12 agreement marks. Use the paged Hand to add or remove items and the local agreement row to toggle acceptance. |
| `nav_gr_mod.window` | 343 × 412 panel, name, description, category, owner visibility, access radios, repeated password and bottom actions. Owners can edit the room name, description, category, owner visibility and furniture movement setting. Access changes and the existing rights, kick and ban commands remain active for authorized players. |
| `nav_gr_password.window` | 343 × 412 panel with the 48 × 64 door, destination, password field and actions. |
| `habbo_doorbell.window` | 254 × 89 inset in a 254 × 111 body. Repeated rings from one visitor share one entry. Next and Previous select the visitor to answer. |

The builder composites bitmap members using their exported positions, flips, ink and blend. It stores repeated rows once and checks that expanding each strip reproduces the full composite byte for byte. The runtime skips the generic inset behind these panels and places the content, controls and click targets on separate layers.

The exported text fields use 9-pixel regular and bold Volter with an 11-pixel line pitch. Text measurement and rendering use the same punctuation substitutions. Title positions snap to whole pixels. The mock tests cover measurement, selected dialog rectangles, button state, callback routing and the image budget.

The panel check compares the generated strips to the composite produced by the builder. A rendered reference from Director and a matching Studio capture are still required to assess the final pixels. The client keeps the moderation list in a separate window accessible from Habbos in room. Client-specific labels and the viewport can also differ.


## Room management after #67

The editor uses the field and action rectangles in `nav_gr_mod.window`. The background members of `nav_gr_mod2.window` and `nav_gr_modify_delete1.window` through `nav_gr_modify_delete3.window` match those of `nav_gr_password.window`. The dialogs reuse that panel. The first two deletion pages use left-aligned bold text with a 10-pixel line pitch. The final page uses centered bold text with an 11-pixel pitch.

- **Save** sends the room ID, metadata, movement flag and access settings together. The server checks ownership, validates the category and filters the room text. Leaving both password fields blank preserves an existing password lock. The save receipt follows server confirmation.
- **Remove** revokes all individual room rights immediately. The separate movement checkbox controls general furniture movement. Pickup remains restricted to the room owner or the item's owner in player-owned rooms.
- **Delete room** requires two confirmations. The server checks ownership and Hand capacity, blocks deletion while other players' furniture remains, and saves the returned inventory and updated ownership list together. A failed profile save restores the room. A successful deletion sends occupants to Hotel View, refreshes the Navigator and replaces the saved room configuration with an empty record.
- The mock walkthrough exercises editing, draft preservation, permissions, confirmation geometry and cancellation. The server suite checks filtered persistence, rights, furniture protection, occupant removal and failed profile saves. These tests use local data and mocks. They do not verify production DataStore behavior or live Studio rendering.


## Transparency discrepancies in the bottom bars and scrollbar

| Surface | Finding from exported-v7 | Correction |
| --- | --- | --- |
| Hotel View and room purse | `entry_bar.window` and `room_bar.window` use ink 36 for `credits_icon`. Seven enclosed white pixels remained between the coins. | All 319 white pixels in the 27 × 31 source are transparent. The black clasp and colored pixels are unchanged. The room dock uses the exported shadow at full blend. |
| Catalogue and Navigator | `habbo_catalogue.window` uses ink 36 for the 15 × 378 scrollbar at (424, 40). Each arrow retained 24 white corner pixels. A rectangular background and border covered the catalogue drawer. | Both directions use transparent corners in the active, pressed and passive states of `scrollbarv1.element`. The track supplies its own rails. The catalogue wrapper lets the blue drawer show through. |
| Club and password door | `club_icon` and `door_password` retained two and 37 enclosed white pixels respectively. | Apply ink 36 to the named icons. Preserve the 178 white highlights on the ink 8 building icon. |
| Trade and doorbell | Outer panel corners retained white. The trade agreement marks shared room editor checkbox artwork despite different ink modes. | Ink 8 removes only edge-connected white. The trade checkbox uses separate ink 36 sprites. Radio interiors remain white. |

The decoded resident chrome atlas differs from the previous revision at 94 pixels, all opaque white changed to transparent. This includes the two legacy scrollbar aliases. Palette index changes account for the larger encoded diff. The Luau checks cover the arrow masks, icon alpha counts and retained highlights. The mocked walkthrough checks the catalogue wrapper, press and release states and purse placement. Final compositing in Studio still needs visual comparison with Director.

Run `python3 tools/check_v7_transparency.py /path/to/exported-v7.zip` with Pillow installed to compare 17 shipped sprite regions against the exported bitmaps without regenerating either atlas. The check reports the first differing pixel and its expected and actual RGBA values.

### Create Own Room and Room-O-Matic

The Navigator's nav_gr_own.window defines a variable-width button capped at 286 px. Common Button Class and button2.element give 103 px of bold Volter advances plus 9 px for font size and two 6 px margins. The English button measures 124 × 18 px.

Room name and description use Volter glyphs with a border-only UIStroke to keep native glyph outlines hidden during editing. The layout picker uses hh_kiosk_room members 0018 and 0036 at native size with separate green checks. The original Club page required fuse_use_special_room_layouts. This client keeps all eight existing choices accessible.

### Private-room furniture audit

Rebuild and compare the private-room floor catalog from the repository root with Pillow and Luau installed.

```sh
python3 tools/build_v7_floor.py /path/to/exported-v7.zip
python3 tools/audit_v7_floor.py /path/to/exported-v7.zip --luau .tools/bin/luau
.tools/bin/luau tests/run_tests.luau
```

The builder reads Director furniture layers, registration points, aliases and mirroring. The class mapping in `tools/v7_floor_classes.csv` connects existing IDs to cast names. The 302 local entries include variants sharing a class. Wall items, public-room scenery and pets are outside this audit.

[Per-item results](floor.csv) record local categories, tile sizes, directions, tints, interactions and states. Footprints and placement directions passed the cast metadata checks. The comparison includes sprite pixels and anchors. Of 1,022 frame comparisons, 563 matched untinted composites and 459 differed. Direct icon matches totaled 182. Local tints and baked colors can produce differences even when the base artwork is correct. The builder and audit share a decoder, so agreement cannot independently validate Director rendering.

The last two columns list direction/frame pairs. Unmapped members include Valentine Duck aliases pointing to absent 6_1 and 4_1 targets and a red TV alias pointing to absent 2_8 artwork. TV frame 9 uses a pixel placeholder. The TV plays frames 0 through 7. Some animation timing remains approximate. The export supplies seasonal headers and artwork but does not independently establish historical server stock, prices, category membership or every color swatch.

The four Asian pieces, three track pieces, football lamp and snow rug have no matching floor class. The wooden screen moves to Deco. Rollers correspond to queue_tile1. The catalog also drops 26 extra recolors or aliases outside the two builders. Saved unsupported items stay out of the live Hand, trades and room occupancy. The profile and room save paths retain them. Deleting a room archives its owner's retired objects with their profile. A retired item owned by another player prevents deletion.

The Luau suite searches for a legal anchor for each item and direction on all eight kiosk layouts. The simulated input tests exercise touch before the first preview, a stale valid preview, rotation, stacking and moving over the original footprint. Live Studio rendering and the original server catalog remain unverified.

Before deployment, back up and test existing room saves. Loading remaps obsolete directions and retains coordinates. Larger footprints such as 3×5 carpets can overlap earlier placements. No automatic rearrangement is performed.
