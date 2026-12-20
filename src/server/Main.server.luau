--!strict
--[[
	Main.server.luau
	Roblox Server bootstrap for Hablox v1 (Milestones 1, 2 & 3).
	- Disables default Roblox 3D character spawning (CharacterAutoLoads = false)
	- Provisions per-room Roblox TextChatService TextChannels for 100% ToS-compliant Say/Shout/Whisper
	- Filters persistent non-chat UGC (room titles, descriptions, player mottos) via TextService:FilterStringAsync
	- Connects DataStoreService room-configuration persistence (with safe in-memory fallback in unpublished Studio)
	- Wires Players, RunService.Heartbeat, ChatService, and RoomManager
]]

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TextChatService = game:GetService("TextChatService")
local TextService = game:GetService("TextService")

Players.CharacterAutoLoads = false

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Constants = require(Shared.Config.Constants)
local RoomModels = require(Shared.Config.RoomModels)
local RoomStyles = require(Shared.Config.RoomStyles)
local IsoCoord = require(Shared.Isometric.IsoCoord)
local HeightmapParser = require(Shared.Room.HeightmapParser)
local OccupancyGrid = require(Shared.Navigation.OccupancyGrid)
local Pathfinder = require(Shared.Navigation.Pathfinder)
local FigureCodec = require(Shared.Avatar.FigureCodec)
local AvatarAnimator = require(Shared.Avatar.AvatarAnimator)
local BadgeCatalog = require(Shared.Avatar.BadgeCatalog)
local FurniCatalog = require(Shared.Furniture.FurniCatalog)
local FurniPlacement = require(Shared.Furniture.FurniPlacement)
local ChatLogic = require(Shared.Social.ChatLogic)
local PacketSchemas = require(Shared.Net.PacketSchemas)

local RoomManager = require(script.Parent.Room.RoomManager)
local ChatService = require(script.Parent.Social.ChatService)
local RoomDirectory = require(script.Parent.Infrastructure.RoomDirectory)
local MessagingBus = require(script.Parent.Infrastructure.MessagingBus)
local TeleportManager = require(script.Parent.Infrastructure.TeleportManager)

-- Create / retrieve ReplicatedStorage RemoteEvents folder
local remotesFolder = ReplicatedStorage:FindFirstChild(Constants.REMOTE_FOLDER_NAME)
if remotesFolder == nil then
	remotesFolder = Instance.new("Folder")
	remotesFolder.Name = Constants.REMOTE_FOLDER_NAME
	remotesFolder.Parent = ReplicatedStorage
end

local remoteEvents: { [string]: RemoteEvent } = {}
for _, remoteName in PacketSchemas.RemoteNames do
	local existing = remotesFolder:FindFirstChild(remoteName)
	local ev: RemoteEvent
	if existing ~= nil and existing:IsA("RemoteEvent") then
		ev = existing
	else
		ev = Instance.new("RemoteEvent")
		ev.Name = remoteName
		ev.Parent = remotesFolder
	end
	remoteEvents[remoteName] = ev
end

-- Create folder for per-room TextChatService TextChannels
local channelsFolder = TextChatService:FindFirstChild("HabloxRoomChannels")
if channelsFolder == nil then
	channelsFolder = Instance.new("Folder")
	channelsFolder.Name = "HabloxRoomChannels"
	channelsFolder.Parent = TextChatService
end

-- Optional DataStoreService backends for Guest Room configs & Player Profiles (graceful in-memory fallback if Studio API access is disabled)
local roomDataStore: DataStore? = nil
local profileDataStore: DataStore? = nil
pcall(function()
	roomDataStore = DataStoreService:GetDataStore("HabloxRoomConfigs_v1")
	profileDataStore = DataStoreService:GetDataStore("HabloxPlayerProfiles_v1")
end)

local profileBackend = if profileDataStore ~= nil
	then {
		getAsync = function(key: string): (boolean, any)
			local store = profileDataStore
			if store == nil then
				return false, nil
			end
			return pcall(function()
				return store:GetAsync(key)
			end)
		end,
		setAsync = function(key: string, payload: any): boolean
			local store = profileDataStore
			if store == nil then
				return false
			end
			return pcall(function()
				store:SetAsync(key, payload)
			end)
		end,
		updateAsync = function(key: string, transform: (current: any) -> any): (boolean, any)
			local store = profileDataStore
			if store == nil then
				return false, nil
			end
			return pcall(function()
				return store:UpdateAsync(key, transform)
			end)
		end,
	}
	else nil

