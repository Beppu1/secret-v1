--!strict
--[[
	PlayerProfileStore.luau
	Durable versioned Player_<userId> persistence combining SessionLock + Migrations + retry backoff (Milestone 4).
	Pluggable DataStore backend allows 100% deterministic headless Luau testing and seamless Roblox DataStoreService binding.
]]

local Migrations = require("./Migrations")
local SessionLock = require("./SessionLock")

export type ProfileKVBackend = {
	getAsync: (key: string) -> (boolean, any),
	setAsync: (key: string, payload: any) -> boolean,
	updateAsync: (key: string, transform: (current: any) -> any) -> (boolean, any),
	retryDelayFn: ((attempt: number) -> ())?,
}

export type LoadDefaults = {
	name: string,
	figure: string,
	gender: "M" | "F",
	ownedBadges: { string },
	startingCredits: number,
}

export type PlayerProfileStoreInstance = {
	loadAndLock: (
		self: PlayerProfileStoreInstance,
		userId: number,
		defaults: LoadDefaults,
		nowSec: number
	) -> (boolean, Migrations.PlayerProfileData?, boolean, string?),
	saveProfile: (self: PlayerProfileStoreInstance, profile: Migrations.PlayerProfileData, nowSec: number) -> boolean,
	releaseLock: (self: PlayerProfileStoreInstance, userId: number) -> boolean,
	renewLock: (self: PlayerProfileStoreInstance, userId: number, nowSec: number) -> boolean,
	getJobId: (self: PlayerProfileStoreInstance) -> string,
}

type StoreState = {
	_jobId: string,
	_backend: ProfileKVBackend,
	_locker: SessionLock.SessionLockInstance,
	_memData: { [string]: any },
}

local PlayerProfileStore = {}
PlayerProfileStore.__index = PlayerProfileStore

local function profileKey(userId: number): string
	return "Player_" .. tostring(userId)
end

local function lockKey(userId: number): string
	return "Lock_Player_" .. tostring(userId)
end

local function deepCloneProfile(p: Migrations.PlayerProfileData): Migrations.PlayerProfileData
	local inv: { Migrations.SavedInventoryItem } = table.create(#p.inventory) :: any
	for i, it in p.inventory do
		inv[i] = { itemId = it.itemId, defId = it.defId, dedication = it.dedication }
	end
	local friends: { Migrations.SavedFriendEntry } = table.create(#p.friends) :: any
	for i, f in p.friends do
		friends[i] = { userId = f.userId, name = f.name }
	end
	local reqs: { Migrations.SavedFriendEntry } = table.create(#p.incomingFriendRequests) :: any
	for i, r in p.incomingFriendRequests do
		reqs[i] = { userId = r.userId, name = r.name }
	end
	local badges: { string } = table.create(#p.ownedBadges) :: any
	for i, b in p.ownedBadges do
		badges[i] = b
	end
	local rooms: { string } = table.create(#p.ownedRoomIds) :: any
	for i, rid in p.ownedRoomIds do
		rooms[i] = rid
	end
	local vouchers: { [string]: boolean } = {}
	for k, v in p.redeemedVouchers do
		vouchers[k] = v
	end
	return {
		schemaVersion = p.schemaVersion,
		userId = p.userId,
		name = p.name,
		figure = p.figure,
		gender = p.gender,
		motto = p.motto,
		badgeCode = p.badgeCode,
		badgeVisible = p.badgeVisible,
		ownedBadges = badges,
		credits = p.credits,
		lastDailyClaimAt = p.lastDailyClaimAt,
		redeemedVouchers = vouchers,
		inventory = inv,
		friends = friends,
		incomingFriendRequests = reqs,
		ownedRoomIds = rooms,
		favourites = table.clone(p.favourites or {}),
	}
end

function PlayerProfileStore.new(jobId: string, backend: ProfileKVBackend?, lockTtlSec: number?): PlayerProfileStoreInstance
	local memData: { [string]: any } = {}
	local resolvedBackend: ProfileKVBackend = backend or {
		getAsync = function(key: string): (boolean, any)
			return true, memData[key]
		end,
		setAsync = function(key: string, payload: any): boolean
			memData[key] = payload
			return true
		end,
		updateAsync = function(key: string, transform: (current: any) -> any): (boolean, any)
			local nextVal = transform(memData[key])
			memData[key] = nextVal
			return true, nextVal
		end,
	}

	local locker = SessionLock.new(lockTtlSec or 180, {
		updateAsync = resolvedBackend.updateAsync,
	})

	local self: StoreState = {
		_jobId = jobId,
		_backend = resolvedBackend,
		_locker = locker,
		_memData = memData,
	}
	setmetatable(self :: any, PlayerProfileStore)
	return (self :: any) :: PlayerProfileStoreInstance
end

local MAX_DATASTORE_RETRIES = 3

function PlayerProfileStore.loadAndLock(
	self: StoreState,
	userId: number,
	defaults: LoadDefaults,
	nowSec: number
): (boolean, Migrations.PlayerProfileData?, boolean, string?)
	local locked, conflict = self._locker:acquire(lockKey(userId), self._jobId, nowSec)
	if not locked then
		return false, nil, false, "SESSION_LOCKED:" .. tostring(conflict)
	end

	local callOk = false
	local ok = false
	local raw: any = nil
	for attempt = 1, MAX_DATASTORE_RETRIES do
		callOk, ok, raw = pcall(self._backend.getAsync, profileKey(userId))
		if callOk and ok then
			break
		end
		if attempt < MAX_DATASTORE_RETRIES and self._backend.retryDelayFn ~= nil then
			self._backend.retryDelayFn(attempt)
		end
	end
	if not callOk or not ok then
		self._locker:release(lockKey(userId), self._jobId)
		return false, nil, false, "DATASTORE_READ_FAILED"
	end

	local isNewProfile = (raw == nil)
	local migrated = Migrations.migratePlayerProfile(
		raw,
		userId,
		defaults.name,
		defaults.figure,
		defaults.gender,
		defaults.ownedBadges,
		defaults.startingCredits
	)
	return true, migrated, isNewProfile, nil
end

function PlayerProfileStore.saveProfile(
	self: StoreState,
	profile: Migrations.PlayerProfileData,
	nowSec: number
): boolean
	-- Strictly require that THIS server currently holds the active session lock before writing!
	local owner = self._locker:getLockOwner(lockKey(profile.userId), nowSec)
	if owner ~= self._jobId then
		return false
	end
	self._locker:renew(lockKey(profile.userId), self._jobId, nowSec)
	local payload = deepCloneProfile(profile)
	for attempt = 1, MAX_DATASTORE_RETRIES do
		local callOk, saved = pcall(self._backend.setAsync, profileKey(profile.userId), payload)
		if callOk and saved == true then
			return true
		end
		if attempt < MAX_DATASTORE_RETRIES and self._backend.retryDelayFn ~= nil then
			self._backend.retryDelayFn(attempt)
		end
	end
	return false
end

function PlayerProfileStore.renewLock(self: StoreState, userId: number, nowSec: number): boolean
	return self._locker:renew(lockKey(userId), self._jobId, nowSec)
end

function PlayerProfileStore.releaseLock(self: StoreState, userId: number): boolean
	return self._locker:release(lockKey(userId), self._jobId)
end

function PlayerProfileStore.getJobId(self: StoreState): string
	return self._jobId
end

return PlayerProfileStore
