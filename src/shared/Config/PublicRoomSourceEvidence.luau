--!strict
--[[
	PublicRoomSourceEvidence.luau
	Small, source-backed index of room templates found in the byte-verified fallback
	Director casts. These are template facts only: they do NOT map templates to the
	current runtime public-room IDs, define walkable tile maps, or validate runtime art.
]]

export type RoomTemplateEvidence = {
	castFile: string,
	castMd5: string,
	templateName: string,
	authoredDateText: string,
	elementCount: number,
	inspectionRenderedElementCount: number,
	inspectionStatus: "PARTIAL_RENDER",
}

local templates: { [string]: RoomTemplateEvidence } = {
	cinema_a = {
		castFile = "hh_room_cinema.cct",
		castMd5 = "ec0ee49ae10c09828990b2ca48d0b338",
		templateName = "cinema_a",
		authoredDateText = "12.01.2004 / 15:21",
		elementCount = 16,
		inspectionRenderedElementCount = 15,
		inspectionStatus = "PARTIAL_RENDER",
	},
	park_a = {
		castFile = "hh_room_park.cct",
		castMd5 = "03e0a697b31f6c6e33f04526372f4c71",
		templateName = "park_a",
		authoredDateText = "26.8.2003 / 13:19",
		elementCount = 51,
		inspectionRenderedElementCount = 43,
		inspectionStatus = "PARTIAL_RENDER",
	},
	park_b = {
		castFile = "hh_room_park.cct",
		castMd5 = "03e0a697b31f6c6e33f04526372f4c71",
		templateName = "park_b",
		authoredDateText = "26.8.2003 / 13:19",
		elementCount = 7,
		inspectionRenderedElementCount = 2,
		inspectionStatus = "PARTIAL_RENDER",
	},
	pool_a = {
		castFile = "hh_room_pool.cct",
		castMd5 = "f70bc7ad81a480a69c2375776f10904d",
		templateName = "pool_a",
		authoredDateText = "12.1.2004 / 16:13",
		elementCount = 31,
		inspectionRenderedElementCount = 27,
		inspectionStatus = "PARTIAL_RENDER",
	},
	pool_b = {
		castFile = "hh_room_pool.cct",
		castMd5 = "f70bc7ad81a480a69c2375776f10904d",
		templateName = "pool_b",
		authoredDateText = "23.10.2003 / 10:13",
		elementCount = 27,
		inspectionRenderedElementCount = 24,
		inspectionStatus = "PARTIAL_RENDER",
	},
	pool_tower = {
		castFile = "hh_room_pool.cct",
		castMd5 = "f70bc7ad81a480a69c2375776f10904d",
		templateName = "pool_tower",
		authoredDateText = "23.10.2003 / 10:13",
		elementCount = 7,
		inspectionRenderedElementCount = 6,
		inspectionStatus = "PARTIAL_RENDER",
	},
	md_a = {
		castFile = "hh_room_terrace.cct",
		castMd5 = "58743456b6f6e603d6f2ba45353d05dd",
		templateName = "md_a",
		authoredDateText = "3/10/04 / 16:02",
		elementCount = 34,
		inspectionRenderedElementCount = 28,
		inspectionStatus = "PARTIAL_RENDER",
	},
	theater = {
		castFile = "hh_room_theater.cct",
		castMd5 = "c317233a047f7f05a7ee27e63dd8fb11",
		templateName = "theater",
		authoredDateText = "11.11.2004 / 15:15",
		elementCount = 14,
		inspectionRenderedElementCount = 12,
		inspectionStatus = "PARTIAL_RENDER",
	},
}

for _, template in templates do
	table.freeze(template)
end
table.freeze(templates)

local runtimePublicModelStatus: { [string]: string } = {
	public_welcome_lounge = "NO_SOURCE_CAST",
	public_cafe = "NO_SOURCE_CAST",
	public_terrace = "SPRITES_MAPPED:pool_a",
	public_club_massiva = "NO_SOURCE_CAST",
	public_theatredrome = "SPRITES_MAPPED:theater",
	public_pool_b = "SPRITES_MAPPED:pool_b",
	public_pool_tower = "SPRITES_MAPPED:pool_tower",
	public_park_a = "SPRITES_MAPPED:park_a",
	public_park_b = "SPRITES_MAPPED:park_b",
	public_sun_terrace = "SPRITES_MAPPED:md_a",
	public_cinema = "SPRITES_MAPPED:cinema_a",
}
table.freeze(runtimePublicModelStatus)

local PublicRoomSourceEvidence = table.freeze({
	targetBuild = "UNKNOWN",
	locale = "UNKNOWN",
	geometryMapping = "UNKNOWN",
	pixelComparisonAgainstRuntimeAssets = "NOT_PERFORMED",
	directorRuntimeComparison = "NOT_PERFORMED",
	templates = templates,
	runtimePublicModelStatus = runtimePublicModelStatus,
})

return PublicRoomSourceEvidence
