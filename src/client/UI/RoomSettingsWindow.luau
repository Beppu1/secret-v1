--!strict
--[[
	RoomSettingsWindow.luau
	Authentic 2005 Habbo Hotel v7 Room Access, Rights & Doorbell Controller (Milestone 4).
	Provides:
	- Room Settings window (Open / Doorbell / Password access mode + password box + Room Rights / Kick / Ban)
	- Doorbell Ringing alert popup (Let In / Ignore) for room owners & rights holders
	- Password Entry prompt modal when joining a password-protected Guest Room
]]

local WindowManager = require(script.Parent.WindowManager)
local ClassicTheme = require(script.Parent.ClassicTheme)
local RealV7SpriteCache = require(script.Parent.Parent.Render.RealV7SpriteCache)

export type RoomSettingsCallbacks = {
	onUpdateAccess: (accessMode: string, password: string?) -> (),
	onUpdateRights: (targetUserId: number, grant: boolean) -> (),
	onKickUser: (targetUserId: number, ban: boolean) -> (),
	onDoorbellRespond: (visitorUserId: number, approve: boolean) -> (),
	onSubmitRoomPassword: (roomId: string, password: string) -> (),
}

export type RoomSettingsWindowInstance = {
	toggle: (self: RoomSettingsWindowInstance) -> (),
	open: (self: RoomSettingsWindowInstance) -> (),
	close: (self: RoomSettingsWindowInstance) -> (),
	setRoomContext: (
		self: RoomSettingsWindowInstance,
		roomName: string,
		roomType: string,
		isOwner: boolean,
		accessMode: string,
		rightsUserIds: { number },
		avatars: { any },
		localUserId: number,
		meta: any?
	) -> (),
	showDoorbell: (self: RoomSettingsWindowInstance, roomId: string, visitorUserId: number, visitorName: string) -> (),
	showPasswordPrompt: (self: RoomSettingsWindowInstance, roomId: string, roomName: string?) -> (),
	destroy: (self: RoomSettingsWindowInstance) -> (),
}

type RoomSettingsState = {
	_win: WindowManager.WindowHandle,
	_doorbellWin: WindowManager.WindowHandle,
	_passwordWin: WindowManager.WindowHandle,
	_callbacks: RoomSettingsCallbacks,
	_selectedMode: string,
	_openBtn: TextButton,
	_bellBtn: TextButton,
	_passBtn: TextButton,
	_passInput: TextBox,
	_confirm: TextBox,
	_description: TextLabel,
	_category: TextLabel,
	_message: TextLabel,
	_showYes: ImageLabel,
	_showNo: ImageLabel,
	_radios: { [string]: ImageLabel },
	_applyAccessBtn: TextButton,
	_ownerNote: TextLabel,
	_peopleScroll: ScrollingFrame,
	_doorbellText: TextLabel,
	_visitors: { { id: number, name: string } },
	_visitorIndex: number,
	_requestNumber: TextLabel,
	_previous: TextButton,
	_next: TextButton,
	_passwordRoom: TextLabel,
	_pendingPassRoomId: string?,
	_passPromptInput: TextBox,
	_isOwner: boolean,
	_roomType: string,
}

local RoomSettingsWindow = {}
RoomSettingsWindow.__index = RoomSettingsWindow

local function refreshModeButtons(self: RoomSettingsState)
	local canEditAccess = self._isOwner and (self._roomType ~= "public")
	self._openBtn.Active = canEditAccess
	self._bellBtn.Active = canEditAccess
	self._passBtn.Active = canEditAccess
	self._applyAccessBtn.Active = canEditAccess
	self._applyAccessBtn.Visible = canEditAccess
	for mode, image in self._radios do
		RealV7SpriteCache.applySprite(image, "controls", if mode == self._selectedMode then "radio_on" else "radio_off")
	end
	local editing = canEditAccess and self._selectedMode == "password"
	self._passInput.Visible = editing
	self._confirm.Visible = editing
	if not editing then
		self._passInput.Text = ""
		self._confirm.Text = ""
	end
