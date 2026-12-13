--!strict
--[[
	AssetManifest.luau
	Central asset ID manifest for Hablox v1.
	All 5 1:1 authentic 2005-2006 Habbo Shockwave atlases (hotel_view, room_arch, ui_chrome,
	furni, avatars) are embedded as lossless palette-indexed RLE packs in ReplicatedStorage.Shared.Assets
	and hydrated automatically at runtime via AssetService:CreateEditableImage (ResampleMode.Pixelated).
	If you ever upload workspace_processed/v7_atlases/*.png to Roblox Creator Hub, paste their
	rbxassetid:// URLs below to switch straight to CDN image delivery without changing any rendering code.
]]

local AssetManifest = {}

AssetManifest.Atlases = table.freeze({
	hotel_view = "",  -- workspace_processed/v7_atlases/atlas_hotel_view.png (720x434)
	room_arch = "",   -- workspace_processed/v7_atlases/atlas_room_arch.png  (512x137)
	ui_chrome = "",   -- workspace_processed/v7_atlases/atlas_ui_chrome.png  (512x136)
	furni = "",       -- workspace_processed/v7_atlases/atlas_furni.png      (1024x577)
	furni_2 = "",     -- official Habbo V9 furni pack 2                      (1024x1024)
	furni_3 = "",     -- official Habbo V9 furni pack 3                      (1024x960)
	furni_small = "", -- official Habbo V9 hh_furni_small.cst Hand icons     (1024x272)
	cat_pages = "",   -- official Habbo V9 Catalogue banners/teasers & icons (1024x480)
	room_o_matic = "", -- authentic Habbo Room-o-Matic kiosk & 20 model wireframes (768x512, lazy)
	avatars = "",     -- Release 7 hh_people_1/2 parts, page 1 (tools/build_v7_avatar_pack.py)
	avatars_2 = "",   -- Release 7 hh_people_1/2 parts, page 2
}) :: { [string]: string }

-- Legacy single-sprite hooks preserved for compatibility
AssetManifest.Room = table.freeze({
	FloorTile64 = "",
	FloorTile32 = "",
	WallLeft64 = "",
	WallRight64 = "",
	DoorLeft64 = "",
	BlockHilite64 = "",
})

AssetManifest.UI = table.freeze({
	HotelViewBackdrop = "",
	WindowTopLeft = "",
	WindowTopMiddle = "",
	WindowTopRight = "",
	BalloonLeft = "",
	BalloonMiddle = "",
	BalloonRight = "",
})

AssetManifest.Sound = table.freeze({
	ChatTick = "",
	ConsoleBeep = "",
	DoorBell = "",
	Click = "",
})

function AssetManifest.hasAsset(id: string?): boolean
	return type(id) == "string" and #id > 0 and string.sub(id, 1, 13) == "rbxassetid://"
end

return table.freeze(AssetManifest)