local roomConfigBackend = if roomDataStore ~= nil
	then {
		save = function(key: string, payload: any): boolean
			local store = roomDataStore
			if store == nil then
				return false
			end
			local ok = pcall(function()
				store:SetAsync(key, payload)
			end)
			return ok
		end,
		load = function(key: string): any?
			local store = roomDataStore
			if store == nil then
				return nil
			end
			local ok, result = pcall(function()
				return store:GetAsync(key)
			end)
			return if ok then result else nil
		end,
	}
	else nil

local playersById: { [number]: Player } = {}
local roomChannels: { [string]: TextChannel } = {}
local manager: RoomManager.RoomManagerInstance
local chatService: ChatService.ChatServiceInstance

local function getOrCreateRoomChannel(roomId: string): TextChannel
	local existing = roomChannels[roomId]
	if existing ~= nil then
		return existing
	end

	local channelName = "Room_" .. roomId
	local found = channelsFolder:FindFirstChild(channelName)
	local channel: TextChannel
	if found ~= nil and found:IsA("TextChannel") then
		channel = found
	else
		channel = Instance.new("TextChannel")
		channel.Name = channelName
		channel.Parent = channelsFolder
	end

	channel.ShouldDeliverCallback = function(message: TextChatMessage, targetSource: TextSource): boolean
		local sender = message.TextSource
		if sender == nil then
			return false
		end
		return chatService:evaluateDelivery(
			sender.UserId,
			targetSource.UserId,
			roomId,
			message.MessageId,
			message.Text,
			message.Metadata,
			os.clock()
		)
	end

	roomChannels[roomId] = channel
	return channel
end

local function syncPlayerTextChannel(userId: number, oldRoomId: string?, newRoomId: string?)
	if oldRoomId ~= nil and roomChannels[oldRoomId] ~= nil then
		local oldChannel = roomChannels[oldRoomId]
		for _, child in oldChannel:GetChildren() do
			if child:IsA("TextSource") and child.UserId == userId then
				child:Destroy()
			end
		end
	end
	if newRoomId ~= nil then
		local channel = getOrCreateRoomChannel(newRoomId)
		pcall(function()
			channel:AddUserAsync(userId)
		end)
	end
end

local function filterPersistentText(rawText: string, fromUserId: number): string
	if rawText == "" then
		return ""
	end
	local ok, filtered = pcall(function()
		local result = TextService:FilterStringAsync(rawText, fromUserId, Enum.TextFilterContext.PublicChat)
		return result:GetNonChatStringForBroadcastAsync()
	end)
	if ok and type(filtered) == "string" then
		return filtered
	end
	return "###"
end

local function filterPrivateMessage(rawText: string, fromUserId: number, _toUserId: number): string
	if rawText == "" then
		return ""
	end
	local ok, filtered = pcall(function()
		local result = TextService:FilterStringAsync(rawText, fromUserId, Enum.TextFilterContext.PrivateChat)
		return result:GetNonChatStringForBroadcastAsync()
	end)
	if ok and type(filtered) == "string" then
		return filtered
	end
	return "###"
end

local serverJobId = if game.JobId ~= nil and game.JobId ~= "" then game.JobId else "studio_local"
local roomDirectory = RoomDirectory.new(serverJobId, nil, nil)
local messagingBus = MessagingBus.new(serverJobId, 8, nil)

local transport = {
	sendToUser = function(userId: number, eventName: string, payload: any)
		local player = playersById[userId]
		local ev = remoteEvents[eventName]
		if player ~= nil and ev ~= nil then
			ev:FireClient(player, payload)
		end
	end,
	broadcastToUsers = function(userIds: { number }, eventName: string, payload: any)
		local ev = remoteEvents[eventName]
		if ev == nil then
			return
		end
		for _, userId in userIds do
			local player = playersById[userId]
			if player ~= nil then
				ev:FireClient(player, payload)
			end
		end
	end,
}

