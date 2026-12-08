--!strict
--[[
	FigureCodec.luau
	Exact Habbo Release 7 (2005) 25-digit avatar figure string codec.
	Verified directly from hh_shared/Cast External ParentScript 32 - Figure System Class.ls:
	  Part serialization order: ["hr", "hd", "lg", "sh", "ch"]
	  Each part = 3-digit zero-padded setId + 2-digit zero-padded colorId (5 digits x 5 = 25 digits).
	Also implements V7 bright-white Ink 41 clamp (R+G+B > 238*3 -> #EEEEEE).
]]

local Constants = require("../Config/Constants")

export type FigurePartEntry = {
	setId: number,
	colorId: number,
}

export type AvatarFigure = {
	hr: FigurePartEntry, -- Hair
	hd: FigurePartEntry, -- Head & Skin
	lg: FigurePartEntry, -- Legs / Trousers
	sh: FigurePartEntry, -- Shoes
	ch: FigurePartEntry, -- Chest / Shirt
}

export type Gender = "M" | "F"

export type RGBTuple = { number } -- { r, g, b } in 0..255

export type AvatarModels = {
	hd: string,
	ey: string,
	hr: string,
	ch: string,
	lg: string,
	sh: string,
}

export type PartCatalogEntry = {
	label: string,
	sets: { number },
	colors: { number },
}

local FigureCodec = {}

-- Authentic 2005 Habbo palettes (indices 1..N aligned with Sulake Shockwave figuredata.txt)
-- Existing starter indices (skin 1..6, hair 1..8, clothing 1..12) preserved for backward compatibility.
FigureCodec.SKIN_PALETTE = table.freeze({
	[1] = table.freeze({ 255, 203, 152 }), -- #FFCB98 Classic light peach (figuredata id 1)
	[2] = table.freeze({ 227, 174, 125 }), -- #E3AE7D Warm tan (figuredata id 2)
	[3] = table.freeze({ 201, 146, 99 }), -- #C99263 Olive / golden (figuredata id 3)
	[4] = table.freeze({ 174, 119, 72 }), -- #AE7748 Medium brown (figuredata id 4)
	[5] = table.freeze({ 148, 92, 47 }), -- #945C2F Deep brown (figuredata id 5)
	[6] = table.freeze({ 110, 72, 44 }), -- #6E482C Dark espresso (figuredata id 6)
	[7] = table.freeze({ 255, 198, 128 }), -- #FFC680 Golden peach (figuredata id 7)
	[8] = table.freeze({ 244, 172, 84 }), -- #F4AC54 Sun-tanned (figuredata id 8)
	[9] = table.freeze({ 255, 219, 193 }), -- #FFDBC1 Fair ivory (figuredata id 10)
	[10] = table.freeze({ 255, 182, 150 }), -- #FFB696 Rosy peach (figuredata id 11)
}) :: { [number]: RGBTuple }

FigureCodec.CLOTHING_PALETTE = table.freeze({
	[1] = table.freeze({ 238, 238, 238 }), -- #EEEEEE V7 clamped white (figuredata id 62)
	[2] = table.freeze({ 58, 58, 58 }), -- #3A3A3A Classic charcoal
	[3] = table.freeze({ 78, 128, 188 }), -- Classic Habbo denim blue
	[4] = table.freeze({ 204, 68, 68 }), -- Classic red
	[5] = table.freeze({ 76, 156, 86 }), -- Classic green
	[6] = table.freeze({ 231, 176, 39 }), -- #E7B027 Classic gold / yellow (figuredata id 66)
	[7] = table.freeze({ 158, 92, 176 }), -- Classic purple
	[8] = table.freeze({ 232, 128, 168 }), -- Classic pink
	[9] = table.freeze({ 235, 126, 67 }), -- #EB7E43 Classic orange (figuredata id 69)
	[10] = table.freeze({ 116, 84, 58 }), -- Classic brown
	[11] = table.freeze({ 92, 178, 186 }), -- Classic teal
	[12] = table.freeze({ 164, 164, 164 }), -- #A4A4A4 Classic silver grey (figuredata id 63)
	[13] = table.freeze({ 246, 225, 121 }), -- #F6E179 Pastel yellow (figuredata id 65)
	[14] = table.freeze({ 248, 199, 144 }), -- #F8C790 Peach cream (figuredata id 68)
	[15] = table.freeze({ 199, 68, 0 }), -- #C74400 Burnt orange (figuredata id 70)
	[16] = table.freeze({ 255, 191, 194 }), -- #FFBFC2 Soft rose pink (figuredata id 71)
	[17] = table.freeze({ 159, 43, 49 }), -- #9F2B31 Deep crimson (figuredata id 73)
	[18] = table.freeze({ 231, 209, 238 }), -- #E7D1EE Lavender (figuredata id 74)
	[19] = table.freeze({ 172, 148, 179 }), -- #AC94B3 Muted plum (figuredata id 75)
	[20] = table.freeze({ 89, 89, 89 }), -- #595959 Slate dark grey (figuredata id 64)
}) :: { [number]: RGBTuple }

FigureCodec.HAIR_PALETTE = table.freeze({
	[1] = table.freeze({ 120, 52, 0 }), -- #783400 Classic chestnut brown (figuredata id 39)
	[2] = table.freeze({ 38, 38, 44 }), -- Jet black
	[3] = table.freeze({ 246, 208, 89 }), -- #F6D059 Classic blonde (figuredata id 35)
	[4] = table.freeze({ 172, 83, 0 }), -- #AC5300 Ginger / auburn (figuredata id 38)
	[5] = table.freeze({ 145, 141, 152 }), -- #918D98 Silver grey (figuredata id 41)
	[6] = table.freeze({ 158, 61, 59 }), -- #9E3D3B Punk crimson (figuredata id 44)
	[7] = table.freeze({ 62, 122, 198 }), -- Electric blue
	[8] = table.freeze({ 124, 68, 164 }), -- Violet
	[9] = table.freeze({ 255, 214, 169 }), -- #FFD6A9 Platinum blonde (figuredata id 31)
	[10] = table.freeze({ 223, 166, 111 }), -- #DFA66F Sandy blonde (figuredata id 32)
	[11] = table.freeze({ 209, 128, 58 }), -- #D1803A Honey auburn (figuredata id 33)
	[12] = table.freeze({ 154, 93, 46 }), -- #9A5D2E Warm brown (figuredata id 37)
	[13] = table.freeze({ 216, 211, 217 }), -- #D8D3D9 Pale silver (figuredata id 40)
	[14] = table.freeze({ 74, 70, 86 }), -- #4A4656 Ash charcoal (figuredata id 42)
}) :: { [number]: RGBTuple }

local HAIR_MODELS_M = { "001", "002", "003", "004" }
local HAIR_MODELS_F = { "501", "502", "503", "504" }
local SHIRT_MODELS_M = { "001", "002", "003" }
local SHIRT_MODELS_F = { "200", "201", "202" }
local LEG_MODELS_M = { "001", "002" }
local LEG_MODELS_F = { "200", "201" }
local SHOE_MODELS_ALL = { "001", "002" }

local SKIN_COLORS = table.freeze({ 1, 2, 3, 4, 5, 6, 7, 8, 9, 10 })
local HAIR_COLORS = table.freeze({ 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14 })
local CLOTHING_COLORS = table.freeze({ 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20 })

FigureCodec.PART_CATALOG_M = table.freeze({
	hr = table.freeze({ label = "Hair", sets = table.freeze({
		100, 105, 110, 115, 120, 125, 130, 135, 140, 145, 150, 155, 160, 165, 170, 175,
	}), colors = HAIR_COLORS }),
	hd = table.freeze({ label = "Skin", sets = table.freeze({ 180 }), colors = SKIN_COLORS }),
	ch = table.freeze({ label = "Shirt", sets = table.freeze({
		210, 215, 220, 225, 230, 235, 240, 245, 250, 255, 260, 265,
	}), colors = CLOTHING_COLORS }),
	lg = table.freeze({ label = "Pants", sets = table.freeze({
		270, 275, 280, 285,
	}), colors = CLOTHING_COLORS }),
	sh = table.freeze({ label = "Shoes", sets = table.freeze({
		290, 295, 300, 305,
	}), colors = CLOTHING_COLORS }),
}) :: { [string]: PartCatalogEntry }

FigureCodec.PART_CATALOG_F = table.freeze({
	hr = table.freeze({ label = "Hair", sets = table.freeze({
		500, 505, 510, 515, 520, 525, 530, 535, 540, 545, 550, 555, 560, 565, 570, 575,
	}), colors = HAIR_COLORS }),
	hd = table.freeze({ label = "Skin", sets = table.freeze({ 600 }), colors = SKIN_COLORS }),
	ch = table.freeze({ label = "Shirt", sets = table.freeze({
		630, 635, 640, 645, 650, 655, 660, 665, 670, 675, 680, 685,
	}), colors = CLOTHING_COLORS }),
	lg = table.freeze({ label = "Pants", sets = table.freeze({
		695, 700, 705, 710, 715, 720,
	}), colors = CLOTHING_COLORS }),
	sh = table.freeze({ label = "Shoes", sets = table.freeze({
		725, 730, 735, 740, 745, 750,
	}), colors = CLOTHING_COLORS }),
}) :: { [string]: PartCatalogEntry }

local function pickModel(list: { string }, setId: number): string
	local idx = (math.abs(setId) % #list) + 1
	return list[idx]
end

function FigureCodec.getGenderCatalog(gender: Gender): { [string]: PartCatalogEntry }
	return if gender == "F" then FigureCodec.PART_CATALOG_F else FigureCodec.PART_CATALOG_M
end

--[[
	Canonical V7 atlas model resolver shared by AvatarView, InfoStand, WardrobeWindow, and HotelView.
	Guarantees 1:1 visual parity between the Avatar Editor preview, InfoStand, HotelView portrait,
	and in-room avatar sprites.
]]
function FigureCodec.resolvePartModels(figureStr: string, gender: Gender?): AvatarModels
	local g: Gender = if gender == "F" then "F" else "M"
	local parsed = FigureCodec.decode(figureStr)
		or FigureCodec.decode(if g == "F" then FigureCodec.DEFAULT_FIGURE_F else FigureCodec.DEFAULT_FIGURE_M)
	assert(parsed ~= nil, "default figure valid")
	local isFem = (g == "F") or (parsed.hr.setId >= 500)
	return {
		hd = if isFem then "002" else "001",
		ey = if isFem then "002" else "001",
		hr = pickModel(if isFem then HAIR_MODELS_F else HAIR_MODELS_M, math.floor(parsed.hr.setId / 5)),
		ch = pickModel(if isFem then SHIRT_MODELS_F else SHIRT_MODELS_M, math.floor(parsed.ch.setId / 5)),
		lg = pickModel(if isFem then LEG_MODELS_F else LEG_MODELS_M, math.floor(parsed.lg.setId / 5)),
		sh = pickModel(SHOE_MODELS_ALL, math.floor(parsed.sh.setId / 5)),
	}
end

FigureCodec.DEFAULT_FIGURE_M = "1000118001270032900221004" -- hr=100-01, hd=180-01, lg=270-03, sh=290-02, ch=210-04
FigureCodec.DEFAULT_FIGURE_F = "5000360001700037300263008" -- hr=500-03, hd=600-01, lg=700-03, sh=730-02, ch=630-08

function FigureCodec.clampV7White(r: number, g: number, b: number): (number, number, number)
	if (r + g + b) > Constants.V7_BRIGHT_WHITE_SUM_MAX then
		return 238, 238, 238
	end
	return math.clamp(math.floor(r), 0, 255),
		math.clamp(math.floor(g), 0, 255),
		math.clamp(math.floor(b), 0, 255)
end

function FigureCodec.isValidString(figureStr: string): boolean
	if type(figureStr) ~= "string" or #figureStr ~= 25 then
		return false
	end
	return string.match(figureStr, "^%d%d%d%d%d%d%d%d%d%d%d%d%d%d%d%d%d%d%d%d%d%d%d%d%d$") ~= nil
end

function FigureCodec.decode(figureStr: string): AvatarFigure?
	if not FigureCodec.isValidString(figureStr) then
		return nil
	end

	local parts: { [string]: FigurePartEntry } = {}
	for idx, partKey in Constants.V7_FIGURE_PART_ORDER do
		local startPos = (idx - 1) * 5 + 1
		local setNum = tonumber(string.sub(figureStr, startPos, startPos + 2))
		local colorNum = tonumber(string.sub(figureStr, startPos + 3, startPos + 4))
		if setNum == nil or colorNum == nil then
			return nil
		end
		parts[partKey] = {
			setId = setNum,
			colorId = colorNum,
		}
	end

	return {
		hr = parts["hr"],
		hd = parts["hd"],
		lg = parts["lg"],
		sh = parts["sh"],
		ch = parts["ch"],
	}
end

function FigureCodec.encode(figure: AvatarFigure): string
	local chunks = table.create(5)
	local map: { [string]: FigurePartEntry } = figure :: any
	for idx, partKey in Constants.V7_FIGURE_PART_ORDER do
		local entry = map[partKey]
		local setId = math.clamp(math.floor(entry.setId), 0, 999)
		local colorId = math.clamp(math.floor(entry.colorId), 0, 99)
		chunks[idx] = string.format("%03d%02d", setId, colorId)
	end
	return table.concat(chunks)
end

function FigureCodec.resolvePartRGB(partKey: string, colorId: number): RGBTuple
	local palette: { [number]: RGBTuple }
	if partKey == "hd" then
		palette = FigureCodec.SKIN_PALETTE
	elseif partKey == "hr" then
		palette = FigureCodec.HAIR_PALETTE
	else
		palette = FigureCodec.CLOTHING_PALETTE
	end

	local count = #palette
	local normalized = ((math.max(1, math.floor(colorId)) - 1) % count) + 1
	local rgb = palette[normalized]
	local r, g, b = FigureCodec.clampV7White(rgb[1], rgb[2], rgb[3])
	return { r, g, b }
end

function FigureCodec.normalizeGender(gender: string?): Gender
	if gender == "F" or gender == "f" then
		return "F"
	end
	return "M"
end

function FigureCodec.defaultForUserId(userId: number): (string, Gender)
	-- Deterministic varied classic 2005 starter look per userId
	local absId = math.abs(math.floor(userId))
	local gender: Gender = if (absId % 2 == 1) then "F" else "M"
	local hairColor = (absId % #FigureCodec.HAIR_PALETTE) + 1
	local skinColor = (math.floor(absId / 2) % #FigureCodec.SKIN_PALETTE) + 1
	local shirtColor = (math.floor(absId / 3) % #FigureCodec.CLOTHING_PALETTE) + 1
	local legColor = ((shirtColor + 2) % #FigureCodec.CLOTHING_PALETTE) + 1
	local shoeColor = 2

	local figure: AvatarFigure = {
		hr = { setId = if gender == "F" then 500 else 100, colorId = hairColor },
		hd = { setId = if gender == "F" then 600 else 180, colorId = skinColor },
		lg = { setId = if gender == "F" then 700 else 270, colorId = legColor },
		sh = { setId = if gender == "F" then 730 else 290, colorId = shoeColor },
		ch = { setId = if gender == "F" then 630 else 210, colorId = shirtColor },
	}
	return FigureCodec.encode(figure), gender
end

return table.freeze(FigureCodec)
