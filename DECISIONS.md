# Decisions and evidence

## D001 — File-type triage before room work

**Decision:** Treat the primary `release7` archive as a script-only source, not as an asset archive. Do not use existing public-room geometry or embedded atlas data until its provenance and pixel correspondence to an original source are checked.

**Evidence:** `source_archive/primary_release7_probe/` contains 383 `.ls` files (1,811,935 bytes), four `.tsv` inventory files (239,764 bytes), and one `.txt` crawl note (2,180 bytes). It contains no `.cst`, `.cct`, `.dcr`, image, audio, `.room`, `.props`, or `.window` files. The `.ls` files include animation/interaction logic and resource-name references; they do not themselves provide the original bitmap/audio payloads or a complete public-room map set. Project-wide, 87 `.luau` files contain 6,019,029 bytes; some are packed atlas strings, but those are processed project data, not original-format evidence.

**What would change this decision:** Original CCT/CST payloads, or source-bound evidence that a specific embedded project sprite is byte/pixel-equivalent to an original member. Until then, existing packs are `UNVERIFIED` for public-room use.

## D002 — Preserve and inspect the byte-verified fallback casts

**Decision:** Treat the connected Google Drive fallback as supplemental evidence, not proof of target build, locale, or runtime room mapping. Keep source bytes and Drive MD5/size checks ahead of decoding; record each source template separately from runtime models. The fallback `release7/` recursive inventory remains incomplete.

**Evidence:** The fallback root and `Finished/` contain 75 acquired files totaling 22,344,286 bytes; every local file passed Drive size and MD5 checks (`source_archive/fallback_drive/acquired_files.tsv`, `verified_files.tsv`). Byte-verified Director 1858 casts contain eight `.room` templates in `hh_room_cinema`, `hh_room_park`, `hh_room_pool`, `hh_room_terrace`, and `hh_room_theater`. Their embedded visual placements and partial renders are recorded in `FALLBACK_ROOM_SOURCE_REPORT.md`; the source cast MD5s are in `PublicRoomSourceEvidence.luau`. These templates do not establish tile walkability, target room aliases, or the current runtime public maps.

**What would change this decision:** Reconciled folder/cast reference data or a source-bound capture that demonstrates the target build, runtime room alias, exact room geometry, and pixel-level match.

## D003 — Working build candidate; provenance remains unknown

**Decision:** Use `Finished/habbo.dir` as the leading *analysis candidate* while comparing cast references and target-era evidence. Do not label it “the 2005 build” or claim a locale/build match. Keep the project target build and locale `UNKNOWN` until the original data supports a narrower conclusion.

**Evidence:** The live fallback listing includes `Finished/habbo.dir` (ID `1ia1G-ae5tFGhoalU89D23UKwxpVmg3NX`, Drive MD5 `7a3c864cfb737d97981cd260e161b495`, 126,818 bytes); the file is now locally acquired and byte-verified. Selected cast member inventories and `.room` text have been parsed, but neither the directory references nor embedded dates establish an exact target build or locale. Drive `modifiedTime` or a folder name is not accepted as build proof.

**What would change this decision:** Reacquired byte-verified directory/cast evidence showing a different candidate has a more complete and consistent public-room dependency graph, or a decoded build/locale marker.

## D004 — Provisional public-room roster from primary directories

**Decision:** Track each public-room-specific directory in the primary source, including seasonal variants and zero-byte/empty casts. Treat `hh_room` and `hh_room_private` as shared/private-room engines rather than public-room instances. Do not collapse room variants or map names to product room names without source evidence.

**Evidence:** The primary listing contains room-specific directories `hh_room_bar`, `hh_room_cinema`, `hh_room_den`, `hh_room_disco`, `hh_room_floorlobbies`, `hh_room_gamehall`, `hh_room_hallway`, `hh_room_lobby`, `hh_room_park`, `hh_room_picnic`, `hh_room_pool`, `hh_room_space_cafe`, `hh_room_terrace`, `hh_room_theater`, four theater variants, and `hh_room_tv_studio_general`. Two of these folders have only zero-byte scripts. Their presence establishes source folders, not confirmed hotel-room names or playable room models.

