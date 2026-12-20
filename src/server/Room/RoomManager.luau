--!strict
--[[
	RoomManager.luau
	Server-side coordinator managing public & private RoomState instances,
	player sessions (look, motto, badges, Hand inventory), room creation,
	Catalogue acquisition, ownership-enforced furniture placement/move/pickup/toggle,
	floor/wall styling, persistent room configuration saving/reloading, and rate limits.
]]

local Validator = require("../Security/Validator")
local RateLimiter = require("../Security/RateLimiter")
local RoomState = require("./RoomState")
local RoomConfigStore = require("../Persistence/RoomConfigStore")
local Migrations = require("../Persistence/Migrations")
local PlayerProfileStore = require("../Persistence/PlayerProfileStore")
local EconomyService = require("../Economy/EconomyService")
local TradeService = require("../Economy/TradeService")
local FriendService = require("../Social/FriendService")

export type Transport = {
	sendToUser: (userId: number, eventName: string, payload: any) -> (),
	broadcastToUsers: (userIds: { number }, eventName: string, payload: any) -> (),
}

export type ManagerHooks = {
	onPlayerRoomChanged: ((userId: number, oldRoomId: string?, newRoomId: string?) -> ())?,
	filterPersistentText: ((rawText: string, fromUserId: number) -> string)?,
	filterPrivateMessage: ((rawText: string, fromUserId: number, toUserId: number) -> string)?,
	roomConfigBackend: RoomConfigStore.StorageBackend?,
	profileBackend: PlayerProfileStore.ProfileKVBackend?,
	jobId: string?,
	wallClock: (() -> number)?,
}

export type ManagerDeps = {
	Constants: any,
	RoomModels: any,
	RoomStyles: any,
	IsoCoord: any,
	HeightmapParser: any,
	OccupancyGrid: any,
	Pathfinder: any,
	FigureCodec: any,
	AvatarAnimator: any,
	BadgeCatalog: any,
	FurniCatalog: any,
	FurniPlacement: any,
	PacketSchemas: any,
}

export type HandItem = {
	itemId: string,
	defId: string,
	dedication: string?,
}

type PlayerSession = {
	userId: number,
	name: string,
	figure: string,
	gender: "M" | "F",
	motto: string,
	badgeCode: string,
	badgeVisible: boolean,
	ownedBadges: { string },
	inventory: { HandItem },
	retiredItems: { HandItem },
	handPage: number,
	tradeId: string?,
	ownedRoomIds: { string },
	favourites: { string },
	roomId: string?,
	profileLoaded: boolean,
}

type RoomManagerState = {
	_deps: ManagerDeps,
	_transport: Transport,
	_hooks: ManagerHooks,
	_configStore: RoomConfigStore.RoomConfigStoreInstance,
	_profileStore: PlayerProfileStore.PlayerProfileStoreInstance,
	_economy: EconomyService.EconomyServiceInstance,
	_trade: TradeService.TradeServiceInstance,
	_friends: FriendService.FriendServiceInstance,
	_rateLimiter: RateLimiter.RateLimiterInstance,
	_defaultRoomId: string,
	_rooms: { [string]: RoomState.RoomStateInstance },
	_roomOrder: { string },
	_players: { [number]: PlayerSession },
	_nextPrivateRoomSeq: number,
	_nextItemSeq: number,
	_lastHeartbeatAt: number,
}

export type RoomManagerInstance = {
	createRoomFromModel: (
		self: RoomManagerInstance,
		roomId: string,
		name: string,
		description: string,
		ownerUserId: number,
		ownerName: string,
		modelId: string,
		maxUsers: number?,
		fresh: boolean?
	) -> RoomState.RoomStateInstance?,
	getRoom: (self: RoomManagerInstance, roomId: string) -> RoomState.RoomStateInstance?,
	getPlayerRoomId: (self: RoomManagerInstance, userId: number) -> string?,
	getPlayerInventory: (self: RoomManagerInstance, userId: number) -> { HandItem },
	getRoomSummaries: (self: RoomManagerInstance) -> { any },
	onPlayerAdded: (self: RoomManagerInstance, userId: number, name: string, startInHotelView: boolean?) -> (),
	onPlayerRemoving: (self: RoomManagerInstance, userId: number) -> (),
	joinRoom: (self: RoomManagerInstance, userId: number, roomId: string, passwordAttempt: string?) -> boolean,
	leaveRoom: (self: RoomManagerInstance, userId: number) -> boolean,
	handleWalkRequest: (self: RoomManagerInstance, userId: number, x: any, y: any, nowSec: number) -> boolean,
	handleSwitchRoomRequest: (self: RoomManagerInstance, userId: number, roomId: any, nowSec: number, passwordAttempt: any?) -> boolean,
	handleLeaveRoomRequest: (self: RoomManagerInstance, userId: number, nowSec: number?) -> boolean,
	handleFavourite: (self: RoomManagerInstance, userId: number, roomId: any, selected: any, nowSec: number) -> boolean,
	handleNavigatorListRequest: (self: RoomManagerInstance, userId: number, nowSec: number) -> boolean,
	handleCreateRoomRequest: (
		self: RoomManagerInstance,
		userId: number,
		name: any,
		description: any,
		modelId: any,
		maxUsers: any,
		nowSec: number,
		options: any?
	) -> (boolean, string?),
	handleUpdateLookRequest: (self: RoomManagerInstance, userId: number, figure: any, gender: any, nowSec: number) -> boolean,
	handleUpdateMottoRequest: (self: RoomManagerInstance, userId: number, rawMotto: any, nowSec: number) -> boolean,
	handleSetBadgeRequest: (self: RoomManagerInstance, userId: number, badgeCode: any, visible: any, nowSec: number) -> boolean,
	handleAvatarActionRequest: (self: RoomManagerInstance, userId: number, actionType: any, param: any, nowSec: number) -> boolean,
	handleLookAtRequest: (self: RoomManagerInstance, userId: number, x: any, y: any, nowSec: number) -> boolean,
	handleSnapshotRequest: (self: RoomManagerInstance, userId: number, nowSec: number?) -> boolean,
	handleInventoryRequest: (self: RoomManagerInstance, userId: number, nowSec: number?, page: any?) -> boolean,
	handleCatalogAcquireRequest: (self: RoomManagerInstance, userId: number, defId: any, nowSec: number, dedication: string?) -> (boolean, string?),
	handlePlaceFurniRequest: (
		self: RoomManagerInstance,
		userId: number,
		itemId: any,
		x: any,
		y: any,
		dir: any,
		nowSec: number
	) -> boolean,
	handleMoveFurniRequest: (
		self: RoomManagerInstance,
		userId: number,
		itemId: any,
		x: any,
		y: any,
		dir: any,
		nowSec: number
	) -> boolean,
	handlePickupFurniRequest: (self: RoomManagerInstance, userId: number, itemId: any, nowSec: number) -> boolean,
	handleToggleFurniRequest: (self: RoomManagerInstance, userId: number, itemId: any, nowSec: number) -> boolean,
	handlePublicBotChat: (self: RoomManagerInstance, userId: number, roomId: string, rawText: string) -> boolean,
	handleSetRoomStyleRequest: (
		self: RoomManagerInstance,
		userId: number,
		wallId: any,
		floorId: any,
		nowSec: number,
		handItemId: any?
	) -> boolean,
	-- Milestone 4: Economy, Safe Trading, Console/Friends, Room Permissions & Profile Lifecycle
	getEconomyService: (self: RoomManagerInstance) -> EconomyService.EconomyServiceInstance,
	getTradeService: (self: RoomManagerInstance) -> TradeService.TradeServiceInstance,
	getFriendService: (self: RoomManagerInstance) -> FriendService.FriendServiceInstance,
	getProfileStore: (self: RoomManagerInstance) -> PlayerProfileStore.PlayerProfileStoreInstance,
	handleClaimDailyCredits: (self: RoomManagerInstance, userId: number, nowSec: number) -> boolean,
	handleRedeemVoucher: (self: RoomManagerInstance, userId: number, rawCode: any, nowSec: number) -> boolean,
	handleTradeStart: (self: RoomManagerInstance, userId: number, targetUserId: any, nowSec: number) -> boolean,
	handleTradeAddItem: (self: RoomManagerInstance, userId: number, itemId: any, nowSec: number) -> boolean,
	handleTradeRemoveItem: (self: RoomManagerInstance, userId: number, itemId: any, nowSec: number) -> boolean,
	handleTradeAccept: (self: RoomManagerInstance, userId: number, nowSec: number) -> boolean,
	handleTradeConfirm: (self: RoomManagerInstance, userId: number, nowSec: number) -> boolean,
	handleTradeCancel: (self: RoomManagerInstance, userId: number) -> boolean,
	handleFriendAdd: (self: RoomManagerInstance, userId: number, targetUserId: any, nowSec: number) -> boolean,
	handleFriendRespond: (self: RoomManagerInstance, userId: number, requesterUserId: any, accept: any, nowSec: number) -> boolean,
	handleFriendRemove: (self: RoomManagerInstance, userId: number, friendUserId: any, nowSec: number) -> boolean,
	handleFriendFollow: (self: RoomManagerInstance, userId: number, friendUserId: any, nowSec: number) -> boolean,
	handleConsolePM: (self: RoomManagerInstance, userId: number, targetUserId: any, rawText: any, nowSec: number) -> boolean,
	handleConsoleSearch: (self: RoomManagerInstance, userId: number, rawQuery: any, nowSec: number) -> boolean,
	handleRoomAccessUpdate: (self: RoomManagerInstance, userId: number, accessMode: any, rawPassword: any, nowSec: number, edit: any?) -> boolean,
	handleRoomRightsUpdate: (self: RoomManagerInstance, userId: number, targetUserId: any, grant: any, nowSec: number) -> boolean,
	handleRoomKick: (self: RoomManagerInstance, userId: number, targetUserId: any, ban: any, nowSec: number) -> boolean,
	handleDoorbellResponse: (self: RoomManagerInstance, userId: number, visitorUserId: any, approve: any, nowSec: number) -> boolean,
	saveAllProfiles: (self: RoomManagerInstance, nowSec: number) -> (),
	shutdownAll: (self: RoomManagerInstance, nowSec: number) -> (),
	triggerAvatarSpeak: (
		self: RoomManagerInstance,
		userId: number,
		gesture: string,
		triggerWave: boolean,
		speakDurationMs: number?,
		chatMode: string?
	) -> (),
	tick: (self: RoomManagerInstance, nowSec: number) -> (),
}

local RoomManager = {}
RoomManager.__index = RoomManager

local MAX_INVENTORY_ITEMS = 500
local MAX_OWNED_ROOMS = 25

local function getWallTime(self: RoomManagerState): number
	if self._hooks.wallClock ~= nil then
		return self._hooks.wallClock()
	end
	return os.time()
end -- Milestone 6 Area 13: supports large Hands (>200 items) safely within DataStore limits

local function getRoomUserIds(self: RoomManagerState, roomId: string, excludeUserId: number?): { number }
	local list: { number } = {}
	for userId, session in self._players do
		if session.roomId == roomId and userId ~= excludeUserId then
			table.insert(list, userId)
		end
	end
	return list
end

local function bumpItemSeqFromId(self: RoomManagerState, itemId: string)
	local seqStr = string.match(itemId, "_(%d+)$")
	if seqStr ~= nil then
		local seqNum = tonumber(seqStr)
		if seqNum ~= nil and seqNum >= self._nextItemSeq then
			self._nextItemSeq = seqNum + 1
		end
	end
end

local function nextItemId(self: RoomManagerState, prefix: string): string
	local id = string.format("%s_%d", prefix, self._nextItemSeq)
	self._nextItemSeq += 1
	return id
end

local function persistRoomConfig(self: RoomManagerState, room: RoomState.RoomStateInstance): boolean
	if room.roomType == "public" then
		return false
	end
	local permSnap = room.permissions:exportState()
	local savedFurni = self._configStore:serializeFurniMap(room:getAllFurniMap())
	for _, record in room.retiredFurni do
		table.insert(savedFurni, record)
	end
	return self._configStore:saveRoom({
		schemaVersion = 2,
		roomId = room.roomId,
		wallId = room.wallId,
		floorId = room.floorId,
		furni = savedFurni,
		meta = {
			name = room.name,
			description = room.description,
			ownerUserId = room.ownerUserId,
			ownerName = room.ownerName,
			modelId = room.modelId,
			maxUsers = room.maxUsers,
			category = room.category,
			showOwner = room.showOwner,
			allowOthersMove = room.allowOthersMove,
		},
		permissions = {
			accessMode = permSnap.accessMode,
			password = permSnap.password,
			rightsUserIds = permSnap.rightsUserIds,
			bannedUserIds = permSnap.bannedUserIds,
		},
	})
