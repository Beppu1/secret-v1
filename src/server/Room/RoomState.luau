--!strict
--[[
	RoomState.luau
	Server-authoritative room simulation instance (Milestones 1, 2 & 3).
	Owns the room's parsed heightmap, occupancy grid, active avatar entities,
	placed furniture (multi-tile footprints, stacking, seats, beds, rugs, gates, lamps, dice),
	wall/floor customization, pathfinding, exact 500ms V7 walk ticks, and ownership checks.
]]

local RoomPermissions = require("./RoomPermissions")

export type PathStep = {
	x: number,
	y: number,
	z: number,
}

export type PendingFurniInteract = {
	itemId: string,
	targetX: number,
	targetY: number,
	furniX: number,
	furniY: number,
}

export type ServerAvatar = {
	userId: number,
	name: string,
	figure: string,
	gender: "M" | "F",
	motto: string,
	badgeCode: string,
	badgeVisible: boolean,
	ownedBadges: { string },
	x: number,
	y: number,
	z: number,
	bodyDir: number,
	headDir: number,
	headLookResetAt: number,
	action: string, -- "std" | "wlk" | "sit" | "lay" | "dance"
	danceStyle: number,
	carryItem: string,
	nextSipAt: number,
	lastActiveAt: number,
	isSleeping: boolean,
	pendingInteract: PendingFurniInteract?,
	isBot: boolean,
	isMoving: boolean,
	path: { PathStep },
	pathIndex: number,
	nextStepAt: number,
	pendingGoalX: number?,
	pendingGoalY: number?,
}

export type NpcBotSpec = {
	userId: number,
	name: string,
	figure: string,
	gender: "M" | "F",
	motto: string,
	badgeCode: string,
	x: number,
	y: number,
	dir: number,
	carryItem: string?,
}

export type PlacedFurni = {
	itemId: string,
	defId: string,
	dedication: string?,
	ownerUserId: number,
	ownerName: string,
	x: number,
	y: number,
	z: number,
	dir: number,
	state: number,
}

export type RoomConfig = {
	roomId: string,
	name: string,
	description: string,
	ownerUserId: number,
	ownerName: string,
	roomType: "public" | "private",
	modelId: string,
	doorX: number,
	doorY: number,
	doorZ: number,
	doorDir: number,
	floorId: string,
	wallId: string,
	heightmapRaw: string,
	maxUsers: number,
	category: string?,
	showOwner: boolean?,
	allowOthersMove: boolean?,
}

export type AvatarJoinProfile = {
	userId: number,
	name: string,
	figure: string,
	gender: "M" | "F",
	motto: string,
	badgeCode: string,
	badgeVisible: boolean,
	ownedBadges: { string },
}

export type RoomEventCallbacks = {
	onAvatarStep: ((roomId: string, packet: any) -> ())?,
	onAvatarStop: ((roomId: string, packet: any) -> ())?,
	onAvatarDoorExit: ((roomId: string, userId: number) -> ())?,
	onAvatarUpdated: ((roomId: string, packet: any) -> ())?,
	onFurniPlaced: ((roomId: string, packet: any) -> ())?,
	onFurniUpdated: ((roomId: string, packet: any) -> ())?,
	onFurniRemoved: ((roomId: string, packet: any) -> ())?,
	onRoomStyleUpdated: ((roomId: string, packet: any) -> ())?,
}

export type SharedDeps = {
	Constants: any,
	IsoCoord: any,
	HeightmapParser: any,
	OccupancyGrid: any,
	Pathfinder: any,
	AvatarAnimator: any,
	FurniCatalog: any,
	FurniPlacement: any,
	RoomStyles: any,
}

type RoomStateInternal = {
	roomId: string,
	name: string,
	description: string,
	ownerUserId: number,
	ownerName: string,
	roomType: "public" | "private",
	modelId: string,
	doorX: number,
	doorY: number,
	doorZ: number,
	doorDir: number,
	floorId: string,
	wallId: string,
	heightmapRaw: string,
	maxUsers: number,
	category: string?,
	showOwner: boolean,
	allowOthersMove: boolean,
	heightmap: any,
	occupancy: any,
	avatars: { [number]: ServerAvatar },
	occupantCount: number,
	placedFurni: { [string]: PlacedFurni },
	retiredFurni: { any },
	furniCount: number,
	permissions: RoomPermissions.RoomPermissionsInstance,
	_nextRollerTickAt: number,
	_teleCloseAt: { [string]: number },
	_deps: SharedDeps,
	_callbacks: RoomEventCallbacks,
}

export type RoomStateInstance = {
	roomId: string,
	name: string,
	description: string,
	ownerUserId: number,
	ownerName: string,
	roomType: "public" | "private",
	modelId: string,
	doorX: number,
	doorY: number,
	doorZ: number,
	doorDir: number,
	floorId: string,
	wallId: string,
	heightmapRaw: string,
	maxUsers: number,
	category: string?,
	showOwner: boolean,
	allowOthersMove: boolean,
	heightmap: any,
	occupancy: any,
	occupantCount: number,
	retiredFurni: { any },
	furniCount: number,
	permissions: RoomPermissions.RoomPermissionsInstance,
	canModifyRoom: (self: RoomStateInstance, userId: number) -> boolean,
	addAvatar: (self: RoomStateInstance, profile: AvatarJoinProfile) -> (boolean, any?),
	removeAvatar: (self: RoomStateInstance, userId: number) -> boolean,
	getAvatar: (self: RoomStateInstance, userId: number) -> ServerAvatar?,
	requestWalk: (self: RoomStateInstance, userId: number, goalX: number, goalY: number, nowSec: number) -> boolean,
	updateAvatarLook: (self: RoomStateInstance, userId: number, figure: string, gender: "M" | "F") -> boolean,
	updateAvatarMotto: (self: RoomStateInstance, userId: number, motto: string) -> boolean,
	setAvatarBadge: (self: RoomStateInstance, userId: number, badgeCode: string, visible: boolean) -> boolean,
	triggerAvatarAction: (self: RoomStateInstance, userId: number, actionType: string, param: number?) -> boolean,
	lookAtTile: (self: RoomStateInstance, userId: number, targetX: number, targetY: number, nowSec: number?) -> boolean,
	emitAvatarSpeak: (
		self: RoomStateInstance,
		userId: number,
		gesture: string,
		triggerWave: boolean,
		speakDurationMs: number?,
		chatMode: string?,
		nowSec: number?
	) -> (),
	placeFurni: (
		self: RoomStateInstance,
		itemId: string,
		defId: string,
		ownerUserId: number,
		ownerName: string,
		x: number,
		y: number,
		dir: number,
		bypassOwnership: boolean?,
		dedication: string?
	) -> (boolean, PlacedFurni?, string?),
	moveFurni: (
		self: RoomStateInstance,
		actorUserId: number,
		itemId: string,
		x: number,
		y: number,
		dir: number
	) -> (boolean, PlacedFurni?, string?),
	pickupFurni: (self: RoomStateInstance, actorUserId: number, itemId: string) -> (boolean, PlacedFurni?, string?),
	toggleFurniState: (
		self: RoomStateInstance,
		actorUserId: number,
		itemId: string,
		nowSec: number?
	) -> (boolean, PlacedFurni?, string?),
	setRoomStyle: (self: RoomStateInstance, actorUserId: number, wallId: string?, floorId: string?) -> (boolean, string?),
	spawnNpcBot: (self: RoomStateInstance, bot: NpcBotSpec) -> boolean,
	setAvatarCarryItem: (
		self: RoomStateInstance,
		userId: number,
		carryItem: string,
		nowSec: number?,
		triggerDrink: boolean?
	) -> boolean,
	getFurni: (self: RoomStateInstance, itemId: string) -> PlacedFurni?,
	getAllFurniMap: (self: RoomStateInstance) -> { [string]: PlacedFurni },
	loadSavedLayout: (self: RoomStateInstance, wallId: string, floorId: string, furniList: { any }) -> (),
	stepSimulation: (self: RoomStateInstance, nowSec: number) -> (),
	buildAvatarSnapshot: (self: RoomStateInstance, avatar: ServerAvatar) -> any,
	buildRoomSnapshot: (self: RoomStateInstance, availableRooms: { any }) -> any,
}

local RoomState = {}
RoomState.__index = RoomState

local MAX_FURNI_PER_ROOM = 150

