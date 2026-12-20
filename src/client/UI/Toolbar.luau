--!strict
--[[
	Toolbar.luau
	1:1 Authentic 2005-2006 Habbo Hotel V7-V9 Bottom Room Bar (hh_room.cst `room_bar.window`).
	Pixel-matched to native 720x540 Habbo Shockwave screenshot (`image-13.png`):
	  - Exact 50px classic matte charcoal bottom bar (#555555) with 1px #8C8C8C top highlight & 1px #666666 bevel
	  - Left: Rounded white `Say ▾` / `Shout ▾` dropdown pill (80x19, #EFEFEF, 1px #000000 border, divider + arrow)
	    with upward dropdown menu + whisper chip
	  - Center: Clean rounded white chat input pill (#EFEFEF, 1px #000000 border, zero clutter placeholder)
	  - Right: Exact 7 authentic isometric icons + drop shadows in exact pixel order:
	           [Console PDA] [Navigator] [Purse] [Catalogue] [Giant Hand] [Sound Speaker] [Help ?]
	  - Bottom-left directly above bar (`RoomBarOverlay`): Crisp Volter (Goldfish) white `Room:` & `Owner:` lines
]]

local ClassicTheme = require(script.Parent.ClassicTheme)
local RealV7SpriteCache = require(script.Parent.Parent.Render.RealV7SpriteCache)

export type ToolbarCallbacks = {
	onHotelView: () -> (),
	onToggleNavigator: () -> (),
	onToggleHand: () -> (),
	onToggleCatalog: () -> (),
	onTogglePurse: () -> (),
	onToggleConsole: () -> (),
	onToggleWardrobe: () -> (),
	onToggleBadges: () -> (),
	onToggleRoomInfo: () -> (),
	onToggleRoomSettings: () -> (),
	onToggleHelp: (() -> ())?,
	onToggleZoom: () -> (),
	onSendChat: (text: string, mode: "CHAT" | "SHOUT" | "WHISPER", whisperTargetUserId: number?) -> (),
	onQuickAction: (actionType: string, param: number?) -> (),
}

export type ToolbarInstance = {
	setInRoom: (self: ToolbarInstance, inRoom: boolean, roomName: string?, ownerName: string?) -> (),
	setZoomLabel: (self: ToolbarInstance, zoom: number) -> (),
	setCredits: (self: ToolbarInstance, credits: number) -> (),
	setConsoleUnread: (self: ToolbarInstance, unreadCount: number) -> (),
	setWhisperTarget: (self: ToolbarInstance, userId: number?, name: string?) -> (),
	showNotice: (self: ToolbarInstance, msg: string) -> (),
	destroy: (self: ToolbarInstance) -> (),
}

type ToolbarState = {
	_callbacks: ToolbarCallbacks,
	_bar: Frame,
	_roomOverlay: Frame,
	_roomNameLabel: TextLabel,
	_roomOwnerLabel: TextLabel,
	_tooltipLabel: TextLabel,
	_noticeLabel: TextLabel,
	_chatWrap: Frame,
	_chatMode: "CHAT" | "SHOUT" | "WHISPER",
	_whisperUserId: number?,
	_whisperName: string?,
	_modeBtn: TextButton,
	_modeText: TextLabel,
	_modeMenu: Frame,
	_whisperChip: TextButton,
	_chatPill: Frame,
	_chatInput: TextBox,
	_handBtn: TextButton,
	_consoleIcon: ImageLabel,
	_consoleBadge: TextLabel,
	_credits: number,
	_unread: number,
	_inRoom: boolean,
}

local Toolbar = {}
Toolbar.__index = Toolbar

local BAR_H = 54 -- hh_interface.cst alapalkki_bg (1x54) & hh_room.cst room_bar.window (#height: 54)
local RIGHT_DOCK_W = 236 -- 720 - 484 exact 6-icon dock width from hh_room.cst room_bar.window

local function addFieldSprites(parent: Frame, z: number)
	local fL = Instance.new("ImageLabel")
	fL.Name = "FieldL"
	fL.Size = UDim2.fromOffset(6, 17)
	fL.Position = UDim2.fromOffset(0, 0)
	fL.BackgroundTransparency = 1
	fL.ResampleMode = Enum.ResamplerMode.Pixelated
	fL.ZIndex = z
	RealV7SpriteCache.applySprite(fL, "ui_chrome", "field_l")
	fL.Parent = parent

	local fM = Instance.new("ImageLabel")
	fM.Name = "FieldM"
	fM.Size = UDim2.new(1, -12, 0, 17)
	fM.Position = UDim2.fromOffset(6, 0)
	fM.BackgroundTransparency = 1
	fM.ScaleType = Enum.ScaleType.Stretch
	fM.ResampleMode = Enum.ResamplerMode.Pixelated
	fM.ZIndex = z
	RealV7SpriteCache.applySprite(fM, "ui_chrome", "field_m")
	fM.Parent = parent

	local fR = Instance.new("ImageLabel")
	fR.Name = "FieldR"
	fR.Size = UDim2.fromOffset(6, 17)
	fR.Position = UDim2.new(1, -6, 0, 0)
	fR.BackgroundTransparency = 1
	fR.ResampleMode = Enum.ResamplerMode.Pixelated
	fR.ZIndex = z
	RealV7SpriteCache.applySprite(fR, "ui_chrome", "field_r")
	fR.Parent = parent
end

local function refreshChatBarLayout(self: ToolbarState)
	local hasWhisper = (self._whisperUserId ~= nil)
	self._whisperChip.Visible = hasWhisper and self._inRoom
	self._chatWrap.Visible = self._inRoom
	self._modeBtn.Visible = self._inRoom
	if not self._inRoom then
		self._modeMenu.Visible = false
	end
	if hasWhisper then
		self._whisperChip.Text = "To: " .. (self._whisperName or "Habbo") .. " [x]"
		self._chatPill.Position = UDim2.fromOffset(200, 14)
		self._chatPill.Size = UDim2.new(1, -(200 + RIGHT_DOCK_W + 6), 0, 17)
		self._chatInput.PlaceholderText = ""
	else
		self._chatPill.Position = UDim2.fromOffset(93, 14)
		self._chatPill.Size = UDim2.new(1, -(93 + RIGHT_DOCK_W + 8), 0, 17)
		self._chatInput.PlaceholderText = ""
	end
end

function Toolbar.new(parent: Instance, callbacks: ToolbarCallbacks): ToolbarInstance
	-- =========================================================================
	-- 1. BOTTOM-LEFT ROOM INFO TEXT DIRECTLY OVER BLACK VOID (Exact image-13.png!)
	--    Room: <roomName>
	--    Owner: <ownerName>
	-- =========================================================================
	local roomOverlay = Instance.new("Frame")
	roomOverlay.Name = "RoomBarOverlay"
	roomOverlay.Size = UDim2.fromOffset(260, 28)
	roomOverlay.Position = UDim2.new(0, 15, 1, -(BAR_H + 37))
	roomOverlay.BackgroundTransparency = 1
	roomOverlay.BorderSizePixel = 0
	roomOverlay.ZIndex = 880090
	roomOverlay.Visible = false
	roomOverlay.Parent = parent

	local infoBtn = Instance.new("TextButton")
	infoBtn.Name = "InfoBtn"
	infoBtn.Size = UDim2.fromOffset(250, 13)
	infoBtn.Position = UDim2.fromOffset(0, 0)
	infoBtn.BackgroundTransparency = 1
	infoBtn.Text = ""
	infoBtn.ZIndex = 880091
	infoBtn.Parent = roomOverlay

	local roomNameLabel = ClassicTheme.createLabel(
		infoBtn,
		"RoomTitle",
		"Room: Welcome Lounge",
		UDim2.fromScale(1, 1),
		UDim2.fromOffset(0, 0),
		11,
		false,
		Color3.fromRGB(255, 255, 255),
		Enum.TextXAlignment.Left
	)
	roomNameLabel.TextTruncate = Enum.TextTruncate.AtEnd
	roomNameLabel.ZIndex = 880092
	infoBtn.MouseButton1Click:Connect(function()
		callbacks.onToggleRoomInfo()
	end)

	local settingsBtn = Instance.new("TextButton")
	settingsBtn.Name = "SettingsBtn"
	settingsBtn.Size = UDim2.fromOffset(250, 13)
	settingsBtn.Position = UDim2.fromOffset(0, 11)
	settingsBtn.BackgroundTransparency = 1
	settingsBtn.Text = ""
	settingsBtn.ZIndex = 880091
	settingsBtn.Parent = roomOverlay

	local roomOwnerLabel = ClassicTheme.createLabel(
		settingsBtn,
		"RoomOwner",
		"Owner: Habbo Staff",
		UDim2.fromScale(1, 1),
		UDim2.fromOffset(0, 0),
		11,
		false,
		Color3.fromRGB(255, 255, 255),
		Enum.TextXAlignment.Left
	)
	roomOwnerLabel.TextTruncate = Enum.TextTruncate.AtEnd
	roomOwnerLabel.ZIndex = 880092
	settingsBtn.MouseButton1Click:Connect(function()
		callbacks.onToggleRoomSettings()
	end)

	-- =========================================================================
	-- 2. 54PX HABBO BOTTOM BAR (`hh_interface.cst alapalkki_bg`, 1x54)
	--    row 0: #000000, row 1: #8C8C8C, row 2: #666666, rows 3..52: #555555, row 53: #000000
	-- =========================================================================
	local bar = Instance.new("Frame")
	bar.Name = "ClassicToolbar"
	bar.Size = UDim2.new(1, 0, 0, BAR_H)
	bar.Position = UDim2.new(0, 0, 1, -BAR_H)
	bar.BackgroundColor3 = Color3.fromRGB(85, 85, 85) -- #555555
	bar.BorderSizePixel = 0
	bar.ZIndex = 880100
	bar.Parent = parent

	local background = Instance.new("ImageLabel")
	background.Name = "BarArtwork"
	background.BackgroundTransparency = 1
	background.Size = UDim2.fromScale(1, 1)
	background.ZIndex = 880101
	RealV7SpriteCache.applySprite(background, "controls", "room_bar")
	background.Parent = bar

	-- Subtle status/toast line directly above the toolbar center
	local noticeLabel = ClassicTheme.createLabel(
		parent,
		"ToolbarNotice",
		"",
		UDim2.fromOffset(380, 18),
		UDim2.new(0.5, -190, 1, -(BAR_H + 22)),
		11,
		true,
		Color3.fromRGB(255, 240, 160),
		Enum.TextXAlignment.Center
	)
	noticeLabel.BackgroundColor3 = Color3.fromRGB(20, 26, 36)
	noticeLabel.BackgroundTransparency = 0.2
	noticeLabel.Visible = false
	noticeLabel.ZIndex = 880120

	-- =========================================================================
	-- 3. LEFT: 72x17 `int_speechmode_dropmenu` (`field_l`/`field_m`/`field_r`, x=12, y=14)
	-- =========================================================================
	local modePillFrame = Instance.new("Frame")
	modePillFrame.Name = "ModePillFrame"
	modePillFrame.Size = UDim2.fromOffset(72, 17)
	modePillFrame.Position = UDim2.fromOffset(12, 14)
	modePillFrame.BackgroundTransparency = 1
	modePillFrame.BorderSizePixel = 0
	modePillFrame.ZIndex = 880103
	modePillFrame.Parent = bar
	local function menuArt(parent: Frame, key: string)
		local artwork = Instance.new("ImageLabel")
		artwork.Name = "MenuArtwork"
		artwork.Size = UDim2.fromScale(1, 1)
		artwork.BackgroundTransparency = 1
		artwork.ZIndex = parent.ZIndex
		RealV7SpriteCache.applySprite(artwork, "controls", key)
		artwork.Parent = parent
	end
	menuArt(modePillFrame, "dropmenu")

	local modeBtn = Instance.new("TextButton")
	modeBtn.Name = "ModeBtn"
	modeBtn.Size = UDim2.fromScale(1, 1)
	modeBtn.Position = UDim2.fromOffset(0, 0)
	modeBtn.BackgroundTransparency = 1
	modeBtn.BorderSizePixel = 0
	modeBtn.Text = ""
	modeBtn.AutoButtonColor = false
	modeBtn.ZIndex = 880104
	modeBtn.Parent = modePillFrame

	local modeText = ClassicTheme.createLabel(
		modeBtn,
		"ModeText",
		"Say",
		UDim2.fromOffset(52, 17),
		UDim2.fromOffset(7, 0),
		11,
		false,
		Color3.fromRGB(0, 0, 0),
		Enum.TextXAlignment.Left
	)
	modeText.ZIndex = 880105

	-- Upward popup dropdown menu (`room_bar.window` #keylist: ["say", "whisper", "shout"])
	local modeMenu = Instance.new("Frame")
	modeMenu.Name = "ModeDropdownMenu"
	modeMenu.Size = UDim2.fromOffset(72, 53)
	modeMenu.Position = UDim2.fromOffset(12, -41)
	modeMenu.BackgroundColor3 = Color3.fromRGB(239, 239, 239)
	modeMenu.BorderColor3 = Color3.fromRGB(0, 0, 0)
	modeMenu.BorderSizePixel = 0
	modeMenu.BackgroundTransparency = 1
	modeMenu.Visible = false
	modeMenu.ZIndex = 880130
	modeMenu.Parent = bar
	menuArt(modeMenu, "choices")

	local optSay = Instance.new("TextButton")
	optSay.Name = "OptSay"
	optSay.Size = UDim2.fromOffset(66, 17)
	optSay.Position = UDim2.fromOffset(1, 1)
	optSay.BackgroundColor3 = Color3.fromRGB(239, 239, 239)
	optSay.BorderSizePixel = 0
	optSay.Font = Enum.Font.Code
	optSay.TextSize = 11
	optSay.TextColor3 = Color3.fromRGB(0, 0, 0)
	optSay.TextXAlignment = Enum.TextXAlignment.Left
	optSay.Text = "  Say"
	optSay.ZIndex = 880131
	optSay.Parent = modeMenu

	local optWhisper = Instance.new("TextButton")
	optWhisper.Name = "OptWhisper"
	optWhisper.Size = UDim2.fromOffset(66, 17)
	optWhisper.Position = UDim2.fromOffset(1, 18)
	optWhisper.BackgroundColor3 = Color3.fromRGB(239, 239, 239)
	optWhisper.BorderSizePixel = 0
	optWhisper.Font = Enum.Font.Code
	optWhisper.TextSize = 11
	optWhisper.TextColor3 = Color3.fromRGB(0, 0, 0)
	optWhisper.TextXAlignment = Enum.TextXAlignment.Left
	optWhisper.Text = "  Whisper"
	optWhisper.ZIndex = 880131
	optWhisper.Parent = modeMenu

	local optShout = Instance.new("TextButton")
	optShout.Name = "OptShout"
	optShout.Size = UDim2.fromOffset(66, 17)
	optShout.Position = UDim2.fromOffset(1, 35)
	optShout.BackgroundColor3 = Color3.fromRGB(239, 239, 239)
	optShout.BorderSizePixel = 0
	optShout.Font = Enum.Font.Code
	optShout.TextSize = 11
	optShout.TextColor3 = Color3.fromRGB(0, 0, 0)
	optShout.TextXAlignment = Enum.TextXAlignment.Left
	optShout.Text = "  Shout"
	optShout.ZIndex = 880131
	optShout.Parent = modeMenu
	for _, option in {optSay, optWhisper, optShout} do
		option.Position = UDim2.fromOffset(3, option.Position.Y.Offset)
		option.AutoButtonColor = false
		option.BackgroundTransparency = 1
		option.BackgroundColor3 = Color3.fromRGB(195, 195, 195)
		option.MouseEnter:Connect(function() option.BackgroundTransparency = 0 end)
		option.MouseLeave:Connect(function() option.BackgroundTransparency = 1 end)
		option.MouseButton1Click:Connect(function() option.BackgroundTransparency = 1 end)
	end

	local whisperChip = Instance.new("TextButton")
	whisperChip.Name = "WhisperChip"
	whisperChip.Size = UDim2.fromOffset(96, 17)
	whisperChip.Position = UDim2.fromOffset(98, 14)
	whisperChip.BackgroundColor3 = Color3.fromRGB(244, 210, 88)
	whisperChip.BorderColor3 = Color3.fromRGB(0, 0, 0)
	whisperChip.BorderSizePixel = 1
	whisperChip.Font = ClassicTheme.FontBold
	whisperChip.Text = "To: Habbo [x]"
	whisperChip.TextSize = 10
	whisperChip.TextColor3 = Color3.fromRGB(20, 20, 20)
	whisperChip.TextTruncate = Enum.TextTruncate.AtEnd
	whisperChip.Visible = false
	whisperChip.ZIndex = 880104
	whisperChip.Parent = bar

	-- =========================================================================
	-- 4. CENTER: EXACT CLEAN WHITE ROUNDED CHAT INPUT PILL (x=100, y=14, h=17)
	-- =========================================================================
	local chatWrap = Instance.new("Frame")
	chatWrap.Name = "ChatWrap"
	chatWrap.Size = UDim2.fromScale(1, 1)
	chatWrap.BackgroundTransparency = 1
	chatWrap.ZIndex = 880102
	chatWrap.Parent = bar

	local chatPill = Instance.new("Frame")
	chatPill.Name = "ChatInputPill"
	chatPill.Size = UDim2.new(1, -(93 + RIGHT_DOCK_W + 8), 0, 17)
	chatPill.Position = UDim2.fromOffset(93, 14)
	chatPill.BackgroundTransparency = 1
	chatPill.BorderSizePixel = 0
	chatPill.ZIndex = 880103
	chatPill.Parent = chatWrap
	addFieldSprites(chatPill, 880103)

	local chatInput = Instance.new("TextBox")
	chatInput.Name = "ChatInput"
	chatInput.Size = UDim2.new(1, -15, 0, 10)
	chatInput.Position = UDim2.fromOffset(7, 4)
	chatInput.BackgroundTransparency = 1
	chatInput.BorderSizePixel = 0
	chatInput.Font = Enum.Font.Code
	chatInput.TextSize = 11
	chatInput.TextColor3 = Color3.fromRGB(0, 0, 0)
	chatInput.PlaceholderText = ""
	chatInput.Text = ""
	chatInput.ClearTextOnFocus = false
	chatInput.TextXAlignment = Enum.TextXAlignment.Left
	chatInput.ZIndex = 880105
	chatInput.Parent = chatPill

	local tooltipLabel = ClassicTheme.createLabel(
		bar,
		"RoomRollover",
		"",
		UDim2.new(1, -(97 + RIGHT_DOCK_W + 11), 0, 14),
		UDim2.fromOffset(97, 36),
		10,
		false,
		Color3.fromRGB(216, 216, 216),
		Enum.TextXAlignment.Left
	)
	tooltipLabel.ZIndex = 880103

	-- =========================================================================
	-- 5. RIGHT: EXACT 6 AUTHENTIC 2005 HABBO `room_bar.window` ICONS (rightDock x = locH - 484)
	--    [Console PDA] [Navigator] [Purse] [Catalogue] [Giant Hand] [Help ?]
	-- =========================================================================
	local rightDock = Instance.new("Frame")
	rightDock.Name = "RightIconDock"
	rightDock.Size = UDim2.fromOffset(RIGHT_DOCK_W, BAR_H)
	rightDock.Position = UDim2.new(1, -RIGHT_DOCK_W, 0, 0)
	rightDock.BackgroundTransparency = 1
	rightDock.ZIndex = 880103
	rightDock.Parent = bar

	local function makeDockIcon(
		name: string,
		spriteKey: string,
		shadowKey: string?,
		xOff: number,
		yOff: number,
		tooltipFn: () -> string,
		onClick: () -> ()
	): (TextButton, ImageLabel)
		local rect = RealV7SpriteCache.getRect("ui_chrome", spriteKey)
		local iw = if rect ~= nil then rect.w else 24
		local ih = if rect ~= nil then rect.h else 28
		local btnW = math.max(24, iw + 4)

		local btn = Instance.new("TextButton")
		btn.Name = name
		btn.Size = UDim2.fromOffset(btnW, BAR_H - 4)
		btn.Position = UDim2.fromOffset(xOff - 2, 2)
		btn.BackgroundTransparency = 1
		btn.Text = ""
		btn.ZIndex = 880104
		btn.Parent = rightDock

		local iconX = math.floor((btnW - iw) * 0.5)
		local iconY = yOff - 2

		if shadowKey ~= nil then
			local sdRect = RealV7SpriteCache.getRect("ui_chrome", shadowKey)
			if sdRect ~= nil then
				local sd = Instance.new("ImageLabel")
				sd.Name = "Shadow"
				sd.Size = UDim2.fromOffset(sdRect.w, sdRect.h)
				sd.Position = UDim2.fromOffset(iconX, iconY + 2)
				sd.BackgroundTransparency = 1
				sd.ImageTransparency = 0 -- room_bar.window uses ink 0 and 100% blend on #555555.
				sd.ZIndex = 880104
				RealV7SpriteCache.applySprite(sd, "ui_chrome", shadowKey)
				sd.Parent = btn
			end
		end

		local ico = Instance.new("ImageLabel")
		ico.Name = "Icon"
		ico.Size = UDim2.fromOffset(iw, ih)
		ico.Position = UDim2.fromOffset(iconX, iconY)
		ico.BackgroundTransparency = 1
		ico.ZIndex = 880105
		RealV7SpriteCache.applySprite(ico, "ui_chrome", spriteKey)
		ico.Parent = btn

		btn.MouseEnter:Connect(function()
			tooltipLabel.Text = tooltipFn()
			ico.Position = UDim2.fromOffset(iconX, iconY - 2)
		end)
		btn.MouseLeave:Connect(function()
			tooltipLabel.Text = ""
			ico.Position = UDim2.fromOffset(iconX, iconY)
		end)
		btn.MouseButton1Click:Connect(onClick)
		return btn, ico
	end

	local selfRef: ToolbarState? = nil

	-- Exact pixel (locH - 484, locV - 35) from hh_room.cst room_bar.window (720px bar):
	-- Tooltips verbatim from 2005 Habbo Hotel UK external_texts.txt (`interface_icon_*`)!
	local consoleBtn, consoleIcon = makeDockIcon("ConsoleBtn", "icon_console_dark", "icon_console_sd", 10, 9, function()
		return "Messenger, friends & messages on here"
	end, function()
		callbacks.onToggleConsole()
	end)
	local _navBtn = makeDockIcon("NavBtn", "icon_hotel", "icon_hotel_sd", 41, 9, function()
		return "Navigator, navigate around"
	end, function()
		callbacks.onToggleNavigator()
	end)
	local _purseBtn = makeDockIcon("PurseBtn", "icon_purse", "icon_purse_sd", 82, 13, function()
		local c = if selfRef ~= nil then selfRef._credits else 200
		return "Purse, manage your coins (" .. tostring(c) .. " Credits)"
	end, function()
		callbacks.onTogglePurse()
	end)
	local _catalogBtn = makeDockIcon("CatalogBtn", "icon_catalog", "icon_catalog_sd", 122, 9, function()
		return "Catalogue, furnishing your room"
	end, function()
		callbacks.onToggleCatalog()
	end)
	local handBtn = makeDockIcon("HandBtn", "icon_hand", "icon_hand_sd", 152, 16, function()
		return "Hand, your inventory"
	end, function()
		callbacks.onToggleHand()
	end)
	local _helpBtn = makeDockIcon("HelpBtn", "icon_help", "icon_help_sd", 203, 12, function()
		return "Help, need help?"
	end, function()
		if callbacks.onToggleHelp ~= nil then
			callbacks.onToggleHelp()
		else
			callbacks.onToggleRoomInfo()
		end
	end)

	-- Unread message pip on Console PDA (permanently hidden: 2005 room_bar uses lit/dark icon)
	local consoleBadge = Instance.new("TextLabel")
	consoleBadge.Name = "UnreadPip"
	consoleBadge.Size = UDim2.fromOffset(15, 12)
	consoleBadge.Position = UDim2.new(1, -12, 0, 1)
	consoleBadge.BackgroundColor3 = Color3.fromRGB(226, 44, 44)
	consoleBadge.BorderColor3 = Color3.fromRGB(0, 0, 0)
	consoleBadge.BorderSizePixel = 1
	consoleBadge.Font = ClassicTheme.FontBold
	consoleBadge.Text = ""
	consoleBadge.TextSize = 9
	consoleBadge.TextColor3 = Color3.fromRGB(255, 255, 255)
	consoleBadge.Visible = false
	consoleBadge.ZIndex = 880107
	consoleBadge.Parent = consoleBtn

	local self: ToolbarState = {
		_callbacks = callbacks,
		_bar = bar,
		_roomOverlay = roomOverlay,
		_roomNameLabel = roomNameLabel,
		_roomOwnerLabel = roomOwnerLabel,
		_tooltipLabel = tooltipLabel,
		_noticeLabel = noticeLabel,
		_chatWrap = chatWrap,
		_chatMode = "CHAT",
		_whisperUserId = nil,
		_whisperName = nil,
		_modeBtn = modeBtn,
		_modeText = modeText,
		_modeMenu = modeMenu,
		_whisperChip = whisperChip,
		_chatPill = chatPill,
		_chatInput = chatInput,
		_handBtn = handBtn,
		_consoleIcon = consoleIcon,
		_consoleBadge = consoleBadge,
		_credits = 200,
		_unread = 0,
		_inRoom = false,
	}
	selfRef = self

	modeBtn.MouseButton1Click:Connect(function()
		modeMenu.Visible = not modeMenu.Visible
	end)
	optSay.MouseButton1Click:Connect(function()
		self._chatMode = "CHAT"
		modeText.Text = "Say"
		modeMenu.Visible = false
		refreshChatBarLayout(self)
	end)
	optWhisper.MouseButton1Click:Connect(function()
		self._chatMode = "WHISPER"
		modeText.Text = "Whisper"
		modeMenu.Visible = false
		refreshChatBarLayout(self)
	end)
	optShout.MouseButton1Click:Connect(function()
		self._chatMode = "SHOUT"
		modeText.Text = "Shout"
		modeMenu.Visible = false
		refreshChatBarLayout(self)
	end)

	whisperChip.MouseButton1Click:Connect(function()
		self._whisperUserId = nil
		self._whisperName = nil
		if self._chatMode == "WHISPER" then
			self._chatMode = "CHAT"
			modeText.Text = "Say"
		end
		refreshChatBarLayout(self)
	end)

	local function submitChat()
		local raw = chatInput.Text
		local trimmed = string.gsub(raw, "^%s*(.-)%s*$", "%1")
		if trimmed == "" then
			return
		end
		if self._chatMode == "WHISPER" and self._whisperUserId == nil then
			self:showNotice("Click a Habbo first to whisper to them.")
			return
		end
		chatInput.Text = ""
		if self._whisperUserId ~= nil then
			callbacks.onSendChat(trimmed, "WHISPER", self._whisperUserId)
		else
			callbacks.onSendChat(trimmed, self._chatMode, nil)
		end
	end

	chatInput.FocusLost:Connect(function(enterPressed: boolean)
		if enterPressed then
			submitChat()
		end
	end)

	setmetatable(self :: any, Toolbar)
	refreshChatBarLayout(self)
	return (self :: any) :: ToolbarInstance
end

function Toolbar.setInRoom(self: ToolbarState, inRoom: boolean, roomName: string?, ownerName: string?)
	self._inRoom = inRoom
	self._bar.Visible = inRoom
	self._roomOverlay.Visible = inRoom
	self._handBtn.Visible = inRoom
	if inRoom then
		self._roomNameLabel.Text = "Room: " .. (roomName or "Habbo Room")
		self._roomOwnerLabel.Text = "Owner: " .. (ownerName or "Habbo")
	else
		self._whisperUserId = nil
		self._whisperName = nil
		self._modeMenu.Visible = false
	end
	refreshChatBarLayout(self)
end

function Toolbar.setZoomLabel(_self: ToolbarState, _zoom: number)
	-- Zoom toggle is cleanly in the corner utility cluster
end

function Toolbar.setCredits(self: ToolbarState, credits: number)
	self._credits = math.max(0, math.floor(credits))
end

function Toolbar.setConsoleUnread(self: ToolbarState, unreadCount: number)
	self._unread = math.max(0, math.floor(unreadCount))
	self._consoleBadge.Visible = false -- 2005 room_bar uses lit/dark Console PDA icon, not a red count pill
	if self._unread > 0 then
		RealV7SpriteCache.applySprite(self._consoleIcon, "ui_chrome", "icon_console")
	else
		RealV7SpriteCache.applySprite(self._consoleIcon, "ui_chrome", "icon_console_dark")
	end
end

function Toolbar.setWhisperTarget(self: ToolbarState, userId: number?, name: string?)
	self._whisperUserId = userId
	self._whisperName = name
	if userId ~= nil then
		self._chatMode = "WHISPER"
		self._modeText.Text = "Whisper"
	elseif self._chatMode == "WHISPER" then
		self._chatMode = "CHAT"
		self._modeText.Text = "Say"
	end
	refreshChatBarLayout(self)
	if userId ~= nil then
		self._chatInput:CaptureFocus()
	end
end

function Toolbar.showNotice(self: ToolbarState, msg: string)
	self._noticeLabel.Text = "  " .. msg .. "  "
	self._noticeLabel.Visible = true
	task.delay(3.5, function()
		if self._noticeLabel ~= nil and self._noticeLabel.Text == ("  " .. msg .. "  ") then
			self._noticeLabel.Visible = false
		end
	end)
end

function Toolbar.destroy(self: ToolbarState)
	self._bar:Destroy()
	self._roomOverlay:Destroy()
	self._noticeLabel:Destroy()
end

return Toolbar