manager = RoomManager.new({
	Constants = Constants,
	RoomModels = RoomModels,
	RoomStyles = RoomStyles,
	IsoCoord = IsoCoord,
	HeightmapParser = HeightmapParser,
	OccupancyGrid = OccupancyGrid,
	Pathfinder = Pathfinder,
	FigureCodec = FigureCodec,
	AvatarAnimator = AvatarAnimator,
	BadgeCatalog = BadgeCatalog,
	FurniCatalog = FurniCatalog,
	FurniPlacement = FurniPlacement,
	PacketSchemas = PacketSchemas,
}, transport, {
	onPlayerRoomChanged = syncPlayerTextChannel,
	filterPersistentText = filterPersistentText,
	filterPrivateMessage = filterPrivateMessage,
	roomConfigBackend = roomConfigBackend,
	profileBackend = profileBackend,
	jobId = serverJobId,
})

local _teleportManager = TeleportManager.new(serverJobId, {
	saveAndReleasePlayer = function(userId: number, nowSec: number): boolean
		manager:saveAllProfiles(nowSec)
		return manager:getProfileStore():releaseLock(userId)
	end,
})

-- Publish initial public spaces into RoomDirectory
for _, summary in manager:getRoomSummaries() do
	roomDirectory:claimRoomHost(summary.roomId, os.clock())
	roomDirectory:publishRoom({
		roomId = summary.roomId,
		name = summary.name,
		ownerUserId = summary.ownerUserId,
		ownerName = summary.ownerName,
		roomType = summary.roomType,
		modelId = summary.modelId,
		accessMode = summary.accessMode or "open",
		occupantCount = summary.occupantCount,
		maxUsers = summary.maxUsers,
		hostJobId = serverJobId,
		accessCode = nil,
		updatedAt = os.clock(),
	}, os.clock())
end

chatService = ChatService.new({ ChatLogic = ChatLogic }, {
	getPlayerRoomId = function(userId: number): string?
		return manager:getPlayerRoomId(userId)
	end,
	triggerAvatarSpeak = function(
		userId: number,
		gesture: string,
		triggerWave: boolean,
		speakDurationMs: number?,
		chatMode: string?
	)
		manager:triggerAvatarSpeak(userId, gesture, triggerWave, speakDurationMs, chatMode)
	end,
	triggerAvatarAction = function(userId: number, actionType: string, param: number?)
		manager:handleAvatarActionRequest(userId, actionType, param, os.clock())
	end,
	onRoomChatSpoken = function(userId: number, roomId: string, rawText: string)
		manager:handlePublicBotChat(userId, roomId, rawText)
	end,
	onFloodBlocked = function(userId: number, remainingSec: number)
		local p = playersById[userId]
		if p ~= nil then
			remoteEvents[PacketSchemas.RemoteNames.SystemError]:FireClient(p, {
				code = "FLOOD_BLOCKED",
				message = ChatLogic.FLOOD_WARNING_TEXT,
				remainingSec = remainingSec,
			})
		end
	end,
})

-- Client -> Server remote listeners (all validated & rate-limited inside RoomManager)
local names = PacketSchemas.RemoteNames

remoteEvents[names.RequestWalk].OnServerEvent:Connect(function(player: Player, x: any, y: any)
	manager:handleWalkRequest(player.UserId, x, y, os.clock())
end)

remoteEvents[names.RequestSwitchRoom].OnServerEvent:Connect(function(player: Player, roomId: any, passwordAttempt: any)
	manager:handleSwitchRoomRequest(player.UserId, roomId, os.clock(), passwordAttempt)
end)

remoteEvents[names.RequestRoomSnapshot].OnServerEvent:Connect(function(player: Player)
	manager:handleSnapshotRequest(player.UserId, os.clock())
end)

remoteEvents[names.RequestLeaveRoom].OnServerEvent:Connect(function(player: Player)
	manager:handleLeaveRoomRequest(player.UserId, os.clock())
end)

remoteEvents[names.RequestFavourite].OnServerEvent:Connect(function(player: Player, roomId: any, selected: any)
	manager:handleFavourite(player.UserId, roomId, selected, os.clock())
end)