function RoomState.new(
	deps: SharedDeps,
	config: RoomConfig,
	callbacks: RoomEventCallbacks?
): RoomStateInstance
	local parsed = deps.HeightmapParser.parse(config.heightmapRaw)
	local occupancy = deps.OccupancyGrid.new(parsed, config.doorX, config.doorY)

	local self: RoomStateInternal = {
		roomId = config.roomId,
		name = config.name,
		description = config.description,
		ownerUserId = config.ownerUserId,
		ownerName = config.ownerName,
		roomType = config.roomType,
		modelId = config.modelId,
		doorX = config.doorX,
		doorY = config.doorY,
		doorZ = config.doorZ,
		doorDir = config.doorDir,
		floorId = config.floorId,
		wallId = config.wallId,
		heightmapRaw = config.heightmapRaw,
		maxUsers = config.maxUsers,
		category = config.category,
		showOwner = if config.showOwner == nil then true else config.showOwner,
		allowOthersMove = config.allowOthersMove == true,
		heightmap = parsed,
		occupancy = occupancy,
		avatars = {},
		occupantCount = 0,
		placedFurni = {},
		retiredFurni = {},
		furniCount = 0,
		permissions = RoomPermissions.new(config.ownerUserId, config.roomType),
		_nextRollerTickAt = 0,
		_teleCloseAt = {},
		_deps = deps,
		_callbacks = callbacks or {},
	}

	setmetatable(self :: any, RoomState)
	return (self :: any) :: RoomStateInstance
end

function RoomState.canModifyRoom(self: RoomStateInternal, userId: number): boolean
	if self.permissions:hasRights(userId) then
		return true
	end
	if self.roomType == "private" and self.allowOthersMove then
		return true
	end
	return false
end

local function cloneFurniPacket(f: PlacedFurni): any
	return {
		itemId = f.itemId,
		defId = f.defId,
		dedication = f.dedication,
		ownerUserId = f.ownerUserId,
		ownerName = f.ownerName,
		x = f.x,
		y = f.y,
		z = f.z,
		dir = f.dir,
		state = f.state,
	}
end

function RoomState.buildAvatarSnapshot(_self: RoomStateInternal, avatar: ServerAvatar): any
	local targetX: number? = nil
	local targetY: number? = nil
	local targetZ: number? = nil
	if avatar.isMoving and avatar.pathIndex >= 1 and avatar.pathIndex <= #avatar.path then
		local step = avatar.path[avatar.pathIndex]
		targetX = step.x
		targetY = step.y
		targetZ = step.z
	end
	return {
		userId = avatar.userId,
		name = avatar.name,
		figure = avatar.figure,
		gender = avatar.gender,
		motto = avatar.motto,
		badgeCode = avatar.badgeCode,
		badgeVisible = avatar.badgeVisible,
		ownedBadges = avatar.ownedBadges,
		x = avatar.x,
		y = avatar.y,
		z = avatar.z,
		bodyDir = avatar.bodyDir,
		headDir = avatar.headDir,
		action = avatar.action,
		danceStyle = avatar.danceStyle,
		carryItem = avatar.carryItem,
		isSleeping = avatar.isSleeping,
		isBot = avatar.isBot,
		isMoving = avatar.isMoving,
		targetX = targetX,
		targetY = targetY,
		targetZ = targetZ,
	}
end

function RoomState.buildRoomSnapshot(self: RoomStateInternal, availableRooms: { any }): any
	local avatarList: { any } = {}
	for _, avatar in self.avatars do
		table.insert(avatarList, RoomState.buildAvatarSnapshot(self, avatar))
	end
	table.sort(avatarList, function(a: any, b: any): boolean
		return a.userId < b.userId
	end)

	local furniList: { any } = {}
	for _, f in self.placedFurni do
		table.insert(furniList, cloneFurniPacket(f))
	end
	table.sort(furniList, function(a: any, b: any): boolean
		return a.itemId < b.itemId
	end)

	return {
		roomId = self.roomId,
		name = self.name,
		description = self.description,
		category = self.category,
		ownerUserId = self.ownerUserId,
		ownerName = self.ownerName,
		showOwner = self.showOwner,
		allowOthersMove = self.allowOthersMove,
		roomType = self.roomType,
		modelId = self.modelId,
		doorX = self.doorX,
		doorY = self.doorY,
		doorZ = self.doorZ,
		doorDir = self.doorDir,
		floorId = self.floorId,
		wallId = self.wallId,
		accessMode = self.permissions:getAccessMode(),
		rightsUserIds = self.permissions:getRightsList(),
		heightmap = self.heightmapRaw,
		avatars = avatarList,
		furni = furniList,
		availableRooms = availableRooms,
	}
end

function RoomState.addAvatar(self: RoomStateInternal, profile: AvatarJoinProfile): (boolean, any?)
	if self.avatars[profile.userId] ~= nil then
		return true, RoomState.buildAvatarSnapshot(self, self.avatars[profile.userId])
	end
	-- Authentic 2005 Habbo: Guest Room owners ALWAYS bypass maxUsers so they can never be locked out of their own room!
	local isGuestOwner = (self.roomType == "private")
		and (self.ownerUserId ~= 0)
		and (profile.userId == self.ownerUserId)
	if not isGuestOwner and self.occupantCount >= self.maxUsers then
		return false, nil
	end

	local spawnZ = self.occupancy:getEffectiveZ(self.doorX, self.doorY) or self.doorZ
	local avatar: ServerAvatar = {
		userId = profile.userId,
		name = profile.name,
		figure = profile.figure,
		gender = profile.gender,
		motto = profile.motto,
		badgeCode = profile.badgeCode,
		badgeVisible = profile.badgeVisible,
		ownedBadges = profile.ownedBadges,
		x = self.doorX,
		y = self.doorY,
		z = spawnZ,
		bodyDir = self.doorDir,
		headDir = self.doorDir,
		headLookResetAt = 0,
		action = "std",
		danceStyle = 0,
		carryItem = "",
		nextSipAt = 0,
		lastActiveAt = 0,
		isSleeping = false,
		pendingInteract = nil,
		isBot = false,
		isMoving = false,
		path = {},
		pathIndex = 0,
		nextStepAt = 0,
		pendingGoalX = nil,
		pendingGoalY = nil,
	}

	self.avatars[profile.userId] = avatar
	self.occupantCount += 1
	self.occupancy:addOccupant(avatar.x, avatar.y, profile.userId)
	return true, RoomState.buildAvatarSnapshot(self, avatar)
end

function RoomState.spawnNpcBot(self: RoomStateInternal, bot: NpcBotSpec): boolean
	if self.avatars[bot.userId] ~= nil then
		return true
	end
	local tileZ = self.occupancy:getEffectiveZ(bot.x, bot.y)
	if tileZ == nil then
		return false
	end
	local avatar: ServerAvatar = {
		userId = bot.userId,
		name = bot.name,
		figure = bot.figure,
		gender = bot.gender,
		motto = bot.motto,
		badgeCode = bot.badgeCode,
		badgeVisible = (bot.badgeCode ~= ""),
		ownedBadges = { bot.badgeCode },
		x = bot.x,
		y = bot.y,
		z = tileZ,
		bodyDir = bot.dir,
		headDir = bot.dir,
		headLookResetAt = 0,
		action = "std",
		danceStyle = 0,
		carryItem = bot.carryItem or "",
		nextSipAt = 0,
		lastActiveAt = 0,
		isSleeping = false,
		pendingInteract = nil,
		isBot = true,
		isMoving = false,
		path = {},
		pathIndex = 0,
		nextStepAt = 0,
		pendingGoalX = nil,
		pendingGoalY = nil,
	}
	self.avatars[bot.userId] = avatar
	self.occupancy:addOccupant(avatar.x, avatar.y, bot.userId)
	return true
end

function RoomState.removeAvatar(self: RoomStateInternal, userId: number): boolean
	local avatar = self.avatars[userId]
	if avatar == nil then
		return false
	end
	self.occupancy:removeOccupant(avatar.x, avatar.y, userId)
	self.avatars[userId] = nil
	self.occupantCount = math.max(0, self.occupantCount - 1)
	return true
end

function RoomState.getAvatar(self: RoomStateInternal, userId: number): ServerAvatar?
	return self.avatars[userId]
end

local function emitUpdated(self: RoomStateInternal, payload: any)
	if self._callbacks.onAvatarUpdated ~= nil then
		self._callbacks.onAvatarUpdated(self.roomId, payload)
	end
end

local IDLE_SLEEP_SEC = 300.0 -- Classic 2005 Habbo 5-minute sleep timer (Kepler sleep.timer.seconds = 300)

local function markAvatarActive(self: RoomStateInternal, avatar: ServerAvatar, nowSec: number?)
	avatar.lastActiveAt = if nowSec ~= nil then nowSec else 0
	if avatar.isSleeping then
		avatar.isSleeping = false
		emitUpdated(self, {
			userId = avatar.userId,
			isSleeping = false,
		})
	end