end

local function refreshVisitors(self: RoomSettingsState)
	local total = #self._visitors
	if total == 0 then
		self._doorbellWin:hide()
		return
	end
	self._visitorIndex = math.clamp(self._visitorIndex, 1, total)
	self._doorbellText.Text = self._visitors[self._visitorIndex].name
	self._requestNumber.Text = string.format("%d / %d", self._visitorIndex, total)
	self._requestNumber.Visible = total > 1
	self._previous.Visible = self._visitorIndex > 1
	self._next.Visible = self._visitorIndex < total
	self._doorbellWin:show()
end

local function answer(self: RoomSettingsState, admit: boolean)
	local visitor = table.remove(self._visitors, self._visitorIndex)
	if visitor then
		self._callbacks.onDoorbellRespond(visitor.id, admit)
	end
	refreshVisitors(self)
end

function RoomSettingsWindow.new(
	wm: WindowManager.WindowManagerInstance,
	callbacks: RoomSettingsCallbacks
): RoomSettingsWindowInstance
	local win = wm:createWindow("room_settings", "Room Settings", 363, 453, 148, 47, nil, true)
	local body = win.body
	ClassicTheme.addDialogArt(body, "settings_panel", 343, 412)
	local function label(name: string, text: string, x: number, y: number, w: number, h: number, bold: boolean): TextLabel
		local field = ClassicTheme.createLabel(body, name, text, UDim2.fromOffset(w, h), UDim2.fromOffset(x, y), 9, bold)
		field:SetAttribute("ZOffset", 6)
		return field
	end
	local function radio(name: string, x: number, y: number): ImageLabel
		local image = Instance.new("ImageLabel")
		image.Name = name
		image.BackgroundTransparency = 1
		image.Position = UDim2.fromOffset(x, y)
		image.Size = UDim2.fromOffset(12, 12)
		image:SetAttribute("ZOffset", 6)
		RealV7SpriteCache.applySprite(image, "controls", "radio_off")
		image.Parent = body
		return image
	end
	label("NameTitle", "Room name", 37, 12, 219, 13, true)
	local ownerNote = label("OwnerNote", "", 44, 29, 210, 11, true)
	label("DescriptionTitle", "Room description", 37, 48, 215, 13, true)
	local description = label("Description", "", 41, 67, 220, 33, false)
	description.TextWrapped = true
	description.TextYAlignment = Enum.TextYAlignment.Top
	label("CategoryTitle", "Category", 37, 113, 217, 12, true)
	local category = label("Category", "", 35, 127, 242, 18, false)
	label("OwnerTitle", "Show owner's name", 36, 154, 230, 12, true)
	local showYes = radio("ShowYes", 59, 169)
	local showNo = radio("ShowNo", 140, 169)
	label("Yes", "Yes", 78, 170, 58, 12, false)
	label("No", "No", 162, 170, 58, 12, false)
	label("DoorTitle", "Door status", 38, 195, 225, 12, true)
	local radios: { [string]: ImageLabel } = {}
	local function modeButton(mode: string, name: string, text: string, y: number, width: number): TextButton
		radios[mode] = radio(name .. "Radio", 58, y)
		label(name .. "Label", text, 77, y + 1, width, 12, false)
		local hit = Instance.new("TextButton")
		hit.Name = name
		hit.Text = ""
		hit.BackgroundTransparency = 1
		hit.Size = UDim2.fromOffset(width + 19, 14)
		hit.Position = UDim2.fromOffset(58, y)
		hit:SetAttribute("ZOffset", 7)
		hit.Parent = body
		return hit
	end
	local openBtn = modeButton("open", "ModeOpen", "Open", 212, 200)
	local bellBtn = modeButton("doorbell", "ModeBell", "Locked (doorbell)", 229, 200)
	local passBtn = modeButton("password", "ModePass", "Password protected", 246, 110)
	label("RepeatLabel", "Repeat password", 76, 267, 107, 12, false)
	local function passwordBox(name: string, y: number): TextBox
		local box = ClassicTheme.createTextBox(body, name, "", UDim2.fromOffset(83, 13), UDim2.fromOffset(195, y))
		box.Font = ClassicTheme.FontBold
		box.BackgroundTransparency = 1
		box.BorderSizePixel = 0
		box:SetAttribute("ZOffset", 6)
		box.Visible = false
		return box
	end
	local passInput = passwordBox("RoomPassInput", 250)
	local confirm = passwordBox("ConfirmPassword", 269)
	local message = label("PeopleHdr", "Habbos in room and rights", 35, 289, 273, 12, true)
	local applyAccessBtn = ClassicTheme.createButton(body, "ApplyAccess", "Save", UDim2.fromOffset(68, 23), UDim2.fromOffset(231, 375))
	applyAccessBtn:SetAttribute("ZOffset", 6)
	local cancel = ClassicTheme.createButton(body, "CancelBtn", "Cancel", UDim2.fromOffset(74, 18), UDim2.fromOffset(152, 378))
	cancel:SetAttribute("ZOffset", 6)
	cancel.MouseButton1Click:Connect(function() win:hide() end)

	local peopleScroll = Instance.new("ScrollingFrame")
	peopleScroll.Name = "PeopleList"
	peopleScroll.Size = UDim2.fromOffset(303, 64)
	peopleScroll.Position = UDim2.fromOffset(20, 304)
	peopleScroll.BackgroundColor3 = ClassicTheme.Colors.PanelInset
	peopleScroll.BorderSizePixel = 1
	peopleScroll.BorderColor3 = ClassicTheme.Colors.BorderDark
	peopleScroll.ScrollBarThickness = 8
	peopleScroll.CanvasSize = UDim2.fromOffset(0, 0)
	peopleScroll:SetAttribute("ZOffset", 5)
	peopleScroll.Parent = body

	-- Doorbell Ringing Popup Window (verbatim 2005 external_texts: win_doorbell=Doorbell)
	local selfRef: RoomSettingsState? = nil
	local function centered(parent: Frame, name: string, text: string, x: number, y: number, w: number, h: number, bold: boolean): TextLabel
		local field = ClassicTheme.createLabel(parent, name, text, UDim2.fromOffset(w, h), UDim2.fromOffset(x, y), 9, bold, nil, Enum.TextXAlignment.Center)
		field:SetAttribute("ZOffset", 6)
		return field
	end
	local function action(parent: Frame, name: string, text: string, x: number, y: number, width: number, height: number): TextButton
		local button = ClassicTheme.createButton(parent, name, text, UDim2.fromOffset(width, height), UDim2.fromOffset(x, y))
		button:SetAttribute("ZOffset", 6)
		return button
	end
	local doorbellWin = wm:createWindow("doorbell_alert", "Doorbell", 274, 152, 216, 185, function()
		if selfRef then answer(selfRef, false) end
	end, true)
	local dbBody = doorbellWin.body
	ClassicTheme.addDialogArt(dbBody, "bell_panel", 254, 89)
	local doorbellText = centered(dbBody, "Msg", "", 40, 14, 171, 11, true)
	centered(dbBody, "Question", "Rings the doorbell. Open the door?", 30, 33, 196, 23, false).TextWrapped = true
	local letInBtn = action(dbBody, "LetIn", "Let in", 148, 57, 79, 18)
	local ignoreBellBtn = action(dbBody, "IgnoreBell", "Ignore", 27, 57, 79, 18)
	local previous = action(dbBody, "Previous", "Previous", 6, 93, 88, 18)
	local nextBtn = action(dbBody, "Next", "Next", 164, 93, 83, 18)
	local requestNumber = centered(dbBody, "RequestNumber", "", 29, 98, 196, 13, false)

	local passwordWin = wm:createWindow("room_password", "Navigator", 363, 453, 261, 18, nil, true)
	local pwBody = passwordWin.body
	ClassicTheme.addDialogArt(pwBody, "password_panel", 343, 412)
	local lockIcon = Instance.new("ImageLabel")
	lockIcon.Name = "PasswordDoor"
	lockIcon.Size = UDim2.fromOffset(48, 64)
	lockIcon.Position = UDim2.fromOffset(142, 76)
	lockIcon.BackgroundTransparency = 1
	lockIcon:SetAttribute("ZOffset", 5)
	RealV7SpriteCache.applySprite(lockIcon, "ui_chrome", "door_password")
	lockIcon.Parent = pwBody
	centered(pwBody, "Destination", "Going to Guest Room", 51, 153, 240, 12, true)
	local passwordRoom = centered(pwBody, "RoomName", "", 46, 168, 250, 12, true)
	centered(pwBody, "PwHint", "This room is password protected", 51, 188, 240, 12, false)
	ClassicTheme.createPanel(pwBody, "PasswordBorder", UDim2.fromOffset(136, 24), UDim2.fromOffset(101, 208), Color3.fromRGB(255,255,255)):SetAttribute("ZOffset", 5)
	local passPromptInput = ClassicTheme.createTextBox(pwBody, "PwBox", "", UDim2.fromOffset(132, 12), UDim2.fromOffset(104, 216))
	passPromptInput.BackgroundTransparency = 1
	passPromptInput.BorderSizePixel = 0
	passPromptInput.Font = ClassicTheme.FontBold
	passPromptInput.TextXAlignment = Enum.TextXAlignment.Center
	passPromptInput:SetAttribute("ZOffset", 6)
	local enterPassBtn = action(pwBody, "EnterPw", "OK", 174, 253, 65, 23)
	local cancelPassBtn = action(pwBody, "CancelPw", "Cancel", 93, 256, 73, 18)

	local self: RoomSettingsState = {
		_win = win,
		_doorbellWin = doorbellWin,
		_passwordWin = passwordWin,
		_callbacks = callbacks,
		_selectedMode = "open",
		_openBtn = openBtn,
		_bellBtn = bellBtn,
		_passBtn = passBtn,
		_passInput = passInput,
		_confirm = confirm,
		_description = description,
		_category = category,
		_message = message,
		_showYes = showYes,
		_showNo = showNo,
		_radios = radios,
		_applyAccessBtn = applyAccessBtn,
		_ownerNote = ownerNote,
		_peopleScroll = peopleScroll,
		_doorbellText = doorbellText,
		_visitors = {},
		_visitorIndex = 1,
		_requestNumber = requestNumber,
		_previous = previous,
		_next = nextBtn,
		_passwordRoom = passwordRoom,
		_pendingPassRoomId = nil,
		_passPromptInput = passPromptInput,
		_isOwner = false,
		_roomType = "private",
	}
	selfRef = self
	setmetatable(self :: any, RoomSettingsWindow)

	openBtn.MouseButton1Click:Connect(function()
		if not self._isOwner or self._roomType == "public" then
			return
		end
		self._selectedMode = "open"
		refreshModeButtons(self)
	end)
	bellBtn.MouseButton1Click:Connect(function()
		if not self._isOwner or self._roomType == "public" then
			return
		end
		self._selectedMode = "doorbell"
		refreshModeButtons(self)
	end)
	passBtn.MouseButton1Click:Connect(function()
		if not self._isOwner or self._roomType == "public" then
			return
		end
		self._selectedMode = "password"
		refreshModeButtons(self)
	end)
	applyAccessBtn.MouseButton1Click:Connect(function()
		if not self._isOwner or self._roomType == "public" then
			return
		end
		local pw = if self._selectedMode == "password" then self._passInput.Text else nil
		if pw ~= nil and (pw == "" or pw ~= confirm.Text) then
			message.Text = "Enter the same password twice."
			return
		end
		self._callbacks.onUpdateAccess(self._selectedMode, pw)
		passInput.Text = ""
		confirm.Text = ""
		win:hide()
	end)

	letInBtn.MouseButton1Click:Connect(function() answer(self, true) end)
	ignoreBellBtn.MouseButton1Click:Connect(function() answer(self, false) end)
	previous.MouseButton1Click:Connect(function()
		self._visitorIndex -= 1
		refreshVisitors(self)
	end)
	nextBtn.MouseButton1Click:Connect(function()
		self._visitorIndex += 1
		refreshVisitors(self)
	end)

	local function submitPass()
		if self._pendingPassRoomId ~= nil and self._passPromptInput.Text ~= "" then
			self._callbacks.onSubmitRoomPassword(self._pendingPassRoomId, self._passPromptInput.Text)
			self._passPromptInput.Text = ""
			self._passwordWin:hide()
		end
	end
	enterPassBtn.MouseButton1Click:Connect(submitPass)
	passPromptInput.FocusLost:Connect(function(enterPressed: boolean)
		if enterPressed then
			submitPass()
		end
	end)
	cancelPassBtn.MouseButton1Click:Connect(function()
		self._passwordWin:hide()
	end)

	refreshModeButtons(self)
	return (self :: any) :: RoomSettingsWindowInstance
