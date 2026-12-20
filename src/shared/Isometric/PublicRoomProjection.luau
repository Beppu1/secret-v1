--!strict
--[[
	PublicRoomProjection.luau
	Public-room screen math from hh_room `Room Geometry Class.ls`, driven by a `.room` template's
	`roomdata` (offsetx/offsety/factorx/factory/factorh). Room Interface Class.showRoom passes the roomdata
	offsets to the geometry unchanged, so tiles are in v7 stage pixels (720x540) - the same frame the
	template sprites are drawn in after the Visualizer adds the layout #rect origin to each element.
	offsetz is the visualizer's locZ base, which every template sprite shares, so it is 0 here.
]]

export type Projection = {
	factorX: number,
	factorY: number,
	factorH: number,
	offsetX: number,
	offsetY: number,
	offsetZ: number,
	peopleSize: "sh" | "h",
}

export type HeightQuery = (x: number, y: number) -> number?

local PublicRoomProjection = {}

-- Lingo integer() rounds to the nearest integer, halves away from zero.
function PublicRoomProjection.lingoInteger(v: number): number
	if v >= 0 then
		return math.floor(v + 0.5)
	end
	return -math.floor(-v + 0.5)
end

function PublicRoomProjection.new(roomdata: { [string]: number }): Projection?
	local fx = roomdata.factorx
	local fy = roomdata.factory
	local fh = roomdata.factorh
	if fx == nil or fy == nil or fh == nil then
		return nil
	end
	local peopleSize: "sh" | "h" = if fx < 33 then "sh" else "h"
	local proj: Projection = {
		factorX = fx,
		factorY = fy,
		factorH = fh,
		offsetX = roomdata.offsetx or 0,
		offsetY = roomdata.offsety or 0,
		offsetZ = 0,
		-- Human Class EX: pPeopleSize = getVariable("human.size." & integer(pXFactor)); the casts ship `sh_` (32) and `h_` (64).
		peopleSize = peopleSize,
	}
	return proj
end

-- getScreenCoordinate: the tile's left diamond corner (locH, locV) and its sprite locZ, before integer().
function PublicRoomProjection.screen(p: Projection, x: number, y: number, h: number): (number, number, number)
	local locH = (x - y) * (p.factorX * 0.5) + p.offsetX
	local locV = (y + x) * p.factorY * 0.5 + p.offsetY - h * p.factorH
	local locZ = 1000 * (x + y + 1) + p.offsetZ
	return locH, locV, locZ
end

-- getWorldCoordinate: tile under a stage point. Height 0 wins at once; otherwise heights 1..9 are tried
-- by lifting the point by i * factorh and accepting only a tile whose height is exactly i.
function PublicRoomProjection.world(p: Projection, heightAt: HeightQuery, stageX: number, stageY: number): (number?, number?, number?)
	local int = PublicRoomProjection.lingoInteger
	local ax = (stageX - p.factorY - p.offsetX) / p.factorX
	local tX = int(ax + (stageY - p.offsetY) / p.factorY)
	local tY = int((stageY - p.offsetY) / p.factorY - ax)
	if heightAt(tX, tY) == 0 then
		return tX, tY, 0
	end
	for i = 1, 9 do
		local liftedY = stageY + i * p.factorH
		tX = int(ax + (liftedY - p.offsetY) / p.factorY)
		tY = int((liftedY - p.offsetY) / p.factorY - ax)
		if heightAt(tX, tY) == i then
			return tX, tY, i
		end
	end
	return nil, nil, nil
end

-- Human Class EX draws the avatar canvas at the screen coordinate; with pLocFix (-1, 2) and the -10
-- part offset and canvas registration H - 8, the parts' foot point sits at (locH + factorx/2 - 1, locV - 10).
function PublicRoomProjection.avatarRoot(p: Projection, locH: number, locV: number): (number, number)
	return locH + p.factorX * 0.5 - 1, locV - 10
end

-- Human Class EX: locZ = screen locZ + 2, plus height * 1000 only for `h` figures (pCorrectLocZ).
function PublicRoomProjection.avatarLocZ(p: Projection, x: number, y: number, h: number): number
	local _, _, locZ = PublicRoomProjection.screen(p, x, y, h)
	local extra = if p.peopleSize == "h" then h * 1000 else 0
	return PublicRoomProjection.lingoInteger(locZ + extra) + 2
end

return table.freeze(PublicRoomProjection)