end

function RoomState.updateAvatarLook(
	self: RoomStateInternal,
	userId: number,
	figure: string,
	gender: "M" | "F"
): boolean
	local avatar = self.avatars[userId]
	if avatar == nil then
		return false
	end
	avatar.figure = figure
	avatar.gender = gender
	emitUpdated(self, {
		userId = userId,
		figure = figure,
		gender = gender,
	})
	return true
end

function RoomState.updateAvatarMotto(self: RoomStateInternal, userId: number, motto: string): boolean
	local avatar = self.avatars[userId]
	if avatar == nil then
		return false
	end
	avatar.motto = motto
	emitUpdated(self, {
		userId = userId,
		motto = motto,
	})
	return true
end

function RoomState.setAvatarBadge(
	self: RoomStateInternal,
	userId: number,
	badgeCode: string,
	visible: boolean
): boolean
	local avatar = self.avatars[userId]
	if avatar == nil then
		return false
	end
	local ownsBadge = false
	for _, code in avatar.ownedBadges do
		if code == badgeCode then
			ownsBadge = true
			break
		end
	end
	if not ownsBadge then
		return false
	end
	avatar.badgeCode = badgeCode
	avatar.badgeVisible = visible
	emitUpdated(self, {
		userId = userId,
		badgeCode = badgeCode,
		badgeVisible = visible,
	})
	return true
end

function RoomState.triggerAvatarAction(
	self: RoomStateInternal,
	userId: number,
	actionType: string,
	param: number?
): boolean
	local avatar = self.avatars[userId]
	if avatar == nil then
		return false
	end

	if actionType == "wave" then
		markAvatarActive(self, avatar, nil)
		-- Kepler RoomEntity.java:586: waving stops active dancing
		local stoppedDance = (avatar.action == "dance")
		if stoppedDance then
			avatar.action = "std"
			avatar.danceStyle = 0
		end
		emitUpdated(self, {
			userId = userId,
			wave = true,
			action = if stoppedDance then "std" else nil,
			danceStyle = if stoppedDance then 0 else nil,
		})
		return true
	elseif actionType == "sit" then
		-- Cannot sit while moving or laying in a bed
		if avatar.isMoving or avatar.action == "lay" then
			return false
		end
		markAvatarActive(self, avatar, nil)
		local cardinalDir = math.floor(avatar.bodyDir / 2) * 2
		avatar.bodyDir = cardinalDir
		avatar.headDir = cardinalDir
		avatar.headLookResetAt = 0
		avatar.action = "sit"
		avatar.danceStyle = 0
		emitUpdated(self, {
			userId = userId,
			action = "sit",
			danceStyle = 0,
			bodyDir = avatar.bodyDir,
			headDir = avatar.headDir,
		})
		return true
	elseif actionType == "stand" then
		if avatar.isMoving then
			return false
		end
		-- Classic 2005 Habbo: cannot stand up inside a chair or bed tile (must walk off)
		local inter = self.occupancy:getTileInteraction(avatar.x, avatar.y)
		if inter ~= nil and (inter.kind == "seat" or inter.kind == "lay") then
			return false
		end
		markAvatarActive(self, avatar, nil)
		avatar.action = "std"
		avatar.danceStyle = 0
		emitUpdated(self, {
			userId = userId,
			action = "std",
			danceStyle = 0,
		})
		return true
	elseif actionType == "dance" then
		-- Kepler DANCE.java:24,42-43: cannot dance while moving, sitting, or laying; dancing drops carried drink/food
		if avatar.isMoving or avatar.action == "sit" or avatar.action == "lay" then
			return false
		end
		markAvatarActive(self, avatar, nil)
		local style = math.clamp(math.floor(param or 1), 1, 4)
		avatar.action = "dance"
		avatar.danceStyle = style
		avatar.headDir = avatar.bodyDir
		avatar.headLookResetAt = 0
		local droppedCarry = (avatar.carryItem ~= "")
		if droppedCarry then
			avatar.carryItem = ""
			avatar.nextSipAt = 0
		end
		emitUpdated(self, {
			userId = userId,
			action = "dance",
			danceStyle = style,
			headDir = avatar.headDir,
			carryItem = if droppedCarry then "" else nil,
		})
		return true
	elseif actionType == "drink" then
		if avatar.carryItem == "" then
			avatar.carryItem = "coffee"
		end
		avatar.nextSipAt = os.clock() + self._deps.Constants.DRINK_SIP_INTERVAL_SEC
		emitUpdated(self, {
			userId = userId,
			carryItem = avatar.carryItem,
			drink = true,
		})
		return true
	elseif actionType == "drop" then
		avatar.carryItem = ""
		avatar.nextSipAt = 0
		emitUpdated(self, {
			userId = userId,
			carryItem = "",
		})
		return true
	elseif actionType == "idle" then
		avatar.isSleeping = true
		emitUpdated(self, {
			userId = userId,
			isSleeping = true,
		})
		return true
	end
	return false
end

function RoomState.setAvatarCarryItem(
	self: RoomStateInternal,
	userId: number,
	carryItem: string,
	nowSec: number?,
	triggerDrink: boolean?
): boolean
	local avatar = self.avatars[userId]
	if avatar == nil then
		return false
	end
	local now = nowSec or os.clock()
	avatar.carryItem = carryItem
	avatar.nextSipAt = if carryItem ~= "" then (now + self._deps.Constants.DRINK_SIP_INTERVAL_SEC) else 0
	emitUpdated(self, {
		userId = userId,
		carryItem = carryItem,
		drink = if carryItem ~= "" and triggerDrink == true then true else nil,
	})
	return true
end

function RoomState.lookAtTile(
	self: RoomStateInternal,
	userId: number,
	targetX: number,
	targetY: number,
	nowSec: number?
): boolean
	local avatar = self.avatars[userId]
	-- Kepler LOOKTO.java:48: cannot turn head while moving, dancing, or laying
	if avatar == nil or avatar.isMoving or avatar.action == "dance" or avatar.action == "lay" then
		return false
	end
	local targetDir = self._deps.IsoCoord.directionBetween(avatar.x, avatar.y, targetX, targetY)
	if targetDir == nil then
		return false
	end
	local clampedHead = self._deps.AvatarAnimator.clampHeadDirection(avatar.bodyDir, targetDir)
	avatar.headDir = clampedHead
	-- Kepler RoomTimerManager.java:49: head resets to bodyDir after 6 seconds
	avatar.headLookResetAt = (nowSec or os.clock()) + 6.0
	emitUpdated(self, {
		userId = userId,
		headDir = avatar.headDir,
	})
	return true
end

function RoomState.emitAvatarSpeak(
	self: RoomStateInternal,
	userId: number,
	gesture: string,
	triggerWave: boolean,
	speakDurationMs: number?,
	chatMode: string?,
	nowSec: number?
)
	local speaker = self.avatars[userId]
	if speaker == nil then
		return
	end
	markAvatarActive(self, speaker, nowSec)
	local durMs = if type(speakDurationMs) == "number" and speakDurationMs > 0 then speakDurationMs else 1600
	emitUpdated(self, {
		userId = userId,
		speak = true,
		speakDurationMs = durMs,
		gesture = if gesture ~= "none" then gesture else nil,
		wave = if triggerWave then true else nil,
	})

	-- Kepler RoomEntity.java:444-456: nearby avatars automatically turn their heads toward speaker
	-- (CHAT within distance squared <= 14; SHOUT anywhere in room; never for WHISPER)
	if chatMode ~= "WHISPER" then
		local now = nowSec or os.clock()
		local isShout = (chatMode == "SHOUT")
		for otherId, other in self.avatars do
			if
				otherId ~= userId
				and not other.isMoving
				and other.action ~= "dance"
				and other.action ~= "lay"
			then
				local dx = other.x - speaker.x
				local dy = other.y - speaker.y
				local distSq = dx * dx + dy * dy
				if isShout or distSq <= 14 then
					local lookDir = self._deps.IsoCoord.directionBetween(other.x, other.y, speaker.x, speaker.y)
					if lookDir ~= nil then
						local clampedHead = self._deps.AvatarAnimator.clampHeadDirection(other.bodyDir, lookDir)
						if clampedHead ~= other.headDir then
							other.headDir = clampedHead
							other.headLookResetAt = now + 6.0
							emitUpdated(self, {
								userId = otherId,
								headDir = other.headDir,
							})
						elseif other.headLookResetAt > 0 then
							other.headLookResetAt = now + 6.0
						end
					end
				end
			end
		end
	end
end

-- =========================================================================
-- Milestone 3: Authoritative Furniture Placement, Move, Pickup, Toggle & Style
-- =========================================================================

