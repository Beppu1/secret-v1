--!strict
--[[
	Main.client.luau
	Roblox Client bootstrap for Hablox v1 (Milestones 1, 2 & 3).
	Creates the full-screen classic 2005-2006 2D Habbo Hotel interface:
	- Suppresses default Roblox 3D HUD & default TextChatService window/input bar
	- Manages Hotel View <-> Room transitions
	- Orchestrates RoomRenderer (unified furni+avatar depth sort + ghost preview),
	  CameraController, RoomInputController, WindowManager, NavigatorWindow,
	  WardrobeWindow, BadgeWindow, HandWindow, CatalogWindow (with Spaces),
	  InfoStand, FurniStand, RoomInfoWindow, V7 ChatBubbles, Toolbar, and V7 IgnoreList.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local TextChatService = game:GetService("TextChatService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ChatLogic = require(Shared.Social.ChatLogic)
local RoomStyles = require(Shared.Config.RoomStyles)

local CameraController = require(script.Parent.Render.CameraController)
local RealV7SpriteCache = require(script.Parent.Render.RealV7SpriteCache)
local VolterText = require(script.Parent.Render.VolterText)
local RoomRenderer = require(script.Parent.Render.RoomRenderer)
local RoomInputController = require(script.Parent.Input.RoomInputController)
local ClientNet = require(script.Parent.Net.ClientNet)

local ClassicTheme = require(script.Parent.UI.ClassicTheme)
local WindowManager = require(script.Parent.UI.WindowManager)
local LoadingScreen = require(script.Parent.UI.LoadingScreen)
local HotelView = require(script.Parent.UI.HotelView)
local NavigatorWindow = require(script.Parent.UI.NavigatorWindow)
local RoomOMaticWindow = require(script.Parent.UI.RoomOMaticWindow)
local WardrobeWindow = require(script.Parent.UI.WardrobeWindow)
local BadgeWindow = require(script.Parent.UI.BadgeWindow)
local HandWindow = require(script.Parent.UI.HandWindow)
local CatalogWindow = require(script.Parent.UI.CatalogWindow)
local PurseWindow = require(script.Parent.UI.PurseWindow)
local ConsoleWindow = require(script.Parent.UI.ConsoleWindow)
local TradeWindow = require(script.Parent.UI.TradeWindow)
local RoomSettingsWindow = require(script.Parent.UI.RoomSettingsWindow)
local InfoStand = require(script.Parent.UI.InfoStand)
local FurniStand = require(script.Parent.UI.FurniStand)
local RoomInfoWindow = require(script.Parent.UI.RoomInfoWindow)
local RoomTransition = require(script.Parent.UI.RoomTransition)
local ChatBubbles = require(script.Parent.UI.ChatBubbles)
local Toolbar = require(script.Parent.UI.Toolbar)
local SoundController = require(script.Parent.Audio.SoundController)

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")

pcall(function()
	StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.All, false)
end)
-- Disable ESC menu Reset Character callback (requires retry until Roblox CoreScripts register)
task.spawn(function()
	for _ = 1, 10 do
		local ok = pcall(function()
			StarterGui:SetCore("ResetButtonCallback", false)
		end)
		if ok then
			break
		end
		task.wait(0.25)
	end
end)
-- Lock Workspace 3D camera to Scriptable so default Roblox orbit/right-click camera never steals input
pcall(function()
	local cam = workspace.CurrentCamera
	if cam ~= nil then
		cam.CameraType = Enum.CameraType.Scriptable
	end
end)
pcall(function()
	local chatWin = TextChatService:FindFirstChildOfClass("ChatWindowConfiguration")
	if chatWin ~= nil then
		chatWin.Enabled = false
	end
	local chatBar = TextChatService:FindFirstChildOfClass("ChatInputBarConfiguration")
	if chatBar ~= nil then
		chatBar.Enabled = false
	end
	local bubbleCfg = TextChatService:FindFirstChildOfClass("BubbleChatConfiguration")
	if bubbleCfg ~= nil then
		bubbleCfg.Enabled = false
	end
end)

local screenGui = Instance.new("ScreenGui")
screenGui.Name = "HabloxClassic2D"
screenGui.IgnoreGuiInset = true
screenGui.ResetOnSpawn = false
screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Global
pcall(function()
	screenGui.ClipToDeviceSafeArea = false
	screenGui.SafeAreaCompatibility = Enum.SafeAreaCompatibility.None
end)
screenGui.Parent = playerGui

local viewport = Instance.new("Frame")
viewport.Name = "Viewport"
viewport.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
viewport.BorderSizePixel = 0
viewport.Size = UDim2.fromScale(1, 1)
viewport.Parent = screenGui

local currentRoomId: string? = nil
local currentRoomMeta: any = nil
local cachedRooms: { any } = {}
local ignoreList = ChatLogic.newIgnoreList()

-- Pre-hydrate all 6 1:1 authentic 2005-2006 Habbo Shockwave atlases (hotel_view, room_arch, ui_chrome, furni, avatars, volter_font)
local preloadOk, loadedAtlases = pcall(function()
	return RealV7SpriteCache.preloadAll()
end)
if not preloadOk then
	warn("[Hablox] Atlas preload warning: " .. tostring(loadedAtlases))
end

-- Enable game-wide 1:1 Volter (Goldfish) pixel bitmap typography across every UI window, button, label & chat balloon!
VolterText.enableGlobalHook(viewport)

local camera = CameraController.new()
local renderer = RoomRenderer.new(viewport, camera)
renderer:setVisible(false)
local windowManager = WindowManager.new(viewport, 600000)
local chatBubbles = ChatBubbles.new(viewport)
local net: ClientNet.ClientNetInstance
local roomTransition = RoomTransition.new(viewport, function()
	if net ~= nil then
		net:sendLeaveRoom()
	end
end)
local sfx = SoundController.new()
local lastCreditsCount: number? = nil

local hotelView: HotelView.HotelViewInstance
local navigator: NavigatorWindow.NavigatorInstance
local wardrobe: WardrobeWindow.WardrobeInstance
local badgeWindow: BadgeWindow.BadgeWindowInstance
local handWindow: HandWindow.HandWindowInstance
local catalogWindow: CatalogWindow.CatalogWindowInstance
local purseWindow: PurseWindow.PurseWindowInstance
local consoleWindow: ConsoleWindow.ConsoleWindowInstance
local tradeWindow: TradeWindow.TradeWindowInstance
local roomSettingsWindow: RoomSettingsWindow.RoomSettingsWindowInstance
local infoStand: InfoStand.InfoStandInstance
local furniStand: FurniStand.FurniStandInstance
local roomInfo: RoomInfoWindow.RoomInfoInstance
local toolbar: Toolbar.ToolbarInstance
local inputController: RoomInputController.InputControllerInstance
local helpWindow: WindowManager.WindowHandle

local cachedSelfProfile: any? = nil

local function getLocalAvatarData(): any?
	return renderer:getAvatarInspectData(localPlayer.UserId) or cachedSelfProfile
end

local function applySelfProfile(profile: any)
	if type(profile) ~= "table" then
		return
	end
	if type(profile.favourites) == "table" then navigator:setFavourites(profile.favourites) end
	if cachedSelfProfile == nil then
		cachedSelfProfile = {
			userId = localPlayer.UserId,
			name = localPlayer.Name,
			figure = "1004518001270642906121065",
			gender = "M",
			motto = "",
			badgeCode = "NEW",
			badgeVisible = true,
			ownedBadges = { "NEW", "HC1", "HC2", "GLD" },
		}
	end
	local dst = cachedSelfProfile :: any
	if type(profile.name) == "string" and profile.name ~= "" then
		dst.name = profile.name
	end
	if type(profile.figure) == "string" and profile.figure ~= "" then
		dst.figure = profile.figure
	end
	if profile.gender == "F" or profile.gender == "M" then
		dst.gender = profile.gender
	end
	if type(profile.motto) == "string" then
		dst.motto = profile.motto
	end
	if type(profile.badgeCode) == "string" then
		dst.badgeCode = profile.badgeCode
	end
	if type(profile.badgeVisible) == "boolean" then
		dst.badgeVisible = profile.badgeVisible
	end
	if type(profile.ownedBadges) == "table" then
		dst.ownedBadges = profile.ownedBadges
	end
	if consoleWindow ~= nil then
		consoleWindow:setSelfProfile(dst.name, dst.figure, dst.gender, dst.motto, localPlayer.UserId)
	end
	if hotelView ~= nil then
		hotelView:setPlayerInfo(dst.name, dst.motto, nil, nil, nil)
		hotelView:setAvatarLook(dst.figure, dst.gender)
	end
end

local function syncHotelConsoleCounts()
	if consoleWindow == nil or hotelView == nil then
		return
	end
	local reqs = consoleWindow:getIncomingRequestCount()
	local totalUnread = consoleWindow:getUnreadCount()
	local unreadMsgs = math.max(0, totalUnread - reqs)
	hotelView:setPlayerInfo(localPlayer.Name, nil, nil, unreadMsgs, reqs)
end

local function canModifyCurrentRoom(): boolean
	if currentRoomMeta == nil or currentRoomMeta.roomType == "public" then
		return false
	end
	if currentRoomMeta.allowOthersMove or currentRoomMeta.ownerUserId == 0 or currentRoomMeta.ownerUserId == localPlayer.UserId then
		return true
	end
	if type(currentRoomMeta.rightsUserIds) == "table" then
		for _, uid in currentRoomMeta.rightsUserIds do
			if uid == localPlayer.UserId then
				return true
			end
		end
	end
	return false
end

local function canPickUp(data: any): boolean
	return currentRoomMeta ~= nil and currentRoomMeta.roomType == "private"
		and (currentRoomMeta.ownerUserId == 0 or currentRoomMeta.ownerUserId == localPlayer.UserId
			or data.ownerUserId == localPlayer.UserId)
end

local function refreshRoomSettings()
	if currentRoomMeta == nil then
		return
	end
	local isOwner = (currentRoomMeta.roomType ~= "public")
		and ((currentRoomMeta.ownerUserId == localPlayer.UserId) or (currentRoomMeta.ownerUserId == 0))
	roomSettingsWindow:setRoomContext(
		currentRoomMeta.name or "Room",
		currentRoomMeta.roomType or "private",
		isOwner,
		currentRoomMeta.accessMode or "open",
		if type(currentRoomMeta.rightsUserIds) == "table" then currentRoomMeta.rightsUserIds else {},
		renderer:getAvatarList(),
		localPlayer.UserId,
		currentRoomMeta
	)
end

local function updateHotelStatsFromRooms(rooms: { any })
	local total = 0
	for _, r in rooms do
		total += (r.occupantCount or 0)
	end
	hotelView:setHotelStats(total, #rooms)
end

local function requestSwitchRoom(roomId: string, password: string?)
	roomTransition:showLoading(roomId)
	net:sendSwitchRoom(roomId, password)
end

local function positionNavigatorForHotelView()
	local navWin = viewport:FindFirstChild("Win_navigator", true)
	if navWin ~= nil and navWin:IsA("Frame") then
		local vw = if viewport.AbsoluteSize.X > 0 then viewport.AbsoluteSize.X else 720
		local targetX = math.max(12, math.floor(vw - navWin.Size.X.Offset - 12))
		navWin.Position = UDim2.fromOffset(targetX, 12)
	end
end

local function enterHotelView(rooms: { any }?, selfProfile: any?)
	currentRoomId = nil
	currentRoomMeta = nil
	renderer:clearRoom()
	renderer:setVisible(false)
	inputController:setEnabled(false)
	infoStand:hide()
	furniStand:hide()
	handWindow:hide()
	roomInfo.window:hide()
	roomSettingsWindow:close()
	tradeWindow:close()
	chatBubbles:clear()
	roomTransition:complete()
	hotelView:setVisible(true)
	toolbar:setInRoom(false, nil)
	if selfProfile ~= nil then
		applySelfProfile(selfProfile)
	end
	if rooms ~= nil then
		cachedRooms = rooms
		navigator:setRooms(rooms, nil)
		updateHotelStatsFromRooms(rooms)
	end
	-- Authentic 1:1 `image-11.png`: open Hotel Navigator cleanly on the right side of Hotel View!
	positionNavigatorForHotelView()
	navigator:show()
end

local function refreshCurrentRoomInfo()
	if currentRoomMeta == nil then
		return
	end
	local hideOwner = (currentRoomMeta.showOwner == false) and (currentRoomMeta.ownerUserId ~= localPlayer.UserId)
	local displayOwner = if hideOwner then "-" else (currentRoomMeta.ownerName or "Habbo")
	roomInfo:setRoom(
		currentRoomMeta.name or "Room",
		displayOwner,
		currentRoomMeta.description or "",
		currentRoomMeta.roomType or "private",
		renderer:getAvatarCount()
	)
end

-- Authentic 2005 Habbo Help & Call For Help window (external_texts.txt: win_help, win_callforhelp)
helpWindow = windowManager:createWindow("help", "Habbo Help", 296, 256, 84, 86)
do
	local hBody = helpWindow.body
	local hTitle = ClassicTheme.createLabel(
		hBody,
		"HelpTitle",
		"Habbo Help - Need help?",
		UDim2.new(1, -12, 0, 16),
		UDim2.fromOffset(6, 4),
		12,
		true,
		ClassicTheme.Colors.TextDark
	)
	hTitle:SetAttribute("ZOffset", 4)

	local hText = ClassicTheme.createLabel(
		hBody,
		"HelpBody",
		"Welcome to Habbo Hotel! Use the Hotel Navigator to visit Public Spaces or Guest Rooms.\n\n- Update My Habbo ID >>: Change your look & mission.\n- Console: Message friends & check who is online.\n- Purse: Check Credits & redeem vouchers.\n- Room commands: :sit, :stand, :wave, :dance [1-4], o/",
		UDim2.new(1, -12, 0, 102),
		UDim2.fromOffset(6, 22),
		10,
		false,
		ClassicTheme.Colors.TextDark
	)
	hText.TextWrapped = true
	hText.TextYAlignment = Enum.TextYAlignment.Top
	hText:SetAttribute("ZOffset", 4)

	local cfhBox = ClassicTheme.createContentBox(
		hBody,
		"CallForHelpBox",
		UDim2.new(1, -12, 0, 62),
		UDim2.fromOffset(6, 128),
		Color3.fromRGB(255, 250, 232),
		4
	)
	local cfhTitle = ClassicTheme.createLabel(
		cfhBox,
		"CfhTitle",
		"Alert a Moderator (Call For Help):",
		UDim2.new(1, -12, 0, 14),
		UDim2.fromOffset(6, 4),
		10,
		true,
		Color3.fromRGB(168, 32, 32)
	)
	cfhTitle:SetAttribute("ZOffset", 5)
	local cfhDesc = ClassicTheme.createLabel(
		cfhBox,
		"CfhDesc",
		"If you are experiencing a situation which is making you feel uncomfortable or unsafe, please use Roblox Report Abuse or click Shutup on the user's InfoStand.",
		UDim2.new(1, -12, 0, 40),
		UDim2.fromOffset(6, 19),
		9,
		false,
		ClassicTheme.Colors.TextDark
	)
	cfhDesc.TextWrapped = true
	cfhDesc.TextYAlignment = Enum.TextYAlignment.Top
	cfhDesc:SetAttribute("ZOffset", 5)

	local closeHelpBtn = ClassicTheme.createRealButton(
		hBody,
		"HelpCloseBtn",
		"Close",
		74,
		UDim2.new(1, -80, 1, -28),
		5
	)
	closeHelpBtn.MouseButton1Click:Connect(function()
		helpWindow:hide()
	end)
end

hotelView = HotelView.new(viewport, {
	onOpenNavigator = function()
		if not navigator:isOpen() then
			positionNavigatorForHotelView()
		end
		navigator:toggle()
	end,
	onOpenWardrobe = function()
		local me = getLocalAvatarData()
		if me ~= nil then
			wardrobe:toggleWithLook(me.figure, me.gender, me.name or localPlayer.Name, me.motto or "")
		else
			wardrobe:toggleWithLook("1000118001270032900221004", "M", localPlayer.Name, "")
		end
	end,
	onOpenConsole = function()
		consoleWindow:toggle()
		syncHotelConsoleCounts()
	end,
	onOpenPurse = function()
		purseWindow:toggle()
	end,
	onOpenBadges = function()
		local me = getLocalAvatarData()
		if me ~= nil then
			badgeWindow:toggleWithBadges(me.ownedBadges, me.badgeCode, me.badgeVisible)
		else
			badgeWindow:toggleWithBadges({ "NEW", "HC1", "HC2", "GLD" }, "NEW", true)
		end
	end,
	onOpenHelp = function()
		helpWindow:toggle()
	end,
})
hotelView:setPlayerInfo(localPlayer.Name, "", 200, 0, 0)
-- Authentic 2005 Shockwave boot bar transitions into Hotel View (approved Roblox auto-authentication)
local loadingScreen = LoadingScreen.new(viewport, localPlayer.Name, function()
	if currentRoomId == nil then
		hotelView:playEntryAnimation()
		positionNavigatorForHotelView()
		navigator:show()
	end
end)
hotelView:setVisible(true)

local pendingModifyRoomId: string? = nil

local roomOMatic = RoomOMaticWindow.new(viewport, {
	localUserName = localPlayer.Name,
	onCreateRoom = function(name: string, description: string, modelId: string, maxUsers: number, options: any)
		net:sendCreateRoom(name, description, modelId, maxUsers, options)
	end,
	onEnterRoom = function(roomId: string)
		requestSwitchRoom(roomId)
	end,
})

navigator = NavigatorWindow.new(windowManager, {
	onFavourite = function(id, selected) net:sendFavourite(id, selected) end,
	localUserId = localPlayer.UserId,
	localUserName = localPlayer.Name,
	onEnterRoom = function(roomId: string)
		requestSwitchRoom(roomId)
	end,
	onRefresh = function()
		net:requestNavigatorList()
	end,
	onCreateRoom = function(name: string, description: string, modelId: string, maxUsers: number)
		net:sendCreateRoom(name, description, modelId, maxUsers)
	end,
	onOpenRoomOMatic = function()
		roomOMatic:open()
	end,
	onHotelView = function()
		if currentRoomId ~= nil then
			net:sendLeaveRoom()
		else
			enterHotelView()
		end
	end,
	onModifyRoom = function(roomId: string)
		if currentRoomId == roomId and currentRoomMeta ~= nil then
			refreshRoomSettings()
			roomSettingsWindow:open()
		else
			pendingModifyRoomId = roomId
			requestSwitchRoom(roomId)
			toolbar:showNotice("Opening room settings...")
		end
	end,
})

wardrobe = WardrobeWindow.new(windowManager, {
	onSaveLook = function(figure: string, gender: "M" | "F")
		net:sendUpdateLook(figure, gender)
		toolbar:showNotice("Habbo Details updated!")
	end,
	onSaveMotto = function(motto: string)
		net:sendUpdateMotto(motto)
		hotelView:setPlayerInfo(localPlayer.Name, motto, nil, nil, nil)
	end,
})

badgeWindow = BadgeWindow.new(windowManager, {
	onApplyBadge = function(badgeCode: string, visible: boolean)
		net:sendSetBadge(badgeCode, visible)
		toolbar:showNotice(if visible then ("Equipped badge: " .. badgeCode) else "Badge hidden")
	end,
})

handWindow = HandWindow.new(viewport, {
	onRequestPage = function(page: number) net:requestInventory(page) end,
	onStartPlace = function(itemId: string, defId: string)
		if tradeWindow:isOpen() then
			tradeWindow:toggleHandItem(tostring(itemId))
			return
		end
		local styleKind, styleId = RoomStyles.parseHandStyleDefId(defId)
		if styleKind ~= nil and styleId ~= nil then
			if currentRoomMeta == nil or currentRoomMeta.roomType == "public" or (currentRoomMeta.ownerUserId ~= 0 and currentRoomMeta.ownerUserId ~= localPlayer.UserId) then
				toolbar:showNotice("Enter your own Guest Room first to apply wallpaper & flooring!")
				return
			end
			net:sendSetRoomStyle(nil, nil, itemId)
			local info = RoomStyles.getHandStyleDisplayInfo(defId)
			toolbar:showNotice("Applied " .. (if info ~= nil then info.name else defId) .. "!")
			return
		end
		if currentRoomId == nil then
			toolbar:showNotice("Enter a Guest Room first to place furniture!")
			return
		end
		if not canModifyCurrentRoom() then
			toolbar:showNotice("You can only place furniture in your own Guest Room (or Classic Starter rooms)!")
			return
		end
		renderer:setSelectedFurni(nil)
		renderer:setSelectedUser(nil)
		infoStand:hide()
		furniStand:hide()
		handWindow:hide()
		renderer:startPlacementGhost("place", itemId, defId, nil)
		toolbar:showNotice("Hover a tile to place · [R] Rotate · [Click] Confirm · [Esc/Right-Click] Cancel")
	end,
	onOpenCatalog = function()
		catalogWindow:show()
	end,
})

local pendingCatalogNotice: string? = nil

catalogWindow = CatalogWindow.new(windowManager, {
	onAcquireFurni = function(defId: string, dedication: string?)
		pendingCatalogNotice = "Added to your Hand! Open 'Hand' to place it in a Guest Room."
		net:sendCatalogAcquire(defId, dedication)
	end,
	onApplyWall = function(wallId: string)
		local wpDef = RoomStyles.WallStyles[wallId]
		pendingCatalogNotice = "Bought " .. (if wpDef ~= nil then wpDef.name else ("wallpaper #" .. wallId)) .. "! Open 'Hand' and click it in your Guest Room to apply."
		net:sendCatalogAcquire(RoomStyles.makeWallHandDefId(wallId))
	end,
	onApplyFloor = function(floorId: string)
		local flDef = RoomStyles.FloorStyles[floorId]
		pendingCatalogNotice = "Bought " .. (if flDef ~= nil then flDef.name else ("floor #" .. floorId)) .. "! Open 'Hand' and click it in your Guest Room to apply."
		net:sendCatalogAcquire(RoomStyles.makeFloorHandDefId(floorId))
	end,
})

roomInfo = RoomInfoWindow.new(windowManager, {
	onLeaveRoom = function()
		net:sendLeaveRoom()
	end,
})

purseWindow = PurseWindow.new(windowManager, {
	onRedeemVoucher = function(code: string)
		net:sendRedeemVoucher(code)
	end,
})

consoleWindow = ConsoleWindow.new(windowManager, {
	onRespondRequest = function(requesterUserId: number, accept: boolean)
		net:sendFriendRespond(requesterUserId, accept)
	end,
	onRemoveFriend = function(friendUserId: number)
		net:sendFriendRemove(friendUserId)
	end,
	onSendPM = function(targetUserId: number, text: string)
		net:sendConsolePM(targetUserId, text)
	end,
	onSearchUsers = function(query: string)
		net:sendConsoleSearch(query)
	end,
	onAddFriend = function(targetUserId: number, targetName: string)
		net:sendFriendAdd(targetUserId)
		toolbar:showNotice("Sent friend request to " .. targetName .. "!")
	end,
	onUpdateMotto = function(newMotto: string)
		net:sendUpdateMotto(newMotto)
		toolbar:showNotice("Motto updated!")
	end,
})
consoleWindow:setSelfProfile(localPlayer.Name, nil, nil, nil, localPlayer.UserId)

tradeWindow = TradeWindow.new(windowManager, {
	onAddItem = function(itemId: string)
		net:sendTradeAddItem(itemId)
	end,
	onRemoveItem = function(itemId: string)
		net:sendTradeRemoveItem(itemId)
	end,
	onToggleAccept = function()
		net:sendTradeAccept()
	end,
	onCancel = function()
		net:sendTradeCancel()
	end,
})

roomSettingsWindow = RoomSettingsWindow.new(windowManager, {
	onUpdateAccess = function(accessMode: string, password: string?, edit: any?)
		net:sendRoomAccessUpdate(accessMode, password, edit)
	end,
	onUpdateRights = function(targetUserId: number, grant: boolean)
		net:sendRoomRightsUpdate(targetUserId, grant)
	end,
	onKickUser = function(targetUserId: number, ban: boolean)
		net:sendRoomKick(targetUserId, ban)
	end,
	onDoorbellRespond = function(visitorUserId: number, approve: boolean)
		net:sendDoorbellResponse(visitorUserId, approve)
	end,
	onSubmitRoomPassword = function(roomId: string, password: string)
		requestSwitchRoom(roomId, password)
	end,
})

infoStand = InfoStand.new(viewport, {
	onClose = function()
		renderer:setSelectedUser(nil)
	end,
	onUpdateMotto = function(motto: string)
		net:sendUpdateMotto(motto)
		toolbar:showNotice("Motto updated!")
	end,
	onAction = function(actionType: string, param: number?)
		net:sendAvatarAction(actionType, param)
	end,
	onOpenWardrobe = function()
		local me = getLocalAvatarData()
		if me ~= nil then
			wardrobe:openWithLook(me.figure, me.gender)
		end
	end,
	onOpenBadges = function()
		local me = getLocalAvatarData()
		if me ~= nil then
			badgeWindow:openWithBadges(me.ownedBadges, me.badgeCode, me.badgeVisible)
		end
	end,
	onStartWhisper = function(userId: number, name: string)
		toolbar:setWhisperTarget(userId, name)
	end,
	onStartTrade = function(userId: number, name: string)
		net:sendTradeStart(userId)
		toolbar:showNotice("Opened Safe Trade with " .. name .. "!")
	end,
	onAddFriend = function(userId: number, name: string)
		net:sendFriendAdd(userId)
		toolbar:showNotice("Sent friend request to " .. name .. "!")
	end,
	onToggleIgnore = function(userId: number, name: string): boolean
		local ignored = ignoreList:toggleIgnored(userId)
		toolbar:showNotice(if ignored then ("Ignoring " .. name) else ("Unignored " .. name))
		return ignored
	end,
	isIgnored = function(userId: number): boolean
		return ignoreList:isIgnored(userId)
	end,
})

furniStand = FurniStand.new(viewport, {
	onClose = function()
		renderer:setSelectedFurni(nil)
	end,
	onMove = function(itemId: string, defId: string, dir: number)
		furniStand:hide()
		renderer:startPlacementGhost("move", itemId, defId, dir)
		toolbar:showNotice("Move mode · Hover destination · [R] Rotate · [Click] Confirm · [Esc] Cancel")
	end,
	onRotate = function(itemId: string, x: number, y: number, nextDir: number)
		net:sendMoveFurni(itemId, x, y, nextDir)
	end,
	onPickup = function(itemId: string)
		net:sendPickupFurni(itemId)
		furniStand:hide()
		renderer:setSelectedFurni(nil)
	end,
	onToggle = function(itemId: string)
		net:sendToggleFurni(itemId)
	end,
})

toolbar = Toolbar.new(viewport, {
	onHotelView = function()
		-- Already in the Hotel View: nothing to leave.
		if currentRoomId ~= nil then
			net:sendLeaveRoom()
		end
	end,
	onToggleNavigator = function()
		navigator:toggle()
	end,
	onToggleHand = function()
		handWindow:toggle()
	end,
	onToggleCatalog = function()
		catalogWindow:toggle()
	end,
	onTogglePurse = function()
		purseWindow:toggle()
	end,
	onToggleConsole = function()
		consoleWindow:toggle()
		toolbar:setConsoleUnread(consoleWindow:getUnreadCount())
	end,
	onToggleWardrobe = function()
		local me = getLocalAvatarData()
		if me ~= nil then
			wardrobe:toggleWithLook(me.figure, me.gender, me.name or localPlayer.Name, me.motto or "")
		else
			wardrobe:toggleWithLook("1000118001270032900221004", "M", localPlayer.Name, "")
		end
	end,
	onToggleBadges = function()
		local me = getLocalAvatarData()
		if me ~= nil then
			badgeWindow:toggleWithBadges(me.ownedBadges, me.badgeCode, me.badgeVisible)
		else
			badgeWindow:toggleWithBadges({ "NEW", "HC1", "HC2", "GLD" }, "NEW", true)
		end
	end,
	onToggleRoomInfo = function()
		if currentRoomId ~= nil then
			refreshCurrentRoomInfo()
			roomInfo:toggle()
		end
	end,
	onToggleRoomSettings = function()
		if currentRoomId ~= nil then
			refreshRoomSettings()
			roomSettingsWindow:toggle()
		end
	end,
	onToggleHelp = function()
		helpWindow:toggle()
	end,
	onToggleZoom = function()
		local nextZoom = renderer:toggleZoom()
		toolbar:setZoomLabel(nextZoom)
	end,
	onSendChat = function(text: string, mode: "CHAT" | "SHOUT" | "WHISPER", whisperTargetUserId: number?)
		if currentRoomId ~= nil then
			local cmd = ChatLogic.parseCommand(text)
			if cmd.isCommand and cmd.action == "chooser" then
				local avs = renderer:getAvatarList()
				local names: { string } = {}
				for _, av in avs do
					table.insert(names, tostring(av.name or "Habbo"))
				end
				toolbar:showNotice(string.format("Chooser (%d Habbos): %s", #names, table.concat(names, ", ")))
				return
			elseif cmd.isCommand and cmd.action == "furni" then
				local count = 0
				if currentRoomMeta ~= nil and type(currentRoomMeta.furni) == "table" then
					count = #currentRoomMeta.furni
				end
				toolbar:showNotice(string.format("Room Furni List: %d items in %s", count, tostring((currentRoomMeta and currentRoomMeta.name) or "Room")))
				return
			end
			net:sendRoomChat(currentRoomId, text, mode, whisperTargetUserId)
		end
	end,
	onQuickAction = function(actionType: string, param: number?)
		if currentRoomId ~= nil then
			net:sendAvatarAction(actionType, param)
		end
	end,
})
toolbar:setInRoom(false, nil)

inputController = RoomInputController.new(renderer, camera, {
	onAvatarClicked = function(userId: number)
		renderer:setSelectedFurni(nil)
		furniStand:hide()
		renderer:setSelectedUser(userId)
		local data = renderer:getAvatarInspectData(userId)
		if data ~= nil then
			infoStand:showAvatar(data, userId == localPlayer.UserId)
			if userId ~= localPlayer.UserId then
				net:sendLookAt(data.x, data.y)
			end
		end
	end,
	onFurniClicked = function(itemId: string, isDoubleClick: boolean)
		renderer:setSelectedUser(nil)
		infoStand:hide()
		renderer:setSelectedFurni(itemId)
		local data = renderer:getFurniInspectData(itemId)
		if data ~= nil then
			furniStand:showFurni(data, canModifyCurrentRoom(), canPickUp(data))
			if isDoubleClick and data.def ~= nil and data.def.interactionType ~= "none" then
				net:sendToggleFurni(itemId)
			end
		end
	end,
	onTileClicked = function(x: number, y: number)
		net:sendWalk(x, y)
	end,
	onDoorClicked = function(x: number, y: number)
		local me = getLocalAvatarData()
		if me ~= nil and me.x == x and me.y == y then
			net:sendLeaveRoom()
		else
			-- Classic 2005 Habbo (RoomEntity.java:217-229): walking onto the doorway automatically exits to Hotel View
			net:sendWalk(x, y)
		end
	end,
	onEmptyClicked = function()
		renderer:setSelectedUser(nil)
		renderer:setSelectedFurni(nil)
		infoStand:hide()
		furniStand:hide()
	end,
	onZoomToggled = function(nextZoom: number)
		toolbar:setZoomLabel(nextZoom)
	end,
	onGhostConfirm = function(mode: "place" | "move", itemId: string, x: number, y: number, dir: number, valid: boolean)
		if not valid then
			toolbar:showNotice("Cannot place furniture on that tile!")
			return
		end
		renderer:clearPlacementGhost()
		if mode == "place" then
			net:sendPlaceFurni(itemId, x, y, dir)
		else
			net:sendMoveFurni(itemId, x, y, dir)
		end
	end,
	onGhostCancel = function()
		renderer:clearPlacementGhost()
		toolbar:showNotice("Cancelled placement.")
	end,
	onGhostRotate = function()
		local nextDir = renderer:rotatePlacementGhost()
		if nextDir ~= nil then
			toolbar:showNotice("Rotated furniture (dir " .. tostring(nextDir) .. ")")
		end
	end,
	onEscapePressed = function()
		windowManager:closeTopWindow()
	end,
})

net = ClientNet.new({
	onRoomSnapshot = function(snapshot: any)
		loadingScreen:markServerReady()
		currentRoomId = snapshot.roomId
		currentRoomMeta = snapshot
		hotelView:setVisible(false)
		renderer:setVisible(true)
		inputController:setEnabled(true)
		chatBubbles:clear()
		infoStand:hide()
		furniStand:hide()
		roomTransition:showLoading(tostring(snapshot.name or "Room"))
		sfx:play("room_enter")

		renderer:loadRoom(snapshot)
		local selfData = getLocalAvatarData()
		if selfData ~= nil then
			applySelfProfile(selfData)
		end
		syncHotelConsoleCounts()
		toolbar:setInRoom(true, snapshot.name, if snapshot.showOwner == false then nil else snapshot.ownerName)
		navigator:hide()
		refreshCurrentRoomInfo()
		refreshRoomSettings()
		if pendingModifyRoomId ~= nil and pendingModifyRoomId == currentRoomId then
			pendingModifyRoomId = nil
			roomSettingsWindow:open()
		end
		roomTransition:complete()

		if type(snapshot.availableRooms) == "table" then
			cachedRooms = snapshot.availableRooms
			navigator:setRooms(snapshot.availableRooms, currentRoomId)
			updateHotelStatsFromRooms(snapshot.availableRooms)
		end
	end,
	onLeftRoom = function(packet: any)
		loadingScreen:markServerReady()
		local rooms = if type(packet) == "table" then packet.availableRooms else cachedRooms
		local selfProf = if type(packet) == "table" then packet.selfProfile else nil
		enterHotelView(rooms, selfProf)
	end,
	onNavigatorList = function(packet: any)
		if type(packet) == "table" and type(packet.favourites) == "table" then navigator:setFavourites(packet.favourites) end
		if type(packet) == "table" and packet.creationFailed then
			roomOMatic:setCreatedRoom(nil, nil, packet.requestId)
			return
		end
		if type(packet) == "table" and type(packet.rooms) == "table" then
			if packet.updatedRoomId and packet.updatedRoomId == currentRoomId then roomSettingsWindow:saved() end
			if packet.deletedRoomId then roomSettingsWindow:deleted(packet.deletedRoomId) end
			cachedRooms = packet.rooms
			navigator:setRooms(packet.rooms, currentRoomId)
			updateHotelStatsFromRooms(packet.rooms)
			if type(packet.createdRoomId) == "string" then
				roomOMatic:setCreatedRoom(packet.createdRoomId, packet.createdRoomName, packet.requestId)
			end
		end
	end,
	onAvatarJoined = function(avatarData: any)
		renderer:addAvatar(avatarData)
		refreshCurrentRoomInfo()
		refreshRoomSettings()
	end,
	onAvatarLeft = function(packet: any)
		renderer:removeAvatar(packet.userId)
		if infoStand:getSelectedUserId() == packet.userId then
			infoStand:hide()
		end
		refreshCurrentRoomInfo()
		refreshRoomSettings()
	end,
	onAvatarStep = function(packet: any)
		renderer:handleAvatarStep(packet, os.clock())
	end,
	onAvatarStop = function(packet: any)
		renderer:handleAvatarStop(packet)
	end,
	onAvatarUpdated = function(packet: any)
		renderer:handleAvatarUpdated(packet)
		local data = renderer:getAvatarInspectData(packet.userId)
		if data ~= nil then
			infoStand:refreshIfShowing(data, packet.userId == localPlayer.UserId)
			if packet.userId == localPlayer.UserId then
				applySelfProfile(data)
				syncHotelConsoleCounts()
			end
		elseif type(packet) == "table" and packet.userId == localPlayer.UserId then
			applySelfProfile(packet)
			syncHotelConsoleCounts()
		end
	end,
	onInventorySnapshot = function(packet: any)
		if type(packet) == "table" and type(packet.items) == "table" then
			handWindow:setItems(packet.items, packet.page, packet.pages)
			if not packet.pageRequest and pendingCatalogNotice ~= nil then
				toolbar:showNotice(pendingCatalogNotice)
				pendingCatalogNotice = nil
			end
		end
	end,
	onFurniPlaced = function(packet: any)
		renderer:addFurni(packet)
		sfx:play("furni_place")
	end,
	onFurniUpdated = function(packet: any)
		renderer:updateFurni(packet)
		local data = renderer:getFurniInspectData(packet.itemId)
		if data ~= nil then
			furniStand:refreshIfShowing(data, canModifyCurrentRoom(), canPickUp(data))
			if data.def ~= nil and data.def.interactionType == "dice" then
				sfx:play("dice_roll")
			elseif data.def ~= nil and data.def.interactionType == "dispenser" then
				sfx:play("ui_click")
			else
				sfx:play("ui_click")
			end
		end
	end,
	onFurniRemoved = function(packet: any)
		renderer:removeFurni(packet.itemId)
		sfx:play("furni_pickup")
		if furniStand:getSelectedItemId() == packet.itemId then
			furniStand:hide()
		end
	end,
	onRoomStyleUpdated = function(packet: any)
		if currentRoomMeta ~= nil and packet.roomId == currentRoomId then
			currentRoomMeta.wallId = packet.wallId
			currentRoomMeta.floorId = packet.floorId
			renderer:applyRoomStyle(packet.wallId, packet.floorId)
			sfx:play("ui_click")
		end
	end,
	onPurseUpdated = function(packet: any)
		if type(packet) == "table" then
			local credits = tonumber(packet.credits) or 0
			if lastCreditsCount ~= nil and credits ~= lastCreditsCount then
				sfx:play("cash_register")
			end
			lastCreditsCount = credits
			toolbar:setCredits(credits)
			hotelView:setPlayerInfo(localPlayer.Name, nil, credits, nil, nil)
			syncHotelConsoleCounts()
			catalogWindow:setCredits(credits)
			purseWindow:updatePurse(packet)
		end
	end,
	onTradeStateUpdated = function(packet: any)
		local wasTrading = tradeWindow:isOpen()
		tradeWindow:updateTradeState(packet)
		if not wasTrading and tradeWindow:isOpen() then handWindow:show() end
		if type(packet) == "table" then
			local phase = tostring(packet.phase or packet.state or "")
			local reason = packet.reason or packet.cancelReason
			if phase == "completed" then
				sfx:play("trade_complete")
				toolbar:showNotice("Safe Trade completed! Items swapped cleanly.")
			elseif phase == "cancelled" and reason ~= nil then
				toolbar:showNotice("Trade cancelled (" .. tostring(reason) .. ").")
			end
		end
	end,
	onConsoleSnapshot = function(packet: any)
		consoleWindow:updateSnapshot(packet)
		local unread = consoleWindow:getUnreadCount()
		toolbar:setConsoleUnread(unread)
		syncHotelConsoleCounts()
	end,
	onConsoleSearchResult = function(packet: any)
		consoleWindow:updateSearchResults(packet)
	end,
	onConsolePMReceived = function(packet: any)
		consoleWindow:receivePM(packet)
		local unread = consoleWindow:getUnreadCount()
		toolbar:setConsoleUnread(unread)
		syncHotelConsoleCounts()
		if type(packet) == "table" and packet.fromUserId == localPlayer.UserId then
			sfx:play("console_sent")
		elseif type(packet) == "table" then
			sfx:play("console_msg")
			toolbar:showNotice("Console PM from " .. tostring(packet.fromName or "Habbo") .. "!")
		end
	end,
	onDoorbellRinging = function(packet: any)
		if type(packet) == "table" then
			sfx:play("doorbell")
			roomSettingsWindow:showDoorbell(
				tostring(packet.roomId or ""),
				tonumber(packet.visitorUserId) or 0,
				tostring(packet.visitorName or "Habbo")
			)
		end
	end,
	onRoomPermissionsUpdated = function(packet: any)
		if currentRoomMeta ~= nil and type(packet) == "table" and packet.roomId == currentRoomId then
			currentRoomMeta.accessMode = packet.accessMode
			currentRoomMeta.rightsUserIds = packet.rightsUserIds
			if packet.name then
				currentRoomMeta.name = packet.name
				currentRoomMeta.description = packet.description
				currentRoomMeta.category = packet.category
				currentRoomMeta.showOwner = packet.showOwner
				currentRoomMeta.allowOthersMove = packet.allowOthersMove
				toolbar:setInRoom(true, packet.name, if packet.showOwner == false then nil else currentRoomMeta.ownerName)
				refreshCurrentRoomInfo()
			end
			furniStand:hide()
			refreshRoomSettings()
		end
		if type(packet) == "table" and type(packet.roomId) == "string" and type(packet.accessMode) == "string" then
			local updated = false
			for _, r in cachedRooms do
				if r.roomId == packet.roomId then
					r.accessMode = packet.accessMode
					updated = true
					break
				end
			end
			if updated then
				navigator:setRooms(cachedRooms, currentRoomId)
			end
		end
	end,
	onSystemError = function(packet: any)
		if type(packet) == "table" then
			local code = tostring(packet.code or "")
			if code == "BOT_CHAT" and type(packet.message) == "string" then
				local botUserId = tonumber(packet.botUserId) or 0
				local botName = tostring(packet.botName or "Habbo Staff")
				local rawMsg = packet.message :: string
				local prefix = botName .. ": "
				local cleanMsg = if string.sub(rawMsg, 1, #prefix) == prefix
					then string.sub(rawMsg, #prefix + 1)
					else rawMsg
				local shirtRgb = renderer:getAvatarShirtRgb(botUserId)
				local headX = renderer:getAvatarScreenHead(botUserId)
				local anchorX = headX or (viewport.AbsoluteSize.X * 0.5)
				chatBubbles:pushMessage(botName, cleanMsg, "CHAT", shirtRgb, anchorX, os.clock())
				sfx:play("drink_sip")
				return
			end
			roomTransition:complete()
			pendingCatalogNotice = nil
			if string.sub(code, 1, 18) == "PASSWORD_REQUIRED:" then
				local targetRoomId = string.sub(code, 19)
				local destination = targetRoomId
				for _, room in cachedRooms do
					if room.roomId == targetRoomId then
						destination = room.name or targetRoomId
						break
					end
				end
				roomSettingsWindow:showPasswordPrompt(targetRoomId, destination)
			end
			if type(packet.message) == "string" then
				toolbar:showNotice(packet.message)
				sfx:play("error_buzz")
			end
		end
	end,
	onChatMessage = function(senderUserId: number, senderName: string, text: string, mode: "CHAT" | "SHOUT" | "WHISPER")
		if currentRoomId == nil then
			return
		end
		if senderUserId ~= localPlayer.UserId and ignoreList:isIgnored(senderUserId) then
			return
		end
		local displayText = text
		if
			mode == "CHAT"
			and senderUserId ~= localPlayer.UserId
			and currentRoomMeta ~= nil
			and currentRoomMeta.roomType == "public"
		then
			local me = getLocalAvatarData()
			local spk = renderer:getAvatarInspectData(senderUserId)
			if me ~= nil and spk ~= nil then
				local dist = math.max(math.abs((me.x or 0) - (spk.x or 0)), math.abs((me.y or 0) - (spk.y or 0)))
				displayText = ChatLogic.applyPublicRoomDistance(text, dist, senderUserId + #text)
			end
		end
		local shirtRgb = renderer:getAvatarShirtRgb(senderUserId)
		local headX = renderer:getAvatarScreenHead(senderUserId)
		local anchorX = headX or (viewport.AbsoluteSize.X * 0.5)
		chatBubbles:pushMessage(senderName, displayText, mode, shirtRgb, anchorX, os.clock())
	end,
})

viewport:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
	renderer:onViewportResized()
	windowManager:clampAllToViewport()
end)

RunService.RenderStepped:Connect(function(dt: number)
	local now = os.clock()
	loadingScreen:update(dt)
	if currentRoomId ~= nil then
		renderer:updateAndRender(now, dt)
	end
	hotelView:update(dt)
	handWindow:update(dt)
	roomTransition:update(dt)
	chatBubbles:update(now, dt)
	tradeWindow:step(now)
end)

net:requestRoomSnapshot()