end

local function copyItems(session: PlayerSession, first: number, last: number): { HandItem }
	local copy: { HandItem } = {}
	for i = first, last do
		local item = session.inventory[i]
		table.insert(copy, { itemId = item.itemId, defId = item.defId, dedication = item.dedication })
	end
	return copy
end

local function sendInventory(self: RoomManagerState, session: PlayerSession, requested: number?)
	local size = self._deps.Constants.HAND_PAGE_SIZE
	local count = #session.inventory
	local pages = math.max(1, math.ceil(count / size))
	local page = math.clamp(requested or session.handPage, 1, pages)
	session.handPage = page
	self._transport.sendToUser(session.userId, self._deps.PacketSchemas.RemoteNames.InventorySnapshot, {
		page = page,
		pages = pages,
		pageRequest = requested ~= nil,
		items = copyItems(session, (page - 1) * size + 1, math.min(count, page * size)),
		tradeItems = if session.tradeId and not requested then copyItems(session, 1, count) else nil,
	})
end

local function sendPurse(self: RoomManagerState, userId: number, nowSec: number)
	local snap = self._economy:getAccountSnapshot(userId, nowSec)
	if snap ~= nil then
		self._transport.sendToUser(userId, self._deps.PacketSchemas.RemoteNames.PurseUpdated, snap)
	end
end