local function refreshAvatarsAfterFurniChange(self: RoomStateInternal)
	for _, av in self.avatars do
		if not av.isMoving then
			local inter = self.occupancy:getTileInteraction(av.x, av.y)
			if inter ~= nil then
				local changed = false
				if math.abs(av.z - inter.z) > 1e-3 then
					av.z = inter.z
					changed = true
				end
				if inter.kind == "floor" and (av.action == "sit" or av.action == "lay") then
					av.action = "std"
					changed = true
				elseif inter.kind == "seat" and av.action ~= "sit" then
					av.action = "sit"
					if inter.dir ~= nil then
						av.bodyDir = inter.dir
						av.headDir = inter.dir
					end
					changed = true
				elseif inter.kind == "lay" and av.action ~= "lay" then
					av.action = "lay"
					if inter.dir ~= nil then
						av.bodyDir = inter.dir
						av.headDir = inter.dir
					end
					changed = true
				end
				if changed and self._callbacks.onAvatarStop ~= nil then
					self._callbacks.onAvatarStop(self.roomId, {
						userId = av.userId,
						x = av.x,
						y = av.y,
						z = av.z,
						bodyDir = av.bodyDir,
						headDir = av.headDir,
						action = av.action,
					})
				end
			end
		end
	end
end

function RoomState.placeFurni(
	self: RoomStateInternal,
	itemId: string,
	defId: string,
	ownerUserId: number,
	ownerName: string,
	x: number,
	y: number,
	dir: number,
	bypassOwnership: boolean?,
	dedication: string?
): (boolean, PlacedFurni?, string?)
	if not bypassOwnership and not RoomState.canModifyRoom(self, ownerUserId) then
		return false, nil, "NO_ROOM_RIGHTS"
	end
	if self.furniCount >= MAX_FURNI_PER_ROOM then
		return false, nil, "ROOM_FURNI_LIMIT"
	end
	if self.placedFurni[itemId] ~= nil then
		return false, nil, "DUPLICATE_ITEM_ID"
	end

	local def = self._deps.FurniCatalog.get(defId)
	if def == nil then
		return false, nil, "UNKNOWN_FURNI_DEF"
	end

	local ok, resolvedZ, reason = self._deps.FurniPlacement.validatePlacement(
		self.heightmap,
		self.placedFurni,
		self.avatars,
		def,
		x,
		y,
		dir,
		self.doorX,
		self.doorY,
		nil
	)
	if not ok then
		return false, nil, reason
	end

	local placed: PlacedFurni = {
		itemId = itemId,
		defId = defId,
		dedication = dedication,
		ownerUserId = ownerUserId,
		ownerName = ownerName,
		x = x,
		y = y,
		z = resolvedZ,
		dir = dir,
		state = 0,
	}
	self.placedFurni[itemId] = placed
	self.furniCount += 1
	self.occupancy:rebuildFurniture(self.placedFurni)
	refreshAvatarsAfterFurniChange(self)

	if self._callbacks.onFurniPlaced ~= nil then
		self._callbacks.onFurniPlaced(self.roomId, cloneFurniPacket(placed))
	end
	return true, placed, nil
end

local function settleStackedFurniAbove(
	self: RoomStateInternal,
	vacatedTiles: { { x: number, y: number } },
	ignoreItemId: string?
)
	local vacatedLookup: { [string]: boolean } = {}
	for _, t in vacatedTiles do
		vacatedLookup[tostring(t.x) .. "," .. tostring(t.y)] = true
	end

	type Candidate = { item: PlacedFurni, def: any, tiles: { { x: number, y: number } } }
	local candidates: { Candidate } = {}
	for id, item in self.placedFurni do
		if id ~= ignoreItemId then
			local itemDef = self._deps.FurniCatalog.get(item.defId)
			if itemDef ~= nil then
				local fp = self._deps.FurniPlacement.getFootprintTiles(item.x, item.y, itemDef.width, itemDef.length, item.dir)
				local touches = false
				for _, ft in fp do
					if vacatedLookup[tostring(ft.x) .. "," .. tostring(ft.y)] then
						touches = true
						break
					end
				end
				if touches then
					table.insert(candidates, { item = item, def = itemDef, tiles = fp })
				end
			end
		end
	end

	if #candidates == 0 then
		return
	end

	-- Process bottom-up so multi-tier stacks settle cleanly onto each other without floating
	table.sort(candidates, function(a: Candidate, b: Candidate)
		if math.abs(a.item.z - b.item.z) > 1e-4 then
			return a.item.z < b.item.z
		end
		return a.item.itemId < b.item.itemId
	end)

	for _, entry in candidates do
		local item = entry.item
		local highestSupport = -math.huge
		for _, ft in entry.tiles do
			local floorH = self.heightmap:getHeight(ft.x, ft.y) or 0
			local tileSupport = floorH
			for otherId, other in self.placedFurni do
				if otherId ~= item.itemId and other.z < item.z + 1e-3 then
					local oDef = self._deps.FurniCatalog.get(other.defId)
					if oDef ~= nil then
						local oTop = other.z + oDef.stackHeight
						if oTop <= item.z + 1e-3 then
							local oFp = self._deps.FurniPlacement.getFootprintTiles(other.x, other.y, oDef.width, oDef.length, other.dir)
							for _, oft in oFp do
								if oft.x == ft.x and oft.y == ft.y then
									if oTop > tileSupport then
										tileSupport = oTop
									end
									break
								end
							end
						end
					end
				end
			end
			if tileSupport > highestSupport then
				highestSupport = tileSupport
			end
		end

		if highestSupport > -math.huge and highestSupport < item.z - 1e-3 then
			item.z = highestSupport
			if self._callbacks.onFurniUpdated ~= nil then
				self._callbacks.onFurniUpdated(self.roomId, cloneFurniPacket(item))
			end
		end
	end
end

function RoomState.moveFurni(
	self: RoomStateInternal,
	actorUserId: number,
	itemId: string,
	x: number,
	y: number,
	dir: number
): (boolean, PlacedFurni?, string?)
	if not RoomState.canModifyRoom(self, actorUserId) then
		return false, nil, "NO_ROOM_RIGHTS"
	end
	local existing = self.placedFurni[itemId]
	if existing == nil then
		return false, nil, "FURNI_NOT_FOUND"
	end
	local def = self._deps.FurniCatalog.get(existing.defId)
	if def == nil then
		return false, nil, "UNKNOWN_FURNI_DEF"
	end

	local ok, resolvedZ, reason = self._deps.FurniPlacement.validatePlacement(
		self.heightmap,
		self.placedFurni,
		self.avatars,
		def,
		x,
		y,
		dir,
		self.doorX,
		self.doorY,
		itemId
	)
	if not ok then
		return false, nil, reason
	end

	local oldTiles = self._deps.FurniPlacement.getFootprintTiles(existing.x, existing.y, def.width, def.length, existing.dir)
	existing.x = x
	existing.y = y
	existing.z = resolvedZ
	existing.dir = dir
	settleStackedFurniAbove(self, oldTiles, itemId)
	self.occupancy:rebuildFurniture(self.placedFurni)
	refreshAvatarsAfterFurniChange(self)

	if self._callbacks.onFurniUpdated ~= nil then
		self._callbacks.onFurniUpdated(self.roomId, cloneFurniPacket(existing))
	end
	return true, existing, nil
end

function RoomState.pickupFurni(
	self: RoomStateInternal,
	actorUserId: number,
	itemId: string
): (boolean, PlacedFurni?, string?)
	if self.roomType == "public" then
		return false, nil, "NO_ROOM_RIGHTS"
	end
	local existing = self.placedFurni[itemId]
	if existing == nil then
		return false, nil, "FURNI_NOT_FOUND"
	end
	-- Authentic 2005 Habbo anti-theft/anti-grief rule (Room-o-Matic: "Furniture cannot be stolen"):
	-- Only the Guest Room Owner OR the furniture's own original owner may pick up an item.
	-- Visitors with Flat Rights or `allowOthersMove` may move/rotate and place their own items,
	-- never strip-pick up another Habbo's furniture!
	local isRoomOwner = (self.ownerUserId == 0) or (self.ownerUserId == actorUserId)
	local isItemOwner = (existing.ownerUserId ~= 0) and (existing.ownerUserId == actorUserId)
	if not isRoomOwner and not isItemOwner then
		return false, nil, "NO_ROOM_RIGHTS"
	end

	local oldDef = self._deps.FurniCatalog.get(existing.defId)
	local oldTiles = if oldDef ~= nil
		then self._deps.FurniPlacement.getFootprintTiles(existing.x, existing.y, oldDef.width, oldDef.length, existing.dir)
		else { { x = existing.x, y = existing.y } }

	self.placedFurni[itemId] = nil
	self.furniCount = math.max(0, self.furniCount - 1)
	settleStackedFurniAbove(self, oldTiles, nil)
	self.occupancy:rebuildFurniture(self.placedFurni)
	refreshAvatarsAfterFurniChange(self)

	if self._callbacks.onFurniRemoved ~= nil then
		self._callbacks.onFurniRemoved(self.roomId, { itemId = itemId })
	end
	return true, existing, nil