end

function RoomSettingsWindow.setRoomContext(
	self: RoomSettingsState,
	roomName: string,
	roomType: string,
	isOwner: boolean,
	accessMode: string,
	rightsUserIds: { number },
	avatars: { any },
	localUserId: number,
	meta: any?
)
	local rightsMap: { [number]: boolean } = {}
	for _, uid in rightsUserIds do
		rightsMap[uid] = true
	end
	local hasLocalRights = (roomType ~= "public") and (isOwner or (rightsMap[localUserId] == true))

	self._isOwner = isOwner
	self._roomType = roomType
	self._selectedMode = accessMode
	self._ownerNote.Text = roomName
	self._description.Text = if meta then meta.description or "" else ""
	self._category.Text = if meta then meta.category or "Guest Rooms" else "Guest Rooms"
	local show = not meta or meta.showOwner ~= false
	RealV7SpriteCache.applySprite(self._showYes, "controls", if show then "radio_on" else "radio_off")
	RealV7SpriteCache.applySprite(self._showNo, "controls", if show then "radio_off" else "radio_on")
	self._message.Text = if hasLocalRights then "Habbos in room and rights" else "Habbos in room"
	if not self._win:isVisible() then
		self._passInput.Text = ""
		self._confirm.Text = ""
	end
	refreshModeButtons(self)

	for _, child in self._peopleScroll:GetChildren() do
		child:Destroy()
	end

	local y = 4
	for _, av in avatars do
		local uid = tonumber(av.userId) or 0
		if uid ~= localUserId then
			local hasRight = (rightsMap[uid] == true)
			local row = ClassicTheme.createPanel(
				self._peopleScroll,
				"Habbo_" .. tostring(uid),
				UDim2.new(1, -10, 0, 30),
				UDim2.fromOffset(4, y),
				ClassicTheme.Colors.PanelBg
			)
			row:SetAttribute("ZOffset", 6)
			local showOwnerBtns = isOwner and roomType ~= "public"
			local showKickOnly = (not showOwnerBtns) and hasLocalRights and roomType ~= "public"
			local nameWidth = if showOwnerBtns then 96 elseif showKickOnly then 210 else 256
			local nameLbl = ClassicTheme.createLabel(
				row,
				"Name",
				tostring(av.name or "Habbo") .. (if hasRight then " [R]" else ""),
				UDim2.fromOffset(nameWidth, 22),
				UDim2.fromOffset(6, 4),
				10,
				hasRight,
				ClassicTheme.Colors.TextDark
			)
			nameLbl.TextTruncate = Enum.TextTruncate.AtEnd
			nameLbl:SetAttribute("ZOffset", 7)
			if showOwnerBtns then
				local rBtn = ClassicTheme.createButton(
					row,
					"Rights",
					if hasRight then "Revoke" else "Rights",
					UDim2.fromOffset(68, 20),
					UDim2.new(1, -166, 0, 5),
					if hasRight then ClassicTheme.Colors.ButtonBg else ClassicTheme.Colors.GoldAccent
				)
				rBtn.TextSize = 8
				rBtn:SetAttribute("ZOffset", 7)
				rBtn.MouseButton1Click:Connect(function()
					self._callbacks.onUpdateRights(uid, not hasRight)
				end)

				local kickBtn = ClassicTheme.createButton(
					row,
					"Kick",
					"Kick",
					UDim2.fromOffset(36, 20),
					UDim2.new(1, -94, 0, 5),
					ClassicTheme.Colors.OrangeWarn,
					ClassicTheme.Colors.TextLight
				)
				kickBtn.TextSize = 9
				kickBtn:SetAttribute("ZOffset", 7)
				kickBtn.MouseButton1Click:Connect(function()
					self._callbacks.onKickUser(uid, false)
				end)

				local banBtn = ClassicTheme.createButton(
					row,
					"Ban",
					"Ban",
					UDim2.fromOffset(50, 20),
					UDim2.new(1, -54, 0, 5),
					ClassicTheme.Colors.RedFull,
					ClassicTheme.Colors.TextLight
				)
				banBtn.TextSize = 9
				banBtn:SetAttribute("ZOffset", 7)
				banBtn.MouseButton1Click:Connect(function()
					self._callbacks.onKickUser(uid, true)
				end)
			elseif showKickOnly then
				local kickBtn = ClassicTheme.createButton(
					row,
					"Kick",
					"Kick",
					UDim2.fromOffset(44, 20),
					UDim2.new(1, -50, 0, 5),
					ClassicTheme.Colors.OrangeWarn,
					ClassicTheme.Colors.TextLight
				)
				kickBtn.TextSize = 9
				kickBtn:SetAttribute("ZOffset", 7)
				kickBtn.MouseButton1Click:Connect(function()
					self._callbacks.onKickUser(uid, false)
				end)
			end
			y += 34
		end
	end
	if y == 4 then
		local aloneLbl = ClassicTheme.createLabel(
			self._peopleScroll,
			"Alone",
			"No other Habbos are currently in this room.",
			UDim2.new(1, -12, 0, 22),
			UDim2.fromOffset(6, 8),
			10,
			false,
			ClassicTheme.Colors.TextMuted
		)
		aloneLbl:SetAttribute("ZOffset", 6)
	end
	self._peopleScroll.CanvasSize = UDim2.fromOffset(0, math.max(y + 4, 40))
