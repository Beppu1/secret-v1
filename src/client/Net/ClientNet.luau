--!strict
--[[
	ClientNet.luau
	Client network transport wrapper for all Milestone 1, 2 & 3 RemoteEvents
	AND Roblox TextChatService per-room TextChannel messaging.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TextChatService = game:GetService("TextChatService")
local Shared = ReplicatedStorage:WaitForChild("Shared")

local Constants = require(Shared.Config.Constants)
local PacketSchemas = require(Shared.Net.PacketSchemas)
local ChatLogic = require(Shared.Social.ChatLogic)

export type ClientNetHandlers = {
	onRoomSnapshot: ((packet: any) -> ())?,
	onLeftRoom: ((packet: any) -> ())?,
	onNavigatorList: ((packet: any) -> ())?,
	onAvatarJoined: ((packet: any) -> ())?,
	onAvatarLeft: ((packet: any) -> ())?,
	onAvatarStep: ((packet: any) -> ())?,
	onAvatarStop: ((packet: any) -> ())?,
	onAvatarUpdated: ((packet: any) -> ())?,
	onInventorySnapshot: ((packet: any) -> ())?,
	onFurniPlaced: ((packet: any) -> ())?,
	onFurniUpdated: ((packet: any) -> ())?,
	onFurniRemoved: ((packet: any) -> ())?,
	onRoomStyleUpdated: ((packet: any) -> ())?,
	onPurseUpdated: ((packet: any) -> ())?,
	onTradeStateUpdated: ((packet: any) -> ())?,
	onConsoleSnapshot: ((packet: any) -> ())?,
	onConsolePMReceived: ((packet: any) -> ())?,
	onConsoleSearchResult: ((packet: any) -> ())?,
	onDoorbellRinging: ((packet: any) -> ())?,
	onRoomPermissionsUpdated: ((packet: any) -> ())?,
	onSystemError: ((packet: any) -> ())?,
	onChatMessage: ((senderUserId: number, senderName: string, text: string, mode: "CHAT" | "SHOUT" | "WHISPER") -> ())?,
}

export type ClientNetInstance = {
	sendWalk: (self: ClientNetInstance, x: number, y: number) -> (),
	sendSwitchRoom: (self: ClientNetInstance, roomId: string, passwordAttempt: string?) -> (),
	sendLeaveRoom: (self: ClientNetInstance) -> (),
	requestRoomSnapshot: (self: ClientNetInstance) -> (),
	sendFavourite: (self: ClientNetInstance, roomId: string, selected: boolean) -> (),
	requestNavigatorList: (self: ClientNetInstance) -> (),
	sendCreateRoom: (self: ClientNetInstance, name: string, description: string, modelId: string, maxUsers: number, options: any?) -> (),
	sendUpdateLook: (self: ClientNetInstance, figure: string, gender: "M" | "F") -> (),
	sendUpdateMotto: (self: ClientNetInstance, motto: string) -> (),
	sendSetBadge: (self: ClientNetInstance, badgeCode: string, visible: boolean) -> (),
	sendAvatarAction: (self: ClientNetInstance, actionType: string, param: number?) -> (),
	sendLookAt: (self: ClientNetInstance, x: number, y: number) -> (),
	requestInventory: (self: ClientNetInstance, page: number?) -> (),
	sendCatalogAcquire: (self: ClientNetInstance, defId: string, dedication: string?) -> (),
	sendPlaceFurni: (self: ClientNetInstance, itemId: string, x: number, y: number, dir: number) -> (),
	sendMoveFurni: (self: ClientNetInstance, itemId: string, x: number, y: number, dir: number) -> (),
	sendPickupFurni: (self: ClientNetInstance, itemId: string) -> (),
	sendToggleFurni: (self: ClientNetInstance, itemId: string) -> (),
	sendSetRoomStyle: (self: ClientNetInstance, wallId: string?, floorId: string?, handItemId: string?) -> (),
	-- Milestone 4 senders
	sendClaimDailyCredits: (self: ClientNetInstance) -> (),
	sendRedeemVoucher: (self: ClientNetInstance, code: string) -> (),
	sendTradeStart: (self: ClientNetInstance, targetUserId: number) -> (),
	sendTradeAddItem: (self: ClientNetInstance, itemId: string) -> (),
	sendTradeRemoveItem: (self: ClientNetInstance, itemId: string) -> (),
	sendTradeAccept: (self: ClientNetInstance) -> (),
	sendTradeConfirm: (self: ClientNetInstance) -> (),
	sendTradeCancel: (self: ClientNetInstance) -> (),
	sendFriendAdd: (self: ClientNetInstance, targetUserId: number) -> (),
	sendFriendRespond: (self: ClientNetInstance, requesterUserId: number, accept: boolean) -> (),
	sendFriendRemove: (self: ClientNetInstance, friendUserId: number) -> (),
	sendFriendFollow: (self: ClientNetInstance, friendUserId: number) -> (),
	sendConsolePM: (self: ClientNetInstance, targetUserId: number, text: string) -> (),
	sendConsoleSearch: (self: ClientNetInstance, query: string) -> (),
	sendRoomAccessUpdate: (self: ClientNetInstance, accessMode: string, password: string?, edit: any?) -> (),
	sendRoomRightsUpdate: (self: ClientNetInstance, targetUserId: number, grant: boolean) -> (),
	sendRoomKick: (self: ClientNetInstance, targetUserId: number, ban: boolean) -> (),
	sendDoorbellResponse: (self: ClientNetInstance, visitorUserId: number, approve: boolean) -> (),
	sendRoomChat: (
		self: ClientNetInstance,
		roomId: string,
		text: string,
		mode: "CHAT" | "SHOUT" | "WHISPER",
		whisperTargetUserId: number?
	) -> boolean,
	destroy: (self: ClientNetInstance) -> (),
}

type ClientNetState = {
	_remotes: { [string]: RemoteEvent },
	_connections: { RBXScriptConnection },
}

local ClientNet = {}
ClientNet.__index = ClientNet

function ClientNet.new(handlers: ClientNetHandlers): ClientNetInstance
	local folder = ReplicatedStorage:WaitForChild(Constants.REMOTE_FOLDER_NAME)
	local remotes: { [string]: RemoteEvent } = {}
	for _, remoteName in PacketSchemas.RemoteNames do
		remotes[remoteName] = folder:WaitForChild(remoteName) :: RemoteEvent
	end

	local connections: { RBXScriptConnection } = {}
	local names = PacketSchemas.RemoteNames

	local function bind(remoteName: string, cb: ((packet: any) -> ())?)
		if cb ~= nil then
			table.insert(connections, remotes[remoteName].OnClientEvent:Connect(cb))
		end
	end

	bind(names.RoomSnapshot, handlers.onRoomSnapshot)
	bind(names.LeftRoom, handlers.onLeftRoom)
	bind(names.NavigatorList, handlers.onNavigatorList)
	bind(names.AvatarJoined, handlers.onAvatarJoined)
	bind(names.AvatarLeft, handlers.onAvatarLeft)
	bind(names.AvatarStep, handlers.onAvatarStep)
	bind(names.AvatarStop, handlers.onAvatarStop)
	bind(names.AvatarUpdated, handlers.onAvatarUpdated)
	bind(names.InventorySnapshot, handlers.onInventorySnapshot)
	bind(names.FurniPlaced, handlers.onFurniPlaced)
	bind(names.FurniUpdated, handlers.onFurniUpdated)
	bind(names.FurniRemoved, handlers.onFurniRemoved)
	bind(names.RoomStyleUpdated, handlers.onRoomStyleUpdated)
	bind(names.PurseUpdated, handlers.onPurseUpdated)
	bind(names.TradeStateUpdated, handlers.onTradeStateUpdated)
	bind(names.ConsoleSnapshot, handlers.onConsoleSnapshot)
	bind(names.ConsolePMReceived, handlers.onConsolePMReceived)
	bind(names.ConsoleSearchResult, handlers.onConsoleSearchResult)
	bind(names.DoorbellRinging, handlers.onDoorbellRinging)
	bind(names.RoomPermissionsUpdated, handlers.onRoomPermissionsUpdated)
	bind(names.SystemError, handlers.onSystemError)

	if handlers.onChatMessage ~= nil then
		local onChat = handlers.onChatMessage
		table.insert(
			connections,
			TextChatService.MessageReceived:Connect(function(message: TextChatMessage)
				if message.Status ~= Enum.TextChatMessageStatus.Success then
					return
				end
				local source = message.TextSource
				if source == nil then
					return
				end
				local meta = ChatLogic.decodeMetadata(message.Metadata)
				onChat(source.UserId, source.Name, message.Text, meta.mode)
			end)
		)
	end

	local self: ClientNetState = {
		_remotes = remotes,
		_connections = connections,
	}
	setmetatable(self :: any, ClientNet)
	return (self :: any) :: ClientNetInstance
end

function ClientNet.sendWalk(self: ClientNetState, x: number, y: number)
	self._remotes[PacketSchemas.RemoteNames.RequestWalk]:FireServer(x, y)
end

function ClientNet.sendSwitchRoom(self: ClientNetState, roomId: string, passwordAttempt: string?)
	self._remotes[PacketSchemas.RemoteNames.RequestSwitchRoom]:FireServer(roomId, passwordAttempt)
end

function ClientNet.sendLeaveRoom(self: ClientNetState)
	self._remotes[PacketSchemas.RemoteNames.RequestLeaveRoom]:FireServer()
end

function ClientNet.requestRoomSnapshot(self: ClientNetState)
	self._remotes[PacketSchemas.RemoteNames.RequestRoomSnapshot]:FireServer()
end

function ClientNet.sendFavourite(self: ClientNetState, roomId: string, selected: boolean)
	self._remotes[PacketSchemas.RemoteNames.RequestFavourite]:FireServer(roomId, selected)
end

function ClientNet.requestNavigatorList(self: ClientNetState)
	self._remotes[PacketSchemas.RemoteNames.RequestNavigatorList]:FireServer()
end

function ClientNet.sendCreateRoom(
	self: ClientNetState,
	name: string,
	description: string,
	modelId: string,
	maxUsers: number,
	options: any?
)
	self._remotes[PacketSchemas.RemoteNames.RequestCreateRoom]:FireServer(name, description, modelId, maxUsers, options)
end

function ClientNet.sendUpdateLook(self: ClientNetState, figure: string, gender: "M" | "F")
	self._remotes[PacketSchemas.RemoteNames.RequestUpdateLook]:FireServer(figure, gender)
end

function ClientNet.sendUpdateMotto(self: ClientNetState, motto: string)
	self._remotes[PacketSchemas.RemoteNames.RequestUpdateMotto]:FireServer(motto)
end

function ClientNet.sendSetBadge(self: ClientNetState, badgeCode: string, visible: boolean)
	self._remotes[PacketSchemas.RemoteNames.RequestSetBadge]:FireServer(badgeCode, visible)
end

function ClientNet.sendAvatarAction(self: ClientNetState, actionType: string, param: number?)
	self._remotes[PacketSchemas.RemoteNames.RequestAvatarAction]:FireServer(actionType, param)
end

function ClientNet.sendLookAt(self: ClientNetState, x: number, y: number)
	self._remotes[PacketSchemas.RemoteNames.RequestLookAt]:FireServer(x, y)
end

-- Milestone 3 senders
function ClientNet.requestInventory(self: ClientNetState, page: number?)
	self._remotes[PacketSchemas.RemoteNames.RequestInventory]:FireServer(page)
end

function ClientNet.sendCatalogAcquire(self: ClientNetState, defId: string, dedication: string?)
	self._remotes[PacketSchemas.RemoteNames.RequestCatalogAcquire]:FireServer(defId, dedication)
end

function ClientNet.sendPlaceFurni(self: ClientNetState, itemId: string, x: number, y: number, dir: number)
	self._remotes[PacketSchemas.RemoteNames.RequestPlaceFurni]:FireServer(itemId, x, y, dir)
end

function ClientNet.sendMoveFurni(self: ClientNetState, itemId: string, x: number, y: number, dir: number)
	self._remotes[PacketSchemas.RemoteNames.RequestMoveFurni]:FireServer(itemId, x, y, dir)
end

function ClientNet.sendPickupFurni(self: ClientNetState, itemId: string)
	self._remotes[PacketSchemas.RemoteNames.RequestPickupFurni]:FireServer(itemId)
end

function ClientNet.sendToggleFurni(self: ClientNetState, itemId: string)
	self._remotes[PacketSchemas.RemoteNames.RequestToggleFurni]:FireServer(itemId)
end

function ClientNet.sendSetRoomStyle(self: ClientNetState, wallId: string?, floorId: string?, handItemId: string?)
	self._remotes[PacketSchemas.RemoteNames.RequestSetRoomStyle]:FireServer(wallId, floorId, handItemId)
end

-- Milestone 4 senders
function ClientNet.sendClaimDailyCredits(self: ClientNetState)
	self._remotes[PacketSchemas.RemoteNames.RequestClaimDailyCredits]:FireServer()
end

function ClientNet.sendRedeemVoucher(self: ClientNetState, code: string)
	self._remotes[PacketSchemas.RemoteNames.RequestRedeemVoucher]:FireServer(code)
end

function ClientNet.sendTradeStart(self: ClientNetState, targetUserId: number)
	self._remotes[PacketSchemas.RemoteNames.RequestTradeStart]:FireServer(targetUserId)
end

function ClientNet.sendTradeAddItem(self: ClientNetState, itemId: string)
	self._remotes[PacketSchemas.RemoteNames.RequestTradeAddItem]:FireServer(itemId)
end

function ClientNet.sendTradeRemoveItem(self: ClientNetState, itemId: string)
	self._remotes[PacketSchemas.RemoteNames.RequestTradeRemoveItem]:FireServer(itemId)
end

function ClientNet.sendTradeAccept(self: ClientNetState)
	self._remotes[PacketSchemas.RemoteNames.RequestTradeAccept]:FireServer()
end

function ClientNet.sendTradeConfirm(self: ClientNetState)
	self._remotes[PacketSchemas.RemoteNames.RequestTradeConfirm]:FireServer()
end

function ClientNet.sendTradeCancel(self: ClientNetState)
	self._remotes[PacketSchemas.RemoteNames.RequestTradeCancel]:FireServer()
end

function ClientNet.sendFriendAdd(self: ClientNetState, targetUserId: number)
	self._remotes[PacketSchemas.RemoteNames.RequestFriendAdd]:FireServer(targetUserId)
end

function ClientNet.sendFriendRespond(self: ClientNetState, requesterUserId: number, accept: boolean)
	self._remotes[PacketSchemas.RemoteNames.RequestFriendRespond]:FireServer(requesterUserId, accept)
end

function ClientNet.sendFriendRemove(self: ClientNetState, friendUserId: number)
	self._remotes[PacketSchemas.RemoteNames.RequestFriendRemove]:FireServer(friendUserId)
end

function ClientNet.sendFriendFollow(self: ClientNetState, friendUserId: number)
	self._remotes[PacketSchemas.RemoteNames.RequestFriendFollow]:FireServer(friendUserId)
end

function ClientNet.sendConsolePM(self: ClientNetState, targetUserId: number, text: string)
	self._remotes[PacketSchemas.RemoteNames.RequestConsolePM]:FireServer(targetUserId, text)
end

function ClientNet.sendConsoleSearch(self: ClientNetState, query: string)
	self._remotes[PacketSchemas.RemoteNames.RequestConsoleSearch]:FireServer(query)
end

function ClientNet.sendRoomAccessUpdate(self: ClientNetState, accessMode: string, password: string?, edit: any?)
	self._remotes[PacketSchemas.RemoteNames.RequestRoomAccessUpdate]:FireServer(accessMode, password, edit)
end

function ClientNet.sendRoomRightsUpdate(self: ClientNetState, targetUserId: number, grant: boolean)
	self._remotes[PacketSchemas.RemoteNames.RequestRoomRightsUpdate]:FireServer(targetUserId, grant)
end

function ClientNet.sendRoomKick(self: ClientNetState, targetUserId: number, ban: boolean)
	self._remotes[PacketSchemas.RemoteNames.RequestRoomKick]:FireServer(targetUserId, ban)
end

function ClientNet.sendDoorbellResponse(self: ClientNetState, visitorUserId: number, approve: boolean)
	self._remotes[PacketSchemas.RemoteNames.RequestDoorbellResponse]:FireServer(visitorUserId, approve)
end

function ClientNet.sendRoomChat(
	_self: ClientNetState,
	roomId: string,
	text: string,
	mode: "CHAT" | "SHOUT" | "WHISPER",
	whisperTargetUserId: number?
): boolean
	local folder = TextChatService:FindFirstChild("HabloxRoomChannels")
	if folder == nil then
		return false
	end
	local channel = folder:FindFirstChild("Room_" .. roomId)
	if channel == nil or not channel:IsA("TextChannel") then
		return false
	end
	local meta = ChatLogic.encodeMetadata(mode, whisperTargetUserId)
	task.spawn(function()
		pcall(function()
			channel:SendAsync(text, meta)
		end)
	end)
	return true
end

function ClientNet.destroy(self: ClientNetState)
	for _, conn in self._connections do
		conn:Disconnect()
	end
	table.clear(self._connections)
end

return ClientNet