end

local function findDispenserStandTile(
	self: RoomStateInternal,
	furni: PlacedFurni,
	def: any,
	avatar: ServerAvatar
): (number?, number?, boolean)
	local rotW, rotH = self._deps.IsoCoord.rotateFootprint(def.width, def.length, furni.dir)
	local frontCandidates: { { x: number, y: number } } = {}
	local d = furni.dir % 8
	if d == 0 then
		-- The classic north-facing Samovar is approached from its positive-Y side, matching the V7 dispenser interaction.
		for dx = 0, rotW - 1 do
			table.insert(frontCandidates, { x = furni.x + dx, y = furni.y + rotH })
		end
	elseif d == 2 then
		for dy = 0, rotH - 1 do
			table.insert(frontCandidates, { x = furni.x + rotW, y = furni.y + dy })
		end
	elseif d == 4 then
		for dx = 0, rotW - 1 do
			table.insert(frontCandidates, { x = furni.x + dx, y = furni.y + rotH })
		end
	elseif d == 6 then
		for dy = 0, rotH - 1 do
			table.insert(frontCandidates, { x = furni.x - 1, y = furni.y + dy })
		end
	else
		for dx = 0, rotW - 1 do
			table.insert(frontCandidates, { x = furni.x + dx, y = furni.y - 1 })
		end
	end

	-- 1. Already standing directly on a primary front tile!
	for _, tile in frontCandidates do
		if avatar.x == tile.x and avatar.y == tile.y then
			return tile.x, tile.y, true
		end
	end

	-- 2. Walk to the closest reachable primary front tile directly in front of the machine!
	local bestFrontX: number? = nil
	local bestFrontY: number? = nil
	local bestFrontSteps = math.huge
	for _, tile in frontCandidates do
		if self.occupancy:isWalkable(tile.x, tile.y, true, avatar.userId) then
			local path = self._deps.Pathfinder.findPath(
				self.occupancy,
				avatar.x,
				avatar.y,
				tile.x,
				tile.y,
				{ ignoreUserId = avatar.userId }
			)
			if path ~= nil and #path > 0 and #path < bestFrontSteps then
				bestFrontSteps = #path
				bestFrontX = tile.x
				bestFrontY = tile.y
			end
		end
	end
	if bestFrontX ~= nil and bestFrontY ~= nil then
		return bestFrontX, bestFrontY, false
	end

	-- 3. Fallback when primary front tile is blocked (wall/corner/table/occupant):
	--    check cardinal adjacent tiles around the footprint first, then diagonal adjacent tiles.
	local cardinalCandidates: { { x: number, y: number } } = {}
	local diagCandidates: { { x: number, y: number } } = {}
	local minX = furni.x - 1
	local maxX = furni.x + rotW
	local minY = furni.y - 1
	local maxY = furni.y + rotH
	for tx = minX, maxX do
		for ty = minY, maxY do
			local insideX = tx >= furni.x and tx < furni.x + rotW
			local insideY = ty >= furni.y and ty < furni.y + rotH
			if not (insideX and insideY) then
				if insideX or insideY then
					table.insert(cardinalCandidates, { x = tx, y = ty })
				else
					table.insert(diagCandidates, { x = tx, y = ty })
				end
			end
		end
	end

	for _, list in { cardinalCandidates, diagCandidates } do
		for _, tile in list do
			if avatar.x == tile.x and avatar.y == tile.y then
				return tile.x, tile.y, true
			end
		end
		local bx: number? = nil
		local by: number? = nil
		local bestSteps = math.huge
		for _, tile in list do
			if self.occupancy:isWalkable(tile.x, tile.y, true, avatar.userId) then
				local path = self._deps.Pathfinder.findPath(
					self.occupancy,
					avatar.x,
					avatar.y,
					tile.x,
					tile.y,
					{ ignoreUserId = avatar.userId }
				)
				if path ~= nil and #path > 0 and #path < bestSteps then
					bestSteps = #path
					bx = tile.x
					by = tile.y
				end
			end
		end
		if bx ~= nil and by ~= nil then
			return bx, by, false
		end
	end

	return nil, nil, false
end

local function dispenseHandItemToAvatar(
	self: RoomStateInternal,
	avatar: ServerAvatar,
	furni: PlacedFurni,
	def: any,
	nowSec: number
)
	local faceDir = self._deps.IsoCoord.directionBetween(avatar.x, avatar.y, furni.x, furni.y)
	if faceDir ~= nil then
		avatar.bodyDir = faceDir
		avatar.headDir = faceDir
	end
	if self._callbacks.onFurniUpdated then
		local packet = cloneFurniPacket(furni)
		packet.dispensed = true
		self._callbacks.onFurniUpdated(self.roomId, packet)
	end
	local itemKey = string.lower(def.dispenseItem or "cola")
	avatar.carryItem = itemKey
	avatar.nextSipAt = nowSec + self._deps.Constants.DRINK_SIP_INTERVAL_SEC
	emitUpdated(self, {
		userId = avatar.userId,
		bodyDir = avatar.bodyDir,
		headDir = avatar.headDir,
		carryItem = itemKey,
	})
end

local ROLLER_TICK_SEC = 1.8
local TELEPORT_DOOR_CLOSE_SEC = 0.8

local function rollerStepDelta(dir: number): (number, number)
	local d = dir % 8
	if d == 0 then
		return 0, -1
	elseif d == 2 then
		return 1, 0
	elseif d == 4 then
		return 0, 1
	elseif d == 6 then
		return -1, 0
	end
	return 0, 0
end

local function findTeleporterPartner(self: RoomStateInternal, source: PlacedFurni): PlacedFurni?
	local fallback: PlacedFurni? = nil
	for _, other in self.placedFurni do
		if other.itemId ~= source.itemId then
			local oDef = self._deps.FurniCatalog.get(other.defId)
			if oDef ~= nil and oDef.interactionType == "teleport" then
				if other.defId == source.defId then
					return other
				end
				if fallback == nil then
					fallback = other
				end
			end
		end
	end
	return fallback
end

local function findTeleporterExitTile(
	self: RoomStateInternal,
	partner: PlacedFurni,
	partnerDef: any,
	userId: number
): (number?, number?)
	local rotW, rotH = self._deps.IsoCoord.rotateFootprint(partnerDef.width, partnerDef.length, partner.dir)
	local d = partner.dir % 8
	local frontCandidates: { { x: number, y: number } } = {}
	if d == 2 then
		for dy = 0, rotH - 1 do
			table.insert(frontCandidates, { x = partner.x + rotW, y = partner.y + dy })
		end
	elseif d == 4 then
		for dx = 0, rotW - 1 do
			table.insert(frontCandidates, { x = partner.x + dx, y = partner.y + rotH })
		end
	elseif d == 6 then
		for dy = 0, rotH - 1 do
			table.insert(frontCandidates, { x = partner.x - 1, y = partner.y + dy })
		end
	else
		for dx = 0, rotW - 1 do
			table.insert(frontCandidates, { x = partner.x + dx, y = partner.y - 1 })
		end
	end

	for _, t in frontCandidates do
		if self.occupancy:isWalkable(t.x, t.y, true, userId) and not self.occupancy:hasOtherOccupant(t.x, t.y, userId) then
			return t.x, t.y
		end
	end

	-- Fallback to any adjacent walkable tile around partner teleporter
	for tx = partner.x - 1, partner.x + rotW do
		for ty = partner.y - 1, partner.y + rotH do
			local inside = (tx >= partner.x and tx < partner.x + rotW and ty >= partner.y and ty < partner.y + rotH)
			if not inside and self.occupancy:isWalkable(tx, ty, true, userId) and not self.occupancy:hasOtherOccupant(tx, ty, userId) then
				return tx, ty
			end
		end
	end
	return nil, nil
end