remoteEvents[names.RequestNavigatorList].OnServerEvent:Connect(function(player: Player)
	manager:handleNavigatorListRequest(player.UserId, os.clock())
end)

remoteEvents[names.RequestCreateRoom].OnServerEvent:Connect(
	function(player: Player, name: any, description: any, modelId: any, maxUsers: any, options: any?)
		local ok = manager:handleCreateRoomRequest(player.UserId, name, description, modelId, maxUsers, os.clock(), options)
		if not ok and type(options) == "table" and type(options.requestId) == "number" then
			remoteEvents[names.NavigatorList]:FireClient(player, {requestId = options.requestId, creationFailed = true})
		end
	end
)

remoteEvents[names.RequestUpdateLook].OnServerEvent:Connect(function(player: Player, figure: any, gender: any)
	manager:handleUpdateLookRequest(player.UserId, figure, gender, os.clock())
end)

remoteEvents[names.RequestUpdateMotto].OnServerEvent:Connect(function(player: Player, rawMotto: any)
	manager:handleUpdateMottoRequest(player.UserId, rawMotto, os.clock())
end)

remoteEvents[names.RequestSetBadge].OnServerEvent:Connect(function(player: Player, badgeCode: any, visible: any)
	manager:handleSetBadgeRequest(player.UserId, badgeCode, visible, os.clock())
end)

remoteEvents[names.RequestAvatarAction].OnServerEvent:Connect(function(player: Player, actionType: any, param: any)
	manager:handleAvatarActionRequest(player.UserId, actionType, param, os.clock())
end)

remoteEvents[names.RequestLookAt].OnServerEvent:Connect(function(player: Player, x: any, y: any)
	manager:handleLookAtRequest(player.UserId, x, y, os.clock())
end)

-- Milestone 3: Furniture & Room Building remotes
remoteEvents[names.RequestInventory].OnServerEvent:Connect(function(player: Player, page: any)
	manager:handleInventoryRequest(player.UserId, os.clock(), page)
end)

remoteEvents[names.RequestCatalogAcquire].OnServerEvent:Connect(function(player: Player, defId: any, dedication: any)
	manager:handleCatalogAcquireRequest(player.UserId, defId, os.clock(), dedication)
end)

remoteEvents[names.RequestPlaceFurni].OnServerEvent:Connect(
	function(player: Player, itemId: any, x: any, y: any, dir: any)
		manager:handlePlaceFurniRequest(player.UserId, itemId, x, y, dir, os.clock())
	end
)

remoteEvents[names.RequestMoveFurni].OnServerEvent:Connect(
	function(player: Player, itemId: any, x: any, y: any, dir: any)
		manager:handleMoveFurniRequest(player.UserId, itemId, x, y, dir, os.clock())
	end
)

remoteEvents[names.RequestPickupFurni].OnServerEvent:Connect(function(player: Player, itemId: any)
	manager:handlePickupFurniRequest(player.UserId, itemId, os.clock())
end)

remoteEvents[names.RequestToggleFurni].OnServerEvent:Connect(function(player: Player, itemId: any)
	manager:handleToggleFurniRequest(player.UserId, itemId, os.clock())
end)

remoteEvents[names.RequestSetRoomStyle].OnServerEvent:Connect(function(player: Player, _wallId: any, _floorId: any, handItemId: any)
	-- Enforce Spaces item ownership over the network (prevents free wallpaper/flooring exploit!)
	if type(handItemId) ~= "string" or handItemId == "" then
		return
	end
	manager:handleSetRoomStyleRequest(player.UserId, nil, nil, os.clock(), handItemId)
end)

-- Milestone 4: Economy, Safe Trading, Console/Friends & Room Permissions remotes
remoteEvents[names.RequestClaimDailyCredits].OnServerEvent:Connect(function(player: Player)
	-- Use synchronized Unix epoch time so 24h daily bonus cooldown persists across server restarts!
	manager:handleClaimDailyCredits(player.UserId, os.time())
end)

remoteEvents[names.RequestRedeemVoucher].OnServerEvent:Connect(function(player: Player, rawCode: any)
	manager:handleRedeemVoucher(player.UserId, rawCode, os.clock())
end)

