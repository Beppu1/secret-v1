--!strict
--[[
	ConsoleWindow.luau
	100% Authentic 1:1 2005-2006 Habbo Hotel Yellow Handheld Console (hh_messenger.cst + hh_patch_uk.cst).
	Pixel-matched to classic Habbo Console screens:
	  - Golden-yellow rounded 9-slice PDA chassis (256x298) with dotted grille titlebar (`Habbo Console`) + `[X]`
	  - Recessed charcoal horizontal-scanline LCD (`console_screen_l/m/r`, 235x208)
	  - 4 authentic hardware bottom tabs (`mes_1_up/down`..`mes_4_up/down`):
	      1. MY INFO (default): Live front-facing Habbo avatar head portrait, username, inline editable 1px-white-framed
	         motto input, full-width white dashed divider, and 3 underlined clickable counters
	         ("N New Message(s)", "N Friend Request(s)", "N Notification(s)") opening dedicated LCD sub-views!
	      2. FRIENDS: Scrollable friend list with authentic 14px pixel-art LCD scrollbar (^ / 3x4 dotted thumb / v),
	         real `console_check_on/off` multi-select checkboxes, `console_buddy_head` online/offline indicator,
	         inline Follow button, plus bottom `[?]` + `[Compose A Message]` + `[Remove]` rounded LCD outline buttons!
	      3. FIND: Top white-outlined Search input + `[Search]` rounded LCD button, middle white-outlined 2-zone
	         result card split by `con_dotted_line` (live avatar head, name, status/room, motto, multi-match selector),
	         plus bottom `[Ask To Become A Friend]` button (grey disabled until a non-friend Habbo is selected)!
	      4. HELP: Bold white "Habbo Console Help" header + crisp white-outlined scrollable manual with authentic
	         14px pixel-art LCD scrollbar!
	  - Full interactive LCD sub-views for Inbox/Read Message (Reply/Delete/Back), Compose Message (multi-recipient Send/Cancel),
	    Incoming Friend Requests (Accept/Decline/Back), and Notifications (Clear/Back).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")

local FigureCodec = require(Shared.Avatar.FigureCodec)
local WindowManager = require(script.Parent.WindowManager)
local ClassicTheme = require(script.Parent.ClassicTheme)
local RealV7SpriteCache = require(script.Parent.Parent.Render.RealV7SpriteCache)

export type ConsoleCallbacks = {
	onRespondRequest: (requesterUserId: number, accept: boolean) -> (),
	onRemoveFriend: (friendUserId: number) -> (),
	onSendPM: (targetUserId: number, text: string) -> (),
	onSearchUsers: ((query: string) -> ())?,
	onAddFriend: ((targetUserId: number, targetName: string) -> ())?,
	onUpdateMotto: ((newMotto: string) -> ())?,
}

export type ConsoleWindowInstance = {
	toggle: (self: ConsoleWindowInstance) -> (),
	open: (self: ConsoleWindowInstance) -> (),
	close: (self: ConsoleWindowInstance) -> (),
	isOpen: (self: ConsoleWindowInstance) -> boolean,
	setSelfProfile: (
		self: ConsoleWindowInstance,
		name: string,
		figure: string?,
		gender: ("M" | "F")?,
		motto: string?,
		userId: number?
	) -> (),
	updateSnapshot: (self: ConsoleWindowInstance, packet: any) -> (),
	updateSearchResults: (self: ConsoleWindowInstance, packet: any) -> (),
	receivePM: (self: ConsoleWindowInstance, packet: any) -> (),
	addNotification: (self: ConsoleWindowInstance, text: string) -> (),
	openPMTo: (self: ConsoleWindowInstance, targetUserId: number, targetName: string) -> (),
	getUnreadCount: (self: ConsoleWindowInstance) -> number,
	getIncomingRequestCount: (self: ConsoleWindowInstance) -> number,
	getCounts: (self: ConsoleWindowInstance) -> (number, number, number),
	destroy: (self: ConsoleWindowInstance) -> (),
}

type InboxMessage = {
	id: number,
	fromUserId: number,
	fromName: string,
	toUserId: number,
	text: string,
	read: boolean,
}

type FriendEntry = {
	userId: number,
	name: string,
	motto: string,
	online: boolean,
	roomId: string?,
	roomName: string?,
}

type IncomingRequest = {
	fromUserId: number,
	fromName: string,
}

type SearchMatch = {
	userId: number,
	name: string,
	motto: string,
	figure: string,
	gender: "M" | "F",
	online: boolean,
	roomName: string?,
	isFriend: boolean,
}

type ConsoleTab = "myinfo" | "friends" | "find" | "help"
type ConsoleView = "myinfo" | "friends" | "find" | "help" | "inbox" | "requests" | "notifications" | "compose"

type ConsoleWindowState = {
	_win: WindowManager.WindowHandle,
	_callbacks: ConsoleCallbacks,
	_activeTab: ConsoleTab,
	_view: ConsoleView,
	_tabImgs: { [ConsoleTab]: ImageLabel },
	_reqBadge: TextLabel,
	_msgBadge: TextLabel,
	_lcdContent: Frame,
	_selfUserId: number?,
	_selfName: string,
	_selfFigure: string,
	_selfGender: "M" | "F",
	_selfMotto: string,
	_friends: { FriendEntry },
	_requests: { IncomingRequest },
	_messages: { InboxMessage },
	_notifications: { string },
	_selectedFriendIds: { [number]: boolean },
	_composeTargets: { { userId: number, name: string } },
	_composeDraft: string,
	_inboxIndex: number,
	_searchQuery: string,
	_searchPerformed: boolean,
	_searchResults: { SearchMatch },
	_selectedSearchUserId: number?,
	_searchFeedback: string,
	_nextMsgId: number,
}

local ConsoleWindow = {}
ConsoleWindow.__index = ConsoleWindow

local LCD_FONT = Enum.Font.Code
local LCD_WHITE = Color3.fromRGB(255, 255, 255)
local LCD_MUTED = Color3.fromRGB(154, 154, 154)
local LCD_GOLD = Color3.fromRGB(255, 226, 92)
local LCD_GREEN = Color3.fromRGB(162, 236, 152)

local TAB_SPRITES: { [ConsoleTab]: { up: string, down: string } } = {
	myinfo = { up = "mes_1_up", down = "mes_1_down" },
	friends = { up = "mes_2_up", down = "mes_2_down" },
	find = { up = "mes_3_up", down = "mes_3_down" },
	help = { up = "mes_4_up", down = "mes_4_down" },
}

local function rgbColor(t: { number }): Color3
	return Color3.fromRGB(t[1], t[2], t[3])
end

-- Crisp 1px pixel-perfect white-outlined rectangle box (transparent scanline interior!)
local function createLcdBox(
	parent: Instance,
	name: string,
	w: number,
	h: number,
	pos: UDim2,
	borderColor: Color3?,
	zBase: number?
): Frame
	local z = zBase or 7
	local col = borderColor or LCD_WHITE
	local box = Instance.new("Frame")
	box.Name = name
	box.Size = UDim2.fromOffset(w, h)
	box.Position = pos
	box.BackgroundTransparency = 1
	box.BorderSizePixel = 0
	box:SetAttribute("ZOffset", z)
	box.Parent = parent

	local function edge(eName: string, sz: UDim2, p: UDim2)
		local f = Instance.new("Frame")
		f.Name = eName
		f.Size = sz
		f.Position = p
		f.BackgroundColor3 = col
		f.BorderSizePixel = 0
		f:SetAttribute("ZOffset", z + 1)
		f.Parent = box
	end
	edge("Top", UDim2.new(1, 0, 0, 1), UDim2.fromOffset(0, 0))
	edge("Bottom", UDim2.new(1, 0, 0, 1), UDim2.new(0, 0, 1, -1))
	edge("Left", UDim2.new(0, 1, 1, 0), UDim2.fromOffset(0, 0))
	edge("Right", UDim2.new(0, 1, 1, 0), UDim2.new(1, -1, 0, 0))
	return box
end

-- Authentic 1:1 Habbo Console rounded-pixel outline button (scanlines show straight through!)
-- Matches `[Compose A Message]`, `[Remove]`, `[Search]`, `[Ask To Become A Friend]` in image-6 & image-7!
local function createLcdPillButton(
	parent: Instance,
	name: string,
	text: string,
	w: number,
	h: number,
	pos: UDim2,
	enabled: boolean,
	zBase: number?
): TextButton
	local z = zBase or 8
	local col = if enabled then LCD_WHITE else LCD_MUTED

	local btn = Instance.new("TextButton")
	btn.Name = name
	btn.Size = UDim2.fromOffset(w, h)
	btn.Position = pos
	btn.BackgroundTransparency = 1
	btn.BorderSizePixel = 0
	btn.Text = ""
	btn.AutoButtonColor = false
	btn.Active = enabled
	btn:SetAttribute("ZOffset", z)
	btn.Parent = parent

	local borderParts: { Frame } = {}
	local function addLine(lName: string, sz: UDim2, p: UDim2)
		local f = Instance.new("Frame")
		f.Name = lName
		f.Size = sz
		f.Position = p
		f.BackgroundColor3 = col
		f.BorderSizePixel = 0
		f:SetAttribute("ZOffset", z + 1)
		f.Parent = btn
		table.insert(borderParts, f)
	end

	-- 2px pixel-rounded corners (exact Shockwave LCD outline style!)
	addLine("Top", UDim2.fromOffset(math.max(1, w - 4), 1), UDim2.fromOffset(2, 0))
	addLine("Bottom", UDim2.fromOffset(math.max(1, w - 4), 1), UDim2.fromOffset(2, h - 1))
	addLine("Left", UDim2.fromOffset(1, math.max(1, h - 4)), UDim2.fromOffset(0, 2))
	addLine("Right", UDim2.fromOffset(1, math.max(1, h - 4)), UDim2.fromOffset(w - 1, 2))
	-- 4 crisp 1x1 rounded corner pixels
	addLine("CTL", UDim2.fromOffset(1, 1), UDim2.fromOffset(1, 1))
	addLine("CTR", UDim2.fromOffset(1, 1), UDim2.fromOffset(w - 2, 1))
	addLine("CBL", UDim2.fromOffset(1, 1), UDim2.fromOffset(1, h - 2))
	addLine("CBR", UDim2.fromOffset(1, 1), UDim2.fromOffset(w - 2, h - 2))

	local lbl = Instance.new("TextLabel")
	lbl.Name = "Label"
	lbl.Size = UDim2.new(1, -6, 1, -2)
	lbl.Position = UDim2.fromOffset(3, 1)
	lbl.BackgroundTransparency = 1
	lbl.Font = LCD_FONT
	lbl.Text = text
	lbl.TextSize = 11
	lbl.TextColor3 = col
	lbl.TextXAlignment = Enum.TextXAlignment.Center
	lbl.TextTruncate = Enum.TextTruncate.AtEnd
	lbl:SetAttribute("ZOffset", z + 2)
	lbl.Parent = btn

	if enabled then
		btn.MouseButton1Down:Connect(function()
			lbl.TextColor3 = LCD_GOLD
			for _, f in borderParts do
				f.BackgroundColor3 = LCD_GOLD
			end
		end)
		local function release()
			lbl.TextColor3 = LCD_WHITE
			for _, f in borderParts do
				f.BackgroundColor3 = LCD_WHITE
			end
		end
		btn.MouseButton1Up:Connect(release)
		btn.MouseLeave:Connect(release)
	end

	return btn
end

-- Authentic 1:1 Habbo Console crisp dashed horizontal divider (`con_dotted_line`)
local function createLcdDivider(parent: Instance, name: string, w: number, x: number, y: number, zBase: number?)
	local z = zBase or 8
	local img = Instance.new("ImageLabel")
	img.Name = name
	img.Size = UDim2.fromOffset(w, 1)
	img.Position = UDim2.fromOffset(x, y)
	img.BackgroundTransparency = 1
	img:SetAttribute("ZOffset", z)
	RealV7SpriteCache.applySprite(img, "ui_chrome", "con_dotted_line")
	img.Parent = parent
end

-- Authentic 1:1 Habbo Console 14px pixel-art scrollbar (`^` arrow + 3x4 white-dot thumb + `v` arrow)
-- Matches image-6.png & image-8.png pixel-for-pixel!
local function attachLcdScrollbar(
	parent: Instance,
	scroll: ScrollingFrame,
	x: number,
	y: number,
	height: number,
	zBase: number?
)
	local z = zBase or 9
	local SB_W = 13
	local ARROW_H = 13
	local THUMB_H = 15

	scroll.ScrollBarThickness = 0

	local rail = createLcdBox(parent, "LcdScrollbar", SB_W, height, UDim2.fromOffset(x, y), LCD_WHITE, z)

	-- Up arrow button (13x13 crisp white-outlined square with pixel chevron `^`)
	local upBtn = Instance.new("TextButton")
	upBtn.Name = "ScrollUp"
	upBtn.Size = UDim2.fromOffset(SB_W, ARROW_H)
	upBtn.Position = UDim2.fromOffset(0, 0)
	upBtn.BackgroundTransparency = 1
	upBtn.BorderSizePixel = 0
	upBtn.Text = ""
	upBtn.AutoButtonColor = false
	upBtn:SetAttribute("ZOffset", z + 2)
	upBtn.Parent = rail

	local upDiv = Instance.new("Frame")
	upDiv.Size = UDim2.fromOffset(SB_W, 1)
	upDiv.Position = UDim2.fromOffset(0, ARROW_H - 1)
	upDiv.BackgroundColor3 = LCD_WHITE
	upDiv.BorderSizePixel = 0
	upDiv:SetAttribute("ZOffset", z + 2)
	upDiv.Parent = upBtn

	-- Crisp 5-pixel classic up chevron inside 13x13 box
	for _, pt in { { 6, 4 }, { 5, 5 }, { 7, 5 }, { 4, 6 }, { 8, 6 }, { 3, 7 }, { 9, 7 } } do
		local px = Instance.new("Frame")
		px.Size = UDim2.fromOffset(1, 1)
		px.Position = UDim2.fromOffset(pt[1], pt[2])
		px.BackgroundColor3 = LCD_WHITE
		px.BorderSizePixel = 0
		px:SetAttribute("ZOffset", z + 3)
		px.Parent = upBtn
	end

	-- Down arrow button (13x13 crisp white-outlined square with pixel chevron `v`)
	local downBtn = Instance.new("TextButton")
	downBtn.Name = "ScrollDown"
	downBtn.Size = UDim2.fromOffset(SB_W, ARROW_H)
	downBtn.Position = UDim2.fromOffset(0, height - ARROW_H)
	downBtn.BackgroundTransparency = 1
	downBtn.BorderSizePixel = 0
	downBtn.Text = ""
	downBtn.AutoButtonColor = false
	downBtn:SetAttribute("ZOffset", z + 2)
	downBtn.Parent = rail

	local dnDiv = Instance.new("Frame")
	dnDiv.Size = UDim2.fromOffset(SB_W, 1)
	dnDiv.Position = UDim2.fromOffset(0, 0)
	dnDiv.BackgroundColor3 = LCD_WHITE
	dnDiv.BorderSizePixel = 0
	dnDiv:SetAttribute("ZOffset", z + 2)
	dnDiv.Parent = downBtn

	for _, pt in { { 3, 5 }, { 9, 5 }, { 4, 6 }, { 8, 6 }, { 5, 7 }, { 7, 7 }, { 6, 8 } } do
		local px = Instance.new("Frame")
		px.Size = UDim2.fromOffset(1, 1)
		px.Position = UDim2.fromOffset(pt[1], pt[2])
		px.BackgroundColor3 = LCD_WHITE
		px.BorderSizePixel = 0
		px:SetAttribute("ZOffset", z + 3)
		px.Parent = downBtn
	end

	-- Dotted grip thumb (13x15 with crisp white border + 3x4 white pixel dots, exact image-6 & image-8!)
	local thumb = createLcdBox(rail, "ScrollThumb", SB_W, THUMB_H, UDim2.fromOffset(0, ARROW_H), LCD_WHITE, z + 2)
	for row = 0, 3 do
		for col = 0, 3 do
			local dot = Instance.new("Frame")
			dot.Size = UDim2.fromOffset(1, 1)
			dot.Position = UDim2.fromOffset(3 + col * 2, 3 + row * 2)
			dot.BackgroundColor3 = LCD_WHITE
			dot.BorderSizePixel = 0
			dot:SetAttribute("ZOffset", z + 3)
			dot.Parent = thumb
		end
	end

	local trackTop = ARROW_H
	local trackRange = math.max(1, height - ARROW_H * 2 - THUMB_H)

	local function getMaxScroll(): number
		local viewH = math.max(1, scroll.Size.Y.Offset)
		local canvasH = scroll.CanvasSize.Y.Offset
		return math.max(0, canvasH - viewH)
	end

	local function getCanvasY(): number
		local pos = scroll.CanvasPosition
		return if pos ~= nil then pos.Y else 0
	end

	local function syncThumb()
		local maxScroll = getMaxScroll()
		local ratio = if maxScroll > 0 then math.clamp(getCanvasY() / maxScroll, 0, 1) else 0
		thumb.Position = UDim2.fromOffset(0, trackTop + math.round(ratio * trackRange))
	end

	upBtn.MouseButton1Click:Connect(function()
		local nextY = math.max(0, getCanvasY() - 32)
		scroll.CanvasPosition = Vector2.new(0, nextY)
		syncThumb()
	end)

	downBtn.MouseButton1Click:Connect(function()
		local maxScroll = getMaxScroll()
		local nextY = math.min(maxScroll, getCanvasY() + 32)
		scroll.CanvasPosition = Vector2.new(0, nextY)
		syncThumb()
	end)

	scroll:GetPropertyChangedSignal("CanvasPosition"):Connect(syncThumb)
	scroll:GetPropertyChangedSignal("CanvasSize"):Connect(syncThumb)
	syncThumb()
end

-- Real front-facing (dir=3) Habbo Shockwave Avatar Head Portrait (exact MY INFO head in image-5.png!)
local function renderAvatarHeadPortrait(
	parent: Instance,
	name: string,
	x: number,
	y: number,
	figure: string,
	gender: "M" | "F",
	zBase: number?
): Frame
	local z = zBase or 8
	local box = Instance.new("Frame")
	box.Name = name
	box.Size = UDim2.fromOffset(48, 48)
	box.Position = UDim2.fromOffset(x, y)
	box.BackgroundTransparency = 1
	box.ClipsDescendants = true
	box:SetAttribute("ZOffset", z)
	box.Parent = parent

	local decoded = FigureCodec.decode(figure)
	local skin = rgbColor(FigureCodec.resolvePartRGB("hd", decoded.hd.colorId))
	local hair = rgbColor(FigureCodec.resolvePartRGB("hr", decoded.hr.colorId))

	local hdMod = if gender == "F" then "002" else "001"
	local eyMod = if gender == "F" then "002" else "001"
	local maleHairs = { "001", "002", "003", "004" }
	local femaleHairs = { "501", "502", "503", "504" }
	local hairList = if gender == "F" then femaleHairs else maleHairs
	local hrMod = hairList[((math.max(0, decoded.hr.setId)) % #hairList) + 1]

	local parts: { { key: string, tint: Color3?, zOff: number } } = {
		{ key = "std_hd_" .. hdMod .. "_3_0", tint = skin, zOff = 1 },
		{ key = "std_fc_001_3_0", tint = skin, zOff = 2 },
		{ key = "std_ey_" .. eyMod .. "_3_0", tint = nil, zOff = 3 },
		{ key = "std_hr_" .. hrMod .. "_3_0", tint = hair, zOff = 4 },
	}

	-- Anchor head cleanly inside 48x48 portrait box (head sprites have ay around 64-67)
	local anchorX = 24
	local anchorY = 74
	for _, p in parts do
		local img = Instance.new("ImageLabel")
		img.Name = p.key
		img.BackgroundTransparency = 1
		img:SetAttribute("ZOffset", z + p.zOff)
		local rect = RealV7SpriteCache.applySprite(img, "avatars", p.key, p.tint)
		if rect ~= nil then
			img.Size = UDim2.fromOffset(rect.w, rect.h)
			img.Position = UDim2.fromOffset(anchorX - rect.ax, anchorY - rect.ay)
			img.Parent = box
		else
			img:Destroy()
		end
	end

	return box
end

-- Crisp underlined clickable status link inside MY INFO (exact image-5.png!)
local function createUnderlinedLink(
	parent: Instance,
	name: string,
	text: string,
	x: number,
	y: number,
	highlight: boolean,
	onClick: () -> ()
): TextButton
	local col = if highlight then LCD_GOLD else LCD_WHITE
	local approxW = math.clamp(#text * 7 + 4, 60, 148)

	local btn = Instance.new("TextButton")
	btn.Name = name
	btn.Size = UDim2.fromOffset(approxW, 16)
	btn.Position = UDim2.fromOffset(x, y)
	btn.BackgroundTransparency = 1
	btn.BorderSizePixel = 0
	btn.Text = ""
	btn.AutoButtonColor = false
	btn:SetAttribute("ZOffset", 8)
	btn.Parent = parent

	local lbl = Instance.new("TextLabel")
	lbl.Name = "LinkText"
	lbl.Size = UDim2.fromOffset(approxW, 14)
	lbl.Position = UDim2.fromOffset(0, 0)
	lbl.BackgroundTransparency = 1
	lbl.Font = LCD_FONT
	lbl.Text = text
	lbl.TextSize = 11
	lbl.TextColor3 = col
	lbl.TextXAlignment = Enum.TextXAlignment.Left
	lbl:SetAttribute("ZOffset", 9)
	lbl.Parent = btn

	local underline = Instance.new("Frame")
	underline.Name = "Underline"
	underline.Size = UDim2.fromOffset(math.max(20, #text * 6 + 6), 1)
	underline.Position = UDim2.fromOffset(0, 13)
	underline.BackgroundColor3 = col
	underline.BorderSizePixel = 0
	underline:SetAttribute("ZOffset", 9)
	underline.Parent = btn

	btn.MouseEnter:Connect(function()
		lbl.TextColor3 = LCD_GOLD
		underline.BackgroundColor3 = LCD_GOLD
	end)
	btn.MouseLeave:Connect(function()
		lbl.TextColor3 = col
		underline.BackgroundColor3 = col
	end)
	btn.MouseButton1Click:Connect(onClick)
	return btn
end

local function countUnreadMessages(self: ConsoleWindowState): number
	local n = 0
	for _, m in self._messages do
		if not m.read then
			n += 1
		end
	end
	return n
end

local function countSelectedFriends(self: ConsoleWindowState): number
	local n = 0
	for _, f in self._friends do
		if self._selectedFriendIds[f.userId] == true then
			n += 1
		end
	end
	return n
end

local renderCurrentView: (self: ConsoleWindowState) -> ()

-- =========================================================================
-- VIEW 1: MY INFO (Exact 1:1 match to image-5.png!)
-- =========================================================================
local function renderMyInfo(self: ConsoleWindowState)
	local lcd = self._lcdContent

	-- Left: Real front-facing Habbo avatar head portrait!
	renderAvatarHeadPortrait(lcd, "SelfHeadPortrait", 12, 18, self._selfFigure, self._selfGender, 8)

	-- Top-right: Bold white username (e.g. "N3")
	local nameLbl = Instance.new("TextLabel")
	nameLbl.Name = "SelfNameLabel"
	nameLbl.Size = UDim2.fromOffset(136, 15)
	nameLbl.Position = UDim2.fromOffset(68, 20)
	nameLbl.BackgroundTransparency = 1
	nameLbl.Font = ClassicTheme.FontBold
	nameLbl.Text = self._selfName
	nameLbl.TextSize = 12
	nameLbl.TextColor3 = LCD_WHITE
	nameLbl.TextXAlignment = Enum.TextXAlignment.Left
	nameLbl.TextTruncate = Enum.TextTruncate.AtEnd
	nameLbl:SetAttribute("ZOffset", 8)
	nameLbl.Parent = lcd

	-- Below username: Crisp 1px white-outlined transparent editable Motto Box (exact image-5.png!)
	local mottoBoxFrame = createLcdBox(lcd, "MottoInputFrame", 136, 20, UDim2.fromOffset(68, 39), LCD_WHITE, 8)
	local mottoInput = Instance.new("TextBox")
	mottoInput.Name = "ConsoleMottoInput"
	mottoInput.Size = UDim2.fromOffset(128, 16)
	mottoInput.Position = UDim2.fromOffset(4, 2)
	mottoInput.BackgroundTransparency = 1
	mottoInput.BorderSizePixel = 0
	mottoInput.Font = LCD_FONT
	mottoInput.Text = self._selfMotto
	mottoInput.PlaceholderText = ""
	mottoInput.TextSize = 11
	mottoInput.TextColor3 = LCD_WHITE
	mottoInput.ClearTextOnFocus = false
	mottoInput.TextXAlignment = Enum.TextXAlignment.Left
	mottoInput:SetAttribute("ZOffset", 9)
	mottoInput.Parent = mottoBoxFrame

	mottoInput.FocusLost:Connect(function()
		local cleaned = string.gsub(mottoInput.Text, "^%s*(.-)%s*$", "%1")
		if cleaned ~= self._selfMotto then
			self._selfMotto = cleaned
			if self._callbacks.onUpdateMotto ~= nil then
				self._callbacks.onUpdateMotto(cleaned)
			end
		end
	end)

	-- Middle: Full-width crisp white dashed divider (`con_dotted_line`)
	createLcdDivider(lcd, "MyInfoDivider", 206, 10, 94, 8)

	-- Bottom: 3 exact underlined clickable status counters (image-5.png!)
	local unreadMsgs = countUnreadMessages(self)
	local reqCount = #self._requests
	local notifCount = #self._notifications

	createUnderlinedLink(
		lcd,
		"NewMessagesLink",
		string.format("%d New Message(s)", unreadMsgs),
		68,
		118,
		unreadMsgs > 0,
		function()
			self._view = "inbox"
			self._inboxIndex = math.max(1, #self._messages)
			renderCurrentView(self)
		end
	)

	createUnderlinedLink(
		lcd,
		"FriendRequestsLink",
		string.format("%d Friend Request(s)", reqCount),
		68,
		138,
		reqCount > 0,
		function()
			self._view = "requests"
			renderCurrentView(self)
		end
	)

	createUnderlinedLink(
		lcd,
		"NotificationsLink",
		string.format("%d Notification(s)", notifCount),
		68,
		158,
		notifCount > 0,
		function()
			self._view = "notifications"
			renderCurrentView(self)
		end
	)
end

-- =========================================================================
-- VIEW 2: FRIENDS (Exact 1:1 match to image-6.png!)
-- =========================================================================
local function renderFriends(self: ConsoleWindowState)
	local lcd = self._lcdContent

	local scroll = Instance.new("ScrollingFrame")
	scroll.Name = "FriendsScroll"
	scroll.Size = UDim2.fromOffset(194, 156)
	scroll.Position = UDim2.fromOffset(10, 8)
	scroll.BackgroundTransparency = 1
	scroll.BorderSizePixel = 0
	scroll.ScrollBarThickness = 0
	scroll.CanvasSize = UDim2.fromOffset(0, 156)
	scroll:SetAttribute("ZOffset", 7)
	scroll.Parent = lcd

	local y = 2
	if #self._friends == 0 then
		-- Exact classic empty friends text from image-6.png!
		local emp = Instance.new("TextLabel")
		emp.Name = "EmptyFriendsText"
		emp.Size = UDim2.fromOffset(188, 64)
		emp.Position = UDim2.fromOffset(2, 2)
		emp.BackgroundTransparency = 1
		emp.Font = LCD_FONT
		emp.Text = "You have no Friends on your list.\nYou can send Friend Requests using\nthe 'search' button."
		emp.TextSize = 11
		emp.TextColor3 = LCD_WHITE
		emp.TextWrapped = true
		emp.TextXAlignment = Enum.TextXAlignment.Left
		emp.TextYAlignment = Enum.TextYAlignment.Top
		emp:SetAttribute("ZOffset", 8)
		emp.Parent = scroll
		y = 70
	else
		for idx, f in self._friends do
			local fid = f.userId
			local isChecked = (self._selectedFriendIds[fid] == true)

			-- Authentic `console_check_on` / `console_check_off` (11x11) multi-select checkbox!
			local chkBtn = Instance.new("TextButton")
			chkBtn.Name = "Chk_" .. tostring(fid)
			chkBtn.Size = UDim2.fromOffset(15, 17)
			chkBtn.Position = UDim2.fromOffset(2, y + 2)
			chkBtn.BackgroundTransparency = 1
			chkBtn.Text = ""
			chkBtn:SetAttribute("ZOffset", 8)
			chkBtn.Parent = scroll

			local chkImg = Instance.new("ImageLabel")
			chkImg.Size = UDim2.fromOffset(11, 11)
			chkImg.Position = UDim2.fromOffset(1, 3)
			chkImg.BackgroundTransparency = 1
			chkImg:SetAttribute("ZOffset", 9)
			RealV7SpriteCache.applySprite(chkImg, "ui_chrome", if isChecked then "console_check_on" else "console_check_off")
			chkImg.Parent = chkBtn

			chkBtn.MouseButton1Click:Connect(function()
				self._selectedFriendIds[fid] = not (self._selectedFriendIds[fid] == true)
				renderCurrentView(self)
			end)

			-- Real `console_buddy_head` (15x17, dimmed when offline!)
			local head = Instance.new("ImageLabel")
			head.Name = "Head_" .. tostring(fid)
			head.Size = UDim2.fromOffset(15, 17)
			head.Position = UDim2.fromOffset(18, y + 2)
			head.BackgroundTransparency = 1
			head.ImageTransparency = if f.online then 0 else 0.55
			head:SetAttribute("ZOffset", 8)
			RealV7SpriteCache.applySprite(head, "ui_chrome", "console_buddy_head")
			head.Parent = scroll

			-- Name + Online/Room status
			local nameLbl = Instance.new("TextLabel")
			nameLbl.Name = "Name_" .. tostring(fid)
			nameLbl.Size = UDim2.fromOffset(108, 14)
			nameLbl.Position = UDim2.fromOffset(37, y)
			nameLbl.BackgroundTransparency = 1
			nameLbl.Font = ClassicTheme.FontBold
			nameLbl.Text = f.name
			nameLbl.TextSize = 11
			nameLbl.TextColor3 = if f.online then LCD_WHITE else LCD_MUTED
			nameLbl.TextXAlignment = Enum.TextXAlignment.Left
			nameLbl.TextTruncate = Enum.TextTruncate.AtEnd
			nameLbl:SetAttribute("ZOffset", 8)
			nameLbl.Parent = scroll

			local statusTxt = if f.online
				then (if f.roomName ~= nil then ("In: " .. f.roomName) else "Hotel View")
				else "offline"
			local locLbl = Instance.new("TextLabel")
			locLbl.Name = "Loc_" .. tostring(fid)
			locLbl.Size = UDim2.fromOffset(110, 12)
			locLbl.Position = UDim2.fromOffset(37, y + 14)
			locLbl.BackgroundTransparency = 1
			locLbl.Font = LCD_FONT
			locLbl.Text = statusTxt
			locLbl.TextSize = 9
			locLbl.TextColor3 = if f.online then LCD_GREEN else LCD_MUTED
			locLbl.TextXAlignment = Enum.TextXAlignment.Left
			locLbl.TextTruncate = Enum.TextTruncate.AtEnd
			locLbl:SetAttribute("ZOffset", 8)
			locLbl.Parent = scroll

			y += 30
			if idx < #self._friends then
				createLcdDivider(scroll, "Div_" .. tostring(idx), 186, 2, y + 1, 8)
				y += 6
			end
		end
	end

	scroll.CanvasSize = UDim2.fromOffset(0, math.max(y + 6, 156))
	attachLcdScrollbar(lcd, scroll, 206, 8, 156, 9)

	-- Bottom action bar matching image-6.png pixel-for-pixel: `[?]`  `[Compose A Message]`  `[Remove]`
	local helpBox = createLcdBox(lcd, "MiniHelpBox", 15, 16, UDim2.fromOffset(16, 173), LCD_WHITE, 8)
	local helpBtn = Instance.new("TextButton")
	helpBtn.Name = "MiniHelp"
	helpBtn.Size = UDim2.fromScale(1, 1)
	helpBtn.BackgroundTransparency = 1
	helpBtn.Font = LCD_FONT
	helpBtn.Text = "?"
	helpBtn.TextSize = 11
	helpBtn.TextColor3 = LCD_WHITE
	helpBtn:SetAttribute("ZOffset", 9)
	helpBtn.Parent = helpBox
	helpBtn.MouseButton1Click:Connect(function()
		self._activeTab = "help"
		self._view = "help"
		renderCurrentView(self)
	end)

	local selCount = countSelectedFriends(self)
	local canCompose = (#self._friends > 0)
	local composeBtn = createLcdPillButton(
		lcd,
		"ComposeBtn",
		"Compose A Message",
		112,
		20,
		UDim2.fromOffset(38, 171),
		true,
		8
	)
	composeBtn.MouseButton1Click:Connect(function()
		local targets: { { userId: number, name: string } } = {}
		for _, f in self._friends do
			if self._selectedFriendIds[f.userId] == true then
				table.insert(targets, { userId = f.userId, name = f.name })
			end
		end
		if #targets == 0 and canCompose then
			table.insert(targets, { userId = self._friends[1].userId, name = self._friends[1].name })
		end
		if #targets == 0 then
			-- No friends yet: guide player to FIND tab seamlessly!
			self._activeTab = "find"
			self._view = "find"
			self._searchFeedback = "Search for a Habbo to add first!"
			renderCurrentView(self)
			return
		end
		self._composeTargets = targets
		self._view = "compose"
		renderCurrentView(self)
	end)

	local canRemove = (selCount > 0)
	local removeBtn = createLcdPillButton(
		lcd,
		"RemoveBtn",
		"Remove",
		52,
		20,
		UDim2.fromOffset(162, 171),
		canRemove,
		8
	)
	if canRemove then
		removeBtn.MouseButton1Click:Connect(function()
			for _, f in self._friends do
				if self._selectedFriendIds[f.userId] == true then
					self._selectedFriendIds[f.userId] = nil
					self._callbacks.onRemoveFriend(f.userId)
				end
			end
			renderCurrentView(self)
		end)
	end
end

-- =========================================================================
-- VIEW 3: FIND (Exact 1:1 match to image-7.png!)
-- =========================================================================
local function renderFind(self: ConsoleWindowState)
	local lcd = self._lcdContent

	-- Top Search Input Box (1px white outline, transparent scanlines!)
	local searchBoxFrame = createLcdBox(lcd, "SearchInputFrame", 132, 20, UDim2.fromOffset(14, 15), LCD_WHITE, 8)
	local searchInput = Instance.new("TextBox")
	searchInput.Name = "ConsoleSearchInput"
	searchInput.Size = UDim2.fromOffset(124, 16)
	searchInput.Position = UDim2.fromOffset(4, 2)
	searchInput.BackgroundTransparency = 1
	searchInput.BorderSizePixel = 0
	searchInput.Font = LCD_FONT
	searchInput.Text = self._searchQuery
	searchInput.PlaceholderText = ""
	searchInput.TextSize = 11
	searchInput.TextColor3 = LCD_WHITE
	searchInput.ClearTextOnFocus = false
	searchInput.TextXAlignment = Enum.TextXAlignment.Left
	searchInput:SetAttribute("ZOffset", 9)
	searchInput.Parent = searchBoxFrame

	local function runSearch()
		local q = string.gsub(searchInput.Text, "^%s*(.-)%s*$", "%1")
		self._searchQuery = q
		self._searchFeedback = ""
		if q == "" then
			self._searchPerformed = false
			self._searchResults = {}
			self._selectedSearchUserId = nil
			renderCurrentView(self)
			return
		end
		self._searchPerformed = true
		if self._callbacks.onSearchUsers ~= nil then
			self._callbacks.onSearchUsers(q)
		end
	end

	local searchBtn = createLcdPillButton(lcd, "SearchBtn", "Search", 48, 20, UDim2.fromOffset(158, 15), true, 8)
	searchBtn.MouseButton1Click:Connect(runSearch)
	searchInput.FocusLost:Connect(function(enterPressed: boolean)
		self._searchQuery = searchInput.Text
		if enterPressed then
			runSearch()
		end
	end)

	-- Middle Results Box (194x116 crisp 1px white outline + horizontal dashed divider right across middle, exact image-7.png!)
	local resBox = createLcdBox(lcd, "SearchResultBox", 194, 114, UDim2.fromOffset(14, 43), LCD_WHITE, 8)
	createLcdDivider(resBox, "FindSplitDivider", 190, 2, 62, 9)

	-- Find currently selected search match
	local selectedMatch: SearchMatch? = nil
	for _, m in self._searchResults do
		if m.userId == self._selectedSearchUserId then
			selectedMatch = m
			break
		end
	end
	if selectedMatch == nil and #self._searchResults > 0 then
		selectedMatch = self._searchResults[1]
		self._selectedSearchUserId = selectedMatch.userId
	end

	if selectedMatch ~= nil then
		-- Upper half of results frame: real Habbo head portrait + Name + Online/Room status!
		renderAvatarHeadPortrait(resBox, "FoundHead", 6, 6, selectedMatch.figure, selectedMatch.gender, 9)

		local fName = Instance.new("TextLabel")
		fName.Name = "FoundName"
		fName.Size = UDim2.fromOffset(128, 15)
		fName.Position = UDim2.fromOffset(58, 10)
		fName.BackgroundTransparency = 1
		fName.Font = ClassicTheme.FontBold
		fName.Text = selectedMatch.name
		fName.TextSize = 11
		fName.TextColor3 = LCD_WHITE
		fName.TextXAlignment = Enum.TextXAlignment.Left
		fName.TextTruncate = Enum.TextTruncate.AtEnd
		fName:SetAttribute("ZOffset", 9)
		fName.Parent = resBox

		local statusStr = if selectedMatch.online
			then (if selectedMatch.roomName ~= nil then ("In: " .. selectedMatch.roomName) else "Online (Hotel View)")
			else "Offline"
		local fStatus = Instance.new("TextLabel")
		fStatus.Name = "FoundStatus"
		fStatus.Size = UDim2.fromOffset(128, 14)
		fStatus.Position = UDim2.fromOffset(58, 27)
		fStatus.BackgroundTransparency = 1
		fStatus.Font = LCD_FONT
		fStatus.Text = statusStr
		fStatus.TextSize = 10
		fStatus.TextColor3 = if selectedMatch.online then LCD_GREEN else LCD_MUTED
		fStatus.TextXAlignment = Enum.TextXAlignment.Left
		fStatus.TextTruncate = Enum.TextTruncate.AtEnd
		fStatus:SetAttribute("ZOffset", 9)
		fStatus.Parent = resBox

		local friendNote = if selectedMatch.isFriend then "(Already on Friends list)" else ""
		if friendNote ~= "" then
			local fnLbl = Instance.new("TextLabel")
			fnLbl.Size = UDim2.fromOffset(128, 12)
			fnLbl.Position = UDim2.fromOffset(58, 43)
			fnLbl.BackgroundTransparency = 1
			fnLbl.Font = LCD_FONT
			fnLbl.Text = friendNote
			fnLbl.TextSize = 9
			fnLbl.TextColor3 = LCD_GOLD
			fnLbl.TextXAlignment = Enum.TextXAlignment.Left
			fnLbl:SetAttribute("ZOffset", 9)
			fnLbl.Parent = resBox
		end

		-- Lower half of results frame: Motto + clickable switcher if multiple matches!
		local mottoTxt = if selectedMatch.motto ~= "" then selectedMatch.motto else "No motto set."
		local fMotto = Instance.new("TextLabel")
		fMotto.Name = "FoundMotto"
		fMotto.Size = UDim2.fromOffset(182, 24)
		fMotto.Position = UDim2.fromOffset(6, 67)
		fMotto.BackgroundTransparency = 1
		fMotto.Font = LCD_FONT
		fMotto.Text = mottoTxt
		fMotto.TextSize = 10
		fMotto.TextColor3 = LCD_WHITE
		fMotto.TextWrapped = true
		fMotto.TextXAlignment = Enum.TextXAlignment.Left
		fMotto.TextYAlignment = Enum.TextYAlignment.Top
		fMotto:SetAttribute("ZOffset", 9)
		fMotto.Parent = resBox

		if #self._searchResults > 1 then
			local mx = 6
			for idx, m in self._searchResults do
				if idx > 3 then
					break
				end
				local active = (m.userId == selectedMatch.userId)
				local chip = createLcdPillButton(resBox, "Hit_" .. tostring(idx), m.name, 58, 16, UDim2.fromOffset(mx, 93), active, 9)
				chip.Active = true
				chip.MouseButton1Click:Connect(function()
					self._selectedSearchUserId = m.userId
					renderCurrentView(self)
				end)
				mx += 61
			end
		elseif self._searchFeedback ~= "" then
			local fb = Instance.new("TextLabel")
			fb.Size = UDim2.fromOffset(182, 14)
			fb.Position = UDim2.fromOffset(6, 94)
			fb.BackgroundTransparency = 1
			fb.Font = LCD_FONT
			fb.Text = self._searchFeedback
			fb.TextSize = 10
			fb.TextColor3 = LCD_GOLD
			fb.TextXAlignment = Enum.TextXAlignment.Left
			fb:SetAttribute("ZOffset", 9)
			fb.Parent = resBox
		end
	elseif self._searchPerformed then
		local noRes = Instance.new("TextLabel")
		noRes.Name = "NoResultsText"
		noRes.Size = UDim2.fromOffset(180, 40)
		noRes.Position = UDim2.fromOffset(8, 12)
		noRes.BackgroundTransparency = 1
		noRes.Font = LCD_FONT
		noRes.Text = string.format("No Habbo named '%s' found.", self._searchQuery)
		noRes.TextSize = 11
		noRes.TextColor3 = LCD_WHITE
		noRes.TextWrapped = true
		noRes.TextXAlignment = Enum.TextXAlignment.Left
		noRes.TextYAlignment = Enum.TextYAlignment.Top
		noRes:SetAttribute("ZOffset", 9)
		noRes.Parent = resBox
	elseif self._searchFeedback ~= "" then
		local fb = Instance.new("TextLabel")
		fb.Size = UDim2.fromOffset(180, 36)
		fb.Position = UDim2.fromOffset(8, 12)
		fb.BackgroundTransparency = 1
		fb.Font = LCD_FONT
		fb.Text = self._searchFeedback
		fb.TextSize = 10
		fb.TextColor3 = LCD_GOLD
		fb.TextWrapped = true
		fb.TextXAlignment = Enum.TextXAlignment.Left
		fb.TextYAlignment = Enum.TextYAlignment.Top
		fb:SetAttribute("ZOffset", 9)
		fb.Parent = resBox
	end

	-- Bottom button: `[Ask To Become A Friend]` (disabled grey until a non-friend Habbo is selected, exact image-7.png!)
	local canAsk = (selectedMatch ~= nil and not selectedMatch.isFriend)
	local askBtn = createLcdPillButton(
		lcd,
		"AskFriendBtn",
		"Ask To Become A Friend",
		136,
		20,
		UDim2.fromOffset(14, 166),
		canAsk,
		8
	)
	if canAsk and selectedMatch ~= nil then
		local targetId = selectedMatch.userId
		local targetName = selectedMatch.name
		askBtn.MouseButton1Click:Connect(function()
			if self._callbacks.onAddFriend ~= nil then
				self._callbacks.onAddFriend(targetId, targetName)
			end
			self._searchFeedback = "Friend Request sent to " .. targetName .. "!"
			table.insert(self._notifications, "Sent Friend Request to " .. targetName .. ".")
			renderCurrentView(self)
		end)
	end
end

-- =========================================================================
-- VIEW 4: HELP (Exact 1:1 match to image-8.png!)
-- =========================================================================
local function renderHelp(self: ConsoleWindowState)
	local lcd = self._lcdContent

	local hdr = Instance.new("TextLabel")
	hdr.Name = "HelpHeader"
	hdr.Size = UDim2.fromOffset(196, 16)
	hdr.Position = UDim2.fromOffset(14, 14)
	hdr.BackgroundTransparency = 1
	hdr.Font = ClassicTheme.FontBold
	hdr.Text = "Habbo Console Help"
	hdr.TextSize = 12
	hdr.TextColor3 = LCD_WHITE
	hdr.TextXAlignment = Enum.TextXAlignment.Left
	hdr:SetAttribute("ZOffset", 8)
	hdr.Parent = lcd

	-- Crisp 1px white-outlined scrollable help box with 13px pixel scrollbar flush on right (exact image-8.png!)
	local helpBox = createLcdBox(lcd, "HelpTextBox", 196, 140, UDim2.fromOffset(14, 36), LCD_WHITE, 8)

	local scroll = Instance.new("ScrollingFrame")
	scroll.Name = "HelpScroll"
	scroll.Size = UDim2.fromOffset(176, 132)
	scroll.Position = UDim2.fromOffset(5, 4)
	scroll.BackgroundTransparency = 1
	scroll.BorderSizePixel = 0
	scroll.ScrollBarThickness = 0
	scroll.CanvasSize = UDim2.fromOffset(0, 270)
	scroll:SetAttribute("ZOffset", 9)
	scroll.Parent = helpBox

	local bodyTxt = Instance.new("TextLabel")
	bodyTxt.Name = "HelpBodyText"
	bodyTxt.Size = UDim2.fromOffset(172, 260)
	bodyTxt.Position = UDim2.fromOffset(0, 0)
	bodyTxt.BackgroundTransparency = 1
	bodyTxt.Font = LCD_FONT
	bodyTxt.Text = "You can use the Habbo Console\n"
		.. "to keep in constant contact with\n"
		.. "your friends using instant\n"
		.. "messages.\n\n"
		.. "MY INFO:\n"
		.. "Edit your personal motto and\n"
		.. "read New Messages, Friend\n"
		.. "Requests and Notifications.\n\n"
		.. "FRIENDS:\n"
		.. "Tick friends to Compose A\n"
		.. "Message, or Remove them.\n\n"
		.. "FIND:\n"
		.. "Search for Habbos by name and\n"
		.. "Ask To Become A Friend."
	bodyTxt.TextSize = 11
	bodyTxt.TextColor3 = LCD_WHITE
	bodyTxt.TextWrapped = true
	bodyTxt.TextXAlignment = Enum.TextXAlignment.Left
	bodyTxt.TextYAlignment = Enum.TextYAlignment.Top
	bodyTxt:SetAttribute("ZOffset", 10)
	bodyTxt.Parent = scroll

	attachLcdScrollbar(helpBox, scroll, 183, 0, 140, 10)
end

-- =========================================================================
-- SUB-VIEW 5: INBOX / READ MESSAGES (from MY INFO -> "N New Message(s)")
-- =========================================================================
local function renderInbox(self: ConsoleWindowState)
	local lcd = self._lcdContent

	local hdr = Instance.new("TextLabel")
	hdr.Size = UDim2.fromOffset(196, 15)
	hdr.Position = UDim2.fromOffset(14, 10)
	hdr.BackgroundTransparency = 1
	hdr.Font = ClassicTheme.FontBold
	hdr.Text = string.format("Inbox (%d message%s)", #self._messages, if #self._messages == 1 then "" else "s")
	hdr.TextSize = 11
	hdr.TextColor3 = LCD_GOLD
	hdr.TextXAlignment = Enum.TextXAlignment.Left
	hdr:SetAttribute("ZOffset", 8)
	hdr.Parent = lcd

	if #self._messages == 0 then
		local box = createLcdBox(lcd, "InboxEmptyBox", 196, 126, UDim2.fromOffset(14, 30), LCD_WHITE, 8)
		local emp = Instance.new("TextLabel")
		emp.Size = UDim2.fromOffset(184, 60)
		emp.Position = UDim2.fromOffset(6, 8)
		emp.BackgroundTransparency = 1
		emp.Font = LCD_FONT
		emp.Text = "You have no messages.\n\nGo to FRIENDS and press\n'Compose A Message' to write!"
		emp.TextSize = 11
		emp.TextColor3 = LCD_WHITE
		emp.TextWrapped = true
		emp.TextXAlignment = Enum.TextXAlignment.Left
		emp.TextYAlignment = Enum.TextYAlignment.Top
		emp:SetAttribute("ZOffset", 9)
		emp.Parent = box

		local backBtn = createLcdPillButton(lcd, "InboxBack", "Back", 54, 20, UDim2.fromOffset(14, 166), true, 8)
		backBtn.MouseButton1Click:Connect(function()
			self._view = "myinfo"
			renderCurrentView(self)
		end)
		return
	end

	local idx = math.clamp(self._inboxIndex, 1, #self._messages)
	self._inboxIndex = idx
	local msg = self._messages[idx]
	msg.read = true

	local fromLbl = Instance.new("TextLabel")
	fromLbl.Size = UDim2.fromOffset(196, 14)
	fromLbl.Position = UDim2.fromOffset(14, 27)
	fromLbl.BackgroundTransparency = 1
	fromLbl.Font = LCD_FONT
	fromLbl.Text = string.format("From: %s  (%d/%d)", msg.fromName, idx, #self._messages)
	fromLbl.TextSize = 10
	fromLbl.TextColor3 = LCD_WHITE
	fromLbl.TextXAlignment = Enum.TextXAlignment.Left
	fromLbl:SetAttribute("ZOffset", 8)
	fromLbl.Parent = lcd

	local msgBox = createLcdBox(lcd, "InboxMsgBox", 196, 110, UDim2.fromOffset(14, 44), LCD_WHITE, 8)
	local msgTxt = Instance.new("TextLabel")
	msgTxt.Size = UDim2.fromOffset(184, 100)
	msgTxt.Position = UDim2.fromOffset(6, 5)
	msgTxt.BackgroundTransparency = 1
	msgTxt.Font = LCD_FONT
	msgTxt.Text = msg.text
	msgTxt.TextSize = 11
	msgTxt.TextColor3 = LCD_WHITE
	msgTxt.TextWrapped = true
	msgTxt.TextXAlignment = Enum.TextXAlignment.Left
	msgTxt.TextYAlignment = Enum.TextYAlignment.Top
	msgTxt:SetAttribute("ZOffset", 9)
	msgTxt.Parent = msgBox

	local replyBtn = createLcdPillButton(lcd, "ReplyBtn", "Reply", 46, 20, UDim2.fromOffset(14, 164), true, 8)
	replyBtn.MouseButton1Click:Connect(function()
		self._composeTargets = { { userId = msg.fromUserId, name = msg.fromName } }
		self._view = "compose"
		renderCurrentView(self)
	end)

	local delBtn = createLcdPillButton(lcd, "DeleteMsgBtn", "Delete", 48, 20, UDim2.fromOffset(64, 164), true, 8)
	delBtn.MouseButton1Click:Connect(function()
		table.remove(self._messages, idx)
		self._inboxIndex = math.max(1, math.min(idx, #self._messages))
		renderCurrentView(self)
	end)

	local prevBtn = createLcdPillButton(lcd, "PrevMsg", "<", 20, 20, UDim2.fromOffset(116, 164), idx > 1, 8)
	if idx > 1 then
		prevBtn.MouseButton1Click:Connect(function()
			self._inboxIndex = idx - 1
			renderCurrentView(self)
		end)
	end

	local nextBtn = createLcdPillButton(lcd, "NextMsg", ">", 20, 20, UDim2.fromOffset(139, 164), idx < #self._messages, 8)
	if idx < #self._messages then
		nextBtn.MouseButton1Click:Connect(function()
			self._inboxIndex = idx + 1
			renderCurrentView(self)
		end)
	end

	local backBtn = createLcdPillButton(lcd, "InboxBack", "Back", 46, 20, UDim2.fromOffset(164, 164), true, 8)
	backBtn.MouseButton1Click:Connect(function()
		self._view = "myinfo"
		renderCurrentView(self)
	end)
end

-- =========================================================================
-- SUB-VIEW 6: COMPOSE MESSAGE (from FRIENDS -> [Compose A Message] or Inbox Reply)
-- =========================================================================
local function renderCompose(self: ConsoleWindowState)
	local lcd = self._lcdContent

	local names: { string } = {}
	for _, t in self._composeTargets do
		table.insert(names, t.name)
	end
	local toHeader = Instance.new("TextLabel")
	toHeader.Name = "ComposeToLabel"
	toHeader.Size = UDim2.fromOffset(196, 16)
	toHeader.Position = UDim2.fromOffset(14, 12)
	toHeader.BackgroundTransparency = 1
	toHeader.Font = ClassicTheme.FontBold
	toHeader.Text = "To: " .. (if #names > 0 then table.concat(names, ", ") else "(none)")
	toHeader.TextSize = 11
	toHeader.TextColor3 = LCD_GOLD
	toHeader.TextXAlignment = Enum.TextXAlignment.Left
	toHeader.TextTruncate = Enum.TextTruncate.AtEnd
	toHeader:SetAttribute("ZOffset", 8)
	toHeader.Parent = lcd

	local box = createLcdBox(lcd, "ComposeTextBoxFrame", 196, 124, UDim2.fromOffset(14, 32), LCD_WHITE, 8)
	local input = Instance.new("TextBox")
	input.Name = "ComposeInput"
	input.Size = UDim2.fromOffset(186, 114)
	input.Position = UDim2.fromOffset(5, 5)
	input.BackgroundTransparency = 1
	input.BorderSizePixel = 0
	input.Font = LCD_FONT
	input.Text = self._composeDraft
	input.PlaceholderText = "Type your instant message..."
	input.TextSize = 11
	input.TextColor3 = LCD_WHITE
	input.TextWrapped = true
	input.ClearTextOnFocus = false
	input.TextXAlignment = Enum.TextXAlignment.Left
	input.TextYAlignment = Enum.TextYAlignment.Top
	input:SetAttribute("ZOffset", 9)
	input.Parent = box

	local function doSend()
		local txt = string.gsub(input.Text, "^%s*(.-)%s*$", "%1")
		if txt == "" or #self._composeTargets == 0 then
			return
		end
		for _, t in self._composeTargets do
			self._callbacks.onSendPM(t.userId, txt)
		end
		self._composeDraft = ""
		table.insert(self._notifications, "Message sent to " .. table.concat(names, ", ") .. ".")
		self._view = "friends"
		self._activeTab = "friends"
		renderCurrentView(self)
	end

	local sendBtn = createLcdPillButton(lcd, "SendPmBtn", "Send", 64, 20, UDim2.fromOffset(14, 166), #self._composeTargets > 0, 8)
	if #self._composeTargets > 0 then
		sendBtn.MouseButton1Click:Connect(doSend)
	end

	local cancelBtn = createLcdPillButton(lcd, "CancelPmBtn", "Cancel", 64, 20, UDim2.fromOffset(146, 166), true, 8)
	cancelBtn.MouseButton1Click:Connect(function()
		self._composeDraft = ""
		self._view = "friends"
		self._activeTab = "friends"
		renderCurrentView(self)
	end)
end

-- =========================================================================
-- SUB-VIEW 7: INCOMING FRIEND REQUESTS (from MY INFO -> "N Friend Request(s)")
-- =========================================================================
local function renderRequests(self: ConsoleWindowState)
	local lcd = self._lcdContent

	local hdr = Instance.new("TextLabel")
	hdr.Size = UDim2.fromOffset(196, 15)
	hdr.Position = UDim2.fromOffset(14, 10)
	hdr.BackgroundTransparency = 1
	hdr.Font = ClassicTheme.FontBold
	hdr.Text = string.format("Friend Requests (%d)", #self._requests)
	hdr.TextSize = 11
	hdr.TextColor3 = LCD_GOLD
	hdr.TextXAlignment = Enum.TextXAlignment.Left
	hdr:SetAttribute("ZOffset", 8)
	hdr.Parent = lcd

	local scroll = Instance.new("ScrollingFrame")
	scroll.Name = "RequestsScroll"
	scroll.Size = UDim2.fromOffset(186, 128)
	scroll.Position = UDim2.fromOffset(14, 28)
	scroll.BackgroundTransparency = 1
	scroll.BorderSizePixel = 0
	scroll.ScrollBarThickness = 0
	scroll:SetAttribute("ZOffset", 8)
	scroll.Parent = lcd

	local y = 2
	if #self._requests == 0 then
		local emp = Instance.new("TextLabel")
		emp.Size = UDim2.fromOffset(180, 44)
		emp.Position = UDim2.fromOffset(2, 6)
		emp.BackgroundTransparency = 1
		emp.Font = LCD_FONT
		emp.Text = "You have no pending\nFriend Requests."
		emp.TextSize = 11
		emp.TextColor3 = LCD_WHITE
		emp.TextWrapped = true
		emp.TextXAlignment = Enum.TextXAlignment.Left
		emp.TextYAlignment = Enum.TextYAlignment.Top
		emp:SetAttribute("ZOffset", 9)
		emp.Parent = scroll
		y = 50
	else
		for idx, req in self._requests do
			local rid = req.fromUserId
			local rName = Instance.new("TextLabel")
			rName.Size = UDim2.fromOffset(180, 14)
			rName.Position = UDim2.fromOffset(2, y)
			rName.BackgroundTransparency = 1
			rName.Font = ClassicTheme.FontBold
			rName.Text = req.fromName .. " asks to be friends"
			rName.TextSize = 10
			rName.TextColor3 = LCD_WHITE
			rName.TextXAlignment = Enum.TextXAlignment.Left
			rName.TextTruncate = Enum.TextTruncate.AtEnd
			rName:SetAttribute("ZOffset", 9)
			rName.Parent = scroll

			local accBtn = createLcdPillButton(scroll, "Acc_" .. tostring(rid), "Accept", 56, 17, UDim2.fromOffset(2, y + 16), true, 9)
			accBtn.MouseButton1Click:Connect(function()
				self._callbacks.onRespondRequest(rid, true)
			end)

			local decBtn = createLcdPillButton(scroll, "Dec_" .. tostring(rid), "Decline", 56, 17, UDim2.fromOffset(64, y + 16), true, 9)
			decBtn.MouseButton1Click:Connect(function()
				self._callbacks.onRespondRequest(rid, false)
			end)

			y += 38
			if idx < #self._requests then
				createLcdDivider(scroll, "ReqDiv_" .. tostring(idx), 180, 2, y, 9)
				y += 6
			end
		end
	end

	scroll.CanvasSize = UDim2.fromOffset(0, math.max(y + 6, 128))
	attachLcdScrollbar(lcd, scroll, 204, 28, 128, 9)

	local backBtn = createLcdPillButton(lcd, "ReqBackBtn", "Back", 54, 20, UDim2.fromOffset(14, 166), true, 8)
	backBtn.MouseButton1Click:Connect(function()
		self._view = "myinfo"
		renderCurrentView(self)
	end)
end

-- =========================================================================
-- SUB-VIEW 8: NOTIFICATIONS (from MY INFO -> "N Notification(s)")
-- =========================================================================
local function renderNotifications(self: ConsoleWindowState)
	local lcd = self._lcdContent

	local hdr = Instance.new("TextLabel")
	hdr.Size = UDim2.fromOffset(196, 15)
	hdr.Position = UDim2.fromOffset(14, 10)
	hdr.BackgroundTransparency = 1
	hdr.Font = ClassicTheme.FontBold
	hdr.Text = string.format("Notifications (%d)", #self._notifications)
	hdr.TextSize = 11
	hdr.TextColor3 = LCD_GOLD
	hdr.TextXAlignment = Enum.TextXAlignment.Left
	hdr:SetAttribute("ZOffset", 8)
	hdr.Parent = lcd

	local scroll = Instance.new("ScrollingFrame")
	scroll.Name = "NotifScroll"
	scroll.Size = UDim2.fromOffset(186, 128)
	scroll.Position = UDim2.fromOffset(14, 28)
	scroll.BackgroundTransparency = 1
	scroll.BorderSizePixel = 0
	scroll.ScrollBarThickness = 0
	scroll:SetAttribute("ZOffset", 8)
	scroll.Parent = lcd

	local y = 2
	if #self._notifications == 0 then
		local emp = Instance.new("TextLabel")
		emp.Size = UDim2.fromOffset(180, 44)
		emp.Position = UDim2.fromOffset(2, 6)
		emp.BackgroundTransparency = 1
		emp.Font = LCD_FONT
		emp.Text = "No new notifications."
		emp.TextSize = 11
		emp.TextColor3 = LCD_WHITE
		emp.TextXAlignment = Enum.TextXAlignment.Left
		emp.TextYAlignment = Enum.TextYAlignment.Top
		emp:SetAttribute("ZOffset", 9)
		emp.Parent = scroll
		y = 50
	else
		for idx = #self._notifications, 1, -1 do
			local line = Instance.new("TextLabel")
			line.Size = UDim2.fromOffset(180, 26)
			line.Position = UDim2.fromOffset(2, y)
			line.BackgroundTransparency = 1
			line.Font = LCD_FONT
			line.Text = self._notifications[idx]
			line.TextSize = 10
			line.TextColor3 = LCD_WHITE
			line.TextWrapped = true
			line.TextXAlignment = Enum.TextXAlignment.Left
			line.TextYAlignment = Enum.TextYAlignment.Top
			line:SetAttribute("ZOffset", 9)
			line.Parent = scroll
			y += 28
			if idx > 1 then
				createLcdDivider(scroll, "NDiv_" .. tostring(idx), 180, 2, y, 9)
				y += 5
			end
		end
	end

	scroll.CanvasSize = UDim2.fromOffset(0, math.max(y + 6, 128))
	attachLcdScrollbar(lcd, scroll, 204, 28, 128, 9)

	local clearBtn = createLcdPillButton(lcd, "ClearNotifBtn", "Clear", 54, 20, UDim2.fromOffset(14, 166), #self._notifications > 0, 8)
	if #self._notifications > 0 then
		clearBtn.MouseButton1Click:Connect(function()
			self._notifications = {}
			renderCurrentView(self)
		end)
	end

	local backBtn = createLcdPillButton(lcd, "NotifBackBtn", "Back", 54, 20, UDim2.fromOffset(156, 166), true, 8)
	backBtn.MouseButton1Click:Connect(function()
		self._view = "myinfo"
		renderCurrentView(self)
	end)
end

renderCurrentView = function(self: ConsoleWindowState)
	for _, child in self._lcdContent:GetChildren() do
		child:Destroy()
	end

	-- Update the 4 authentic hardware PDA bottom buttons (up vs pressed-down state!)
	for tabId, sprites in TAB_SPRITES do
		local img = self._tabImgs[tabId]
		if img ~= nil then
			RealV7SpriteCache.applySprite(img, "ui_chrome", if self._activeTab == tabId then sprites.down else sprites.up)
		end
	end

	local unreadMsgs = countUnreadMessages(self)
	local reqCount = #self._requests
	self._reqBadge.Visible = (reqCount > 0)
	self._reqBadge.Text = tostring(math.min(99, reqCount))
	self._msgBadge.Visible = (unreadMsgs > 0)
	self._msgBadge.Text = tostring(math.min(99, unreadMsgs))

	if self._view == "myinfo" then
		renderMyInfo(self)
	elseif self._view == "friends" then
		renderFriends(self)
	elseif self._view == "find" then
		renderFind(self)
	elseif self._view == "help" then
		renderHelp(self)
	elseif self._view == "inbox" then
		renderInbox(self)
	elseif self._view == "compose" then
		renderCompose(self)
	elseif self._view == "requests" then
		renderRequests(self)
	elseif self._view == "notifications" then
		renderNotifications(self)
	end
end

function ConsoleWindow.new(
	wm: WindowManager.WindowManagerInstance,
	callbacks: ConsoleCallbacks
): ConsoleWindowInstance
	-- Exact hh_messenger.cst chassis size matching image-5..8: 256 x 298!
	local win = wm:createCustomWindow("console", 256, 298, 36, 54)
	local body = win.body

	-- Authentic +4px 30% rounded drop shadow
	local shR = Instance.new("Frame")
	shR.Size = UDim2.new(0, 6, 1, -14)
	shR.Position = UDim2.new(1, -2, 0, 12)
	shR.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
	shR.BackgroundTransparency = 0.70
	shR.BorderSizePixel = 0
	shR:SetAttribute("ZOffset", 0)
	shR.Parent = body

	local shB = Instance.new("Frame")
	shB.Size = UDim2.new(1, -14, 0, 6)
	shB.Position = UDim2.new(0, 12, 1, -2)
	shB.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
	shB.BackgroundTransparency = 0.70
	shB.BorderSizePixel = 0
	shB:SetAttribute("ZOffset", 0)
	shB.Parent = body

	for _, sc in {
		{ k = "shadow_tr", p = UDim2.new(1, -7, 0, 4) },
		{ k = "shadow_bl", p = UDim2.new(0, 4, 1, -7) },
		{ k = "shadow_br", p = UDim2.new(1, -7, 1, -7) },
	} do
		local cImg = Instance.new("ImageLabel")
		cImg.Size = UDim2.fromOffset(11, 11)
		cImg.Position = sc.p
		cImg.BackgroundTransparency = 1
		cImg.ImageTransparency = 0.70
		cImg:SetAttribute("ZOffset", 0)
		RealV7SpriteCache.applySprite(cImg, "ui_chrome", sc.k)
		cImg.Parent = body
	end

	-- TRUE 9-slice stepped-pixel rounded golden-yellow PDA chassis (`con_win_*`)
	local shell = Instance.new("Frame")
	shell.Name = "YellowChassis"
	shell.Size = UDim2.fromScale(1, 1)
	shell.BackgroundTransparency = 1
	shell.BorderSizePixel = 0
	shell:SetAttribute("ZOffset", 1)
	shell.Parent = body

	local yellowFill = Instance.new("Frame")
	yellowFill.Size = UDim2.new(1, -20, 1, -20)
	yellowFill.Position = UDim2.fromOffset(10, 10)
	yellowFill.BackgroundColor3 = ClassicTheme.Colors.ConsoleYellow
	yellowFill.BorderSizePixel = 0
	yellowFill:SetAttribute("ZOffset", 1)
	yellowFill.Parent = shell

	local function addConSlice(sName: string, key: string, sz: UDim2, pos: UDim2, stretch: boolean)
		local img = Instance.new("ImageLabel")
		img.Name = sName
		img.Size = sz
		img.Position = pos
		img.BackgroundTransparency = 1
		img:SetAttribute("ZOffset", 2)
		RealV7SpriteCache.applySprite(img, "ui_chrome", key)
		if stretch then
			img.ScaleType = Enum.ScaleType.Stretch
		end
		img.Parent = shell
	end
	addConSlice("ConTL", "con_win_tl", UDim2.fromOffset(11, 11), UDim2.fromOffset(0, 0), false)
	addConSlice("ConTM", "con_win_tm", UDim2.new(1, -22, 0, 12), UDim2.fromOffset(11, 0), true)
	addConSlice("ConTR", "con_win_tr", UDim2.fromOffset(11, 11), UDim2.new(1, -11, 0, 0), false)
	addConSlice("ConML", "con_win_ml", UDim2.new(0, 12, 1, -22), UDim2.fromOffset(0, 11), true)
	addConSlice("ConMR", "con_win_mr", UDim2.new(0, 12, 1, -22), UDim2.new(1, -12, 0, 11), true)
	addConSlice("ConBL", "con_win_bl", UDim2.fromOffset(11, 11), UDim2.new(0, 0, 1, -11), false)
	addConSlice("ConBM", "con_win_bm", UDim2.new(1, -22, 0, 12), UDim2.new(0, 11, 1, -12), true)
	addConSlice("ConBR", "con_win_br", UDim2.fromOffset(11, 11), UDim2.new(1, -11, 1, -11), false)

	-- Yellow Dotted Title Bar (`con_grid_tl/tm/tr` + `"Habbo Console"` + `con_close_up`)
	local titleBar = Instance.new("Frame")
	titleBar.Name = "ConsoleTitleBar"
	titleBar.Size = UDim2.new(1, -2, 0, 22)
	titleBar.Position = UDim2.fromOffset(1, 2)
	titleBar.BackgroundTransparency = 1
	titleBar.Active = true
	titleBar:SetAttribute("ZOffset", 3)
	titleBar.Parent = shell
	win:attachDragHandle(titleBar)

	local gL = Instance.new("ImageLabel")
	gL.Size = UDim2.fromOffset(16, 17)
	gL.Position = UDim2.fromOffset(3, 2)
	gL.BackgroundTransparency = 1
	gL:SetAttribute("ZOffset", 3)
	RealV7SpriteCache.applySprite(gL, "ui_chrome", "con_grid_tl")
	gL.Parent = titleBar

	local gM = Instance.new("ImageLabel")
	gM.Size = UDim2.fromOffset(216, 17)
	gM.Position = UDim2.fromOffset(19, 2)
	gM.BackgroundTransparency = 1
	gM:SetAttribute("ZOffset", 3)
	local conTile = RealV7SpriteCache.getRect("ui_chrome", "con_grid_tm_tile")
	if conTile ~= nil then
		RealV7SpriteCache.applyAtlasRect(gM, "ui_chrome", conTile.x, conTile.y, 216, 17)
	else
		RealV7SpriteCache.applySprite(gM, "ui_chrome", "con_grid_tm")
	end
	gM.Parent = titleBar

	local gR = Instance.new("ImageLabel")
	gR.Size = UDim2.fromOffset(17, 17)
	gR.Position = UDim2.fromOffset(235, 2)
	gR.BackgroundTransparency = 1
	gR:SetAttribute("ZOffset", 3)
	RealV7SpriteCache.applySprite(gR, "ui_chrome", "con_grid_tr")
	gR.Parent = titleBar

	local titlePill = Instance.new("Frame")
	titlePill.Size = UDim2.fromOffset(102, 15)
	titlePill.Position = UDim2.new(0.5, -51, 0, 3)
	titlePill.BackgroundColor3 = ClassicTheme.Colors.ConsoleYellow
	titlePill.BorderSizePixel = 0
	titlePill:SetAttribute("ZOffset", 4)
	titlePill.Parent = titleBar

	local titleLbl = ClassicTheme.createLabel(
		titlePill,
		"Title",
		"Habbo Console",
		UDim2.fromScale(1, 1),
		UDim2.fromOffset(0, 0),
		11,
		true,
		ClassicTheme.Colors.ConsoleTitleText,
		Enum.TextXAlignment.Center
	)
	titleLbl:SetAttribute("ZOffset", 5)

	local closeBtn = Instance.new("TextButton")
	closeBtn.Name = "CloseBtn"
	closeBtn.Text = ""
	closeBtn.Size = UDim2.fromOffset(15, 15)
	closeBtn.Position = UDim2.new(1, -21, 0, 3)
	closeBtn.BackgroundTransparency = 1
	closeBtn.BorderSizePixel = 0
	closeBtn:SetAttribute("ZOffset", 6)
	closeBtn.Parent = titleBar

	local closeImg = Instance.new("ImageLabel")
	closeImg.Size = UDim2.fromOffset(13, 13)
	closeImg.Position = UDim2.fromOffset(1, 1)
	closeImg.BackgroundTransparency = 1
	closeImg:SetAttribute("ZOffset", 7)
	RealV7SpriteCache.applySprite(closeImg, "ui_chrome", "con_close_up")
	closeImg.Parent = closeBtn
	closeBtn.MouseButton1Click:Connect(function()
		win:hide()
	end)

	-- =========================================================================
	-- REAL DARK CHARCOAL SCANLINE LCD SCREEN (`console_screen_l/m/r`, 235x208)
	-- =========================================================================
	local lcdWrap = Instance.new("Frame")
	lcdWrap.Name = "LcdScreen"
	lcdWrap.Size = UDim2.fromOffset(235, 208)
	lcdWrap.Position = UDim2.fromOffset(10, 26)
	lcdWrap.BackgroundTransparency = 1
	lcdWrap:SetAttribute("ZOffset", 3)
	lcdWrap.Parent = shell

	local scrL = Instance.new("ImageLabel")
	scrL.Size = UDim2.fromOffset(10, 208)
	scrL.Position = UDim2.fromOffset(0, 0)
	scrL.BackgroundTransparency = 1
	scrL:SetAttribute("ZOffset", 4)
	RealV7SpriteCache.applySprite(scrL, "ui_chrome", "console_screen_l")
	scrL.Parent = lcdWrap

	local scrM = Instance.new("ImageLabel")
	scrM.Size = UDim2.fromOffset(215, 208)
	scrM.Position = UDim2.fromOffset(10, 0)
	scrM.BackgroundTransparency = 1
	scrM.ScaleType = Enum.ScaleType.Stretch
	scrM:SetAttribute("ZOffset", 4)
	RealV7SpriteCache.applySprite(scrM, "ui_chrome", "console_screen_m")
	scrM.Parent = lcdWrap

	local scrR = Instance.new("ImageLabel")
	scrR.Size = UDim2.fromOffset(10, 208)
	scrR.Position = UDim2.fromOffset(225, 0)
	scrR.BackgroundTransparency = 1
	scrR:SetAttribute("ZOffset", 4)
	RealV7SpriteCache.applySprite(scrR, "ui_chrome", "console_screen_r")
	scrR.Parent = lcdWrap

	-- Inner active LCD canvas (225x198 inside the rounded black bezel!)
	local lcdContent = Instance.new("Frame")
	lcdContent.Name = "LcdContent"
	lcdContent.Size = UDim2.fromOffset(225, 198)
	lcdContent.Position = UDim2.fromOffset(5, 5)
	lcdContent.BackgroundTransparency = 1
	lcdContent.BorderSizePixel = 0
	lcdContent:SetAttribute("ZOffset", 6)
	lcdContent.Parent = lcdWrap

	-- =========================================================================
	-- 4 REAL ICONIC YELLOW PDA BOTTOM TABS (`mes_1_up/down` .. `mes_4_up/down`!)
	-- Exact layout matching image-5..8: [MY INFO] [FRIENDS] [FIND] [HELP]
	-- =========================================================================
	local tabImgs: { [ConsoleTab]: ImageLabel } = {}
	local tabDefs: { { id: ConsoleTab, x: number, w: number } } = {
		{ id = "myinfo", x = 31, w = 47 },
		{ id = "friends", x = 78, w = 48 },
		{ id = "find", x = 126, w = 48 },
		{ id = "help", x = 174, w = 48 },
	}

	local tabButtons: { [ConsoleTab]: TextButton } = {}
	for _, td in tabDefs do
		local tb = Instance.new("TextButton")
		tb.Name = "Tab_" .. td.id
		tb.Text = ""
		tb.Size = UDim2.fromOffset(td.w, 49)
		tb.Position = UDim2.fromOffset(td.x, 242)
		tb.BackgroundTransparency = 1
		tb.BorderSizePixel = 0
		tb:SetAttribute("ZOffset", 5)
		tb.Parent = shell

		local img = Instance.new("ImageLabel")
		img.Name = "TabImg"
		img.Size = UDim2.fromOffset(td.w, 49)
		img.BackgroundTransparency = 1
		img:SetAttribute("ZOffset", 6)
		RealV7SpriteCache.applySprite(img, "ui_chrome", TAB_SPRITES[td.id].up)
		img.Parent = tb

		tabImgs[td.id] = img
		tabButtons[td.id] = tb
	end

	local function makeTabPip(parent: Instance, name: string): TextLabel
		local pip = ClassicTheme.createLabel(
			parent,
			name,
			"0",
			UDim2.fromOffset(15, 12),
			UDim2.new(1, -16, 0, 2),
			9,
			true,
			LCD_WHITE,
			Enum.TextXAlignment.Center
		)
		pip.BackgroundColor3 = Color3.fromRGB(204, 42, 36)
		pip.BackgroundTransparency = 0
		pip.BorderColor3 = Color3.fromRGB(0, 0, 0)
		pip.BorderSizePixel = 1
		pip.Visible = false
		pip:SetAttribute("ZOffset", 8)
		return pip
	end

	local reqBadge = makeTabPip(tabButtons.myinfo, "ReqBadge")
	local msgBadge = makeTabPip(tabButtons.friends, "MsgBadge")

	local self: ConsoleWindowState = {
		_win = win,
		_callbacks = callbacks,
		_activeTab = "myinfo",
		_view = "myinfo",
		_tabImgs = tabImgs,
		_reqBadge = reqBadge,
		_msgBadge = msgBadge,
		_lcdContent = lcdContent,
		_selfUserId = nil,
		_selfName = "Habbo",
		_selfFigure = FigureCodec.DEFAULT_FIGURE_M,
		_selfGender = "M",
		_selfMotto = "",
		_friends = {},
		_requests = {},
		_messages = {},
		_notifications = {},
		_selectedFriendIds = {},
		_composeTargets = {},
		_composeDraft = "",
		_inboxIndex = 1,
		_searchQuery = "",
		_searchPerformed = false,
		_searchResults = {},
		_selectedSearchUserId = nil,
		_searchFeedback = "",
		_nextMsgId = 1,
	}
	setmetatable(self :: any, ConsoleWindow)

	tabButtons.myinfo.MouseButton1Click:Connect(function()
		self._activeTab = "myinfo"
		self._view = "myinfo"
		renderCurrentView(self)
	end)
	tabButtons.friends.MouseButton1Click:Connect(function()
		self._activeTab = "friends"
		self._view = "friends"
		renderCurrentView(self)
	end)
	tabButtons.find.MouseButton1Click:Connect(function()
		self._activeTab = "find"
		self._view = "find"
		renderCurrentView(self)
	end)
	tabButtons.help.MouseButton1Click:Connect(function()
		self._activeTab = "help"
		self._view = "help"
		renderCurrentView(self)
	end)

	renderCurrentView(self)
	return (self :: any) :: ConsoleWindowInstance
end

function ConsoleWindow.setSelfProfile(
	self: ConsoleWindowState,
	name: string,
	figure: string?,
	gender: ("M" | "F")?,
	motto: string?,
	userId: number?
)
	if userId ~= nil and userId ~= 0 then
		self._selfUserId = userId
	end
	if name ~= "" then
		self._selfName = name
	end
	if figure ~= nil and figure ~= "" then
		self._selfFigure = figure
	end
	if gender == "M" or gender == "F" then
		self._selfGender = gender
	end
	if motto ~= nil then
		self._selfMotto = motto
	end
	if self._view == "myinfo" then
		renderCurrentView(self)
	end
end

function ConsoleWindow.updateSnapshot(self: ConsoleWindowState, packet: any)
	if type(packet) ~= "table" then
		return
	end

	local friendsOut: { FriendEntry } = {}
	if type(packet.friends) == "table" then
		for _, f in packet.friends do
			if type(f) == "table" then
				table.insert(friendsOut, {
					userId = tonumber(f.userId) or 0,
					name = tostring(f.name or "Habbo"),
					motto = tostring(f.motto or ""),
					online = (f.online == true),
					roomId = if type(f.roomId) == "string" then f.roomId else nil,
					roomName = if type(f.roomName) == "string" then f.roomName else nil,
				})
			end
		end
	end
	self._friends = friendsOut

	-- Read BOTH canonical `incomingRequests` (`fromUserId`/`fromName`) and legacy `requests` cleanly!
	local rawReqs = if type(packet.incomingRequests) == "table"
		then packet.incomingRequests
		elseif type(packet.requests) == "table" then packet.requests
		else {}
	local reqsOut: { IncomingRequest } = {}
	for _, r in rawReqs do
		if type(r) == "table" then
			table.insert(reqsOut, {
				fromUserId = tonumber(r.fromUserId) or tonumber(r.userId) or 0,
				fromName = tostring(r.fromName or r.name or "Habbo"),
			})
		end
	end
	self._requests = reqsOut

	-- Prune stale checked friend selections
	local validIds: { [number]: boolean } = {}
	for _, f in friendsOut do
		validIds[f.userId] = true
	end
	for fid in self._selectedFriendIds do
		if not validIds[fid] then
			self._selectedFriendIds[fid] = nil
		end
	end

	renderCurrentView(self)
end

function ConsoleWindow.updateSearchResults(self: ConsoleWindowState, packet: any)
	if type(packet) ~= "table" then
		return
	end
	if type(packet.query) == "string" then
		self._searchQuery = packet.query
	end
	self._searchPerformed = true
	self._searchFeedback = ""
	local out: { SearchMatch } = {}
	if type(packet.results) == "table" then
		for _, m in packet.results do
			if type(m) == "table" then
				table.insert(out, {
					userId = tonumber(m.userId) or 0,
					name = tostring(m.name or "Habbo"),
					motto = tostring(m.motto or ""),
					figure = tostring(m.figure or FigureCodec.DEFAULT_FIGURE_M),
					gender = if m.gender == "F" then "F" else "M",
					online = (m.online == true),
					roomName = if type(m.roomName) == "string" then m.roomName else nil,
					isFriend = (m.isFriend == true),
				})
			end
		end
	end
	self._searchResults = out
	self._selectedSearchUserId = if #out > 0 then out[1].userId else nil
	renderCurrentView(self)
end

function ConsoleWindow.receivePM(self: ConsoleWindowState, packet: any)
	if type(packet) ~= "table" then
		return
	end
	local fromUserId = tonumber(packet.fromUserId) or 0
	-- FriendService echoes sent PMs to both sender and recipient; never pollute local user's Inbox
	-- with unread messages from themselves (which would also make Reply target self -> NOT_FRIENDS).
	if self._selfUserId ~= nil and fromUserId == self._selfUserId then
		return
	end
	local msg: InboxMessage = {
		id = self._nextMsgId,
		fromUserId = fromUserId,
		fromName = tostring(packet.fromName or "Habbo"),
		toUserId = tonumber(packet.toUserId) or 0,
		text = tostring(packet.text or ""),
		read = (self._win:isVisible() and self._view == "inbox"),
	}
	self._nextMsgId += 1
	table.insert(self._messages, msg)
	if #self._messages > 40 then
		table.remove(self._messages, 1)
	end
	self._inboxIndex = #self._messages
	renderCurrentView(self)
end

function ConsoleWindow.addNotification(self: ConsoleWindowState, text: string)
	if text == "" then
		return
	end
	table.insert(self._notifications, text)
	if #self._notifications > 25 then
		table.remove(self._notifications, 1)
	end
	renderCurrentView(self)
end

function ConsoleWindow.openPMTo(self: ConsoleWindowState, targetUserId: number, targetName: string)
	self._composeTargets = { { userId = targetUserId, name = targetName } }
	self._activeTab = "friends"
	self._view = "compose"
	self._win:show()
	renderCurrentView(self)
end

function ConsoleWindow.getCounts(self: ConsoleWindowState): (number, number, number)
	return countUnreadMessages(self), #self._requests, #self._notifications
end

function ConsoleWindow.getUnreadCount(self: ConsoleWindowState): number
	return countUnreadMessages(self) + #self._requests
end

function ConsoleWindow.getIncomingRequestCount(self: ConsoleWindowState): number
	return #self._requests
end

function ConsoleWindow.toggle(self: ConsoleWindowState)
	self._win:toggle()
	if self._win:isVisible() then
		renderCurrentView(self)
	end
end

function ConsoleWindow.open(self: ConsoleWindowState)
	self._win:show()
	renderCurrentView(self)
end

function ConsoleWindow.close(self: ConsoleWindowState)
	self._win:hide()
end

function ConsoleWindow.isOpen(self: ConsoleWindowState): boolean
	return self._win:isVisible()
end

function ConsoleWindow.destroy(self: ConsoleWindowState)
	self._win.root:Destroy()
end

return ConsoleWindow