local function activateTeleporterForAvatar(
	self: RoomStateInternal,
	avatar: ServerAvatar,
	source: PlacedFurni,
	nowSec: number
)
	local partner = findTeleporterPartner(self, source)
	if partner == nil then
		-- Solo decorative teleporter: cleanly toggle door open/closed!
		source.state = (source.state + 1) % 2
		if self._callbacks.onFurniUpdated ~= nil then
			self._callbacks.onFurniUpdated(self.roomId, cloneFurniPacket(source))
		end
		return
	end

	local partnerDef = self._deps.FurniCatalog.get(partner.defId)
	if partnerDef == nil then
		return
	end

	local exitX, exitY = findTeleporterExitTile(self, partner, partnerDef, avatar.userId)
	if exitX == nil or exitY == nil then
		source.state = (source.state + 1) % 2
		if self._callbacks.onFurniUpdated ~= nil then
			self._callbacks.onFurniUpdated(self.roomId, cloneFurniPacket(source))
		end
		return
	end

	-- Open both paired teleporter doors and schedule crisp automatic close
	source.state = 1
	partner.state = 1
	self._teleCloseAt[source.itemId] = nowSec + TELEPORT_DOOR_CLOSE_SEC
	self._teleCloseAt[partner.itemId] = nowSec + TELEPORT_DOOR_CLOSE_SEC
	if self._callbacks.onFurniUpdated ~= nil then
		self._callbacks.onFurniUpdated(self.roomId, cloneFurniPacket(source))
		self._callbacks.onFurniUpdated(self.roomId, cloneFurniPacket(partner))
	end

	-- Transport avatar cleanly out in front of the paired teleporter!
	self.occupancy:moveOccupant(avatar.x, avatar.y, exitX, exitY, avatar.userId)
	avatar.x = exitX
	avatar.y = exitY
	avatar.z = self.occupancy:getEffectiveZ(exitX, exitY) or partner.z
	avatar.bodyDir = partner.dir
	avatar.headDir = partner.dir
	avatar.isMoving = false
	avatar.path = {}
	avatar.pathIndex = 0
	avatar.pendingGoalX = nil
	avatar.pendingGoalY = nil
	avatar.action = "std"
	avatar.danceStyle = 0

	if self._callbacks.onAvatarStop ~= nil then
		self._callbacks.onAvatarStop(self.roomId, {
			userId = avatar.userId,
			x = avatar.x,
			y = avatar.y,
			z = avatar.z,
			bodyDir = avatar.bodyDir,
			headDir = avatar.headDir,
			action = avatar.action,
		})
	end
end

function RoomState.toggleFurniState(
	self: RoomStateInternal,
	actorUserId: number,
	itemId: string,
	nowSec: number?
): (boolean, PlacedFurni?, string?)
	local existing = self.placedFurni[itemId]
	if existing == nil then
		return false, nil, "FURNI_NOT_FOUND"
	end
	local def = self._deps.FurniCatalog.get(existing.defId)
	if def == nil or def.interactionType == "none" or def.interactionType == "roller" then
		return false, nil, "NOT_INTERACTIVE"
	end

	-- Authentic Habbo Teleporters (Wardrobe, Phonebox, Port-a-Loo, Imperial Teleport, Sci-Fi Port):
	-- Walk up to the teleporter front, open both doors, and transport the avatar to its paired partner!
	if def.interactionType == "teleport" then
		local avatar = self.avatars[actorUserId]
		if avatar == nil then
			-- Allow system/seed calls without an avatar to toggle door state cleanly
			existing.state = (existing.state + 1) % math.max(2, def.stateCount)
			if self._callbacks.onFurniUpdated ~= nil then
				self._callbacks.onFurniUpdated(self.roomId, cloneFurniPacket(existing))
			end
			return true, existing, nil
		end
		local now = nowSec or os.clock()
		local tx, ty, alreadyThere = findDispenserStandTile(self, existing, def, avatar)
		if tx == nil or ty == nil then
			return false, nil, "UNREACHABLE"
		end
		if alreadyThere then
			avatar.pendingInteract = nil
			avatar.pendingGoalX = nil
			avatar.pendingGoalY = nil
			if avatar.isMoving then
				avatar.path = {}
				avatar.pathIndex = 0
			end
			activateTeleporterForAvatar(self, avatar, existing, now)
			return true, existing, nil
		end
		local started = RoomState.requestWalk(self, actorUserId, tx, ty, now)
		if started then
			avatar.pendingInteract = {
				itemId = existing.itemId,
				targetX = tx,
				targetY = ty,
				furniX = existing.x,
				furniY = existing.y,
			}
			return true, existing, nil
		end
		return false, nil, "UNREACHABLE"
	end

	-- Authentic Habbo Drink / Treat Dispensers (Cola Machine, Samovar, Ice Cream Machine, Minibars, Fridge, Mocchamaster):
	-- Walk the avatar up in front of the machine, turn to look at it, and place the hand item in their hand!
	if def.interactionType == "dispenser" then
		local avatar = self.avatars[actorUserId]
		if avatar == nil then
			return false, nil, "AVATAR_NOT_FOUND"
		end
		local now = nowSec or os.clock()
		local tx, ty, alreadyThere = findDispenserStandTile(self, existing, def, avatar)
		if tx == nil or ty == nil then
			return false, nil, "UNREACHABLE"
		end
		if alreadyThere then
			avatar.pendingInteract = nil
			avatar.pendingGoalX = nil
			avatar.pendingGoalY = nil
			if avatar.isMoving then
				avatar.path = {}
				avatar.pathIndex = 0
			end
			dispenseHandItemToAvatar(self, avatar, existing, def, now)
			return true, existing, nil
		end
		local started = RoomState.requestWalk(self, actorUserId, tx, ty, now)
		if started then
			avatar.pendingInteract = {
				itemId = existing.itemId,
				targetX = tx,
				targetY = ty,
				furniX = existing.x,
				furniY = existing.y,
			}
			return true, existing, nil
		end
		return false, nil, "UNREACHABLE"
	end

	if def.stateCount <= 1 then
		return false, nil, "NOT_INTERACTIVE"
	end

	-- Gates require room rights in private rooms; lamps/TVs/dice can be toggled by visitors
	if def.interactionType == "gate" and self.roomType == "private" and not RoomState.canModifyRoom(self, actorUserId) then
		return false, nil, "NO_ROOM_RIGHTS"
	end

	-- Authentic 2005 Habbo / Kepler GateInteractor rule: cannot close a gate while an avatar stands on it!
	if def.interactionType == "gate" and existing.state == 1 then
		local fp = self._deps.FurniPlacement.getFootprintTiles(existing.x, existing.y, def.width, def.length, existing.dir)
		for _, ft in fp do
			if self.occupancy:getOccupantCount(ft.x, ft.y) > 0 then
				return false, nil, "GATE_OCCUPIED"
			end
		end
	end

	if def.interactionType == "dice" then
		existing.state = math.random(1, 6)
	else
		existing.state = (existing.state + 1) % def.stateCount
	end

	if def.interactionType == "gate" then
		self.occupancy:rebuildFurniture(self.placedFurni)
	end

	if self._callbacks.onFurniUpdated ~= nil then
		self._callbacks.onFurniUpdated(self.roomId, cloneFurniPacket(existing))
	end
	return true, existing, nil
end

function RoomState.setRoomStyle(
	self: RoomStateInternal,
	actorUserId: number,
	wallId: string?,
	floorId: string?
): (boolean, string?)
	-- Authentic 2005 Habbo: only the Guest Room Owner can change wallpaper or flooring (never visitors via allowOthersMove or rights)
	local isRoomOwner = (self.roomType ~= "public") and ((self.ownerUserId == 0) or (self.ownerUserId == actorUserId))
	if not isRoomOwner then
		return false, "NO_ROOM_RIGHTS"
	end
	local nextWall = self.wallId
	local nextFloor = self.floorId
	if wallId ~= nil then
		if not self._deps.RoomStyles.isValidWallId(wallId) then
			return false, "INVALID_WALL_ID"
		end
		nextWall = wallId
	end
	if floorId ~= nil then
		if not self._deps.RoomStyles.isValidFloorId(floorId) then
			return false, "INVALID_FLOOR_ID"
		end
		nextFloor = floorId
	end
	self.wallId = nextWall
	self.floorId = nextFloor

	if self._callbacks.onRoomStyleUpdated ~= nil then
		self._callbacks.onRoomStyleUpdated(self.roomId, {
			roomId = self.roomId,
			wallId = self.wallId,
			floorId = self.floorId,
		})
	end
	return true, nil
end

function RoomState.getFurni(self: RoomStateInternal, itemId: string): PlacedFurni?
	return self.placedFurni[itemId]
end

function RoomState.getAllFurniMap(self: RoomStateInternal): { [string]: PlacedFurni }
	return self.placedFurni
end