local function savePlayerProfile(self: RoomManagerState, session: PlayerSession, _nowSec: number): boolean
	-- Never overwrite DataStore if initial loadAndLock failed (prevents profile wipe during lock conflict/outage!)
	if not session.profileLoaded then
		return false
	end
	local wallNow = getWallTime(self)
	local credits, lastDaily, vouchers = self._economy:exportAccountData(session.userId)
	local friendsList, incomingList = self._friends:exportUserSocial(session.userId)
	local invCopy: { Migrations.SavedInventoryItem } = table.create(#session.inventory) :: any
	for i, item in session.inventory do
		invCopy[i] = { itemId = item.itemId, defId = item.defId, dedication = item.dedication }
	end
	-- Retain unsupported items outside the active Hand and trade inventory.
	for _, item in session.retiredItems do
		table.insert(invCopy, item)
	end
	local profile: Migrations.PlayerProfileData = {
		schemaVersion = Migrations.PLAYER_SCHEMA_VERSION,
		userId = session.userId,
		name = session.name,
		figure = session.figure,
		gender = session.gender,
		motto = session.motto,
		badgeCode = session.badgeCode,
		badgeVisible = session.badgeVisible,
		ownedBadges = session.ownedBadges,
		credits = credits,
		lastDailyClaimAt = lastDaily,
		redeemedVouchers = vouchers,
		inventory = invCopy,
		friends = friendsList,
		incomingFriendRequests = incomingList,
		ownedRoomIds = session.ownedRoomIds,
		favourites = table.clone(session.favourites),
	}
	return self._profileStore:saveProfile(profile, wallNow)
end

local function notifyRoomPermissions(self: RoomManagerState, room: RoomState.RoomStateInstance)
	local users = getRoomUserIds(self, room.roomId, nil)
	if #users > 0 then
		self._transport.broadcastToUsers(users, self._deps.PacketSchemas.RemoteNames.RoomPermissionsUpdated, {
			roomId = room.roomId,
			name = room.name,
			description = room.description,
			category = room.category,
			showOwner = room.showOwner,
			allowOthersMove = room.allowOthersMove,
			accessMode = room.permissions:getAccessMode(),
			rightsUserIds = room.permissions:getRightsList(),
		})
	end
end

local PUBLIC_BOT_MAP: { [string]: { userId: number, name: string, greeting: string, servesDrinks: boolean } } = {
	pub_sun_terrace = {
		userId = -1003,
		name = "Lido Guide",
		greeting = "Welcome to Habbo Lido!",
		servesDrinks = true,
	},
	pub_theatredrome = {
		userId = -1005,
		name = "Stage Host",
		greeting = "Welcome to the Theatredrome!",
		servesDrinks = false,
	},
}

local function seedPublicSpaceDecor(self: RoomManagerState)
	local lido = self._rooms["pub_sun_terrace"]
	if lido ~= nil then
		-- No seeded furni: the public-room renderer draws only the v7 template, so server-side items were
		-- invisible obstacles on the original walkable map.
		lido:spawnNpcBot({
			userId = -1003,
			name = "Lido Guide",
			figure = "1000218001270032900121001",
			gender = "M",
			motto = "Poolside chill at Habbo Lido!",
			badgeCode = "HBA",
			x = 6,
			y = 30,
			dir = 4,
			carryItem = "icecream",
		})
	end

	local theatre = self._rooms["pub_theatredrome"]
	if theatre ~= nil then
		-- No seeded furni: the public-room renderer draws only the v7 template, so server-side items were
		-- invisible obstacles on the original walkable map.
		theatre:spawnNpcBot({
			userId = -1005,
			name = "Stage Host",
			figure = "5000218001270012900421001",
			gender = "F",
			motto = "Lights, camera, Theatredrome!",
			badgeCode = "HBA",
			x = 16,
			y = 13,
			dir = 4,
			carryItem = "",
		})
	end
end

function RoomManager.new(
	deps: ManagerDeps,
	transport: Transport,
	hooks: ManagerHooks?
): RoomManagerInstance
	local resolvedHooks: ManagerHooks = hooks or ({} :: ManagerHooks)
	local limiter = RateLimiter.new({
		walk = { capacity = 6, refillPerSec = 4 },
		switch_room = { capacity = 3, refillPerSec = 1 },
		leave_room = { capacity = 4, refillPerSec = 1 },
		snapshot = { capacity = 4, refillPerSec = 1 },
		inventory = { capacity = 6, refillPerSec = 2 },
		navigator = { capacity = 4, refillPerSec = 1 },
		create_room = { capacity = 2, refillPerSec = 0.25 },
		update_look = { capacity = 4, refillPerSec = 1 },
		update_motto = { capacity = 3, refillPerSec = 0.5 },
		set_badge = { capacity = 4, refillPerSec = 1 },
		action = { capacity = 6, refillPerSec = 3 },
		look_at = { capacity = 8, refillPerSec = 5 },
		furni = { capacity = 10, refillPerSec = 5 },
		catalog = { capacity = 8, refillPerSec = 3 },
		economy = { capacity = 5, refillPerSec = 1 },
		trade = { capacity = 12, refillPerSec = 4 },
		friend = { capacity = 6, refillPerSec = 1 },
		pm = { capacity = 6, refillPerSec = 2 },
		room_perm = { capacity = 6, refillPerSec = 1.5 },
	})

	local jobId = resolvedHooks.jobId or "hablox_local_server"
	local profileStore = PlayerProfileStore.new(jobId, resolvedHooks.profileBackend)
	local economy = EconomyService.new()

	local self: RoomManagerState = {
		_deps = deps,
		_transport = transport,
		_hooks = resolvedHooks,
		_configStore = RoomConfigStore.new(resolvedHooks.roomConfigBackend),
		_profileStore = profileStore,
		_economy = economy,
		_trade = nil :: any,
		_friends = nil :: any,
		_rateLimiter = limiter,
		_rooms = {},
		_roomOrder = {},
		-- Only for callers that pass startInHotelView = false/nil (the test suite). The live server
		-- (Main.server) logs everyone in to the Hotel View, as v7 does.
		_defaultRoomId = "pub_theatredrome",
		_players = {},
		_nextPrivateRoomSeq = 1,
		_nextItemSeq = 1000,
		_lastHeartbeatAt = 0,
	}

	self._trade = TradeService.new({
		getPlayerName = function(uid: number): string?
			local p = self._players[uid]
			return if p ~= nil then p.name else nil
		end,
		getPlayerRoomId = function(uid: number): string?
			local p = self._players[uid]
			return if p ~= nil then p.roomId else nil
		end,
		getPlayerInventory = function(uid: number): { TradeService.TradeItem }?
			local p = self._players[uid]
			return if p ~= nil then (p.inventory :: any) else nil
		end,
		getMaxInventorySize = function(): number
			return MAX_INVENTORY_ITEMS
		end,
		commitAtomicSwap = function(
			userA: number,
			itemsFromA: { TradeService.TradeItem },
			userB: number,
			itemsFromB: { TradeService.TradeItem }
		): boolean
			local pA = self._players[userA]
			local pB = self._players[userB]
			if pA == nil or pB == nil then
				return false
			end
			-- Build removal sets & verify exact ownership before mutating either Hand
			local removeA: { [string]: boolean } = {}
			for _, it in itemsFromA do
				removeA[it.itemId] = true
			end
			local removeB: { [string]: boolean } = {}
			for _, it in itemsFromB do
				removeB[it.itemId] = true
			end

			local nextA: { HandItem } = {}
			local foundA = 0
			for _, it in pA.inventory do
				if removeA[it.itemId] then
					foundA += 1
				else
					table.insert(nextA, it)
				end
			end
			local nextB: { HandItem } = {}
			local foundB = 0
			for _, it in pB.inventory do
				if removeB[it.itemId] then
					foundB += 1
				else
					table.insert(nextB, it)
				end
			end
			if foundA ~= #itemsFromA or foundB ~= #itemsFromB then
				return false
			end
			if (#nextA + #itemsFromB) > MAX_INVENTORY_ITEMS or (#nextB + #itemsFromA) > MAX_INVENTORY_ITEMS then
				return false
			end
			-- Transfer the authoritative objects, including their filtered inscriptions.
			for _, it in pB.inventory do
				if removeB[it.itemId] then table.insert(nextA, it) end
			end
			for _, it in pA.inventory do
				if removeA[it.itemId] then table.insert(nextB, it) end
			end
			pA.inventory = nextA
			pB.inventory = nextB
			sendInventory(self, pA)
			sendInventory(self, pB)
			local nowSec = os.clock()
			savePlayerProfile(self, pA, nowSec)
			savePlayerProfile(self, pB, nowSec)
			return true
		end,
		onTradeStateChanged = function(uid: number, packet: any)
			local session = self._players[uid]
			if session then
				if packet.active and session.tradeId ~= packet.tradeId then
					packet.handItems = copyItems(session, 1, #session.inventory)
				end
				session.tradeId = if packet.active then packet.tradeId else nil
			end
			self._transport.sendToUser(uid, self._deps.PacketSchemas.RemoteNames.TradeStateUpdated, packet)
		end,
	})

	self._friends = FriendService.new({
		isPlayerOnline = function(uid: number): boolean
			return self._players[uid] ~= nil
		end,
		getPlayerName = function(uid: number): string?
			local p = self._players[uid]
			return if p ~= nil then p.name else nil
		end,
		getPlayerMotto = function(uid: number): string?
			local p = self._players[uid]
			return if p ~= nil then p.motto else nil
		end,
		getPlayerRoomInfo = function(uid: number): (string?, string?)
			local p = self._players[uid]
			if p == nil or p.roomId == nil then
				return nil, nil
			end
			local r = self._rooms[p.roomId]
			return p.roomId, if r ~= nil then r.name else nil
		end,
		filterPrivateMessage = resolvedHooks.filterPrivateMessage,
		onConsoleUpdated = function(uid: number, snapshot: any)
			self._transport.sendToUser(uid, self._deps.PacketSchemas.RemoteNames.ConsoleSnapshot, snapshot)
		end,
		onPrivateMessage = function(toUserId: number, packet: any)
			self._transport.sendToUser(toUserId, self._deps.PacketSchemas.RemoteNames.ConsolePMReceived, packet)
		end,
	})

	setmetatable(self :: any, RoomManager)

	-- Public rooms: the 7 rooms whose v7 room cast and original server model both exist.
	RoomManager.createRoomFromModel(
		self,
		"pub_sun_terrace",
		"Habbo Lido",
		"Lido pool deck with changing booths.",
		0,
		"Hotel Staff",
		"public_terrace",
		35
	)
	RoomManager.createRoomFromModel(
		self,
		"pub_theatredrome",
		"Theatredrome",
		"Auditorium with a stage.",
		0,
		"Hotel Staff",
		"public_theatredrome",
		45
	)
	RoomManager.createRoomFromModel(
		self,
		"pub_pool_b",
		"Lido B",
		"Lido deep end with the diving tower and FUSE screen.",
		0,
		"Hotel Staff",
		"public_pool_b",
		35
	)
	RoomManager.createRoomFromModel(
		self,
		"pub_park_a",
		"The Park",
		"Main park area with buses and kiosks.",
		0,
		"Hotel Staff",
		"public_park_a",
		50
	)
	RoomManager.createRoomFromModel(
		self,
		"pub_park_b",
		"The Infobus",
		"Inside the park bus.",
		0,
		"Hotel Staff",
		"public_park_b",
		25
	)
	RoomManager.createRoomFromModel(
		self,
		"pub_terrace_md",
		"Rooftop Rumble",
		"Rooftop pool with the Wobble Squabble bridge and waterfalls.",
		0,
		"Hotel Staff",
		"public_sun_terrace",
		35
	)
	RoomManager.createRoomFromModel(
		self,
		"pub_cinema",
		"Cinema",
		"Cinema with screen and fountain.",
		0,
		"Hotel Staff",
		"public_cinema",
		30
	)

	for _, row in self._deps.RoomModels.ExportRooms do
		RoomManager.createRoomFromModel(self, row.roomId, row.displayName, "", 0, "Hotel Staff", row.id, row.maxUsers)
	end

	-- Classic Starter Guest Rooms (open sandbox rooms for building + M1 compatibility)
	RoomManager.createRoomFromModel(
		self,
		"test_model_a",
		"Classic Starter (Model A)",
		"Iconic 2005 starter guest room — open for building & stacking!",
		0,
		"Frank",
		"model_a",
		25
	)
	RoomManager.createRoomFromModel(
		self,
		"test_model_b",
		"Classic L-Room (Model B)",
		"Authentic 94-tile L-shaped private suite.",
		0,
		"Frank",
		"model_b",
		25
	)
	RoomManager.createRoomFromModel(
		self,
		"test_model_c",
		"Cozy 6x6 (Model C)",
		"Authentic 36-tile compact private hangout.",
		0,
		"Frank",
		"model_c",
		25
	)
	RoomManager.createRoomFromModel(
		self,
		"test_model_d",
		"Long Hall (Model D)",
		"Authentic 84-tile classic corridor room.",
		0,
		"Frank",
		"model_d",
		25
	)

	seedPublicSpaceDecor(self)

	return (self :: any) :: RoomManagerInstance
end

function RoomManager.createRoomFromModel(
	self: RoomManagerState,
	roomId: string,
	name: string,
	description: string,
	ownerUserId: number,
	ownerName: string,
	modelId: string,
	maxUsers: number?,
	fresh: boolean?
): RoomState.RoomStateInstance?
	local model = self._deps.RoomModels.get(modelId)
	if model == nil then
		return nil
	end

	local remotes = self._deps.PacketSchemas.RemoteNames
	local room = RoomState.new(
		{
			Constants = self._deps.Constants,
			IsoCoord = self._deps.IsoCoord,
			HeightmapParser = self._deps.HeightmapParser,
			OccupancyGrid = self._deps.OccupancyGrid,
			Pathfinder = self._deps.Pathfinder,
			AvatarAnimator = self._deps.AvatarAnimator,
			FurniCatalog = self._deps.FurniCatalog,
			FurniPlacement = self._deps.FurniPlacement,
			RoomStyles = self._deps.RoomStyles,
		},
		{
			roomId = roomId,
			name = name,
			description = description,
			ownerUserId = ownerUserId,
			ownerName = ownerName,
			roomType = model.roomType,
			modelId = model.id,
			doorX = model.doorX,
			doorY = model.doorY,
			doorZ = model.doorZ,
			doorDir = model.doorDir,
			floorId = model.defaultFloorId,
			wallId = model.defaultWallId,
			heightmapRaw = model.heightmap,
			maxUsers = maxUsers or self._deps.Constants.DEFAULT_ROOM_MAX_USERS,
		},
		{
			onAvatarStep = function(rId: string, packet: any)
				local recipients = getRoomUserIds(self, rId, nil)
				if #recipients > 0 then
					self._transport.broadcastToUsers(recipients, remotes.AvatarStep, packet)
				end
			end,
			onAvatarStop = function(rId: string, packet: any)
				local recipients = getRoomUserIds(self, rId, nil)
				if #recipients > 0 then
					self._transport.broadcastToUsers(recipients, remotes.AvatarStop, packet)
				end
			end,
			onAvatarDoorExit = function(_rId: string, userId: number)
				RoomManager.leaveRoom(self, userId)
			end,
			onAvatarUpdated = function(rId: string, packet: any)
				local recipients = getRoomUserIds(self, rId, nil)
				if #recipients > 0 then
					self._transport.broadcastToUsers(recipients, remotes.AvatarUpdated, packet)
				end
			end,
			onFurniPlaced = function(rId: string, packet: any)
				local recipients = getRoomUserIds(self, rId, nil)
				if #recipients > 0 then
					self._transport.broadcastToUsers(recipients, remotes.FurniPlaced, packet)
				end
			end,
			onFurniUpdated = function(rId: string, packet: any)
				local recipients = getRoomUserIds(self, rId, nil)
				if #recipients > 0 then
					self._transport.broadcastToUsers(recipients, remotes.FurniUpdated, packet)
				end
			end,
			onFurniRemoved = function(rId: string, packet: any)
				local recipients = getRoomUserIds(self, rId, nil)
				if #recipients > 0 then
					self._transport.broadcastToUsers(recipients, remotes.FurniRemoved, packet)
				end
			end,
			onRoomStyleUpdated = function(rId: string, packet: any)
				local recipients = getRoomUserIds(self, rId, nil)
				if #recipients > 0 then
					self._transport.broadcastToUsers(recipients, remotes.RoomStyleUpdated, packet)
				end
			end,
		}
	)

	-- Restore persisted room layout/styles, metadata & permissions if available for guest rooms
	if model.roomType == "private" and not fresh then
		local saved = self._configStore:loadRoom(roomId)
		if saved ~= nil then
			for _, rec in saved.furni do
				if type(rec.itemId) == "string" then
					bumpItemSeqFromId(self, rec.itemId)
				end
			end
			room:loadSavedLayout(saved.wallId, saved.floorId, saved.furni)
			if type(saved.meta) == "table" then
				if type(saved.meta.category) == "string" and saved.meta.category ~= "" then
					room.category = saved.meta.category
				end
				if type(saved.meta.showOwner) == "boolean" then
					room.showOwner = saved.meta.showOwner
				end
				if type(saved.meta.allowOthersMove) == "boolean" then
					room.allowOthersMove = saved.meta.allowOthersMove
				end
			end
			if type(saved.permissions) == "table" then
				room.permissions:loadState(saved.permissions)
			end
		end
	end

	if self._rooms[roomId] == nil then
		table.insert(self._roomOrder, roomId)
	end
	self._rooms[roomId] = room
	return room
end

function RoomManager.getRoom(self: RoomManagerState, roomId: string): RoomState.RoomStateInstance?
	return self._rooms[roomId]
end

function RoomManager.getPlayerRoomId(self: RoomManagerState, userId: number): string?
	local session = self._players[userId]
	return if session ~= nil then session.roomId else nil
end

function RoomManager.getPlayerInventory(self: RoomManagerState, userId: number): { HandItem }
	local session = self._players[userId]
	if session == nil then
		return {}
	end
	return session.inventory
end

function RoomManager.getRoomSummaries(self: RoomManagerState): { any }
	local summaries: { any } = table.create(#self._roomOrder) :: any
	for i, roomId in self._roomOrder do
		local r = self._rooms[roomId]
		summaries[i] = {
			roomId = r.roomId,
			name = r.name,
			description = r.description,
			ownerUserId = r.ownerUserId,
			ownerName = r.ownerName,
			roomType = r.roomType,
			modelId = r.modelId,
			occupantCount = r.occupantCount,
			maxUsers = r.maxUsers,
			accessMode = r.permissions:getAccessMode(),
			category = r.category,
			showOwner = r.showOwner,
		}
	end
	return summaries
end

local function detachFromCurrentRoom(self: RoomManagerState, session: PlayerSession): string?
	local currentId = session.roomId
	if currentId == nil then
		return nil
	end
	if self._trade:isInTrade(session.userId) then
		self._trade:cancelTradeForUser(session.userId, "LEFT_ROOM")
	end
	local room = self._rooms[currentId]
	session.roomId = nil
	if room ~= nil then
		room:removeAvatar(session.userId)
		local others = getRoomUserIds(self, currentId, session.userId)
		if #others > 0 then
			self._transport.broadcastToUsers(others, self._deps.PacketSchemas.RemoteNames.AvatarLeft, {
				userId = session.userId,
			})
		end
	end
	return currentId
end

function RoomManager.joinRoom(
	self: RoomManagerState,
	userId: number,
	roomId: string,
	passwordAttempt: string?
): boolean
	local session = self._players[userId]
	local targetRoom = self._rooms[roomId]
	if session == nil or targetRoom == nil then
		return false
	end

	if session.roomId == roomId then
		self._transport.sendToUser(
			userId,
			self._deps.PacketSchemas.RemoteNames.RoomSnapshot,
			targetRoom:buildRoomSnapshot(RoomManager.getRoomSummaries(self))
		)
		return true
	end

	-- Milestone 4: Enforce Room Access Controls (Open / Doorbell / Password / Banned)
	local accessResult = targetRoom.permissions:checkEntry(userId, passwordAttempt)
	if accessResult == "BANNED" then
		self._transport.sendToUser(userId, self._deps.PacketSchemas.RemoteNames.SystemError, {
			code = "ROOM_BANNED",
			message = "You are banned from this room.",
		})
		return false
	elseif accessResult == "BAD_PASSWORD" then
		self._transport.sendToUser(userId, self._deps.PacketSchemas.RemoteNames.SystemError, {
			code = "PASSWORD_REQUIRED:" .. roomId,
			message = "This room requires a password.",
		})
		return false
	elseif accessResult == "NEED_DOORBELL" then
		targetRoom.permissions:ringDoorbell(userId, session.name)
		local notified = 0
		for uid in self._players do
			if self._players[uid].roomId == roomId and targetRoom.permissions:hasRights(uid) then
				self._transport.sendToUser(uid, self._deps.PacketSchemas.RemoteNames.DoorbellRinging, {
					roomId = roomId,
					visitorUserId = userId,
					visitorName = session.name,
				})
				notified += 1
			end
		end
		self._transport.sendToUser(userId, self._deps.PacketSchemas.RemoteNames.SystemError, {
			code = if notified > 0 then "DOORBELL_RINGING" else "DOORBELL_NO_ANSWER",
			message = if notified > 0
				then "Ringing doorbell... waiting for room owner to answer."
				else "No one with rights is in this room to answer the doorbell.",
		})
		return false
	end

	targetRoom.permissions:consumeDoorbellPass(userId)

	local oldRoomId = detachFromCurrentRoom(self, session)

	local ok, avatarSnap = targetRoom:addAvatar({
		userId = session.userId,
		name = session.name,
		figure = session.figure,
		gender = session.gender,
		motto = session.motto,
		badgeCode = session.badgeCode,
		badgeVisible = session.badgeVisible,
		ownedBadges = session.ownedBadges,
	})
	if not ok then
		if self._hooks.onPlayerRoomChanged ~= nil then
			self._hooks.onPlayerRoomChanged(userId, oldRoomId, nil)
		end
		self._transport.sendToUser(userId, self._deps.PacketSchemas.RemoteNames.SystemError, {
			code = "ROOM_FULL",
			message = "Room is full.",
		})
		return false
	end

	session.roomId = roomId
	if self._hooks.onPlayerRoomChanged ~= nil then
		self._hooks.onPlayerRoomChanged(userId, oldRoomId, roomId)
	end

	self._transport.sendToUser(
		userId,
		self._deps.PacketSchemas.RemoteNames.RoomSnapshot,
		targetRoom:buildRoomSnapshot(RoomManager.getRoomSummaries(self))
	)

	local others = getRoomUserIds(self, roomId, userId)
	if #others > 0 then
		self._transport.broadcastToUsers(others, self._deps.PacketSchemas.RemoteNames.AvatarJoined, avatarSnap)
	end

	self._friends:notifyPresenceChanged(userId)
	return true
end

local function buildSelfProfilePayload(session: PlayerSession): { [string]: any }
	return {
		favourites = table.clone(session.favourites),
		userId = session.userId,
		name = session.name,
		figure = session.figure,
		gender = session.gender,
		motto = session.motto,
		badgeCode = session.badgeCode,
		badgeVisible = session.badgeVisible,
		ownedBadges = session.ownedBadges,
	}
end

function RoomManager.leaveRoom(self: RoomManagerState, userId: number): boolean
	local session = self._players[userId]
	if session == nil then
		return false
	end
	local oldRoomId = detachFromCurrentRoom(self, session)
	if self._hooks.onPlayerRoomChanged ~= nil then
		self._hooks.onPlayerRoomChanged(userId, oldRoomId, nil)
	end
	self._transport.sendToUser(userId, self._deps.PacketSchemas.RemoteNames.LeftRoom, {
		availableRooms = RoomManager.getRoomSummaries(self),
		selfProfile = buildSelfProfilePayload(session),
	})
	self._friends:notifyPresenceChanged(userId)
	return true
end

function RoomManager.onPlayerAdded(
	self: RoomManagerState,
	userId: number,
	name: string,
	startInHotelView: boolean?
)
	local wallNow = getWallTime(self)
	local defFigure, defGender = self._deps.FigureCodec.defaultForUserId(userId)
	local starterBadges = self._deps.BadgeCatalog.DefaultStarterBadges
	local owned: { string } = {}
	for i = 1, #starterBadges do
		owned[i] = starterBadges[i]
	end

	local loadedOk, profile, isNew, loadErr = self._profileStore:loadAndLock(userId, {
		name = name,
		figure = defFigure,
		gender = defGender,
		ownedBadges = owned,
		startingCredits = EconomyService.STARTING_CREDITS,
	}, wallNow)

	local figure = defFigure
	local gender: "M" | "F" = defGender
	local motto = "Checking into Hablox '05!"
	local badgeCode = "NEW"
	local badgeVisible = true
	local playerBadges = owned
	local playerHand: { HandItem } = {}
	local retiredItems: { HandItem } = {}
	local ownedRooms: { string } = {}
	local credits = EconomyService.STARTING_CREDITS
	local lastDaily = 0
	local redeemedVouchers: { [string]: boolean } = {}
	local savedFriends: { FriendService.FriendRecord } = {}
	local savedIncoming: { FriendService.FriendRecord } = {}

	if loadedOk and profile ~= nil then
		figure = profile.figure
		gender = profile.gender
		motto = profile.motto
		badgeCode = profile.badgeCode
		badgeVisible = profile.badgeVisible
		playerBadges = profile.ownedBadges
		credits = profile.credits
		lastDaily = profile.lastDailyClaimAt
		redeemedVouchers = profile.redeemedVouchers
		ownedRooms = profile.ownedRoomIds
		savedFriends = profile.friends
		savedIncoming = profile.incomingFriendRequests
		for _, it in profile.inventory do
			bumpItemSeqFromId(self, it.itemId)
			local active = self._deps.FurniCatalog.get(it.defId) or self._deps.RoomStyles.getHandStyleDisplayInfo(it.defId)
			table.insert(if active then playerHand else retiredItems, { itemId = it.itemId, defId = it.defId, dedication = it.dedication })
		end
	end

	-- Seed starter Hand inventory only for confirmed brand-new accounts (never when loadAndLock failed!)
	if loadedOk and isNew then
		for _, defId in self._deps.FurniCatalog.StarterHandItems do
			table.insert(playerHand, {
				itemId = nextItemId(self, "item"),
				defId = defId,
			})
		end
	end

	local session: PlayerSession = {
		userId = userId,
		name = name,
		figure = figure,
		gender = gender,
		motto = motto,
		badgeCode = badgeCode,
		badgeVisible = badgeVisible,
		ownedBadges = playerBadges,
		inventory = playerHand,
		retiredItems = retiredItems,
		handPage = 1,
		tradeId = nil,
		ownedRoomIds = ownedRooms,
		favourites = if loadedOk and profile then table.clone(profile.favourites or {}) else {},
		roomId = nil,
		profileLoaded = loadedOk,
	}
	self._players[userId] = session
	self._economy:registerAccount(userId, credits, lastDaily, redeemedVouchers)
	self._friends:registerUser(userId, name, savedFriends, savedIncoming)

	-- Rehydrate player's persisted Guest Rooms from RoomConfigStore on login / server restart,
	-- and advance _nextPrivateRoomSeq past any existing sequence suffix to prevent ID collision!
	for _, rid in session.ownedRoomIds do
		local seqStr = string.match(rid, "^guest_%d+_(%d+)$")
		if seqStr ~= nil then
			local seqNum = tonumber(seqStr)
			if seqNum ~= nil and seqNum >= self._nextPrivateRoomSeq then
				self._nextPrivateRoomSeq = seqNum + 1
			end
		end
		if self._rooms[rid] == nil then
			local saved = self._configStore:loadRoom(rid)
			if saved ~= nil and type(saved.meta) == "table" then
				local meta = saved.meta
				local modelId = if type(meta.modelId) == "string" and self._deps.RoomModels.isGuestModel(meta.modelId)
					then meta.modelId
					else "model_a"
				local rName = if type(meta.name) == "string" and meta.name ~= "" then meta.name else (name .. "'s Room")
				local rDesc = if type(meta.description) == "string" then meta.description else ""
				local rOwnerId = if type(meta.ownerUserId) == "number" and meta.ownerUserId ~= 0 then meta.ownerUserId else userId
				local rOwnerName = if type(meta.ownerName) == "string" and meta.ownerName ~= "" then meta.ownerName else name
				local rCap = if type(meta.maxUsers) == "number" and meta.maxUsers >= 5 then meta.maxUsers else 25
				RoomManager.createRoomFromModel(self, rid, rName, rDesc, rOwnerId, rOwnerName, modelId, rCap)
			end
		end
	end

	if not loadedOk then
		self._transport.sendToUser(userId, self._deps.PacketSchemas.RemoteNames.SystemError, {
			code = "PROFILE_LOAD_DEGRADED",
			message = "Could not lock your Habbo profile (" .. tostring(loadErr or "DATASTORE_ERROR") .. "). Progress will not overwrite saved data.",
		})
	end

	if startInHotelView == true then
		self._transport.sendToUser(userId, self._deps.PacketSchemas.RemoteNames.LeftRoom, {
			availableRooms = RoomManager.getRoomSummaries(self),
			selfProfile = buildSelfProfilePayload(session),
		})
	else
		RoomManager.joinRoom(self, userId, self._defaultRoomId)
	end
	sendInventory(self, session)
	sendPurse(self, userId, wallNow)
	self._friends:pushSnapshot(userId)
end

function RoomManager.onPlayerRemoving(self: RoomManagerState, userId: number)
	local wallNow = getWallTime(self)
	local session = self._players[userId]
	if session ~= nil then
		if self._trade:isInTrade(userId) then
			self._trade:cancelTradeForUser(userId, "DISCONNECTED")
		end
		if session.profileLoaded then
			savePlayerProfile(self, session, wallNow)
			self._profileStore:releaseLock(userId)
		end

		local oldRoomId = detachFromCurrentRoom(self, session)
		if self._hooks.onPlayerRoomChanged ~= nil then
			self._hooks.onPlayerRoomChanged(userId, oldRoomId, nil)
		end
		self._players[userId] = nil
		self._friends:unregisterUser(userId)
		self._economy:unregisterAccount(userId)
	end
	self._rateLimiter:clearUser(userId)
end

function RoomManager.handleWalkRequest(
	self: RoomManagerState,
	userId: number,
	x: any,
	y: any,
	nowSec: number
): boolean
	if not self._rateLimiter:consume(userId, "walk", nowSec, 1) then
		return false
	end
	local session = self._players[userId]
	if session == nil or session.roomId == nil then
		return false
	end
	local room = self._rooms[session.roomId]
	if room == nil then
		return false
	end

	local valid, gx, gy = Validator.validateWalkRequest(x, y, room.heightmap.width, room.heightmap.height)
	if not valid or gx == nil or gy == nil then
		return false
	end

	return room:requestWalk(userId, gx, gy, nowSec)
end

function RoomManager.handleSwitchRoomRequest(
	self: RoomManagerState,
	userId: number,
	roomId: any,
	nowSec: number,
	passwordAttempt: any?
): boolean
	if not self._rateLimiter:consume(userId, "switch_room", nowSec, 1) then
		return false
	end
	local valid, cleanId = Validator.validateRoomId(roomId)
	if not valid or cleanId == nil then
		return false
	end
	local cleanPass = Validator.validateRoomPasswordAttempt(passwordAttempt)
	return RoomManager.joinRoom(self, userId, cleanId, cleanPass)
end

function RoomManager.handleLeaveRoomRequest(self: RoomManagerState, userId: number, nowSec: number?): boolean
	if not self._rateLimiter:consume(userId, "leave_room", nowSec or os.clock(), 1) then
		return false
	end
	return RoomManager.leaveRoom(self, userId)
end

function RoomManager.handleFavourite(self: RoomManagerState, userId: number, roomId: any, selected: any, nowSec: number): boolean
	local session = self._players[userId]
	if not session or type(roomId) ~= "string" or type(selected) ~= "boolean" then return false end
	local ids = session.favourites
	local index = table.find(ids, roomId)
	local room = self._rooms[roomId]
	local allowed = self._rateLimiter:consume(userId, "navigator", nowSec, 1)
		and (not selected or (room ~= nil and (index ~= nil or #ids < 100)))
	if allowed then
		if selected and not index then
			table.insert(ids, roomId)
		elseif not selected and index then
			table.remove(ids, index)
		end
	end
	self._transport.sendToUser(userId, self._deps.PacketSchemas.RemoteNames.NavigatorList, {
		favourites = table.clone(ids),
	})
	-- The normal autosave and session-close paths persist the updated list.
	return allowed
end

function RoomManager.handleNavigatorListRequest(self: RoomManagerState, userId: number, nowSec: number): boolean
	if not self._rateLimiter:consume(userId, "navigator", nowSec, 1) then
		return false
	end
	if self._players[userId] == nil then
		return false
	end
	self._transport.sendToUser(userId, self._deps.PacketSchemas.RemoteNames.NavigatorList, {
		rooms = RoomManager.getRoomSummaries(self),
	})
	return true
end

function RoomManager.handleCreateRoomRequest(
	self: RoomManagerState,
	userId: number,
	name: any,
	description: any,
	modelId: any,
	maxUsers: any,
	nowSec: number,
	options: any?
): (boolean, string?)
	if not self._rateLimiter:consume(userId, "create_room", nowSec, 1) then
		return false, nil
	end
	local session = self._players[userId]
	if session == nil then
		return false, nil
	end

	local ok, cleanName, cleanDesc, cleanModel, cap =
		Validator.validateCreateRoom(name, description, modelId, maxUsers)
	if not ok or cleanName == nil or cleanDesc == nil or cleanModel == nil or cap == nil then
		self._transport.sendToUser(userId, self._deps.PacketSchemas.RemoteNames.SystemError, {
			code = "INVALID_ROOM_CONFIG",
			message = "Invalid room name, layout, or capacity.",
		})
		return false, nil
	end

	if not self._deps.RoomModels.isGuestModel(cleanModel) then
		return false, nil
	end

	if #session.ownedRoomIds >= MAX_OWNED_ROOMS then
		self._transport.sendToUser(userId, self._deps.PacketSchemas.RemoteNames.SystemError, {
			code = "MAX_ROOMS_REACHED",
			message = "You have reached the maximum number of Guest Rooms (" .. tostring(MAX_OWNED_ROOMS) .. ").",
		})
		return false, nil
	end

	local password = ""
	if type(options) == "table" and options.accessMode == "password" then
		password = Validator.validateRoomPasswordAttempt(options.password) or ""
		if password == "" then return false, nil end
	end

	local finalName = cleanName
	local finalDesc = cleanDesc
	if self._hooks.filterPersistentText ~= nil then
		finalName = self._hooks.filterPersistentText(cleanName, userId)
		if finalDesc ~= "" then
			finalDesc = self._hooks.filterPersistentText(cleanDesc, userId)
		end
	end

	-- TextService can yield while the owner leaves or another request completes.
	if self._players[userId] ~= session or #session.ownedRoomIds >= MAX_OWNED_ROOMS or finalName == "" then
		return false, nil
	end

	local ownedSet: { [string]: boolean } = {}
	for _, rid in session.ownedRoomIds do
		ownedSet[rid] = true
		local seqStr = string.match(rid, "^guest_%d+_(%d+)$")
		if seqStr ~= nil then
			local seqNum = tonumber(seqStr)
			if seqNum ~= nil and seqNum >= self._nextPrivateRoomSeq then
				self._nextPrivateRoomSeq = seqNum + 1
			end
		end
	end
	local newRoomId = string.format("guest_%d_%d", math.abs(userId), self._nextPrivateRoomSeq)
	self._nextPrivateRoomSeq += 1
	while self._rooms[newRoomId] ~= nil or ownedSet[newRoomId] do
		newRoomId = string.format("guest_%d_%d", math.abs(userId), self._nextPrivateRoomSeq)
		self._nextPrivateRoomSeq += 1
	end

	local created = RoomManager.createRoomFromModel(
		self,
		newRoomId,
		finalName,
		finalDesc,
		userId,
		session.name,
		cleanModel,
		cap,
		true
	)
	if created == nil then
		return false, nil
	end

	local autoEnter = true
	if type(options) == "table" then
		if type(options.category) == "string" and #options.category <= 32 then
			local cleanCat = Validator.sanitizePlainText(options.category, 32)
			if #cleanCat > 0 then
				created.category = cleanCat
			end
		end
		if type(options.showOwner) == "boolean" then
			created.showOwner = options.showOwner
		end
		if type(options.allowOthersMove) == "boolean" then
			created.allowOthersMove = options.allowOthersMove
		end
		if options.accessMode == "doorbell" then
			created.permissions:setAccessMode("doorbell", nil)
		elseif options.accessMode == "password" then
			created.permissions:setAccessMode("password", password)
		else
			created.permissions:setAccessMode("open", nil)
		end
		if options.autoEnter == false then
			autoEnter = false
		end
	end

	table.insert(session.ownedRoomIds, newRoomId)
	savePlayerProfile(self, session, nowSec)
	persistRoomConfig(self, created)
	if autoEnter then
		RoomManager.joinRoom(self, userId, newRoomId)
	else
		self._transport.sendToUser(userId, self._deps.PacketSchemas.RemoteNames.NavigatorList, {
			rooms = RoomManager.getRoomSummaries(self),
			createdRoomId = newRoomId,
			requestId = if type(options) == "table" and type(options.requestId) == "number" then options.requestId else nil,
			createdRoomName = finalName,
		})
	end
	return true, newRoomId
end

function RoomManager.handleUpdateLookRequest(
	self: RoomManagerState,
	userId: number,
	figure: any,
	gender: any,
	nowSec: number
): boolean
	if not self._rateLimiter:consume(userId, "update_look", nowSec, 1) then
		return false
	end
	local session = self._players[userId]
	if session == nil then
		return false
	end
	local ok, cleanFig, cleanGender = Validator.validateLookUpdate(figure, gender)
	if not ok or cleanFig == nil or cleanGender == nil then
		return false
	end
	-- Figure System Class validateFigure: only sets from the gender's part list, colours in range.
	if not self._deps.FigureCodec.isValidForGender(cleanFig, cleanGender) then
		return false
	end
	session.figure = cleanFig
	session.gender = cleanGender

	if session.roomId ~= nil then
		local room = self._rooms[session.roomId]
		if room ~= nil then
			room:updateAvatarLook(userId, cleanFig, cleanGender)
		end
	else
		self._transport.sendToUser(
			userId,
			self._deps.PacketSchemas.RemoteNames.AvatarUpdated,
			buildSelfProfilePayload(session)
		)
	end
	return true
end

function RoomManager.handleUpdateMottoRequest(
	self: RoomManagerState,
	userId: number,
	rawMotto: any,
	nowSec: number
): boolean
	if not self._rateLimiter:consume(userId, "update_motto", nowSec, 1) then
		return false
	end
	local session = self._players[userId]
	if session == nil then
		return false
	end
	local ok, cleanMotto = Validator.validateMotto(rawMotto)
	if not ok or cleanMotto == nil then
		return false
	end

	local filtered = cleanMotto
	if filtered ~= "" and self._hooks.filterPersistentText ~= nil then
		filtered = self._hooks.filterPersistentText(filtered, userId)
	end
	session.motto = filtered

	if session.roomId ~= nil then
		local room = self._rooms[session.roomId]
		if room ~= nil then
			room:updateAvatarMotto(userId, filtered)
		end
	else
		self._transport.sendToUser(
			userId,
			self._deps.PacketSchemas.RemoteNames.AvatarUpdated,
			buildSelfProfilePayload(session)
		)
	end
	return true
end

function RoomManager.handleSetBadgeRequest(
	self: RoomManagerState,
	userId: number,
	badgeCode: any,
	visible: any,
	nowSec: number
): boolean
	if not self._rateLimiter:consume(userId, "set_badge", nowSec, 1) then
		return false
	end
	local session = self._players[userId]
	if session == nil then
		return false
	end
	local ok, cleanCode, cleanVis = Validator.validateBadgeSelection(badgeCode, visible)
	if not ok or cleanCode == nil or cleanVis == nil then
		return false
	end

	local owns = false
	for _, code in session.ownedBadges do
		if code == cleanCode then
			owns = true
			break
		end
	end
	if not owns then
		return false
	end

	session.badgeCode = cleanCode
	session.badgeVisible = cleanVis

	if session.roomId ~= nil then
		local room = self._rooms[session.roomId]
		if room ~= nil then
			room:setAvatarBadge(userId, cleanCode, cleanVis)
		end
	else
		self._transport.sendToUser(
			userId,
			self._deps.PacketSchemas.RemoteNames.AvatarUpdated,
			buildSelfProfilePayload(session)
		)
	end
	return true
end

function RoomManager.handleAvatarActionRequest(
	self: RoomManagerState,
	userId: number,
	actionType: any,
	param: any,
	nowSec: number
): boolean
	if not self._rateLimiter:consume(userId, "action", nowSec, 1) then
		return false
	end
	local session = self._players[userId]
	if session == nil or session.roomId == nil then
		return false
	end
	local room = self._rooms[session.roomId]
	if room == nil then
		return false
	end
	local ok, cleanAction, cleanParam = Validator.validateAvatarAction(actionType, param)
	if not ok or cleanAction == nil then
		return false
	end
	return room:triggerAvatarAction(userId, cleanAction, cleanParam)
end

function RoomManager.handleLookAtRequest(
	self: RoomManagerState,
	userId: number,
	x: any,
	y: any,
	nowSec: number
): boolean
	if not self._rateLimiter:consume(userId, "look_at", nowSec, 1) then
		return false
	end
	local session = self._players[userId]
	if session == nil or session.roomId == nil then
		return false
	end
	local room = self._rooms[session.roomId]
	if room == nil then
		return false
	end
	local ok, gx, gy = Validator.validateWalkRequest(x, y, room.heightmap.width, room.heightmap.height)
	if not ok or gx == nil or gy == nil then
		return false
	end
	return room:lookAtTile(userId, gx, gy, nowSec)
end

function RoomManager.handleSnapshotRequest(self: RoomManagerState, userId: number, nowSec: number?): boolean
	if not self._rateLimiter:consume(userId, "snapshot", nowSec or os.clock(), 1) then
		return false
	end
	local session = self._players[userId]
	if session == nil then
		return false
	end
	sendInventory(self, session)
	sendPurse(self, userId, os.clock())
	self._friends:pushSnapshot(userId)
	if session.roomId == nil then
		self._transport.sendToUser(userId, self._deps.PacketSchemas.RemoteNames.LeftRoom, {
			availableRooms = RoomManager.getRoomSummaries(self),
			selfProfile = buildSelfProfilePayload(session),
		})
		return true
	end
	local room = self._rooms[session.roomId]
	if room == nil then
		return false
	end
	self._transport.sendToUser(
		userId,
		self._deps.PacketSchemas.RemoteNames.RoomSnapshot,
		room:buildRoomSnapshot(RoomManager.getRoomSummaries(self))
	)
	return true
end

-- =========================================================================
-- Milestone 3: Hand Inventory, Catalogue & Room Building Handlers
-- =========================================================================

function RoomManager.handleInventoryRequest(self: RoomManagerState, userId: number, nowSec: number?, page: any?): boolean
	if not self._rateLimiter:consume(userId, "inventory", nowSec or os.clock(), 1) then
		return false
	end
	local session = self._players[userId]
	if session == nil then
		return false
	end
	if page ~= nil and (type(page) ~= "number" or page < 1 or page % 1 ~= 0) then return false end
	sendInventory(self, session, page or 1)
	return true
end

function RoomManager.handleCatalogAcquireRequest(
	self: RoomManagerState,
	userId: number,
	defId: any,
	nowSec: number,
	dedication: any?
): (boolean, string?)
	if not self._rateLimiter:consume(userId, "catalog", nowSec, 1) then
		return false, nil
	end
	local session = self._players[userId]
	if session == nil then
		return false, nil
	end
	if #session.inventory >= MAX_INVENTORY_ITEMS then
		self._transport.sendToUser(userId, self._deps.PacketSchemas.RemoteNames.SystemError, {
			code = "HAND_FULL",
			message = "Your Hand is full! Place some furniture first.",
		})
		return false, nil
	end
	local ok, cleanDefId = Validator.validateDefId(defId)
	if not ok or cleanDefId == nil then
		return false, nil
	end

	local itemName: string
	local price: number
	local def = self._deps.FurniCatalog.get(cleanDefId)
	if def ~= nil then
		itemName = def.name
		price = def.priceCredits or 0
	else
		local lookupStyle: ((string) -> any)? = self._deps.RoomStyles.getHandStyleDisplayInfo
		local styleInfo = if type(lookupStyle) == "function"
			then lookupStyle(cleanDefId)
			else nil
		if styleInfo == nil then
			return false, nil
		end
		itemName = styleInfo.name
		price = styleInfo.priceCredits or 0
	end

	local note: string? = nil
	if dedication ~= nil and dedication ~= "" then
		local filter = self._hooks.filterPersistentText
		if not def or def.shape ~= "trophy" or type(dedication) ~= "string" or #dedication > 120
			or not utf8.len(dedication) or not filter then
			self._transport.sendToUser(userId, self._deps.PacketSchemas.RemoteNames.SystemError, {
				code = "INVALID_DEDICATION", message = "Check the trophy note (120 bytes maximum).",
			})
			return false, nil
		end
		local clean = Validator.sanitizePlainText(dedication, 120)
		if clean ~= "" then
			note = filter(clean, userId)
			-- Filtering can yield. A different session must never receive the result.
			if self._players[userId] ~= session or #session.inventory >= MAX_INVENTORY_ITEMS then return false, nil end
		end
	end

	-- Milestone 4: Atomic credits deduction from authoritative EconomyService
	if price > 0 then
		local okCharge, reason = self._economy:charge(userId, price, "Catalogue: " .. itemName, nowSec)
		if not okCharge then
			self._transport.sendToUser(userId, self._deps.PacketSchemas.RemoteNames.SystemError, {
				code = reason or "INSUFFICIENT_CREDITS",
				message = string.format("Not enough Credits! Need %d Credits for %s.", price, itemName),
			})
			return false, nil
		end
	end

	local newId = nextItemId(self, "item")
	table.insert(session.inventory, {
		itemId = newId,
		defId = cleanDefId,
		dedication = note,
	})
	sendInventory(self, session)
	sendPurse(self, userId, nowSec)
	savePlayerProfile(self, session, nowSec)
	return true, newId
end

function RoomManager.handlePlaceFurniRequest(
	self: RoomManagerState,
	userId: number,
	itemId: any,
	x: any,
	y: any,
	dir: any,
	nowSec: number
): boolean
	if not self._rateLimiter:consume(userId, "furni", nowSec, 1) then
		return false
	end
	local session = self._players[userId]
	if session == nil or session.roomId == nil then
		return false
	end
	local room = self._rooms[session.roomId]
	if room == nil then
		return false
	end

	local okId, cleanId = Validator.validateFurniId(itemId)
	local okCoord, gx, gy, gdir = Validator.validateFurniCoords(x, y, dir, room.heightmap.width, room.heightmap.height)
	if not okId or cleanId == nil or not okCoord or gx == nil or gy == nil or gdir == nil then
		return false
	end

	-- Verify player owns this item in their Hand
	local invIdx: number? = nil
	local handItem: HandItem? = nil
	for idx, entry in session.inventory do
		if entry.itemId == cleanId then
			invIdx = idx
			handItem = entry
			break
		end
	end
	if invIdx == nil or handItem == nil then
		return false
	end

	-- Prevent placing an item that is currently offered in an active Safe Trade!
	if self._trade:isItemLockedInTrade(userId, cleanId) then
		self._transport.sendToUser(userId, self._deps.PacketSchemas.RemoteNames.SystemError, {
			code = "ITEM_LOCKED_IN_TRADE",
			message = "Cannot place an item while it is offered in an active trade.",
		})
		return false
	end

	local okPlace, _, reason = room:placeFurni(cleanId, handItem.defId, userId, session.name, gx, gy, gdir, false, handItem.dedication)
	if not okPlace then
		self._transport.sendToUser(userId, self._deps.PacketSchemas.RemoteNames.SystemError, {
			code = reason or "PLACE_FAILED",
			message = if reason == "NO_ROOM_RIGHTS"
				then "You can only place furniture in your own Guest Room!"
				else "Cannot place furniture on that tile.",
		})
		return false
	end

	table.remove(session.inventory, invIdx)
	sendInventory(self, session)
	savePlayerProfile(self, session, nowSec)
	persistRoomConfig(self, room)
	return true
end

function RoomManager.handleMoveFurniRequest(
	self: RoomManagerState,
	userId: number,
	itemId: any,
	x: any,
	y: any,
	dir: any,
	nowSec: number
): boolean
	if not self._rateLimiter:consume(userId, "furni", nowSec, 1) then
		return false
	end
	local session = self._players[userId]
	if session == nil or session.roomId == nil then
		return false
	end
	local room = self._rooms[session.roomId]
	if room == nil then
		return false
	end

	local okId, cleanId = Validator.validateFurniId(itemId)
	local okCoord, gx, gy, gdir = Validator.validateFurniCoords(x, y, dir, room.heightmap.width, room.heightmap.height)
	if not okId or cleanId == nil or not okCoord or gx == nil or gy == nil or gdir == nil then
		return false
	end

	local okMove, _, reason = room:moveFurni(userId, cleanId, gx, gy, gdir)
	if not okMove then
		self._transport.sendToUser(userId, self._deps.PacketSchemas.RemoteNames.SystemError, {
			code = reason or "MOVE_FAILED",
			message = if reason == "NO_ROOM_RIGHTS"
				then "Only the room owner can move furniture here."
				else "Cannot move furniture to that tile.",
		})
		return false
	end

	persistRoomConfig(self, room)
	return true
end

function RoomManager.handlePickupFurniRequest(
	self: RoomManagerState,
	userId: number,
	itemId: any,
	nowSec: number
): boolean
	if not self._rateLimiter:consume(userId, "furni", nowSec, 1) then
		return false
	end
	local session = self._players[userId]
	if session == nil or session.roomId == nil then
		return false
	end
	local room = self._rooms[session.roomId]
	if room == nil then
		return false
	end

	local okId, cleanId = Validator.validateFurniId(itemId)
	if not okId or cleanId == nil then
		return false
	end

	-- Pre-check target owner Hand availability BEFORE removing from room (prevents permanent item loss!)
	local existingFurni = room:getFurni(cleanId)
	if existingFurni == nil then
		return false
	end
	local preOwnerId = if existingFurni.ownerUserId ~= 0 then existingFurni.ownerUserId else userId
	local preTargetSession = self._players[preOwnerId]
	if preTargetSession == nil then
		self._transport.sendToUser(userId, self._deps.PacketSchemas.RemoteNames.SystemError, {
			code = "OWNER_OFFLINE",
			message = "Cannot pick up another Habbo's furni while the owner is offline.",
		})
		return false
	end
	if #preTargetSession.inventory >= MAX_INVENTORY_ITEMS then
		self._transport.sendToUser(userId, self._deps.PacketSchemas.RemoteNames.SystemError, {
			code = "HAND_FULL",
			message = "Hand is full! Cannot pick up more furniture right now.",
		})
		return false
	end

	local okPick, removed, reason = room:pickupFurni(userId, cleanId)
	if not okPick or removed == nil then
		self._transport.sendToUser(userId, self._deps.PacketSchemas.RemoteNames.SystemError, {
			code = reason or "PICKUP_FAILED",
			message = "Only the room owner or furniture owner can pick up that item.",
		})
		return false
	end

	-- Return item to its original owner's Hand and persist BOTH player profile & room config atomically!
	table.insert(preTargetSession.inventory, {
		itemId = removed.itemId,
		defId = removed.defId,
		dedication = removed.dedication,
	})
	sendInventory(self, preTargetSession)
	savePlayerProfile(self, preTargetSession, nowSec)
	persistRoomConfig(self, room)
	return true
end

function RoomManager.handleToggleFurniRequest(
	self: RoomManagerState,
	userId: number,
	itemId: any,
	nowSec: number
): boolean
	if not self._rateLimiter:consume(userId, "furni", nowSec, 1) then
		return false
	end
	local session = self._players[userId]
	if session == nil or session.roomId == nil then
		return false
	end
	local room = self._rooms[session.roomId]
	if room == nil then
		return false
	end
	local okId, cleanId = Validator.validateFurniId(itemId)
	if not okId or cleanId == nil then
		return false
	end
	local okToggle = room:toggleFurniState(userId, cleanId, nowSec)
	if okToggle then
		persistRoomConfig(self, room)
	end
	return okToggle
end

function RoomManager.handleSetRoomStyleRequest(
	self: RoomManagerState,
	userId: number,
	wallId: any,
	floorId: any,
	nowSec: number,
	handItemId: any?
): boolean
	if not self._rateLimiter:consume(userId, "furni", nowSec, 1) then
		return false
	end
	local session = self._players[userId]
	if session == nil or session.roomId == nil then
		return false
	end
	local room = self._rooms[session.roomId]
	if room == nil then
		return false
	end

	local cleanWall: string? = nil
	local cleanFloor: string? = nil
	local consumeIdx: number? = nil

	if handItemId ~= nil then
		local okId, cleanId = Validator.validateFurniId(handItemId)
		if not okId or cleanId == nil then
			return false
		end
		local handItem: HandItem? = nil
		for idx, entry in session.inventory do
			if entry.itemId == cleanId then
				consumeIdx = idx
				handItem = entry
				break
			end
		end
		if consumeIdx == nil or handItem == nil then
			return false
		end
		if self._trade:isItemLockedInTrade(userId, cleanId) then
			self._transport.sendToUser(userId, self._deps.PacketSchemas.RemoteNames.SystemError, {
				code = "ITEM_LOCKED_IN_TRADE",
				message = "Cannot apply an item while it is offered in an active trade.",
			})
			return false
		end
		local styleKind, styleId = self._deps.RoomStyles.parseHandStyleDefId(handItem.defId)
		if styleKind == "wall" and styleId ~= nil then
			cleanWall = styleId
		elseif styleKind == "floor" and styleId ~= nil then
			cleanFloor = styleId
		else
			return false
		end
	else
		if wallId ~= nil then
			local okW, w = Validator.validateStyleId(wallId)
			if not okW then
				return false
			end
			cleanWall = w
		end
		if floorId ~= nil then
			local okF, f = Validator.validateStyleId(floorId)
			if not okF then
				return false
			end
			cleanFloor = f
		end
	end

	if cleanWall == nil and cleanFloor == nil then
		return false
	end

	local okStyle, reason = room:setRoomStyle(userId, cleanWall, cleanFloor)
	if not okStyle then
		self._transport.sendToUser(userId, self._deps.PacketSchemas.RemoteNames.SystemError, {
			code = reason or "STYLE_FAILED",
			message = if reason == "NO_ROOM_RIGHTS"
				then "Only the room owner can redecorate walls & floors!"
				else "Invalid wall or floor pattern.",
		})
		return false
	end

	-- Authentic Habbo Spaces consumption: once applied from the Hand, remove it immediately and persist!
	if consumeIdx ~= nil then
		table.remove(session.inventory, consumeIdx)
		sendInventory(self, session)
		savePlayerProfile(self, session, nowSec)
	end

	persistRoomConfig(self, room)
	return true
end

-- =========================================================================
-- Milestone 4: Economy, Safe Trading, Console/Friends, Room Permissions & Profile Lifecycle
-- =========================================================================

function RoomManager.getEconomyService(self: RoomManagerState): EconomyService.EconomyServiceInstance
	return self._economy
end

function RoomManager.getTradeService(self: RoomManagerState): TradeService.TradeServiceInstance
	return self._trade
end

function RoomManager.getFriendService(self: RoomManagerState): FriendService.FriendServiceInstance
	return self._friends
end

function RoomManager.getProfileStore(self: RoomManagerState): PlayerProfileStore.PlayerProfileStoreInstance
	return self._profileStore
end

function RoomManager.handleClaimDailyCredits(self: RoomManagerState, userId: number, nowSec: number): boolean
	if not self._rateLimiter:consume(userId, "economy", nowSec, 1) then
		return false
	end
	local session = self._players[userId]
	if session == nil then
		return false
	end
	local ok, amount, err = self._economy:claimDailyBonus(userId, nowSec)
	if not ok then
		self._transport.sendToUser(userId, self._deps.PacketSchemas.RemoteNames.SystemError, {
			code = err or "DAILY_UNAVAILABLE",
			message = "You have already claimed your daily Credits bonus!",
		})
		return false
	end
	sendPurse(self, userId, nowSec)
	savePlayerProfile(self, session, nowSec)
	self._transport.sendToUser(userId, self._deps.PacketSchemas.RemoteNames.SystemError, {
		code = "DAILY_CLAIMED",
		message = string.format("Claimed +%d daily Habbo Credits!", amount),
	})
	return true
end

function RoomManager.handleRedeemVoucher(
	self: RoomManagerState,
	userId: number,
	rawCode: any,
	nowSec: number
): boolean
	if not self._rateLimiter:consume(userId, "economy", nowSec, 1) then
		return false
	end
	local session = self._players[userId]
	if session == nil then
		return false
	end
	local valid, cleanCode = Validator.validateVoucherCode(rawCode)
	if not valid or cleanCode == nil then
		self._transport.sendToUser(userId, self._deps.PacketSchemas.RemoteNames.SystemError, {
			code = "INVALID_VOUCHER",
			message = "Invalid Habbo voucher code format.",
		})
		return false
	end
	local ok, amount, err = self._economy:redeemVoucher(userId, cleanCode, nowSec)
	if not ok then
		self._transport.sendToUser(userId, self._deps.PacketSchemas.RemoteNames.SystemError, {
			code = err or "VOUCHER_REJECTED",
			message = if err == "VOUCHER_ALREADY_REDEEMED"
				then "You have already redeemed that voucher code!"
				else "Unknown Habbo voucher code.",
		})
		return false
	end
	sendPurse(self, userId, nowSec)
	savePlayerProfile(self, session, nowSec)
	self._transport.sendToUser(userId, self._deps.PacketSchemas.RemoteNames.SystemError, {
		code = "VOUCHER_REDEEMED",
		message = string.format("Voucher redeemed! +%d Credits added to your Purse.", amount),
	})
	return true
end

function RoomManager.handleTradeStart(
	self: RoomManagerState,
	userId: number,
	targetUserId: any,
	nowSec: number
): boolean
	if not self._rateLimiter:consume(userId, "trade", nowSec, 1) then
		return false
	end
	local okUid, targetId = Validator.validateUserId(targetUserId)
	if not okUid or targetId == nil then
		return false
	end
	local ok, err = self._trade:startTrade(userId, targetId, nowSec)
	if not ok then
		self._transport.sendToUser(userId, self._deps.PacketSchemas.RemoteNames.SystemError, {
			code = err or "TRADE_FAILED",
			message = if err == "ALREADY_IN_TRADE" or err == "PARTNER_IN_TRADE" or err == "TARGET_IN_TRADE"
				then "One of you is already in an active trade."
				elseif err == "MUST_BE_IN_SAME_ROOM" or err == "NOT_SAME_ROOM"
					then "You must be in the same room to trade."
				elseif err == "CANNOT_TRADE_SELF" then "You cannot trade with yourself."
				elseif err == "PLAYER_OFFLINE" then "That Habbo is no longer online."
				else "Cannot start trade right now.",
		})
		return false
	end
	return true
end

function RoomManager.handleTradeAddItem(
	self: RoomManagerState,
	userId: number,
	itemId: any,
	nowSec: number
): boolean
	if not self._rateLimiter:consume(userId, "trade", nowSec, 1) then
		return false
	end
	local okId, cleanId = Validator.validateFurniId(itemId)
	if not okId or cleanId == nil then
		return false
	end
	local ok, err = self._trade:addItem(userId, cleanId, nowSec)
	if not ok and err ~= nil then
		self._transport.sendToUser(userId, self._deps.PacketSchemas.RemoteNames.SystemError, {
			code = err,
			message = if err == "TRADE_SLOTS_FULL" or err == "OFFER_FULL"
				then "Trade box is full (max 6 items)."
				elseif err == "ITEM_ALREADY_OFFERED" then "That item is already in your trade box."
				else "Cannot add that item to trade.",
		})
	end
	return ok
end

function RoomManager.handleTradeRemoveItem(
	self: RoomManagerState,
	userId: number,
	itemId: any,
	nowSec: number
): boolean
	if not self._rateLimiter:consume(userId, "trade", nowSec, 1) then
		return false
	end
	local okId, cleanId = Validator.validateFurniId(itemId)
	if not okId or cleanId == nil then
		return false
	end
	local ok = self._trade:removeItem(userId, cleanId, nowSec)
	return ok
end

function RoomManager.handleTradeAccept(self: RoomManagerState, userId: number, nowSec: number): boolean
	if not self._rateLimiter:consume(userId, "trade", nowSec, 1) then
		return false
	end
	local ok = self._trade:toggleAccept(userId, nowSec)
	return ok
end

function RoomManager.handleTradeConfirm(self: RoomManagerState, userId: number, nowSec: number): boolean
	if not self._rateLimiter:consume(userId, "trade", nowSec, 1) then
		return false
	end
	local ok, err = self._trade:confirmTrade(userId, nowSec)
	if not ok and (err == "CONFIRM_COOLDOWN_ACTIVE" or err == "CONFIRM_LOCKED") then
		self._transport.sendToUser(userId, self._deps.PacketSchemas.RemoteNames.SystemError, {
			code = "CONFIRM_COOLDOWN_ACTIVE",
			message = "Anti-scam safety timer active — wait 3 seconds before confirming!",
		})
	end
	return ok
end

function RoomManager.handleTradeCancel(self: RoomManagerState, userId: number): boolean
	return self._trade:cancelTradeForUser(userId, "CANCELLED")
end

function RoomManager.handleFriendAdd(
	self: RoomManagerState,
	userId: number,
	targetUserId: any,
	nowSec: number
): boolean
	if not self._rateLimiter:consume(userId, "friend", nowSec, 1) then
		return false
	end
	local okUid, targetId = Validator.validateUserId(targetUserId)
	if not okUid or targetId == nil then
		return false
	end
	local ok, err = self._friends:sendRequest(userId, targetId)
	if not ok then
		self._transport.sendToUser(userId, self._deps.PacketSchemas.RemoteNames.SystemError, {
			code = err or "FRIEND_ADD_FAILED",
			message = if err == "ALREADY_FRIENDS"
				then "You are already friends with this Habbo."
				elseif err == "FRIEND_CAP_REACHED" then "Friend list is full (max 100)."
				else "Could not send friend request.",
		})
		return false
	end
	return true
end

function RoomManager.handleFriendRespond(
	self: RoomManagerState,
	userId: number,
	requesterUserId: any,
	accept: any,
	nowSec: number
): boolean
	if not self._rateLimiter:consume(userId, "friend", nowSec, 1) then
		return false
	end
	local okUid, reqId = Validator.validateUserId(requesterUserId)
	if not okUid or reqId == nil or type(accept) ~= "boolean" then
		return false
	end
	local ok = self._friends:respondToRequest(userId, reqId, accept)
	if ok then
		local p = self._players[userId]
		if p ~= nil then
			savePlayerProfile(self, p, nowSec)
		end
		local r = self._players[reqId]
		if r ~= nil then
			savePlayerProfile(self, r, nowSec)
		end
	end
	return ok
end

function RoomManager.handleFriendRemove(
	self: RoomManagerState,
	userId: number,
	friendUserId: any,
	nowSec: number
): boolean
	if not self._rateLimiter:consume(userId, "friend", nowSec, 1) then
		return false
	end
	local okUid, fId = Validator.validateUserId(friendUserId)
	if not okUid or fId == nil then
		return false
	end
	local ok = self._friends:removeFriend(userId, fId)
	if ok then
		local p = self._players[userId]
		if p ~= nil then
			savePlayerProfile(self, p, nowSec)
		end
		local other = self._players[fId]
		if other ~= nil then
			savePlayerProfile(self, other, nowSec)
		end
	end
	return ok
end

function RoomManager.handleFriendFollow(
	self: RoomManagerState,
	userId: number,
	friendUserId: any,
	nowSec: number
): boolean
	if not self._rateLimiter:consume(userId, "switch_room", nowSec, 1) then
		return false
	end
	local okUid, fId = Validator.validateUserId(friendUserId)
	if not okUid or fId == nil then
		return false
	end
	if not self._friends:areFriends(userId, fId) then
		return false
	end
	local friendSession = self._players[fId]
	if friendSession == nil or friendSession.roomId == nil then
		self._transport.sendToUser(userId, self._deps.PacketSchemas.RemoteNames.SystemError, {
			code = "FRIEND_NOT_IN_ROOM",
			message = "Your friend is currently on Hotel View or offline.",
		})
		return false
	end
	return RoomManager.joinRoom(self, userId, friendSession.roomId)
end

function RoomManager.handleConsolePM(
	self: RoomManagerState,
	userId: number,
	targetUserId: any,
	rawText: any,
	nowSec: number
): boolean
	if not self._rateLimiter:consume(userId, "pm", nowSec, 1) then
		return false
	end
	local okUid, targetId = Validator.validateUserId(targetUserId)
	local okTxt, cleanText = Validator.validatePrivateMessage(rawText)
	if not okUid or targetId == nil or not okTxt or cleanText == nil then
		return false
	end
	local ok, err = self._friends:sendPrivateMessage(userId, targetId, cleanText, nowSec)
	if not ok and err ~= nil then
		self._transport.sendToUser(userId, self._deps.PacketSchemas.RemoteNames.SystemError, {
			code = err,
			message = if err == "NOT_FRIENDS"
				then "You can only message Habbos on your Friends list."
				else "Your friend is currently offline.",
		})
	end
	return ok
end

function RoomManager.handleConsoleSearch(
	self: RoomManagerState,
	userId: number,
	rawQuery: any,
	nowSec: number
): boolean
	if not self._rateLimiter:consume(userId, "pm", nowSec, 1) then
		return false
	end
	if type(rawQuery) ~= "string" then
		return false
	end
	local trimmed = string.gsub(rawQuery, "^%s*(.-)%s*$", "%1")
	if #trimmed > 32 then
		trimmed = string.sub(trimmed, 1, 32)
	end
	local qLower = string.lower(trimmed)
	local results: { any } = {}
	local seen: { [number]: boolean } = {}

	if qLower ~= "" then
		-- 1. Search all online players (excluding self)
		for otherId, sess in self._players do
			if otherId ~= userId and string.find(string.lower(sess.name), qLower, 1, true) ~= nil then
				seen[otherId] = true
				local roomName: string? = nil
				if sess.roomId ~= nil and self._rooms[sess.roomId] ~= nil then
					roomName = self._rooms[sess.roomId].name
				end
				table.insert(results, {
					userId = otherId,
					name = sess.name,
					motto = sess.motto or "",
					figure = sess.figure,
					gender = sess.gender,
					online = true,
					roomName = roomName,
					isFriend = self._friends:areFriends(userId, otherId),
				})
			end
		end

		-- 2. Include active room avatars / Hotel Staff NPCs matching query for classic Habbo discovery
		for _, room in self._rooms do
			local snap = room:buildRoomSnapshot({})
			if type(snap) == "table" and type(snap.avatars) == "table" then
				for _, av in snap.avatars do
					local aid = tonumber(av.userId) or 0
					local aname = tostring(av.name or "")
					if aid ~= userId and aid ~= 0 and not seen[aid] and string.find(string.lower(aname), qLower, 1, true) ~= nil then
						seen[aid] = true
						table.insert(results, {
							userId = aid,
							name = aname,
							motto = tostring(av.motto or ""),
							figure = tostring(av.figure or self._deps.FigureCodec.DEFAULT_FIGURE_M),
							gender = if av.gender == "F" then "F" else "M",
							online = true,
							roomName = room.name,
							isFriend = self._friends:areFriends(userId, aid),
						})
					end
				end
			end
		end

		table.sort(results, function(a: any, b: any): boolean
			local aExact = (string.lower(a.name) == qLower)
			local bExact = (string.lower(b.name) == qLower)
			if aExact ~= bExact then
				return aExact
			end
			return string.lower(a.name) < string.lower(b.name)
		end)

		while #results > 12 do
			table.remove(results)
		end
	end

	self._transport.sendToUser(userId, self._deps.PacketSchemas.RemoteNames.ConsoleSearchResult, {
		query = trimmed,
		results = results,
	})
	return true
end

local function refreshNavigator(self: RoomManagerState, deletedId: string?, owner: number?, updatedId: string?)
	local rooms = RoomManager.getRoomSummaries(self)
	for uid, player in self._players do
		if deletedId then
			local index = table.find(player.favourites, deletedId)
			if index then table.remove(player.favourites, index) end
		end
		self._transport.sendToUser(uid, self._deps.PacketSchemas.RemoteNames.NavigatorList, {
			rooms = rooms,
			favourites = table.clone(player.favourites),
			deletedRoomId = if uid == owner then deletedId else nil,
			updatedRoomId = if uid == owner then updatedId else nil,
		})
	end
end

local function deleteGuestRoom(self: RoomManagerState, session: PlayerSession, room: RoomState.RoomStateInstance, nowSec: number): (boolean, string?)
	local id = room.roomId
	local owned = table.find(session.ownedRoomIds, id)
	local index = table.find(self._roomOrder, id)
	if not owned or not index or not session.profileLoaded or room.ownerUserId ~= session.userId or id == self._defaultRoomId then
		return false, "Only your own saved Guest Rooms can be deleted."
	end
	local returned: { HandItem } = {}
	local archived: { HandItem } = {}
	for _, item in room.retiredFurni do
		if item.ownerUserId and item.ownerUserId ~= 0 and item.ownerUserId ~= session.userId then
			return false, "This room contains retired furniture owned by another Habbo."
		end
		table.insert(archived, {itemId = item.itemId, defId = item.defId, dedication = item.dedication})
	end
	for _, item in room:getAllFurniMap() do
		if item.ownerUserId ~= session.userId and item.ownerUserId ~= 0 then
			return false, "Return other Habbos' furniture before deleting the room."
		end
		table.insert(returned, {itemId = item.itemId, defId = item.defId, dedication = item.dedication})
	end
	if #session.inventory + #returned > MAX_INVENTORY_ITEMS then
		return false, "Make space in your Hand for the room's furniture first."
	end

	-- Remove the live target before yielding. The inventory and room ownership
	-- change are committed in the same locked profile write.
	self._rooms[id] = nil
	table.remove(self._roomOrder, index)
	table.remove(session.ownedRoomIds, owned)
	for _, item in returned do table.insert(session.inventory, item) end
	for _, item in archived do table.insert(session.retiredItems, item) end
	if not savePlayerProfile(self, session, nowSec) then
		for _ = 1, #archived do table.remove(session.retiredItems) end
		for _, item in returned do
			local i = table.find(session.inventory, item)
			if i then table.remove(session.inventory, i) end
		end
		table.insert(session.ownedRoomIds, math.min(owned, #session.ownedRoomIds + 1), id)
		self._rooms[id] = room
		table.insert(self._roomOrder, math.min(index, #self._roomOrder + 1), id)
		return false, "Your profile could not be saved. Room deletion cancelled."
	end
	for _, uid in getRoomUserIds(self, id, nil) do
		RoomManager.leaveRoom(self, uid)
	end
	sendInventory(self, session)
	refreshNavigator(self, id, session.userId, nil)
	-- A record without metadata cannot be rehydrated on login. Newly created
	-- rooms also skip restoration when a numeric ID is reused after restart.
	self._configStore:saveRoom({schemaVersion = 2, roomId = id, wallId = room.wallId, floorId = room.floorId, furni = {}})
	return true, nil
end

local categories = {
	chill = true, staff_hq = true, salons = true, gaming = true, misc = true,
	help = true, maze = true, restaurants = true, giveaways = true, trade = true,
}

function RoomManager.handleRoomAccessUpdate(
	self: RoomManagerState,
	userId: number,
	accessMode: any,
	rawPassword: any,
	nowSec: number,
	edit: any?
): boolean
	if not self._rateLimiter:consume(userId, "room_perm", nowSec, 1) then
		return false
	end
	local session = self._players[userId]
	if session == nil or session.roomId == nil then
		return false
	end
	local room = self._rooms[session.roomId]
	if room == nil or room.roomType == "public" then
		return false
	end
	if room.ownerUserId ~= 0 and room.ownerUserId ~= userId then
		self._transport.sendToUser(userId, self._deps.PacketSchemas.RemoteNames.SystemError, {
			code = "OWNER_ONLY",
			message = "Only the room owner can change room access settings.",
		})
		return false
	end
	local function reject(message: string): boolean
		self._transport.sendToUser(userId, self._deps.PacketSchemas.RemoteNames.SystemError, {
			code = "ROOM_EDIT_FAILED", message = message,
		})
		return false
	end
	if edit ~= nil then
		if type(edit) ~= "table" or edit.roomId ~= room.roomId or room.ownerUserId ~= userId then
			return reject("Select your own Guest Room first.")
		end
		if edit.action == "delete" then
			local ok, reason = deleteGuestRoom(self, session, room, nowSec)
			if not ok then return reject(reason or "Room deletion failed.") end
			return true
		elseif edit.action == "clearRights" then
			for _, uid in room.permissions:getRightsList() do
				room.permissions:revokeRights(uid)
			end
			local saved = persistRoomConfig(self, room)
			notifyRoomPermissions(self, room)
			if not saved then return reject("Rights were removed for this session only. Please retry.") end
			return true
		elseif edit.action ~= "save" then
			return false
		end
	end

	local keepPassword = edit ~= nil and accessMode == "password" and rawPassword == nil
		and room.permissions:getAccessMode() == "password"
	local okMode, mode, cleanPass = Validator.validateRoomAccess(accessMode, rawPassword)
	if not keepPassword and not okMode then
		return reject("Please specify a valid access mode and password.")
	end
	if edit then
		local ok, name, description = Validator.validateCreateRoom(edit.name, edit.description, room.modelId, room.maxUsers)
		if not ok or not name or not description or type(edit.category) ~= "string" or not categories[edit.category]
			or type(edit.showOwner) ~= "boolean" or type(edit.allowOthersMove) ~= "boolean" then
			return reject("Check the room name, description and category.")
		end
		local filter = self._hooks.filterPersistentText
		if filter then
			name = filter(name, userId)
			if description ~= "" then description = filter(description, userId) end
		end
		if self._players[userId] ~= session or session.roomId ~= room.roomId or self._rooms[room.roomId] ~= room
			or name == "" then return false end
		room.name, room.description = name, description
		room.category, room.showOwner, room.allowOthersMove = edit.category, edit.showOwner, edit.allowOthersMove
	end
	if not keepPassword and mode then room.permissions:setAccessMode(mode, cleanPass) end
	local saved = persistRoomConfig(self, room)
	if self._rooms[room.roomId] == room then
		notifyRoomPermissions(self, room)
		refreshNavigator(self, nil, userId, if saved and edit then room.roomId else nil)
		if not saved then return reject("Room changes apply to this session only. Please retry.") end
	end
	return true
end

function RoomManager.handleRoomRightsUpdate(
	self: RoomManagerState,
	userId: number,
	targetUserId: any,
	grant: any,
	nowSec: number
): boolean
	if not self._rateLimiter:consume(userId, "room_perm", nowSec, 1) then
		return false
	end
	local session = self._players[userId]
	if session == nil or session.roomId == nil then
		return false
	end
	local room = self._rooms[session.roomId]
	if room == nil or room.roomType == "public" then
		return false
	end
	if room.ownerUserId ~= 0 and room.ownerUserId ~= userId then
		self._transport.sendToUser(userId, self._deps.PacketSchemas.RemoteNames.SystemError, {
			code = "OWNER_ONLY",
			message = "Only the room owner can grant or revoke Room Rights.",
		})
		return false
	end
	local okUid, targetId = Validator.validateUserId(targetUserId)
	if not okUid or targetId == nil or type(grant) ~= "boolean" then
		return false
	end
	local changed = if grant then room.permissions:grantRights(targetId) else room.permissions:revokeRights(targetId)
	if changed then
		persistRoomConfig(self, room)
		notifyRoomPermissions(self, room)
	end
	return changed
end

function RoomManager.handleRoomKick(
	self: RoomManagerState,
	userId: number,
	targetUserId: any,
	ban: any,
	nowSec: number
): boolean
	if not self._rateLimiter:consume(userId, "room_perm", nowSec, 1) then
		return false
	end
	local session = self._players[userId]
	if session == nil or session.roomId == nil then
		return false
	end
	local room = self._rooms[session.roomId]
	if room == nil or room.roomType == "public" then
		return false
	end
	local okUid, targetId = Validator.validateUserId(targetUserId)
	if not okUid or targetId == nil or targetId == userId or targetId == room.ownerUserId then
		return false
	end
	local doBan = (ban == true)
	if doBan then
		if room.ownerUserId ~= 0 and room.ownerUserId ~= userId then
			return false
		end
		room.permissions:banUser(targetId)
		persistRoomConfig(self, room)
	else
		if not room.permissions:hasRights(userId) then
			return false
		end
	end

	local targetSession = self._players[targetId]
	if targetSession ~= nil and targetSession.roomId == room.roomId then
		RoomManager.leaveRoom(self, targetId)
		self._transport.sendToUser(targetId, self._deps.PacketSchemas.RemoteNames.SystemError, {
			code = if doBan then "KICKED_AND_BANNED" else "KICKED_FROM_ROOM",
			message = if doBan
				then "You have been banned from that room."
				else "You have been kicked from the room.",
		})
	end
	return true
end

function RoomManager.handleDoorbellResponse(
	self: RoomManagerState,
	userId: number,
	visitorUserId: any,
	approve: any,
	nowSec: number
): boolean
	if not self._rateLimiter:consume(userId, "room_perm", nowSec, 1) then
		return false
	end
	local session = self._players[userId]
	if session == nil or session.roomId == nil then
		return false
	end
	local room = self._rooms[session.roomId]
	if room == nil or not room.permissions:hasRights(userId) then
		return false
	end
	local okUid, visitorId = Validator.validateUserId(visitorUserId)
	if not okUid or visitorId == nil or type(approve) ~= "boolean" then
		return false
	end
	if approve then
		if not room.permissions:approveDoorbell(visitorId) then
			return false
		end
		return RoomManager.joinRoom(self, visitorId, room.roomId)
	else
		local denied = room.permissions:denyDoorbell(visitorId)
		if denied then
			self._transport.sendToUser(visitorId, self._deps.PacketSchemas.RemoteNames.SystemError, {
				code = "DOORBELL_DENIED",
				message = "No one answered the doorbell.",
			})
		end
		return denied
	end
end

function RoomManager.saveAllProfiles(self: RoomManagerState, _nowSec: number)
	local wallNow = getWallTime(self)
	for _, session in self._players do
		if session.profileLoaded then
			savePlayerProfile(self, session, wallNow)
			self._profileStore:renewLock(session.userId, wallNow)
		end
	end
end

function RoomManager.shutdownAll(self: RoomManagerState, _nowSec: number)
	local wallNow = getWallTime(self)
	for userId, session in self._players do
		if self._trade:isInTrade(userId) then
			self._trade:cancelTradeForUser(userId, "SERVER_SHUTDOWN")
		end
		if session.profileLoaded then
			savePlayerProfile(self, session, wallNow)
			self._profileStore:releaseLock(userId)
		end
	end
end

function RoomManager.triggerAvatarSpeak(
	self: RoomManagerState,
	userId: number,
	gesture: string,
	triggerWave: boolean,
	speakDurationMs: number?,
	chatMode: string?
)
	local session = self._players[userId]
	if session == nil or session.roomId == nil then
		return
	end
	local room = self._rooms[session.roomId]
	if room ~= nil then
		room:emitAvatarSpeak(userId, gesture, triggerWave, speakDurationMs, chatMode)
	end
end

function RoomManager.handlePublicBotChat(
	self: RoomManagerState,
	userId: number,
	roomId: string,
	rawText: string
): boolean
	local bot = PUBLIC_BOT_MAP[roomId]
	if bot == nil then
		return false
	end
	local room = self._rooms[roomId]
	local session = self._players[userId]
	if room == nil or session == nil or session.roomId ~= roomId then
		return false
	end

	local lower = string.lower(tostring(rawText or ""))
	local servedDrink: string? = nil
	local replyText: string? = nil

	if bot.servesDrinks then
		if string.find(lower, "coffee", 1, true) ~= nil or string.find(lower, "espresso", 1, true) ~= nil then
			servedDrink = "coffee"
			replyText = string.format("%s: Fresh hot coffee for %s! Enjoy!", bot.name, session.name)
		elseif string.find(lower, "tea", 1, true) ~= nil then
			servedDrink = "tea"
			replyText = string.format("%s: One steaming cup of tea from the Samovar for %s!", bot.name, session.name)
		elseif string.find(lower, "cola", 1, true) ~= nil or string.find(lower, "soda", 1, true) ~= nil then
			servedDrink = "cola"
			replyText = string.format("%s: Ice-cold Habbo Cola coming right up for %s!", bot.name, session.name)
		elseif string.find(lower, "ice cream", 1, true) ~= nil or string.find(lower, "icecream", 1, true) ~= nil then
			servedDrink = "icecream"
			replyText = string.format("%s: One swirl ice cream for %s!", bot.name, session.name)
		end
	end

	if replyText == nil then
		if string.find(lower, "hello", 1, true) ~= nil
			or string.find(lower, "hi ", 1, true) ~= nil
			or lower == "hi"
			or string.find(lower, string.lower(bot.name), 1, true) ~= nil
		then
			replyText = string.format("%s: %s", bot.name, bot.greeting)
		end
	end

	if replyText == nil then
		return false
	end

	room:emitAvatarSpeak(bot.userId, "sml", true)
	if servedDrink ~= nil then
		room:setAvatarCarryItem(userId, servedDrink)
	end
	self._transport.broadcastToUsers(getRoomUserIds(self, roomId, nil), self._deps.PacketSchemas.RemoteNames.SystemError, {
		code = "BOT_CHAT",
		botUserId = bot.userId,
		botName = bot.name,
		message = replyText,
	})
	return true
end

function RoomManager.tick(self: RoomManagerState, nowSec: number)
	for _, roomId in self._roomOrder do
		self._rooms[roomId]:stepSimulation(nowSec)
	end
	-- Periodic 60s SessionLock heartbeat renewal & profile autosave using wall-clock Unix time
	if self._lastHeartbeatAt == 0 then
		self._lastHeartbeatAt = nowSec
	elseif (nowSec - self._lastHeartbeatAt) >= 60 then
		self._lastHeartbeatAt = nowSec
		local wallNow = getWallTime(self)
		for _, session in self._players do
			if session.profileLoaded then
				savePlayerProfile(self, session, wallNow)
				self._profileStore:renewLock(session.userId, wallNow)
			end
		end
	end
end

return RoomManager
