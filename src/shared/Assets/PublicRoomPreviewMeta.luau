--!strict
--[[
	PublicRoomPreviewMeta.luau
	Presentation-only selections for the five current public-room prototypes.

	A selection means only that a small Drive thumbnail is useful as a visual reference
	in the Navigator. It does not claim the file depicts the stable runtime room, prove
	a source alias, or provide scene art/geometry.
]]

export type SpriteRect = {
	read x: number,
	read y: number,
	read w: number,
	read h: number,
	read ax: number,
	read ay: number,
}

export type PreviewSelection = {
	read spriteKey: string,
	read sourceFilename: string,
	read status: "REFERENCE_ONLY",
	read note: string,
}

local function makeSpriteRect(x: number, y: number, w: number, h: number): SpriteRect
	return {
		x = x,
		y = y,
		w = w,
		h = h,
		ax = 0,
		ay = 0,
	}
end

local function makePreviewSelection(spriteKey: string, sourceFilename: string, note: string): PreviewSelection
	return table.freeze({
		spriteKey = spriteKey,
		sourceFilename = sourceFilename,
		status = "REFERENCE_ONLY" :: "REFERENCE_ONLY",
		note = note,
	})
end

local spriteRects: { [string]: SpriteRect } = {
	welcome_lounge = makeSpriteRect(0, 0, 108, 73),
	cafe_ole = makeSpriteRect(108, 0, 108, 73),
	habbo_lido = makeSpriteRect(216, 0, 108, 73),
	club_lounge = makeSpriteRect(324, 0, 108, 73),
	auditorium = makeSpriteRect(432, 0, 108, 73),
}
for _, rect in spriteRects do
	table.freeze(rect)
end
table.freeze(spriteRects)

local prototypeSelections: { [string]: PreviewSelection } = {
	pub_welcome_lounge = makePreviewSelection(
		"welcome_lounge",
		"room_welcome_th.gif",
		"Warm reception and lounge furniture; appearance cue only."
	),
	pub_cafe_ole = makePreviewSelection(
		"cafe_ole",
		"room_ole_old_th.gif",
		"Red seating and cafe tables; appearance cue only."
	),
	pub_sun_terrace = makePreviewSelection(
		"habbo_lido",
		"room_lido_1_th.gif",
		"Outdoor garden and pool edge; appearance cue only."
	),
	pub_club_massiva = makePreviewSelection(
		"club_lounge",
		"room_club_th.gif",
		"Dark lounge, bright screens, red columns and open floor; appearance cue only."
	),
	pub_theatredrome = makePreviewSelection(
		"auditorium",
		"room_theater_th.gif",
		"Auditorium seats and raised stage; appearance cue only."
	),
}
table.freeze(prototypeSelections)

local PublicRoomPreviewMeta = {
	atlasName = "public_room_previews",
	atlasWidth = 540,
	atlasHeight = 73,
	sourceFolderId = "1xhfMrI0-laamRKEz0OMmFMW6Cjm66Uvv",
	sourceFilesAreReferenceOnly = true,
}

function PublicRoomPreviewMeta.getSpriteRect(spriteKey: string): SpriteRect?
	return spriteRects[spriteKey]
end

function PublicRoomPreviewMeta.getPrototypePreview(roomId: string): PreviewSelection?
	return prototypeSelections[roomId]
end

function PublicRoomPreviewMeta.getSpriteCount(): number
	local count = 0
	for _ in spriteRects do
		count += 1
	end
	return count
end

return table.freeze(PublicRoomPreviewMeta)