function RoomState.loadSavedLayout(
	self: RoomStateInternal,
	wallId: string,
	floorId: string,
	furniList: { any }
)
	if self._deps.RoomStyles.isValidWallId(wallId) then
		self.wallId = wallId
	end
	if self._deps.RoomStyles.isValidFloorId(floorId) then
		self.floorId = floorId
	end
	table.clear(self.placedFurni)
	self.furniCount = 0
	table.clear(self.retiredFurni)
	for _, rec in furniList do
		local def = self._deps.FurniCatalog.get(rec.defId)
		if def ~= nil then
			-- Some pre-audit saves used synthetic directions. Preserve the
			-- footprint axis when selecting an exported replacement.
			local dir = rec.dir or 0
			if not self._deps.FurniCatalog.isAllowedDirection(def, dir) then
				local opposite = (dir + 4) % 8
				dir = if self._deps.FurniCatalog.isAllowedDirection(def, opposite) then opposite else def.allowedDirs[1]
			end
			self.placedFurni[rec.itemId] = {
				itemId = rec.itemId,
				defId = rec.defId,
				dedication = rec.dedication,
				ownerUserId = rec.ownerUserId or self.ownerUserId,
				ownerName = rec.ownerName or self.ownerName,
				x = rec.x,
				y = rec.y,
				z = rec.z,
				dir = dir,
				state = rec.state or 0,
			}
			self.furniCount += 1
		else
			table.insert(self.retiredFurni, rec)
		end
	end
	self.occupancy:rebuildFurniture(self.placedFurni)
end

-- =========================================================================
-- Movement & Automatic Seat / Bed Arrival
-- =========================================================================

local function emitStop(self: RoomStateInternal, avatar: ServerAvatar, nowSec: number)
	avatar.isMoving = false
	avatar.danceStyle = 0
	avatar.path = {}
	avatar.pathIndex = 0
	avatar.pendingGoalX = nil
	avatar.pendingGoalY = nil

	-- Check if avatar just arrived in front of a drink dispenser or teleporter they double-clicked / used!
	local pending = avatar.pendingInteract
	avatar.pendingInteract = nil
	local arrivedDispenser: PlacedFurni? = nil
	local arrivedDef: any = nil
	local arrivedTeleporter: PlacedFurni? = nil
	if pending ~= nil and avatar.x == pending.targetX and avatar.y == pending.targetY then
		local furni = self.placedFurni[pending.itemId]
		local def = if furni ~= nil then self._deps.FurniCatalog.get(furni.defId) else nil
		if furni ~= nil and def ~= nil and def.interactionType == "dispenser" then
			arrivedDispenser = furni
			arrivedDef = def
			local faceDir = self._deps.IsoCoord.directionBetween(avatar.x, avatar.y, furni.x, furni.y)
			if faceDir ~= nil then
				avatar.bodyDir = faceDir
				avatar.headDir = faceDir
			end
		elseif furni ~= nil and def ~= nil and def.interactionType == "teleport" then
			arrivedTeleporter = furni
		end
	end

	-- If avatar just arrived at a teleporter, activate it immediately!
	if arrivedTeleporter ~= nil then
		activateTeleporterForAvatar(self, avatar, arrivedTeleporter, nowSec)
		return
	end

	-- Classic Habbo behavior: arriving on a chair/sofa auto-sits facing seat dir; arriving on a bed auto-lays!
	local inter = self.occupancy:getTileInteraction(avatar.x, avatar.y)
	if inter ~= nil and inter.kind == "seat" then
		avatar.action = "sit"
		avatar.z = inter.z
		if inter.dir ~= nil then
			avatar.bodyDir = inter.dir
			avatar.headDir = inter.dir
		end
	elseif inter ~= nil and inter.kind == "lay" then
		avatar.action = "lay"
		avatar.z = inter.z
		if inter.dir ~= nil then
			avatar.bodyDir = inter.dir
			avatar.headDir = inter.dir
		end
	else
		avatar.action = "std"
		if inter ~= nil then
			avatar.z = inter.z
		end
	end

	if self._callbacks.onAvatarStop ~= nil then
		self._callbacks.onAvatarStop(self.roomId, {
			userId = avatar.userId,
			x = avatar.x,
			y = avatar.y,
			z = avatar.z,
			bodyDir = avatar.bodyDir,
			headDir = avatar.headDir,
			action = avatar.action,
		})
	end

	-- Place the dispensed hand item into the avatar's hand now that they are standing in front and facing it!
	if arrivedDispenser ~= nil and arrivedDef ~= nil then
		dispenseHandItemToAvatar(self, avatar, arrivedDispenser, arrivedDef, nowSec)
	end

	-- Authentic 2005 Habbo (Kepler RoomEntity.java:217-229): walking onto the doorway tile exits the room cleanly!
	if not avatar.isBot and avatar.x == self.doorX and avatar.y == self.doorY and self._callbacks.onAvatarDoorExit ~= nil then
		self._callbacks.onAvatarDoorExit(self.roomId, avatar.userId)
	end
end

