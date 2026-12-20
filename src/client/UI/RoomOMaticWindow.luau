--!strict
--[[
	RoomOMaticWindow.luau
	1:1 Pixel-Perfect Authentic Habbo Hotel Shockwave Room-o-Matic Kiosk!
	Matches reference screenshots `image-45.png` .. `image-49.png` across all 5 pages:
	  Page 0: Welcome / Intro (wireframe Habbo guy & girl + PinkFruit quote + Cancel / Start)
	  Page 1 (1/3): Create Your Own Room (Room name, Owner, Category dropdown, Show owner Yes/No, Description)
	  Page 2 (2/3): Choose the layout of your room (eight classic guest room models model_a..model_h
	                with crisp phosphor-green 3D isometric wireframes & exact tile counts!)
	  Page 3 (3/3): Security (Door open / Doorbell / Password + Allow others to move furniture checkbox)
	  Page 4: Congratulations! ("Room name: <name>" + Done / Go to your room)

	Lazy-loads `RealV7Pack_RoomOMatic` (`room_o_matic` atlas) ONLY on first open (0 boot GPU overhead).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")

local RoomModels = require(Shared.Config.RoomModels)
local ClassicTheme = require(script.Parent.ClassicTheme)
local RealV7SpriteCache = require(script.Parent.Parent.Render.RealV7SpriteCache)
local VolterText = require(script.Parent.Parent.Render.VolterText)

export type RoomCreateOptions = {
	category: string,
	showOwner: boolean,
	accessMode: "open" | "doorbell" | "password",
	password: string?,
	allowOthersMove: boolean,
	autoEnter: boolean,
	requestId: number,
}

export type RoomOMaticCallbacks = {
	localUserName: string,
	onCreateRoom: (name: string, description: string, modelId: string, maxUsers: number, options: RoomCreateOptions) -> (),
	onEnterRoom: (roomId: string) -> (),
}

export type RoomOMaticInstance = {
	root: Frame,
	open: (self: RoomOMaticInstance) -> (),
	close: (self: RoomOMaticInstance) -> (),
	isOpen: (self: RoomOMaticInstance) -> boolean,
	setCreatedRoom: (self: RoomOMaticInstance, roomId: string?, roomName: string?, requestId: number) -> (),
	getStep: (self: RoomOMaticInstance) -> number,
	getSelectedModelId: (self: RoomOMaticInstance) -> string,
	destroy: (self: RoomOMaticInstance) -> (),
}

type CategoryChoice = {
	id: string,
	label: string,
}

local CATEGORY_CHOICES: { CategoryChoice } = {
	{ id = "chill", label = "Guest Rooms" },
	{ id = "chill", label = "Hangouts: Sit around and chat" },
	{ id = "staff_hq", label = "Organizations: Gather your groups here" },
	{ id = "salons", label = "Themed: Pretty scenery" },
	{ id = "gaming", label = "Interactive: Games and events" },
	{ id = "misc", label = "Others: All other rooms" },
	{ id = "help", label = "Polls: Questionnaires and feedback queries" },
	{ id = "maze", label = "Embassies: Represent your country" },
	{ id = "restaurants", label = "Music & Clubs: Discos & lounges" },
	{ id = "giveaways", label = "Donations & Giveaways: Junk disposal area" },
	{ id = "trade", label = "Trading: Exchange items" },
}

-- Exact authentic Habbo Room-o-Matic phosphor-green CRT palette (`image-45..49.png`)
local COL = {
	Phosphor = Color3.fromRGB(181, 239, 107), -- #B5EF6B text, dividers, borders
	PhosphorBright = Color3.fromRGB(153, 255, 102), -- #99FF66 highlights
	InputBg = Color3.fromRGB(185, 202, 179), -- #B9CAB3 Room name / Description input fill
	OwnerBg = Color3.fromRGB(90, 118, 58), -- #5A763A read-only Owner field
	DropdownBg = Color3.fromRGB(239, 239, 239), -- #EFEFEF category selector pill
	DropdownHover = Color3.fromRGB(205, 224, 235),
	Black = Color3.fromRGB(0, 0, 0),
	ErrorCol = Color3.fromRGB(255, 180, 90),
}

local KIOSK_W = 324
local KIOSK_H = 478
-- Row y=476 is the bottom opaque edge of the teal pedestal (y=477 is 1px transparent),
-- so anchoring at Y = (1, -(KIOSK_H - 1)) seats the pedestal pixel-flush on the bottom of the screen!
local KIOSK_BOTTOM_OFFSET = KIOSK_H - 1
local BACKDROP_Z = 920000
local BASE_Z = 920010

local RoomOMaticWindow = {}
RoomOMaticWindow.__index = RoomOMaticWindow

type SpriteBinding = {
	img: ImageLabel,
	key: string,
}

type RoomOMaticState = {
	root: Frame,
	_backdrop: TextButton,
	_callbacks: RoomOMaticCallbacks,
	_hydrated: boolean,
	_spriteBindings: { SpriteBinding },
	_step: number, -- 0 = Intro, 1 = 1/3 Info, 2 = 2/3 Layout, 3 = 3/3 Security, 4 = Done
	_modelIndex: number,
	_categoryIdx: number,
	_showOwner: boolean,
	_accessMode: "open" | "doorbell" | "password",
	_allowOthersMove: boolean,
	_createdRoomId: string?,
	_pendingRoomName: string,
	-- Pages
	_pages: { [number]: Frame },
	-- Step 1 controls
	_nameInput: TextBox,
	_descInput: TextBox,
	_catLabel: TextLabel,
	_catPopup: Frame,
	_radioYesImg: ImageLabel,
	_radioNoImg: ImageLabel,
	_step1Err: TextLabel,
	-- Step 2 controls
	_layoutPreview: ImageLabel,
	_tileCountLabel: TextLabel,
	-- Step 3 controls
	_secOpenImg: ImageLabel,
	_secDoorbellImg: ImageLabel,
	_secPasswordImg: ImageLabel,
	_passwordRow: Frame,
	_passwordInput: TextBox,
	_confirm: TextBox,
	_serial: number,
	_pending: number?,
	_step3Err: TextLabel,
	_allowMoveImg: ImageLabel,
	-- Step 4 controls
	_doneRoomNameLbl: TextLabel,
	_doneRoomIdLbl: TextLabel,
	_goRoomBtn: TextButton,
}

local function addStroke(parent: GuiObject, color: Color3, thickness: number)
	local s = Instance.new("UIStroke")
	s.Color = color
	s.Thickness = thickness
	s.Parent = parent
end

local function createCrtLine(parent: Instance, x: number, y: number, w: number, z: number): Frame
	local f = Instance.new("Frame")
	f.Name = "CrtRule"
	f.Size = UDim2.fromOffset(w, 1)
	f.Position = UDim2.fromOffset(x, y)
	f.BackgroundColor3 = COL.Phosphor
	f.BorderSizePixel = 0
	f.ZIndex = z
	f.Parent = parent
	return f
end

local function createCrtLabel(
	parent: Instance,
	name: string,
	text: string,
	w: number,
	h: number,
	x: number,
	y: number,
	bold: boolean,
	align: Enum.TextXAlignment?,
	z: number
): TextLabel
	local lbl = ClassicTheme.createLabel(
		parent,
		name,
		text,
		UDim2.fromOffset(w, h),
		UDim2.fromOffset(x, y),
		11,
		bold,
		COL.Phosphor,
		align or Enum.TextXAlignment.Left
	)
	lbl.ZIndex = z
	return lbl
end

local function applyRomSprite(self: RoomOMaticState, img: ImageLabel, key: string)
	if self._hydrated then
		RealV7SpriteCache.applySprite(img, "room_o_matic", key)
	else
		table.insert(self._spriteBindings, { img = img, key = key })
	end
end

local function ensureHydrated(self: RoomOMaticState)
	if self._hydrated then
		return
	end
	self._hydrated = true
	for _, b in self._spriteBindings do
		RealV7SpriteCache.applySprite(b.img, "room_o_matic", b.key)
	end
	table.clear(self._spriteBindings)
end

-- Exact 1:1 authentic Habbo CRT outline button (`[X] Cancel`, `[->] Start`, `[<-] Previous`, `[->] Next`, `[->] Done`, `[->] Go to your room`)
local function createCrtButton(
	self: RoomOMaticState,
	parent: Instance,
	name: string,
	iconKey: "rom_ico_x" | "rom_ico_right" | "rom_ico_left",
	labelText: string,
	x: number,
	y: number,
	w: number,
	z: number,
	onClick: () -> ()
): TextButton
	local btn = Instance.new("TextButton")
	btn.Name = name
	btn.Text = ""
	btn.AutoButtonColor = false
	btn.Size = UDim2.fromOffset(w, 17)
	btn.Position = UDim2.fromOffset(x, y)
	btn.BackgroundTransparency = 1
	btn.BorderSizePixel = 0
	btn.ZIndex = z
	btn.Parent = parent
	local side = if iconKey == "rom_ico_x" then "cancel" elseif iconKey == "rom_ico_left" then "back" else "fwd"
	for index, key in {"kiosk_left_" .. side, "kiosk_middle", "kiosk_right"} do
		local tile = Instance.new("ImageLabel")
		tile.Name = key
		tile.BackgroundTransparency = 1
		tile.Size = UDim2.fromOffset(if index == 1 then 14 elseif index == 2 then w - 17 else 3, 17)
		tile.Position = UDim2.fromOffset(if index == 1 then 0 elseif index == 2 then 14 else w - 3, 0)
		tile.ZIndex = z
		RealV7SpriteCache.applySprite(tile, "controls", key)
		tile.Parent = btn
	end

	local textAreaX = 16
	local textAreaW = w - textAreaX - 4
	local textW = VolterText.measureText(labelText, false, 1)
	local textX = textAreaX + math.max(0, math.floor((textAreaW - textW) * 0.5))

	local lbl = ClassicTheme.createLabel(
		btn,
		"Label",
		labelText,
		UDim2.fromOffset(textAreaW, 13),
		UDim2.fromOffset(textAreaX, 2),
		11,
		false,
		COL.Phosphor,
		Enum.TextXAlignment.Center
	)
	lbl.TextYAlignment = Enum.TextYAlignment.Center
	lbl.ZIndex = z + 1

	local ul = Instance.new("Frame")
	ul.Name = "Underline"
	ul.Size = UDim2.fromOffset(textW, 1)
	ul.Position = UDim2.fromOffset(textX, 13)
	ul.BackgroundColor3 = COL.Phosphor
	ul.BorderSizePixel = 0
	ul.Active = false
	ul.ZIndex = z + 1
	ul.Parent = btn

	btn.MouseButton1Click:Connect(onClick)
	return btn
end

local function refreshStep1Widgets(self: RoomOMaticState)
	local cat = CATEGORY_CHOICES[self._categoryIdx] or CATEGORY_CHOICES[1]
	self._catLabel.Text = cat.label
	if self._hydrated then
		RealV7SpriteCache.applySprite(self._radioYesImg, "room_o_matic", if self._showOwner then "rom_radio_on" else "rom_radio_off")
		RealV7SpriteCache.applySprite(self._radioNoImg, "room_o_matic", if self._showOwner then "rom_radio_off" else "rom_radio_on")
	end
end

local function refreshStep2Layout(self: RoomOMaticState)
	local ids = RoomModels.KioskModelIds
	local total = #ids
	if self._modelIndex < 1 then
		self._modelIndex = total
	elseif self._modelIndex > total then
		self._modelIndex = 1
	end
	local modelId = ids[self._modelIndex]
	local tileCount = RoomModels.countTiles(modelId)
	self._tileCountLabel.Text = string.format("Room size: %d tiles", tileCount)
	if self._hydrated then
		local spriteKey = "rom_" .. modelId
		RealV7SpriteCache.applySprite(self._layoutPreview, "room_o_matic", spriteKey)
	end
end

local function refreshStep3Widgets(self: RoomOMaticState)
	if self._hydrated then
		RealV7SpriteCache.applySprite(self._secOpenImg, "room_o_matic", if self._accessMode == "open" then "rom_radio_on" else "rom_radio_off")
		RealV7SpriteCache.applySprite(self._secDoorbellImg, "room_o_matic", if self._accessMode == "doorbell" then "rom_radio_on" else "rom_radio_off")
		RealV7SpriteCache.applySprite(self._secPasswordImg, "room_o_matic", if self._accessMode == "password" then "rom_radio_on" else "rom_radio_off")
		RealV7SpriteCache.applySprite(self._allowMoveImg, "room_o_matic", if self._allowOthersMove then "rom_check_on" else "rom_check_off")
	end
	self._passwordRow.Visible = self._accessMode == "password"
end

local function showStep(self: RoomOMaticState, step: number)
	self._step = step
	self._catPopup.Visible = false
	for idx, frame in self._pages do
		frame.Visible = (idx == step)
	end
	if step == 1 then
		self._step1Err.Text = ""
		refreshStep1Widgets(self)
	elseif step == 2 then
		refreshStep2Layout(self)
	elseif step == 3 then
		refreshStep3Widgets(self)
	elseif step == 4 then
		self._doneRoomNameLbl.Text = "Room name: " .. self._pendingRoomName
	end
end

function RoomOMaticWindow.new(parent: GuiObject, callbacks: RoomOMaticCallbacks): RoomOMaticInstance
	-- Full-screen slightly darkened modal overlay behind the Room-o-Matic (dims hotel, windows & bottom bar)
	local backdrop = Instance.new("TextButton")
	backdrop.Name = "RoomOMaticBackdrop"
	backdrop.Text = ""
	backdrop.AutoButtonColor = false
	backdrop.Size = UDim2.fromScale(1, 1)
	backdrop.Position = UDim2.fromOffset(0, 0)
	backdrop.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
	backdrop.BackgroundTransparency = 0.56
	backdrop.BorderSizePixel = 0
	backdrop.Visible = false
	backdrop.Active = true
	backdrop.ZIndex = BACKDROP_Z
	backdrop.Parent = parent

	local root = Instance.new("Frame")
	root.Name = "Win_roomomatic"
	root.Size = UDim2.fromOffset(KIOSK_W, KIOSK_H)
	root.Position = UDim2.new(0.5, -math.floor(KIOSK_W * 0.5), 1, -KIOSK_BOTTOM_OFFSET)
	root.BackgroundTransparency = 1
	root.BorderSizePixel = 0
	root.Visible = false
	root.Active = true
	root.ZIndex = BASE_Z
	root.Parent = parent

	-- Full 1:1 Pixel-Exact Room-o-Matic Kiosk Shell (`rom_shell` 324x478: gold dome, plaque, [X], CRT scanlines, ledge, teal pedestal!)
	local shellImg = Instance.new("ImageLabel")
	shellImg.Name = "KioskShell"
	shellImg.Size = UDim2.fromOffset(KIOSK_W, KIOSK_H)
	shellImg.Position = UDim2.fromOffset(0, 0)
	shellImg.BackgroundTransparency = 1
	shellImg.BorderSizePixel = 0
	shellImg.ResampleMode = Enum.ResamplerMode.Pixelated
	shellImg.ZIndex = BASE_Z
	shellImg.Parent = root

	-- Top-right `[X]` Close button hotspot directly over the kiosk's `[X]` icon (290, 40, 14x13)
	local closeBtn = Instance.new("TextButton")
	closeBtn.Name = "CloseBtn"
	closeBtn.Text = ""
	closeBtn.AutoButtonColor = false
	closeBtn.Size = UDim2.fromOffset(18, 17)
	closeBtn.Position = UDim2.fromOffset(288, 38)
	closeBtn.BackgroundTransparency = 1
	closeBtn.BorderSizePixel = 0
	closeBtn.ZIndex = BASE_Z + 4
	closeBtn.Parent = root

	-- Inner CRT Screen container aligned pixel-exact to the dark green CRT opening (25, 64, 272x256)
	local screen = Instance.new("Frame")
	screen.Name = "Screen"
	screen.Size = UDim2.fromOffset(272, 256)
	screen.Position = UDim2.fromOffset(25, 64)
	screen.BackgroundTransparency = 1
	screen.BorderSizePixel = 0
	screen.ClipsDescendants = false
	screen.ZIndex = BASE_Z + 2
	screen.Parent = root

	-- Build page containers
	local pages: { [number]: Frame } = {}
	for i = 0, 4 do
		local p = Instance.new("Frame")
		p.Name = "Page_" .. tostring(i)
		p.Size = UDim2.fromScale(1, 1)
		p.BackgroundTransparency = 1
		p.BorderSizePixel = 0
		p.Visible = (i == 0)
		p.ZIndex = BASE_Z + 3
		p.Parent = screen
		pages[i] = p
	end

	local self: RoomOMaticState = {
		root = root,
		_backdrop = backdrop,
		_callbacks = callbacks,
		_hydrated = false,
		_spriteBindings = {},
		_step = 0,
		_modelIndex = 1,
		_categoryIdx = 1,
		_showOwner = true,
		_accessMode = "open",
		_allowOthersMove = false,
		_createdRoomId = nil,
		_pendingRoomName = "",
		_pages = pages,
		_nameInput = nil :: any,
		_descInput = nil :: any,
		_catLabel = nil :: any,
		_catPopup = nil :: any,
		_radioYesImg = nil :: any,
		_radioNoImg = nil :: any,
		_step1Err = nil :: any,
		_layoutPreview = nil :: any,
		_tileCountLabel = nil :: any,
		_secOpenImg = nil :: any,
		_secDoorbellImg = nil :: any,
		_secPasswordImg = nil :: any,
		_passwordRow = nil :: any,
		_passwordInput = nil :: any,
		_confirm = nil :: any,
		_serial = 0,
		_pending = nil,
		_step3Err = nil :: any,
		_allowMoveImg = nil :: any,
		_doneRoomNameLbl = nil :: any,
		_doneRoomIdLbl = nil :: any,
		_goRoomBtn = nil :: any,
	}

	applyRomSprite(self, shellImg, "rom_shell")

	local function closeSelf()
		self._catPopup.Visible = false
		self._backdrop.Visible = false
		self.root.Visible = false
	end
	closeBtn.MouseButton1Click:Connect(closeSelf)

	-- =========================================================================
	-- PAGE 0: INTRO (`image-45.png`)
	-- =========================================================================
	local p0 = pages[0]
	local introText = createCrtLabel(
		p0,
		"IntroText",
		"You can decorate and furnish your room however you like and no one can tell you to tidy up or turn the music down. It's up to you if you let everyone in or just a chosen few, or lock the door and chill by yourself. Get creating and in a couple of minutes you'll have your own Habbo Hotel space.",
		222,
		92,
		11,
		14,
		false,
		Enum.TextXAlignment.Left,
		BASE_Z + 4
	)
	introText.TextTruncate = Enum.TextTruncate.None
	introText.TextWrapped = true
	introText.TextYAlignment = Enum.TextYAlignment.Top

	local guyImg = Instance.new("ImageLabel")
	guyImg.Name = "WireframeGuy"
	guyImg.Size = UDim2.fromOffset(16, 42)
	guyImg.Position = UDim2.fromOffset(237, 35)
	guyImg.BackgroundTransparency = 1
	guyImg.ResampleMode = Enum.ResamplerMode.Pixelated
	guyImg.ZIndex = BASE_Z + 4
	applyRomSprite(self, guyImg, "rom_guy")
	guyImg.Parent = p0

	createCrtLine(p0, 7, 114, 255, BASE_Z + 4)

	local girlImg = Instance.new("ImageLabel")
	girlImg.Name = "WireframeGirl"
	girlImg.Size = UDim2.fromOffset(34, 84)
	girlImg.Position = UDim2.fromOffset(10, 128)
	girlImg.BackgroundTransparency = 1
	girlImg.ResampleMode = Enum.ResamplerMode.Pixelated
	girlImg.ZIndex = BASE_Z + 4
	applyRomSprite(self, girlImg, "rom_girl")
	girlImg.Parent = p0

	local quoteText = createCrtLabel(
		p0,
		"QuoteText",
		"Here's what one Habbo says about her room:\n\n\"My mates live miles away, but we can meet up in my room every Friday night and we don't have to worry about getting home afterwards.\" - PinkFruit",
		206,
		92,
		57,
		126,
		false,
		Enum.TextXAlignment.Left,
		BASE_Z + 4
	)
	quoteText.TextTruncate = Enum.TextTruncate.None
	quoteText.TextWrapped = true
	quoteText.TextYAlignment = Enum.TextYAlignment.Top

	createCrtLine(p0, 7, 224, 255, BASE_Z + 4)

	createCrtButton(self, p0, "RomIntroCancelBtn", "rom_ico_x", "Cancel", 19, 232, 78, BASE_Z + 5, closeSelf)
	createCrtButton(self, p0, "RomIntroStartBtn", "rom_ico_right", "Start", 169, 232, 78, BASE_Z + 5, function()
		showStep(self, 1)
	end)

	-- =========================================================================
	-- PAGE 1 (1/3): CREATE YOUR OWN ROOM (`image-46.png`)
	-- =========================================================================
	local p1 = pages[1]
	createCrtLine(p1, 7, 5, 258, BASE_Z + 4)
	createCrtLabel(p1, "Step1Title", "Create Your Own Room", 256, 12, 8, 12, true, Enum.TextXAlignment.Center, BASE_Z + 4)
	createCrtLabel(p1, "Step1Sub", "(You can change these settings later)", 256, 12, 8, 25, false, Enum.TextXAlignment.Center, BASE_Z + 4)
	createCrtLine(p1, 7, 40, 258, BASE_Z + 4)

	createCrtLabel(p1, "RoomNameLbl", "Room name:", 112, 14, 10, 50, false, Enum.TextXAlignment.Right, BASE_Z + 4)
	local nameInput = Instance.new("TextBox")
	nameInput.Name = "RomNameInput"
	nameInput.Size = UDim2.fromOffset(130, 16)
	nameInput.Position = UDim2.fromOffset(128, 49)
	nameInput.BackgroundColor3 = COL.InputBg
	nameInput.BorderSizePixel = 0
	nameInput.Font = ClassicTheme.FontMain
	nameInput.TextSize = 11
	nameInput.TextColor3 = COL.Black
	nameInput.TextXAlignment = Enum.TextXAlignment.Left
	nameInput.TextYAlignment = Enum.TextYAlignment.Center
	nameInput.ClearTextOnFocus = false
	nameInput.Text = ""
	nameInput.PlaceholderText = ""
	nameInput.ZIndex = BASE_Z + 5
	addStroke(nameInput, COL.Black, 1)
	local npad = Instance.new("UIPadding")
	npad.PaddingLeft = UDim.new(0, 3)
	npad.PaddingRight = UDim.new(0, 3)
	npad.Parent = nameInput
	nameInput.Parent = p1
	self._nameInput = nameInput

	createCrtLabel(p1, "OwnerLbl", "Owner:", 112, 14, 10, 70, false, Enum.TextXAlignment.Right, BASE_Z + 4)
	local ownerBox = Instance.new("Frame")
	ownerBox.Name = "OwnerBox"
	ownerBox.Size = UDim2.fromOffset(130, 15)
	ownerBox.Position = UDim2.fromOffset(128, 69)
	ownerBox.BackgroundColor3 = COL.OwnerBg
	ownerBox.BorderSizePixel = 0
	ownerBox.ZIndex = BASE_Z + 4
	addStroke(ownerBox, COL.Black, 1)
	ownerBox.Parent = p1

	local ownerVal = ClassicTheme.createLabel(
		ownerBox,
		"OwnerValue",
		callbacks.localUserName,
		UDim2.fromOffset(124, 13),
		UDim2.fromOffset(3, 1),
		11,
		false,
		COL.Black,
		Enum.TextXAlignment.Left
	)
	ownerVal.TextTruncate = Enum.TextTruncate.AtEnd
	ownerVal.ZIndex = BASE_Z + 5

	createCrtLabel(p1, "CatPrompt", "Choose a category for your room.", 240, 12, 16, 90, false, Enum.TextXAlignment.Left, BASE_Z + 4)

	-- Authentic rounded light-grey Category Dropdown Pill (`image-46.png`: 237x22, r=6, 1px black border, vertical dotted divider, ▼)
	local catBtn = Instance.new("TextButton")
	catBtn.Name = "RomCategoryBtn"
	catBtn.Text = ""
	catBtn.AutoButtonColor = false
	catBtn.Size = UDim2.fromOffset(237, 22)
	catBtn.Position = UDim2.fromOffset(15, 105)
	catBtn.BackgroundColor3 = COL.DropdownBg
	catBtn.BorderSizePixel = 0
	catBtn.ZIndex = BASE_Z + 5
	addStroke(catBtn, COL.Black, 1)
	catBtn.Parent = p1

	local catLabel = ClassicTheme.createLabel(
		catBtn,
		"CatLabel",
		CATEGORY_CHOICES[1].label,
		UDim2.fromOffset(206, 16),
		UDim2.fromOffset(8, 3),
		11,
		false,
		COL.Black,
		Enum.TextXAlignment.Left
	)
	catLabel.TextYAlignment = Enum.TextYAlignment.Center
	catLabel.TextTruncate = Enum.TextTruncate.AtEnd
	catLabel.ZIndex = BASE_Z + 6
	self._catLabel = catLabel

	-- Dotted vertical divider inside dropdown pill at x=218
	for dy = 2, 18, 2 do
		local dot = Instance.new("Frame")
		dot.Size = UDim2.fromOffset(1, 1)
		dot.Position = UDim2.fromOffset(218, dy)
		dot.BackgroundColor3 = COL.Black
		dot.BorderSizePixel = 0
		dot.ZIndex = BASE_Z + 6
		dot.Parent = catBtn
	end

	local dropArrow = Instance.new("ImageLabel")
	dropArrow.Name = "DropArrow"
	dropArrow.Size = UDim2.fromOffset(9, 5)
	dropArrow.Position = UDim2.fromOffset(223, 9)
	dropArrow.BackgroundTransparency = 1
	dropArrow.ResampleMode = Enum.ResamplerMode.Pixelated
	dropArrow.ZIndex = BASE_Z + 6
	applyRomSprite(self, dropArrow, "rom_dropdown_arrow")
	dropArrow.Parent = catBtn

	-- Dropdown popup overlay listing all categories
	local catPopup = Instance.new("ScrollingFrame")
	catPopup.Name = "RomCategoryPopup"
	catPopup.Size = UDim2.fromOffset(237, 114)
	catPopup.Position = UDim2.fromOffset(15, 128)
	catPopup.BackgroundColor3 = COL.DropdownBg
	catPopup.BorderSizePixel = 0
	catPopup.ScrollBarThickness = 5
	catPopup.CanvasSize = UDim2.fromOffset(0, #CATEGORY_CHOICES * 16 + 4)
	catPopup.Visible = false
	catPopup.ZIndex = BASE_Z + 20
	addStroke(catPopup, COL.Black, 1)
	catPopup.Parent = p1
	self._catPopup = (catPopup :: any) :: Frame

	for cIdx, choice in CATEGORY_CHOICES do
		local optBtn = Instance.new("TextButton")
		optBtn.Name = "CatOpt_" .. tostring(cIdx)
		optBtn.Text = ""
		optBtn.AutoButtonColor = false
		optBtn.Size = UDim2.fromOffset(228, 16)
		optBtn.Position = UDim2.fromOffset(2, (cIdx - 1) * 16 + 2)
		optBtn.BackgroundColor3 = COL.DropdownBg
		optBtn.BorderSizePixel = 0
		optBtn.ZIndex = BASE_Z + 21
		optBtn.Parent = catPopup

		local optLbl = ClassicTheme.createLabel(
			optBtn,
			"Lbl",
			choice.label,
			UDim2.fromOffset(222, 14),
			UDim2.fromOffset(4, 1),
			11,
			false,
			COL.Black,
			Enum.TextXAlignment.Left
		)
		optLbl.TextTruncate = Enum.TextTruncate.AtEnd
		optLbl.ZIndex = BASE_Z + 22

		optBtn.MouseEnter:Connect(function()
			optBtn.BackgroundColor3 = COL.DropdownHover
		end)
		optBtn.MouseLeave:Connect(function()
			optBtn.BackgroundColor3 = COL.DropdownBg
		end)
		optBtn.MouseButton1Click:Connect(function()
			self._categoryIdx = cIdx
			self._catPopup.Visible = false
			refreshStep1Widgets(self)
		end)
	end

	catBtn.MouseButton1Click:Connect(function()
		self._catPopup.Visible = not self._catPopup.Visible
	end)

	-- Show owner name Yes / No radios
	local showOwnerLbl = createCrtLabel(
		p1,
		"ShowOwnerPrompt",
		"Do you want your name to be displayed\nwith the room?",
		242,
		24,
		16,
		132,
		false,
		Enum.TextXAlignment.Left,
		BASE_Z + 4
	)
	showOwnerLbl.TextTruncate = Enum.TextTruncate.None
	showOwnerLbl.TextWrapped = true
	showOwnerLbl.TextYAlignment = Enum.TextYAlignment.Top

	local yesBtn = Instance.new("TextButton")
	yesBtn.Name = "RomShowOwnerYesBtn"
	yesBtn.Text = ""
	yesBtn.AutoButtonColor = false
	yesBtn.Size = UDim2.fromOffset(54, 15)
	yesBtn.Position = UDim2.fromOffset(129, 153)
	yesBtn.BackgroundTransparency = 1
	yesBtn.ZIndex = BASE_Z + 5
	yesBtn.Parent = p1

	local radioYesImg = Instance.new("ImageLabel")
	radioYesImg.Size = UDim2.fromOffset(12, 12)
	radioYesImg.Position = UDim2.fromOffset(0, 1)
	radioYesImg.BackgroundTransparency = 1
	radioYesImg.ResampleMode = Enum.ResamplerMode.Pixelated
	radioYesImg.ZIndex = BASE_Z + 5
	applyRomSprite(self, radioYesImg, "rom_radio_on")
	radioYesImg.Parent = yesBtn
	self._radioYesImg = radioYesImg
	createCrtLabel(yesBtn, "Lbl", "Yes", 34, 13, 18, 1, false, Enum.TextXAlignment.Left, BASE_Z + 5)

	local noBtn = Instance.new("TextButton")
	noBtn.Name = "RomShowOwnerNoBtn"
	noBtn.Text = ""
	noBtn.AutoButtonColor = false
	noBtn.Size = UDim2.fromOffset(50, 15)
	noBtn.Position = UDim2.fromOffset(196, 153)
	noBtn.BackgroundTransparency = 1
	noBtn.ZIndex = BASE_Z + 5
	noBtn.Parent = p1

	local radioNoImg = Instance.new("ImageLabel")
	radioNoImg.Size = UDim2.fromOffset(12, 12)
	radioNoImg.Position = UDim2.fromOffset(0, 1)
	radioNoImg.BackgroundTransparency = 1
	radioNoImg.ResampleMode = Enum.ResamplerMode.Pixelated
	radioNoImg.ZIndex = BASE_Z + 5
	applyRomSprite(self, radioNoImg, "rom_radio_off")
	radioNoImg.Parent = noBtn
	self._radioNoImg = radioNoImg
	createCrtLabel(noBtn, "Lbl", "No", 30, 13, 18, 1, false, Enum.TextXAlignment.Left, BASE_Z + 5)

	yesBtn.MouseButton1Click:Connect(function()
		self._showOwner = true
		refreshStep1Widgets(self)
	end)
	noBtn.MouseButton1Click:Connect(function()
		self._showOwner = false
		refreshStep1Widgets(self)
	end)

	-- Room description multiline input
	createCrtLabel(p1, "DescPrompt", "Room description:", 140, 12, 16, 175, false, Enum.TextXAlignment.Left, BASE_Z + 4)

	local step1Err = ClassicTheme.createLabel(
		p1,
		"Step1Error",
		"",
		UDim2.fromOffset(135, 12),
		UDim2.fromOffset(120, 175),
		10,
		false,
		COL.ErrorCol,
		Enum.TextXAlignment.Right
	)
	step1Err.ZIndex = BASE_Z + 5
	self._step1Err = step1Err

	local descInput = Instance.new("TextBox")
	descInput.Name = "RomDescInput"
	descInput.Size = UDim2.fromOffset(238, 29)
	descInput.Position = UDim2.fromOffset(15, 190)
	descInput.BackgroundColor3 = COL.InputBg
	descInput.BorderSizePixel = 0
	descInput.Font = ClassicTheme.FontMain
	descInput.TextSize = 11
	descInput.TextColor3 = COL.Black
	descInput.TextXAlignment = Enum.TextXAlignment.Left
	descInput.TextYAlignment = Enum.TextYAlignment.Top
	descInput.TextWrapped = true
	descInput.MultiLine = true
	descInput.ClearTextOnFocus = false
	descInput.Text = ""
	descInput.PlaceholderText = ""
	descInput.ZIndex = BASE_Z + 5
	addStroke(descInput, COL.Black, 1)
	local dpad = Instance.new("UIPadding")
	dpad.PaddingLeft = UDim.new(0, 3)
	dpad.PaddingRight = UDim.new(0, 3)
	dpad.PaddingTop = UDim.new(0, 2)
	dpad.Parent = descInput
	descInput.Parent = p1
	self._descInput = descInput

	createCrtLine(p1, 7, 224, 258, BASE_Z + 4)
	createCrtButton(self, p1, "RomStep1CancelBtn", "rom_ico_x", "Cancel", 7, 232, 78, BASE_Z + 5, closeSelf)
	createCrtLabel(p1, "Step1PageNum", "1/3", 40, 12, 116, 235, false, Enum.TextXAlignment.Center, BASE_Z + 4)
	createCrtButton(self, p1, "RomStep1NextBtn", "rom_ico_right", "Start", 188, 232, 78, BASE_Z + 5, function()
		local raw = string.gsub(self._nameInput.Text or "", "^%s*(.-)%s*$", "%1")
		if #raw < 2 then
			self._step1Err.Text = "Enter room name (2+ chars)!"
			return
		end
		self._step1Err.Text = ""
		showStep(self, 2)
	end)

	-- =========================================================================
	-- PAGE 2 (2/3): CHOOSE THE LAYOUT OF YOUR ROOM (`image-47.png`)
	-- =========================================================================
	local p2 = pages[2]
	createCrtLine(p2, 8, 8, 258, BASE_Z + 4)
	createCrtLabel(p2, "Step2Title", "Choose the layout of your room", 256, 12, 8, 20, false, Enum.TextXAlignment.Center, BASE_Z + 4)
	createCrtLine(p2, 8, 41, 258, BASE_Z + 4)

	local prevLayoutBtn = Instance.new("TextButton")
	prevLayoutBtn.Name = "RomPrevLayoutBtn"
	prevLayoutBtn.Text = ""
	prevLayoutBtn.AutoButtonColor = false
	prevLayoutBtn.Size = UDim2.fromOffset(29, 33)
	prevLayoutBtn.Position = UDim2.fromOffset(34, 116)
	prevLayoutBtn.BackgroundTransparency = 1
	prevLayoutBtn.ZIndex = BASE_Z + 5
	prevLayoutBtn.Parent = p2

	local prevArrowImg = Instance.new("ImageLabel")
	prevArrowImg.Size = UDim2.fromOffset(25, 29)
	prevArrowImg.Position = UDim2.fromOffset(2, 2)
	prevArrowImg.BackgroundTransparency = 1
	prevArrowImg.ResampleMode = Enum.ResamplerMode.Pixelated
	prevArrowImg.ZIndex = BASE_Z + 5
	applyRomSprite(self, prevArrowImg, "rom_arrow_left")
	prevArrowImg.Parent = prevLayoutBtn

	local layoutPreview = Instance.new("ImageLabel")
	layoutPreview.Name = "RomLayoutPreview"
	layoutPreview.Size = UDim2.fromOffset(104, 78)
	layoutPreview.Position = UDim2.fromOffset(84, 91)
	layoutPreview.BackgroundTransparency = 1
	layoutPreview.ResampleMode = Enum.ResamplerMode.Pixelated
	layoutPreview.ZIndex = BASE_Z + 5
	applyRomSprite(self, layoutPreview, "rom_model_a")
	layoutPreview.Parent = p2
	self._layoutPreview = layoutPreview

	local nextLayoutBtn = Instance.new("TextButton")
	nextLayoutBtn.Name = "RomNextLayoutBtn"
	nextLayoutBtn.Text = ""
	nextLayoutBtn.AutoButtonColor = false
	nextLayoutBtn.Size = UDim2.fromOffset(29, 33)
	nextLayoutBtn.Position = UDim2.fromOffset(209, 116)
	nextLayoutBtn.BackgroundTransparency = 1
	nextLayoutBtn.ZIndex = BASE_Z + 5
	nextLayoutBtn.Parent = p2

	local nextArrowImg = Instance.new("ImageLabel")
	nextArrowImg.Size = UDim2.fromOffset(25, 29)
	nextArrowImg.Position = UDim2.fromOffset(2, 2)
	nextArrowImg.BackgroundTransparency = 1
	nextArrowImg.ResampleMode = Enum.ResamplerMode.Pixelated
	nextArrowImg.ZIndex = BASE_Z + 5
	applyRomSprite(self, nextArrowImg, "rom_arrow_right")
	nextArrowImg.Parent = nextLayoutBtn

	prevLayoutBtn.MouseButton1Click:Connect(function()
		self._modelIndex -= 1
		refreshStep2Layout(self)
	end)
	nextLayoutBtn.MouseButton1Click:Connect(function()
		self._modelIndex += 1
		refreshStep2Layout(self)
	end)

	local tileCountLbl = createCrtLabel(
		p2,
		"RomTileCountLabel",
		"Room size: 104 tiles",
		240,
		14,
		16,
		193,
		false,
		Enum.TextXAlignment.Center,
		BASE_Z + 4
	)
	self._tileCountLabel = tileCountLbl

	createCrtLine(p2, 8, 223, 258, BASE_Z + 4)
	createCrtButton(self, p2, "RomStep2PrevBtn", "rom_ico_left", "Previous", 7, 232, 98, BASE_Z + 5, function()
		showStep(self, 1)
	end)
	createCrtLabel(p2, "Step2PageNum", "2/3", 40, 12, 116, 235, false, Enum.TextXAlignment.Center, BASE_Z + 4)
	createCrtButton(self, p2, "RomStep2NextBtn", "rom_ico_right", "Next", 176, 232, 90, BASE_Z + 5, function()
		showStep(self, 3)
	end)

	-- =========================================================================
	-- PAGE 3 (3/3): SECURITY (`image-48.png`)
	-- =========================================================================
	local p3 = pages[3]
	createCrtLine(p3, 8, 8, 258, BASE_Z + 4)
	createCrtLabel(p3, "Step3Title", "Security", 256, 12, 8, 20, false, Enum.TextXAlignment.Center, BASE_Z + 4)
	createCrtLine(p3, 8, 41, 258, BASE_Z + 4)

	local function createSecRadio(name: string, y: number, label: string, mode: "open" | "doorbell" | "password"): ImageLabel
		local btn = Instance.new("TextButton")
		btn.Name = name
		btn.Text = ""
		btn.AutoButtonColor = false
		btn.Size = UDim2.fromOffset(244, 14)
		btn.Position = UDim2.fromOffset(20, y)
		btn.BackgroundTransparency = 1
		btn.ZIndex = BASE_Z + 5
		btn.Parent = p3

		local img = Instance.new("ImageLabel")
		img.Size = UDim2.fromOffset(12, 12)
		img.Position = UDim2.fromOffset(0, 1)
		img.BackgroundTransparency = 1
		img.ResampleMode = Enum.ResamplerMode.Pixelated
		img.ZIndex = BASE_Z + 5
		applyRomSprite(self, img, if mode == "open" then "rom_radio_on" else "rom_radio_off")
		img.Parent = btn

		createCrtLabel(btn, "Lbl", label, 224, 13, 18, 1, false, Enum.TextXAlignment.Left, BASE_Z + 5)

		btn.MouseButton1Click:Connect(function()
			self._accessMode = mode
			self._step3Err.Text = ""
			refreshStep3Widgets(self)
		end)
		return img
	end

	self._secOpenImg = createSecRadio("RomSecOpenBtn", 51, "Door open", "open")
	self._secDoorbellImg = createSecRadio("RomSecDoorbellBtn", 66, "Door locked - visitors have to ring doorbell", "doorbell")
	self._secPasswordImg = createSecRadio("RomSecPasswordBtn", 81, "Password for selected", "password")

	-- Conditional password field shown ONLY when "Password for selected" is active!
	local pwRow = Instance.new("Frame")
	pwRow.Name = "PasswordRow"
	pwRow.Size = UDim2.fromOffset(220, 20)
	pwRow.Position = UDim2.fromOffset(38, 102)
	pwRow.BackgroundTransparency = 1
	pwRow.Visible = false
	pwRow.ZIndex = BASE_Z + 5
	pwRow.Parent = p3
	self._passwordRow = pwRow

	createCrtLabel(pwRow, "PwLbl", "Password:", 58, 14, 0, 2, false, Enum.TextXAlignment.Left, BASE_Z + 5)
	local function passwordField(name: string, y: number): TextBox
		local pwInput = Instance.new("TextBox")
		pwInput.Name = name
		pwInput.Size = UDim2.fromOffset(146, 16)
		pwInput.Position = UDim2.fromOffset(60, y)
		pwInput.BackgroundColor3 = COL.InputBg
		pwInput.BorderSizePixel = 0
		pwInput.Font = ClassicTheme.FontMain
		pwInput.TextSize = 11
		pwInput.TextColor3 = COL.Black
		pwInput.TextXAlignment = Enum.TextXAlignment.Left
		pwInput.TextYAlignment = Enum.TextYAlignment.Center
		pwInput.ClearTextOnFocus = false
		pwInput.Text = ""
		pwInput.PlaceholderText = ""
		pwInput.ZIndex = BASE_Z + 6
		addStroke(pwInput, COL.Black, 1)
		local pwpad = Instance.new("UIPadding")
		pwpad.PaddingLeft = UDim.new(0, 3)
		pwpad.Parent = pwInput
		pwInput.Parent = pwRow
		return pwInput
	end
	self._passwordInput = passwordField("RomPasswordInput", 1)
	createCrtLabel(pwRow, "Repeat", "Repeat:", 58, 14, 0, 23, false, Enum.TextXAlignment.Left, BASE_Z + 5)
	self._confirm = passwordField("ConfirmPassword", 22)
	local step3Err = createCrtLabel(p3, "Step3Err", "", 220, 14, 24, 147, true, Enum.TextXAlignment.Left, BASE_Z + 5)
	step3Err.TextColor3 = COL.ErrorCol
	self._step3Err = step3Err

	-- Checkbox: "Let other people move your furniture and place their own. (Furniture cannot be stolen.)"
	local allowBtn = Instance.new("TextButton")
	allowBtn.Name = "RomAllowMoveBtn"
	allowBtn.Text = ""
	allowBtn.AutoButtonColor = false
	allowBtn.Size = UDim2.fromOffset(244, 42)
	allowBtn.Position = UDim2.fromOffset(20, 171)
	allowBtn.BackgroundTransparency = 1
	allowBtn.ZIndex = BASE_Z + 5
	allowBtn.Parent = p3

	local allowImg = Instance.new("ImageLabel")
	allowImg.Size = UDim2.fromOffset(10, 10)
	allowImg.Position = UDim2.fromOffset(0, 2)
	allowImg.BackgroundTransparency = 1
	allowImg.ResampleMode = Enum.ResamplerMode.Pixelated
	allowImg.ZIndex = BASE_Z + 5
	applyRomSprite(self, allowImg, "rom_check_off")
	allowImg.Parent = allowBtn
	self._allowMoveImg = allowImg

	local allowLbl = createCrtLabel(
		allowBtn,
		"Lbl",
		"Let other people move your furniture and place their own. (Furniture cannot be stolen.)",
		222,
		42,
		18,
		0,
		false,
		Enum.TextXAlignment.Left,
		BASE_Z + 5
	)
	allowLbl.TextTruncate = Enum.TextTruncate.None
	allowLbl.TextWrapped = true
	allowLbl.TextYAlignment = Enum.TextYAlignment.Top

	allowBtn.MouseButton1Click:Connect(function()
		self._allowOthersMove = not self._allowOthersMove
		refreshStep3Widgets(self)
	end)

	createCrtButton(self, p3, "RomStep3PrevBtn", "rom_ico_left", "Previous", 7, 232, 98, BASE_Z + 5, function()
		if not self._pending then showStep(self, 2) end
	end)
	createCrtLabel(p3, "Step3PageNum", "3/3", 40, 12, 116, 235, false, Enum.TextXAlignment.Center, BASE_Z + 4)
	createCrtButton(self, p3, "RomStep3DoneBtn", "rom_ico_right", "Done", 176, 232, 90, BASE_Z + 5, function()
		if self._pending then return end
		local roomName = string.gsub(self._nameInput.Text or "", "^%s*(.-)%s*$", "%1")
		if #roomName < 2 then
			showStep(self, 1)
			self._step1Err.Text = "Enter room name (2+ chars)!"
			return
		end
		local cleanPassword: string? = nil
		if self._accessMode == "password" then
			local trimmedPw = string.gsub(self._passwordInput.Text or "", "^%s*(.-)%s*$", "%1")
			if #trimmedPw < 1 then
				self._step3Err.Text = "Enter a room password!"
				return
			end
			if #trimmedPw > 32 then
				self._step3Err.Text = "Password exceeds 32 bytes."
				return
			end
			if trimmedPw ~= string.gsub(self._confirm.Text, "^%s*(.-)%s*$", "%1") then
				self._step3Err.Text = "Passwords do not match."
				return
			end
			cleanPassword = trimmedPw
		end
		self._step3Err.Text = ""
		local roomDesc = string.gsub(self._descInput.Text or "", "^%s*(.-)%s*$", "%1")
		local modelId = RoomModels.KioskModelIds[self._modelIndex] or "model_a"
		local cat = CATEGORY_CHOICES[self._categoryIdx] or CATEGORY_CHOICES[1]
		self._pendingRoomName = roomName
		self._createdRoomId = nil

		self._serial += 1
		local requestId = self._serial
		self._pending = requestId
		self._step3Err.Text = "Creating room..."
		task.delay(20, function()
			if self._pending == requestId and self.root.Parent then
				self._pending = nil
				self._step3Err.Text = "Check Own Rooms before retrying."
			end
		end)
		callbacks.onCreateRoom(roomName, roomDesc, modelId, 25, {
			requestId = requestId,
			category = cat.id,
			showOwner = self._showOwner,
			accessMode = self._accessMode,
			password = cleanPassword,
			allowOthersMove = self._allowOthersMove,
			autoEnter = false,
		})
	end)

	-- =========================================================================
	-- PAGE 4: CONGRATULATIONS! (`image-49.png`)
	-- =========================================================================
	local p4 = pages[4]
	local congratsLbl = createCrtLabel(
		p4,
		"CongratsText",
		"Congratulations! You're now the proud owner\nof your own Habbo Hotel room.",
		244,
		30,
		14,
		79,
		false,
		Enum.TextXAlignment.Center,
		BASE_Z + 4
	)
	congratsLbl.TextTruncate = Enum.TextTruncate.None
	congratsLbl.TextWrapped = true
	congratsLbl.TextYAlignment = Enum.TextYAlignment.Top

	local doneRoomNameLbl = createCrtLabel(
		p4,
		"RomDoneRoomName",
		"Room name: ",
		244,
		16,
		14,
		121,
		false,
		Enum.TextXAlignment.Center,
		BASE_Z + 4
	)
	self._doneRoomNameLbl = doneRoomNameLbl
	self._doneRoomIdLbl = createCrtLabel(p4, "RoomNumber", "", 244, 16, 14, 141, false, Enum.TextXAlignment.Center, BASE_Z + 4)

	createCrtButton(self, p4, "RomDoneCloseBtn", "rom_ico_x", "Done", 7, 232, 78, BASE_Z + 5, closeSelf)
	self._goRoomBtn = createCrtButton(self, p4, "RomGoToRoomBtn", "rom_ico_right", "Go to your room", 132, 232, 134, BASE_Z + 5, function()
		local targetId = self._createdRoomId
		closeSelf()
		if targetId ~= nil then
			callbacks.onEnterRoom(targetId)
		end
	end)

	setmetatable(self :: any, RoomOMaticWindow)
	return (self :: any) :: RoomOMaticInstance
end

function RoomOMaticWindow.open(self: RoomOMaticState)
	ensureHydrated(self)
	if self._pending then
		self._backdrop.Visible = true
		self.root.Visible = true
		return
	end
	self._step = 0
	self._modelIndex = 1
	self._categoryIdx = 1
	self._showOwner = true
	self._accessMode = "open"
	self._allowOthersMove = false
	self._createdRoomId = nil
	self._pendingRoomName = ""
	self._nameInput.Text = ""
	self._descInput.Text = ""
	self._passwordInput.Text = ""
	self._confirm.Text = ""
	self._pending = nil
	self._step1Err.Text = ""
	self._step3Err.Text = ""
	self.root.Position = UDim2.new(0.5, -math.floor(KIOSK_W * 0.5), 1, -KIOSK_BOTTOM_OFFSET)
	self._backdrop.Visible = true
	self.root.Visible = true
	showStep(self, 0)
end

function RoomOMaticWindow.close(self: RoomOMaticState)
	self._catPopup.Visible = false
	self._backdrop.Visible = false
	self.root.Visible = false
end

function RoomOMaticWindow.isOpen(self: RoomOMaticState): boolean
	return self.root.Visible
end

function RoomOMaticWindow.setCreatedRoom(self: RoomOMaticState, roomId: string?, roomName: string?, requestId: number)
	if self._pending == nil or requestId ~= self._pending then return end
	self._pending = nil
	if not self.root.Visible then return end
	if not roomId or roomId == "" then
		self._step3Err.Text = "Room creation failed."
		return
	end
	self._createdRoomId = roomId
	self._doneRoomIdLbl.Text = "Room ID: " .. roomId
	showStep(self, 4)
	if roomName ~= nil and roomName ~= "" then
		self._pendingRoomName = roomName
		if self._step == 4 then
			self._doneRoomNameLbl.Text = "Room name: " .. roomName
		end
	end
end

function RoomOMaticWindow.getStep(self: RoomOMaticState): number
	return self._step
end

function RoomOMaticWindow.getSelectedModelId(self: RoomOMaticState): string
	return RoomModels.KioskModelIds[self._modelIndex] or "model_a"
end

function RoomOMaticWindow.destroy(self: RoomOMaticState)
	self._backdrop:Destroy()
	self.root:Destroy()
end

return RoomOMaticWindow