end

function RoomSettingsWindow.showDoorbell(
	self: RoomSettingsState,
	_roomId: string,
	visitorUserId: number,
	visitorName: string
)
	for _, visitor in self._visitors do
		if visitor.id == visitorUserId then return end
	end
	table.insert(self._visitors, { id = visitorUserId, name = visitorName })
	refreshVisitors(self)
end

function RoomSettingsWindow.showPasswordPrompt(self: RoomSettingsState, roomId: string, roomName: string?)
	self._passwordRoom.Text = roomName or roomId
	self._pendingPassRoomId = roomId
	self._passPromptInput.Text = ""
	self._passwordWin:show()
end

function RoomSettingsWindow.toggle(self: RoomSettingsState)
	self._win:toggle()
end

function RoomSettingsWindow.open(self: RoomSettingsState)
	self._win:show()
end

function RoomSettingsWindow.close(self: RoomSettingsState)
	self._visitors = {}
	self._pendingPassRoomId = nil
	self._passPromptInput.Text = ""
	self._doorbellWin:hide()
	self._passwordWin:hide()
	self._win:hide()
end

function RoomSettingsWindow.destroy(self: RoomSettingsState)
	self._win.root:Destroy()
	self._doorbellWin.root:Destroy()
	self._passwordWin.root:Destroy()
end

return RoomSettingsWindow