remoteEvents[names.RequestTradeStart].OnServerEvent:Connect(function(player: Player, targetUserId: any)
	manager:handleTradeStart(player.UserId, targetUserId, os.clock())
end)

remoteEvents[names.RequestTradeAddItem].OnServerEvent:Connect(function(player: Player, itemId: any)
	manager:handleTradeAddItem(player.UserId, itemId, os.clock())
end)

remoteEvents[names.RequestTradeRemoveItem].OnServerEvent:Connect(function(player: Player, itemId: any)
	manager:handleTradeRemoveItem(player.UserId, itemId, os.clock())
end)

remoteEvents[names.RequestTradeAccept].OnServerEvent:Connect(function(player: Player)
	manager:handleTradeAccept(player.UserId, os.clock())
end)

remoteEvents[names.RequestTradeConfirm].OnServerEvent:Connect(function(player: Player)
	manager:handleTradeConfirm(player.UserId, os.clock())
end)

remoteEvents[names.RequestTradeCancel].OnServerEvent:Connect(function(player: Player)
	manager:handleTradeCancel(player.UserId)
end)

remoteEvents[names.RequestFriendAdd].OnServerEvent:Connect(function(player: Player, targetUserId: any)
	manager:handleFriendAdd(player.UserId, targetUserId, os.clock())
end)

remoteEvents[names.RequestFriendRespond].OnServerEvent:Connect(function(player: Player, requesterUserId: any, accept: any)
	manager:handleFriendRespond(player.UserId, requesterUserId, accept, os.clock())
end)

remoteEvents[names.RequestFriendRemove].OnServerEvent:Connect(function(player: Player, friendUserId: any)
	manager:handleFriendRemove(player.UserId, friendUserId, os.clock())
end)

remoteEvents[names.RequestFriendFollow].OnServerEvent:Connect(function(player: Player, friendUserId: any)
	manager:handleFriendFollow(player.UserId, friendUserId, os.clock())
end)

remoteEvents[names.RequestConsolePM].OnServerEvent:Connect(function(player: Player, targetUserId: any, rawText: any)
	manager:handleConsolePM(player.UserId, targetUserId, rawText, os.clock())
end)

remoteEvents[names.RequestConsoleSearch].OnServerEvent:Connect(function(player: Player, rawQuery: any)
	manager:handleConsoleSearch(player.UserId, rawQuery, os.clock())
end)

remoteEvents[names.RequestRoomAccessUpdate].OnServerEvent:Connect(
	function(player: Player, accessMode: any, rawPassword: any, edit: any?)
		manager:handleRoomAccessUpdate(player.UserId, accessMode, rawPassword, os.clock(), edit)
	end
)

remoteEvents[names.RequestRoomRightsUpdate].OnServerEvent:Connect(
	function(player: Player, targetUserId: any, grant: any)
		manager:handleRoomRightsUpdate(player.UserId, targetUserId, grant, os.clock())
	end
)

remoteEvents[names.RequestRoomKick].OnServerEvent:Connect(function(player: Player, targetUserId: any, ban: any)
	manager:handleRoomKick(player.UserId, targetUserId, ban, os.clock())
end)

remoteEvents[names.RequestDoorbellResponse].OnServerEvent:Connect(
	function(player: Player, visitorUserId: any, approve: any)
		manager:handleDoorbellResponse(player.UserId, visitorUserId, approve, os.clock())
	end
)

local function registerPlayer(player: Player)
	playersById[player.UserId] = player
	-- Boot straight into the classic Habbo Hotel View (player chooses a room from the open Navigator!)
	manager:onPlayerAdded(player.UserId, player.Name, true)
end

Players.PlayerAdded:Connect(registerPlayer)

Players.PlayerRemoving:Connect(function(player: Player)
	manager:onPlayerRemoving(player.UserId)
	chatService:clearUser(player.UserId)
	playersById[player.UserId] = nil
end)

for _, player in Players:GetPlayers() do
	registerPlayer(player)
end

game:BindToClose(function()
	manager:shutdownAll(os.time())
	messagingBus:destroy()
end)

RunService.Heartbeat:Connect(function()
	manager:tick(os.clock())
end)
