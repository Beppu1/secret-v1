# Blockers and access limitations

| Item | Status | Reason | Workaround / next step |
|---|---|---|---|
| `mediafire.com/file/22v0blyrmp84i6r/exported-v7.zip` | BLOCKED by environment policy | The coding environment only permits outbound internet to GitHub, codeload.github.com, api.github.com, npm, and PyPI hosts. MediaFire is outside that allowlist; it has not been requested over the network. | Continue with the connected Google Drive fallback, then the pinned GitHub fallback. Record this source as unavailable unless the environment's access changes. |
| `https://www.habborator.org/dump/index.html` | BLOCKED by environment policy | `habborator.org` is outside the outbound host allowlist; the live index and its context could not be fetched. | Use the user-provided Drive dump folder for the selected 108×73 previews only; do not claim to have verified the live page. |
| `www.habborator.org/history/gfx/load/loading_2.gif` | BLOCKED by environment policy | `habborator.org` is outside the same outbound host allowlist. | Do not fetch; use only if access becomes available. The loading image is not required to continue room-source extraction. |
| Original primary Drive archive | NO CURRENT BLOCKER | Primary source was accessible and has been inventoried; it contains decompiled Lingo scripts, not original binary cast assets. | Use the accessible first fallback for missing original cast resources; keep primary-only gaps explicit. |
| Google Drive fallback root/`Finished` `1GI2UeDIpjkGqGCq5_G5xal33Tpucq0r8` | ACQUIRED AND BYTE-VERIFIED | 75 files / 22,344,286 bytes passed local-size and Drive-MD5 checks; selected Director 1858 casts include embedded room templates. | Continue source-to-runtime mapping, cross-cast dependency resolution, and pixel verification; see `FALLBACK_ROOM_SOURCE_REPORT.md`. |
| Fallback `release7/` recursive inventory `1y51n1hCjj4DwXeTzHV6kDTIfYAfvwQ-6` | PARTIAL | 55 immediate folders; room-related queries returned 101 direct-file rows across 18 folders. No results for `hh_room_den`, `hh_room_disco`, `hh_room_floorlobbies`, and theater valentine do not establish emptiness. | Continue relevant direct-child queries with scoped Drive listings; do not infer zero-result folders are empty. The entire 55-folder recursive listing remains incomplete. |
| User-provided Habborator dump folder `1xhfMrI0-laamRKEz0OMmFMW6Cjm66Uvv` | SELECTED THUMBNAILS ACQUIRED; REFERENCE ONLY | Drive listed 228 direct items. Downloaded 34 selected room/lobby/cinema thumbnails; all local sizes and MD5s match Drive. Each is a 108×73, one-frame GIF; five selected previews are embedded in a separate UI atlas. | Treat the five runtime preview choices as presentation only. They do not establish runtime room IDs, geometry, door tiles, or live-scene art; see `PUBLIC_ROOM_DRIVE_ASSET_INSPECTION.md`. |

## Session 2026-12-06 (thread "Finish all public rooms")

| Item | Status | Reason | Workaround / next step |
|---|---|---|---|
| `source_archive/` | BLOCKED: not present | Gitignored and never committed; earlier container that held it is gone | Owner to restore it to the project files folder or a private location this session can read |
| Primary and fallback Google Drive folders | BLOCKED | Proxy CONNECT 403; no Drive connector attached | Attach the Google Drive connector, or upload the files |
| MediaFire `exported-v7.zip` | BLOCKED | Proxy CONNECT 403 | Upload the zip to project files |
| GitHub `Quackster/habbo_src` | BLOCKED | HTTP 403, outside this session's repository scope | Add the repository to the project, or upload `release7/` |

Evidence: `evidence/session_2026-12-06/source_access_probe.log`. With no source readable, no room work was done (rules 1 and 2). See `STATE_SNAPSHOT.md`.

Update 04:15Z: `Beppu1/habbo_src` was added (acquired, see DECISIONS D-2026-12-06-1) and the owner uploaded `v7_Unprotected.rar` (listed and checksummed in `v7_unprotected_rar_listing.log`; matches the earlier fallback `Finished` record by file count and byte total).
