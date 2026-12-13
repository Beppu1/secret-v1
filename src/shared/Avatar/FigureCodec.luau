--!strict
--[[
	FigureCodec.luau
	Exact Habbo Release 7 (2005) 25-digit avatar figure string codec.
	Verified directly from hh_shared/Cast External ParentScript 32 - Figure System Class.ls:
	  Part serialization order: ["hr", "hd", "lg", "sh", "ch"]
	  Each part = 3-digit zero-padded setId + 2-digit zero-padded colorId (5 digits x 5 = 25 digits).
	Also implements V7 bright-white Ink 41 clamp (R+G+B > 238*3 -> #EEEEEE).

	Set ids, the part models each set changes and each set's colours come from FigureData.luau
	(the client's figure part list, filtered to models in the Release 7 people casts), read the way
	Figure System Class does: a set's colour id is its 1-based position in that set's colour list,
	and every part the set changes takes that colour.
]]

local Constants = require("../Config/Constants")
local FigureData = require("./FigureData")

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

-- Model ("001") per body part the figure draws; hd sets also change ey/fc/bd/lh/rh, ch sets ls/rs.
export type AvatarModels = {
	hd: string,
	ey: string,
	fc: string,
	bd: string,
	lh: string,
	rh: string,
	hr: string,
	ch: string,
	ls: string,
	rs: string,
	lg: string,
	sh: string,
}

-- One selectable set from the part list: set id, part -> model, colours as 0xRRGGBB.
export type FigureSet = {
	read s: number,
	read p: { [string]: string },
	read c: { number },
}

-- RGB per main figure part (hr, hd, ch, lg, sh) after the V7 white clamp.
export type FigureColors = {
	hr: RGBTuple,
	hd: RGBTuple,
	ch: RGBTuple,
	lg: RGBTuple,
	sh: RGBTuple,
}

local FigureCodec = {}

FigureCodec.MAIN_PARTS = table.freeze({ "hr", "hd", "ch", "lg", "sh" })

local SUB_PARTS: { [string]: { string } } = {
	hr = { "hr" },
	hd = { "hd", "ey", "fc", "bd", "lh", "rh" },
	ch = { "ch", "ls", "rs" },
	lg = { "lg" },
	sh = { "sh" },
}
FigureCodec.SUB_PARTS = table.freeze(SUB_PARTS)

type SetLocation = { gender: Gender, part: string, index: number, set: FigureSet }

-- Set ids are unique across both genders, so a figure string resolves without its gender.
local SET_BY_ID: { [number]: SetLocation } = {}
for _, g in { "M", "F" } :: { Gender } do
	for _, part in FigureCodec.MAIN_PARTS do
		for index, set in (FigureData :: any)[g][part] do
			SET_BY_ID[set.s] = { gender = g, part = part, index = index, set = set }
		end
	end
end

-- Selectable sets for one main part, in the order the figure creator's arrows step through them.
function FigureCodec.getPartSets(gender: Gender, part: string): { FigureSet }
	return (FigureData :: any)[if gender == "F" then "F" else "M"][part]
end

-- Position (1-based) of a set in its part list, or nil when the id is not in the list.
function FigureCodec.getSetIndex(setId: number): number?
	local loc = SET_BY_ID[setId]
	return if loc ~= nil then loc.index else nil
end

-- The set for a part, falling back to the part's first set like Figure System Class checkAndFixFigure.
local function setFor(part: string, setId: number, gender: Gender): FigureSet
	local loc = SET_BY_ID[setId]
	if loc ~= nil and loc.part == part then
		return loc.set
	end
	return FigureCodec.getPartSets(gender, part)[1]
end

local function hexToRgb(hex: number): RGBTuple
	return { bit32.rshift(hex, 16), bit32.band(bit32.rshift(hex, 8), 0xFF), bit32.band(hex, 0xFF) }
end

-- Colour of a set at a 1-based colour id; ids past the list wrap to 1 (getColorOfPartByOrderNum).
function FigureCodec.setColorRGB(set: FigureSet, colorId: number): RGBTuple
	local idx = math.floor(colorId)
	if idx < 1 or idx > #set.c then
		idx = 1
	end
	local rgb = hexToRgb(set.c[idx])
	local r, g, b = FigureCodec.clampV7White(rgb[1], rgb[2], rgb[3])
	return { r, g, b }
end

local function parsedOrDefault(figureStr: string, gender: Gender?): AvatarFigure
	local parsed = FigureCodec.decode(figureStr)
		or FigureCodec.decode(
			if gender == "F" then FigureCodec.DEFAULT_FIGURE_F else FigureCodec.DEFAULT_FIGURE_M
		)
	assert(parsed ~= nil, "default figure valid")
	return parsed
end

--[[
	Canonical model resolver shared by AvatarView, InfoStand, WardrobeWindow and HotelView, so the
	editor preview, InfoStand, HotelView portrait and room sprites always agree.
]]
function FigureCodec.resolvePartModels(figureStr: string, gender: Gender?): AvatarModels
	local g: Gender = if gender == "F" then "F" else "M"
	local parsed = parsedOrDefault(figureStr, g)
	local models: { [string]: string } = {}
	for _, part in FigureCodec.MAIN_PARTS do
		local set = setFor(part, (parsed :: any)[part].setId, g)
		for _, sub in SUB_PARTS[part] do
			models[sub] = set.p[sub] or "001"
		end
	end
	return models :: any
end

-- RGB per main part for a figure string (the colour every part of that set is drawn with).
function FigureCodec.resolveColors(figureStr: string, gender: Gender?): FigureColors
	local g: Gender = if gender == "F" then "F" else "M"
	local parsed = parsedOrDefault(figureStr, g)
	local colors: { [string]: RGBTuple } = {}
	for _, part in FigureCodec.MAIN_PARTS do
		local entry: FigurePartEntry = (parsed :: any)[part]
		colors[part] = FigureCodec.setColorRGB(setFor(part, entry.setId, g), entry.colorId)
	end
	return colors :: any
end

-- Figure System Class validateFigure: every set must be in the gender's list and every colour
-- id inside that set's colour list.
function FigureCodec.isValidForGender(figureStr: string, gender: Gender): boolean
	local parsed = FigureCodec.decode(figureStr)
	if parsed == nil then
		return false
	end
	for _, part in FigureCodec.MAIN_PARTS do
		local entry: FigurePartEntry = (parsed :: any)[part]
		local loc = SET_BY_ID[entry.setId]
		if loc == nil or loc.part ~= part or loc.gender ~= gender then
			return false
		end
		if entry.colorId < 1 or entry.colorId > #loc.set.c then
			return false
		end
	end
	return true
end

-- Registration Interface Class createDefaultFigure (not random): each part's first set, first colour.
FigureCodec.DEFAULT_FIGURE_M = "1000118001270012900121001" -- hr=100-01, hd=180-01, lg=270-01, sh=290-01, ch=210-01
FigureCodec.DEFAULT_FIGURE_F = "5000160001695017250163001" -- hr=500-01, hd=600-01, lg=695-01, sh=725-01, ch=630-01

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

function FigureCodec.normalizeGender(gender: string?): Gender
	if gender == "F" or gender == "f" then
		return "F"
	end
	return "M"
end

function FigureCodec.defaultForUserId(userId: number): (string, Gender)
	-- Deterministic varied starter look per userId, drawn only from the real part list.
	local absId = math.abs(math.floor(userId))
	local gender: Gender = if absId % 2 == 1 then "F" else "M"
	local figure: { [string]: FigurePartEntry } = {}
	for i, part in FigureCodec.MAIN_PARTS do
		local sets = FigureCodec.getPartSets(gender, part)
		local set = if part == "hd" then sets[1] else sets[(math.floor(absId / (i + 1)) % #sets) + 1]
		figure[part] = { setId = set.s, colorId = (math.floor(absId / (i + 2)) % #set.c) + 1 }
	end
	return FigureCodec.encode(figure :: any), gender
end

return table.freeze(FigureCodec)