local function advanceOneStep(self: RoomStateInternal, avatar: ServerAvatar, nowSec: number)
	if avatar.pendingGoalX ~= nil and avatar.pendingGoalY ~= nil then
		local gx = avatar.pendingGoalX
		local gy = avatar.pendingGoalY
		avatar.pendingGoalX = nil
		avatar.pendingGoalY = nil
		local newPath = self._deps.Pathfinder.findPath(
			self.occupancy,
			avatar.x,
			avatar.y,
			gx,
			gy,
			{ ignoreUserId = avatar.userId }
		)
		if newPath == nil or #newPath == 0 then
			emitStop(self, avatar, nowSec)
			return
		end
		avatar.path = newPath
		avatar.pathIndex = 1
	end

	if avatar.pathIndex < 1 or avatar.pathIndex > #avatar.path then
		emitStop(self, avatar, nowSec)
		return
	end

	local nextStep = avatar.path[avatar.pathIndex]
	local isGoal = (avatar.pathIndex == #avatar.path)

	-- Re-validate step with full diagonal corner-cutting & elevation-delta checks against live room occupancy!
	if not self.occupancy:canStepBetween(avatar.x, avatar.y, nextStep.x, nextStep.y, isGoal, avatar.userId) then
		local finalStep = avatar.path[#avatar.path]
		local replanned = self._deps.Pathfinder.findPath(
			self.occupancy,
			avatar.x,
			avatar.y,
			finalStep.x,
			finalStep.y,
			{ ignoreUserId = avatar.userId }
		)
		if replanned == nil or #replanned == 0 then
			emitStop(self, avatar, nowSec)
			return
		end
		avatar.path = replanned
		avatar.pathIndex = 1
		nextStep = avatar.path[1]
	end

	local fromX, fromY, fromZ = avatar.x, avatar.y, avatar.z
	local toX, toY = nextStep.x, nextStep.y
	local toZ = self.occupancy:getEffectiveZ(toX, toY) or nextStep.z

	local dir = self._deps.IsoCoord.directionBetween(fromX, fromY, toX, toY)
	if dir ~= nil then
		avatar.bodyDir = dir
		avatar.headDir = dir
	end
	avatar.headLookResetAt = 0

	self.occupancy:moveOccupant(fromX, fromY, toX, toY, avatar.userId)
	avatar.x = toX
	avatar.y = toY
	avatar.z = toZ
	avatar.isMoving = true
	avatar.action = "wlk"
	avatar.danceStyle = 0
	avatar.pathIndex += 1
	-- Preserve exact metronomic WALK_TICK_SEC rhythm when stepping continuously (avoids +16ms heartbeat drift!)
	local walkTick = self._deps.Constants.WALK_TICK_SEC
	if avatar.nextStepAt > 0 and nowSec >= avatar.nextStepAt and (nowSec - avatar.nextStepAt) < (walkTick * 0.5) then
		avatar.nextStepAt += walkTick
	else
		avatar.nextStepAt = nowSec + walkTick
	end

	if self._callbacks.onAvatarStep ~= nil then
		self._callbacks.onAvatarStep(self.roomId, {
			userId = avatar.userId,
			fromX = fromX,
			fromY = fromY,
			fromZ = fromZ,
			toX = toX,
			toY = toY,
			toZ = toZ,
			bodyDir = avatar.bodyDir,
			headDir = avatar.headDir,
			durationMs = self._deps.Constants.WALK_TICK_MS,
		})
	end
end

function RoomState.requestWalk(
	self: RoomStateInternal,
	userId: number,
	goalX: number,
	goalY: number,
	nowSec: number
): boolean
	local avatar = self.avatars[userId]
	if avatar == nil then
		return false
	end
	markAvatarActive(self, avatar, nowSec)
	-- Any new walk request supersedes a prior pending furni walk-up interaction
	avatar.pendingInteract = nil
	if goalX == avatar.x and goalY == avatar.y then
		avatar.pendingGoalX = nil
		avatar.pendingGoalY = nil
		-- If currently mid-walk, cancel all remaining queued steps so avatar stops cleanly on this tile!
		if avatar.isMoving then
			avatar.path = {}
			avatar.pathIndex = 0
		end
		return false
	end

	if avatar.isMoving and nowSec < avatar.nextStepAt then
		if self.occupancy:isWalkable(goalX, goalY, true, userId) then
			local candidatePath = self._deps.Pathfinder.findPath(
				self.occupancy,
				avatar.x,
				avatar.y,
				goalX,
				goalY,
				{ ignoreUserId = userId }
			)
			if candidatePath ~= nil and #candidatePath > 0 then
				avatar.pendingGoalX = goalX
				avatar.pendingGoalY = goalY
				return true
			end
		end
		return false
	end

	local path = self._deps.Pathfinder.findPath(
		self.occupancy,
		avatar.x,
		avatar.y,
		goalX,
		goalY,
		{ ignoreUserId = userId }
	)
	if path == nil or #path == 0 then
		return false
	end

	avatar.path = path
	avatar.pathIndex = 1
	avatar.pendingGoalX = nil
	avatar.pendingGoalY = nil
	advanceOneStep(self, avatar, nowSec)
	return true
end

local function stepRollers(self: RoomStateInternal, nowSec: number)
	local rollers: { PlacedFurni } = {}
	for _, f in self.placedFurni do
		local fDef = self._deps.FurniCatalog.get(f.defId)
		if fDef ~= nil and fDef.interactionType == "roller" then
			table.insert(rollers, f)
		end
	end
	if #rollers == 0 then
		return
	end

	local movedAvatars: { [number]: boolean } = {}
	local movedItems: { [string]: boolean } = {}
	local anyFurniMoved = false
	local walkTick = self._deps.Constants.WALK_TICK_SEC

	-- Phase 1: Slide stacked furniture resting on top of rollers FIRST and rebuild occupancy
	-- so an avatar riding behind a sliding item glides seamlessly onto the freed roller tile!
	for _, roller in rollers do
		local rollerDef = self._deps.FurniCatalog.get(roller.defId)
		if rollerDef == nil then
			continue
		end
		local dx, dy = rollerStepDelta(roller.dir)
		if dx == 0 and dy == 0 then
			continue
		end
		local nx = roller.x + dx
		local ny = roller.y + dy
		local rollerTopZ = roller.z + rollerDef.stackHeight

		for _, item in self.placedFurni do
			if
				item.itemId ~= roller.itemId
				and not movedItems[item.itemId]
				and item.x == roller.x
				and item.y == roller.y
				and item.z >= rollerTopZ - 0.05
			then
				local itemDef = self._deps.FurniCatalog.get(item.defId)
				if itemDef ~= nil and itemDef.interactionType ~= "roller" then
					local ok, resolvedZ = self._deps.FurniPlacement.validatePlacement(
						self.heightmap,
						self.placedFurni,
						self.avatars,
						itemDef,
						nx,
						ny,
						item.dir,
						self.doorX,
						self.doorY,
						item.itemId
					)
					if ok then
						item.x = nx
						item.y = ny
						item.z = resolvedZ
						movedItems[item.itemId] = true
						anyFurniMoved = true
						if self._callbacks.onFurniUpdated ~= nil then
							local pkt = cloneFurniPacket(item)
							pkt.isRollerSlide = true
							self._callbacks.onFurniUpdated(self.roomId, pkt)
						end
					end
				end
			end
		end
	end

	if anyFurniMoved then
		self.occupancy:rebuildFurniture(self.placedFurni)
		refreshAvatarsAfterFurniChange(self)
	end

	-- Phase 2: Slide standing/sitting non-moving avatars riding rollers!
	for _, roller in rollers do
		local dx, dy = rollerStepDelta(roller.dir)
		if dx == 0 and dy == 0 then
			continue
		end
		local nx = roller.x + dx
		local ny = roller.y + dy

		for _, avatar in self.avatars do
			if
				not avatar.isBot
				and not avatar.isMoving
				and not movedAvatars[avatar.userId]
				and avatar.x == roller.x
				and avatar.y == roller.y
			then
				if
					self.occupancy:isWalkable(nx, ny, true, avatar.userId)
					and not self.occupancy:hasOtherOccupant(nx, ny, avatar.userId)
				then
					local fromX, fromY, fromZ = avatar.x, avatar.y, avatar.z
					local toZ = self.occupancy:getEffectiveZ(nx, ny) or fromZ
					self.occupancy:moveOccupant(fromX, fromY, nx, ny, avatar.userId)
					avatar.x = nx
					avatar.y = ny
					avatar.z = toZ
					avatar.isMoving = true
					avatar.path = {}
					avatar.pathIndex = 0
					avatar.pendingGoalX = nil
					avatar.pendingGoalY = nil
					avatar.nextStepAt = nowSec + walkTick
					movedAvatars[avatar.userId] = true

					if self._callbacks.onAvatarStep ~= nil then
						self._callbacks.onAvatarStep(self.roomId, {
							userId = avatar.userId,
							fromX = fromX,
							fromY = fromY,
							fromZ = fromZ,
							toX = nx,
							toY = ny,
							toZ = toZ,
							bodyDir = avatar.bodyDir,
							headDir = avatar.headDir,
							durationMs = self._deps.Constants.WALK_TICK_MS,
						})
					end
				end
			end
		end
	end
end

function RoomState.stepSimulation(self: RoomStateInternal, nowSec: number)
	local sipInterval = self._deps.Constants.DRINK_SIP_INTERVAL_SEC
	for _, avatar in self.avatars do
		if avatar.isMoving and nowSec >= avatar.nextStepAt then
			advanceOneStep(self, avatar, nowSec)
			if self.avatars[avatar.userId] == nil then
				continue
			end
		end
		-- Kepler / 2005 Habbo server-synced 5-minute idle sleep (works while standing OR sitting!)
		if not avatar.isBot then
			if avatar.isMoving or avatar.action == "dance" or avatar.action == "lay" then
				avatar.lastActiveAt = nowSec
				if avatar.isSleeping then
					avatar.isSleeping = false
					emitUpdated(self, { userId = avatar.userId, isSleeping = false })
				end
			else
				if avatar.lastActiveAt == 0 then
					avatar.lastActiveAt = nowSec
				elseif not avatar.isSleeping and (nowSec - avatar.lastActiveAt) >= IDLE_SLEEP_SEC then
					avatar.isSleeping = true
					emitUpdated(self, { userId = avatar.userId, isSleeping = true })
				end
			end
		end
		-- Kepler StatusTask.processHeadRotation: reset head look back to body direction after 6 seconds
		if avatar.headLookResetAt > 0 and nowSec >= avatar.headLookResetAt then
			avatar.headLookResetAt = 0
			if avatar.headDir ~= avatar.bodyDir then
				avatar.headDir = avatar.bodyDir
				emitUpdated(self, {
					userId = avatar.userId,
					headDir = avatar.headDir,
				})
			end
		end
		-- Authentic Habbo behavior: automatically sip held hand item every 30 seconds (even while walking or sitting!)
		if avatar.carryItem ~= "" and avatar.action ~= "lay" and avatar.nextSipAt > 0 and nowSec >= avatar.nextSipAt then
			avatar.nextSipAt = nowSec + sipInterval
			emitUpdated(self, {
				userId = avatar.userId,
				carryItem = avatar.carryItem,
				drink = true,
			})
		end
	end

	-- Auto-close recently opened teleporter doors cleanly
	local toClose: { string }? = nil
	for itemId, closeAt in self._teleCloseAt do
		if nowSec >= closeAt then
			if toClose == nil then
				toClose = {}
			end
			table.insert(toClose :: { string }, itemId)
		end
	end
	if toClose ~= nil then
		for _, itemId in toClose do
			self._teleCloseAt[itemId] = nil
			local f = self.placedFurni[itemId]
			if f ~= nil and f.state ~= 0 then
				f.state = 0
				if self._callbacks.onFurniUpdated ~= nil then
					self._callbacks.onFurniUpdated(self.roomId, cloneFurniPacket(f))
				end
			end
		end
	end

	-- Authentic Habbo Roller tick (~1.8s cycle sliding avatars & stacked furni along roller direction)
	if self._nextRollerTickAt == 0 then
		self._nextRollerTickAt = nowSec + ROLLER_TICK_SEC
	elseif nowSec >= self._nextRollerTickAt then
		self._nextRollerTickAt = nowSec + ROLLER_TICK_SEC
		stepRollers(self, nowSec)
	end
end

return RoomState