**What would change this decision:** Navigator/resource data or cast linkage establishing a different public roster, mapping, or an alias/variant relationship.

## D005 — Missing data stays absent

**Decision:** Add no new hand-authored tile maps, positions, footprints, sprite art, audio, strings, capacity, or server rules to source-first public-room work. A field that cannot be sourced remains `nil`/empty and is marked `MISSING` or `UNKNOWN`. Existing runtime maps, placements, bot dialogue, and capacities remain prototype data, not source evidence; do not mark them verified or silently substitute them for missing source data.

**Evidence:** The primary archive contains no binary cast payloads. The fallback now provides selected embedded `.room` visual templates and source sprite placement, but these do not establish tile occupancy, room aliases, doors, or server rules. `RoomModels.luau` now explicitly labels current public heightmaps as later-era candidates; the source/runtime mapping remains `UNKNOWN`.

**What would change this decision:** A decoded original member/resource or original capture with verifiable coordinates and source provenance.

## D006 — Platform handling

**Decision:** Keep the 2D Roblox GUI architecture only as a reversible rendering host. Use nearest-neighbor/integer positions for any source-backed sprite output, and no public-room texture/art until the source atlas mapping is verified. Roblox asset IDs remain blank until the user uploads verified packed sheets.

**Evidence:** `src/client/Render/RoomRenderer.luau` implements a 2D GUI renderer; `AssetManifest.luau` has blank CDN IDs and existing packs are embedded in Luau. No Roblox asset upload is available through the local repository toolchain.

**What would change this decision:** A verified original capture or byte-derived rendering comparison demonstrating a more faithful, source-backed path within Roblox constraints.

## D007 — Use selected Drive GIFs only as prototype reference thumbnails

**Decision:** Five user-provided thumbnails are embedded in a separate atlas and shown only in public-room Navigator detail cards, labeled as reference-only art. The preview choices are based on visible content; they do not claim the GIF depicts that stable runtime room, establish a source-to-runtime alias, provide live-scene art, or verify dates/geometry. Keep all five existing maps, doors, and seeds unverified; do not infer grid layout from 108×73 previews.

**Evidence:** Drive folder `1xhfMrI0-laamRKEz0OMmFWW6Cjm66Uvv` returned 228 direct items. Targeted name queries yielded 27 thumbnail candidates for the five prototype labels and seven unmapped lobby/cinema comparators. All 34 inspected GIFs are 108×73, one frame, and passed local-size and Drive-MD5 checks. Five visible-content selections are packed in `PublicRoomPreviewPack.luau` and registered as `REFERENCE_ONLY` in `PublicRoomPreviewMeta.luau`; the full observations and ignored acquisition manifest are documented in `PUBLIC_ROOM_DRIVE_ASSET_INSPECTION.md` and `source_archive/habborator_public_room_thumbnails/`.

**What would change this decision:** Full-resolution source room assets with target build/locale and explicit room aliases/geometry; or explicit user direction to use a particular asset as room-scene art after any necessary Roblox upload.

## 2026-12-06 (thread "Finish all public rooms")

- **D-2026-12-06-1 Script source.** Use `github.com/Beppu1/habbo_src` at `631d250a91b7372ce297ac9b163787a6b7100731`, `release7/`, as the primary script source. Evidence: folder count, file count, byte total and the six zero-byte paths equal the primary Drive `release7` record (`evidence/session_2026-12-06/habbo_src_release7_inventory.log`). Per-file SHA-256 cannot be compared because the Drive-side SHA-256 manifest was in the lost `source_archive/`.
- **D-2026-12-06-2 habbo-shockwave-client-sources.** Not used. Its `main` branch has only a builder script and release list; the `releases/*` branches its README links to are absent on this remote.
- **D-2026-12-06-3 Fact extraction method.** Room behaviour is recorded as line-cited facts (`data/public_rooms/script_facts/`) by a regex extractor, checked by a verifier (cited file SHA-256 and line text) and an independent substring count pass. The second pass found 6 count differences in the first extractor (method-call `registerProcedure`, expression `MOVE` targets, list-form `createObject`); the extractor was fixed and both checks now report 0 differences.
