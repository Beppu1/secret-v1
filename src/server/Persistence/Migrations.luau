--!strict
--[[
	Migrations.luau
	Versioned schema migration & sanitization pipeline for persisted Player profiles and Room configs (Milestone 4).
	Ensures backwards-compatible upgrades whenever new fields are added without ever corrupting saved inventories or credits.
]]

export type SavedInventoryItem = {
	itemId: string,
	defId: string,
	dedication: string?,
}

export type SavedFriendEntry = {
	userId: number,
	name: string,
}

export type PlayerProfileData = {
	schemaVersion: number,
	userId: number,
	name: string,
	figure: string,
	gender: "M" | "F",
	motto: string,
	badgeCode: string,
	badgeVisible: boolean,
	ownedBadges: { string },
	credits: number,
	lastDailyClaimAt: number,
	redeemedVouchers: { [string]: boolean },
	inventory: { SavedInventoryItem },
	friends: { SavedFriendEntry },
	incomingFriendRequests: { SavedFriendEntry },
	ownedRoomIds: { string },
	favourites: { string }?,
}

local Migrations = {}

Migrations.PLAYER_SCHEMA_VERSION = 2
Migrations.ROOM_SCHEMA_VERSION = 2

local function copyStringArray(list: any, fallback: { string }): { string }
	if type(list) ~= "table" then
		local out: { string } = {}
		for i, v in fallback do
			out[i] = v
		end
		return out
	end
	local out: { string } = {}
	for _, v in list do
		if type(v) == "string" then
			table.insert(out, v)
		end
	end
	return out
end

local function copyInventory(list: any): { SavedInventoryItem }
	local out: { SavedInventoryItem } = {}
	if type(list) ~= "table" then
		return out
	end
	local seen: { [string]: boolean } = {}
	for _, entry in list do
		if type(entry) == "table" and type(entry.itemId) == "string" and entry.itemId ~= "" and type(entry.defId) == "string" and entry.defId ~= "" then
			-- Deduplicate item UUIDs on load as an extra anti-duplication invariant
			if not seen[entry.itemId] then
				seen[entry.itemId] = true
				table.insert(out, {
					itemId = entry.itemId,
					defId = entry.defId,
					dedication = if type(entry.dedication) == "string" then entry.dedication else nil,
				})
			end
		end
	end
	return out
end

local function copyFriendList(list: any): { SavedFriendEntry }
	local out: { SavedFriendEntry } = {}
	if type(list) ~= "table" then
		return out
	end
	local seen: { [number]: boolean } = {}
	for _, entry in list do
		if type(entry) == "table" and type(entry.userId) == "number" and type(entry.name) == "string" then
			if not seen[entry.userId] then
				seen[entry.userId] = true
				table.insert(out, {
					userId = entry.userId,
					name = entry.name,
				})
			end
		end
	end
	return out
end

function Migrations.migratePlayerProfile(
	raw: any,
	userId: number,
	fallbackName: string,
	defaultFigure: string,
	defaultGender: "M" | "F",
	defaultBadges: { string },
	startingCredits: number
): PlayerProfileData
	if type(raw) ~= "table" then
		return {
			schemaVersion = Migrations.PLAYER_SCHEMA_VERSION,
			userId = userId,
			name = fallbackName,
			figure = defaultFigure,
			gender = defaultGender,
			motto = "Checking into Hablox '05!",
			badgeCode = defaultBadges[1] or "NEW",
			badgeVisible = true,
			ownedBadges = copyStringArray(nil, defaultBadges),
			credits = startingCredits,
			lastDailyClaimAt = 0,
			redeemedVouchers = {},
			inventory = {},
			friends = {},
			incomingFriendRequests = {},
			ownedRoomIds = {},
			favourites = {},
		}
	end

	local fig = if type(raw.figure) == "string" and #raw.figure == 25 then raw.figure else defaultFigure
	local gender: "M" | "F" = if raw.gender == "F" then "F" elseif raw.gender == "M" then "M" else defaultGender
	local motto = if type(raw.motto) == "string" then string.sub(raw.motto, 1, 60) else "Checking into Hablox '05!"
	local ownedBadges = copyStringArray(raw.ownedBadges, defaultBadges)
	if #ownedBadges == 0 then
		ownedBadges = copyStringArray(nil, defaultBadges)
	end
	local badgeCode = if type(raw.badgeCode) == "string" then raw.badgeCode else ownedBadges[1]
	local badgeVisible = if type(raw.badgeVisible) == "boolean" then raw.badgeVisible else true

	local credits = startingCredits
	if type(raw.credits) == "number" and raw.credits == raw.credits and raw.credits >= 0 then
		credits = math.floor(raw.credits)
	end

	local vouchers: { [string]: boolean } = {}
	if type(raw.redeemedVouchers) == "table" then
		for k, v in raw.redeemedVouchers do
			if type(k) == "string" and v == true then
				vouchers[k] = true
			end
		end
	end

	return {
		schemaVersion = Migrations.PLAYER_SCHEMA_VERSION,
		userId = userId,
		name = if type(raw.name) == "string" and #raw.name > 0 then raw.name else fallbackName,
		figure = fig,
		gender = gender,
		motto = motto,
		badgeCode = badgeCode,
		badgeVisible = badgeVisible,
		ownedBadges = ownedBadges,
		credits = credits,
		lastDailyClaimAt = if type(raw.lastDailyClaimAt) == "number" then raw.lastDailyClaimAt else 0,
		redeemedVouchers = vouchers,
		inventory = copyInventory(raw.inventory),
		friends = copyFriendList(raw.friends),
		incomingFriendRequests = copyFriendList(raw.incomingFriendRequests),
		ownedRoomIds = copyStringArray(raw.ownedRoomIds, {}),
		favourites = copyStringArray(raw.favourites, {}),
	}
end

return table.freeze(Migrations)
