--!strict
--[[
	NavigatorWindow.luau
	1:1 Pixel-Exact Authentic Habbo Hotel Navigator (hh_navigator.cst).
	Matched pixel-for-pixel to native 362x452 Habbo Shockwave references:
	- Window: "Hotel Navigator" (362x452, `Win_navigator`) in classic steel-blue dotted titlebar chrome
	  with exact 10px left/right/bottom steel-blue margins and 342x413 inner content stack
	- Top Primary Tabs (y=0..57, 172+171px):
	  1. "Public Spaces" (`nav_ico_act_pr` / `nav_ico_pr`, 47x49)
	  2. "Rooms" (`nav_ico_act_gr` / `nav_ico_gr`, 38x41)
	  Active tab #D4DDE1 + 2px #9BBCC7 bottom bevel; Inactive tab #88ADBD + 2px #6695A7 bottom bevel
	- Public Spaces View:
	  - Flush #EFEFEF list card with bold "Public Rooms" + underlined "Hide Full Rooms"
	  - 16px-tall (18px pitch) rounded category pills with crisp pixel `+`/`-` & `Open >>>` sprites
	  - Split two-pill expanded room rows: #DADADA name pill (250x16) + 2px gap + occupancy-colored `Go >` pill (58x16)
	  - Optional 18px #D4DDE1 `<< Hotel view` strip when inside a room
	- Rooms View:
	  - 3 Flush Sub-Tabs (`Search`, `Own Room(s)`, `Favourites`) seamlessly merging into active sub-band
	  - Default Categories Home: #EFEFEF card with bold "Guest Rooms" + 10 collapsible/drilldown categories
	  - Category Drill-Down: 18px #D4DDE1 `<< Guest Rooms` + `Hide Full Rooms` strip over #EFEFEF split-pill room rows
	  - Own Room(s): seamless #D4DDE1 banner ("Here you can create your own room!" + beveled "Create Own Room" + `nav_ico_roomomatic`)
	    over #EFEFEF "Your Rooms." split-pill rows + Room-o-Matic builder
	- Bottom #D4DDE1 Info / Selected Room Card (flush at y=316..412, height 97px, 2px #9BBCC7 top bevel):
	  - Public Spaces default: `nav_bellhop` (49x70)
	  - Guest Rooms default: `nav_guest_couple` (55x57)
	  - Own Room(s) default: `nav_own_key` (54x56 Big Golden Key)
	  - Selected Room: `thumb_*` or `door_open`/`door_closed`/`door_password` + bold "(occ/max) Owner: ..." +
	    authentic beveled `Add to favourites` / `Modify` + double-ringed primary `Go` button
	- Authentic 15px Habbo pixel scrollbar (`scroll_up`, `scroll_down`, `scroll_lift`)
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")

local RoomModels = require(Shared.Config.RoomModels)
local PublicRoomPreviewMeta = require(Shared.Assets.PublicRoomPreviewMeta)
local ClassicTheme = require(script.Parent.ClassicTheme)
local WindowManager = require(script.Parent.WindowManager)
local RealV7SpriteCache = require(script.Parent.Parent.Render.RealV7SpriteCache)
local VolterText = require(script.Parent.Parent.Render.VolterText)

export type NavigatorCallbacks = {
	onEnterRoom: (roomId: string) -> (),
	onRefresh: () -> (),
	onCreateRoom: (name: string, description: string, modelId: string, maxUsers: number) -> (),
	onOpenRoomOMatic: (() -> ())?,
	onModifyRoom: ((roomId: string) -> ())?,
	onHotelView: (() -> ())?,
	localUserId: number?,
	localUserName: string?,
}

export type NavigatorMainTab = "public" | "rooms"
export type NavigatorRoomsSubTab = "categories" | "search" | "own" | "favourites"

export type NavigatorInstance = {
	window: WindowManager.WindowHandle,
	setRooms: (self: NavigatorInstance, rooms: { any }, currentRoomId: string?) -> (),
	setMainTab: (self: NavigatorInstance, tab: NavigatorMainTab) -> (),
	setRoomsSubTab: (self: NavigatorInstance, subTab: NavigatorRoomsSubTab) -> (),
	toggleCategory: (self: NavigatorInstance, categoryId: string) -> (),
	toggleFavourite: (self: NavigatorInstance, roomId: string) -> boolean,
	getActiveMainTab: (self: NavigatorInstance) -> NavigatorMainTab,
	getActiveRoomsSubTab: (self: NavigatorInstance) -> NavigatorRoomsSubTab,
	show: (self: NavigatorInstance) -> (),
	hide: (self: NavigatorInstance) -> (),
	isOpen: (self: NavigatorInstance) -> boolean,
	toggle: (self: NavigatorInstance) -> (),
}

type PublicCategoryDef = {
	id: string,
	label: string,
	roomIds: { string },
}

type GuestCategoryDef = {
	id: string,
	label: string,
	keywords: { string },
}

type ScrollbarWidget = {
	bar: Frame,
	scroll: ScrollingFrame,
	track: Frame,
	thumb: Frame,
	sync: () -> (),
}

type NavigatorState = {
	window: WindowManager.WindowHandle,
	_callbacks: NavigatorCallbacks,
	_mainTab: NavigatorMainTab,
	_roomsSubTab: NavigatorRoomsSubTab,
	_selectedGuestCatId: string?,
	_creatingRoom: boolean,
	_hideFullRooms: boolean,
	_searchQuery: string,
	_rooms: { any },
	_currentRoomId: string?,
	_selectedPublicRoomId: string?,
	_selectedGuestRoomId: string?,
	_expandedCategories: { [string]: boolean },
	_expandedGuestCats: { [string]: boolean },
	_favourites: { [string]: boolean? },
	_showBottomInfo: boolean,
	-- Top primary tabs
	_pubTabBtn: TextButton,
	_pubTabIcon: ImageLabel,
	_pubTabBevel: Frame,
	_roomsTabBtn: TextButton,
	_roomsTabIcon: ImageLabel,
	_roomsTabBevel: Frame,
	-- Public Spaces view
	_publicView: Frame,
	_pubActionStrip: Frame,
	_pubActionHideBtn: TextButton,
	_pubActionHideLine: Frame,
	_pubInnerCard: Frame,
	_publicHideFullBtn: TextButton,
	_publicHideFullLine: Frame,
	_publicScroll: ScrollingFrame,
	_publicScrollbar: ScrollbarWidget,
	-- Rooms view
	_roomsView: Frame,
	_subTabSearchBtn: TextButton,
	_subTabSearchIcon: ImageLabel,
	_subTabSearchSeam: Frame,
	_subTabOwnBtn: TextButton,
	_subTabOwnIcon: ImageLabel,
	_subTabOwnSeam: Frame,
	_subTabFavBtn: TextButton,
	_subTabFavIcon: ImageLabel,
	_subTabFavSeam: Frame,
	_roomsBreadcrumbStrip: Frame,
	_roomsActionLeftBtn: TextButton,
	_roomsStripHideBtn: TextButton,
	_roomsStripHideLine: Frame,
	_ownCreateBanner: Frame,
	_searchBarFrame: Frame,
	_searchBox: TextBox,
	_roomsListCard: Frame,
	_roomsListHeader: TextLabel,
	_roomsCardHideBtn: TextButton,
	_roomsCardHideLine: Frame,
	_roomsScroll: ScrollingFrame,
	_roomsScrollbar: ScrollbarWidget,
	-- Room-o-Matic panel
	_createPanel: Frame,
	_selectedModelId: string,
	_selectedCap: number,
	_modelButtons: { [string]: TextButton },
	_capButtons: { [number]: TextButton },
	_nameInput: TextBox,
	_descInput: TextBox,
	_statusLabel: TextLabel,
	-- Bottom info / detail panel
	_infoPanel: Frame,
	_infoArt: ImageLabel,
	_infoArtBorder: Frame,
	_infoTitle: TextLabel,
	_infoSubline: TextLabel,
	_infoBody: TextLabel,
	_infoModifyBtn: TextButton,
	_infoFavBtn: TextButton,
	_infoGoOuter: Frame,
	_infoGoBtn: TextButton,
	_infoCloseBtn: TextButton,
}

-- Exact 1:1 RGB palette sampled directly from the authentic Habbo Navigator screenshots
local NAV_COL = table.freeze({
	TabActive = Color3.fromRGB(212, 221, 225), -- #D4DDE1
	TabActiveBevel = Color3.fromRGB(155, 188, 199), -- #9BBCC7
	TabInactive = Color3.fromRGB(136, 173, 189), -- #88ADBD
	TabInactiveBevel = Color3.fromRGB(102, 149, 167), -- #6695A7
	ListCardBg = Color3.fromRGB(239, 239, 239), -- #EFEFEF
	RowNeutral = Color3.fromRGB(218, 218, 218), -- #DADADA (left pill of split room row)
	RowSelected = Color3.fromRGB(194, 214, 228), -- #C2D6E4
	PillGreen = Color3.fromRGB(99, 192, 127), -- #63C07F (1..69% occupancy)
	PillYellow = Color3.fromRGB(230, 198, 64), -- #E6C640 (70..99% occupancy)
	PillRed = Color3.fromRGB(204, 51, 51), -- #CC3333 (100% full)
	PillSilver = Color3.fromRGB(192, 192, 192), -- #C0C0C0 (empty 0 players)
	ActionLink = Color3.fromRGB(59, 98, 115), -- #3B6273 ("Guest Rooms" / "Hotel view")
	HideFullLink = Color3.fromRGB(128, 128, 128), -- #808080 ("Hide Full Rooms")
	ButtonBg = Color3.fromRGB(239, 239, 239), -- #EFEFEF
	ButtonBevelDark = Color3.fromRGB(192, 192, 192), -- #C0C0C0 inner bottom-right bevel
	ButtonShadow = Color3.fromRGB(162, 176, 183), -- subtle 1px drop under buttons on #D4DDE1
	BorderDark = Color3.fromRGB(0, 0, 0), -- #000000 crisp 1px Habbo outline
	TextDark = Color3.fromRGB(0, 0, 0),
	TextMuted = Color3.fromRGB(92, 98, 104),
	TextWhite = Color3.fromRGB(255, 255, 255),
	ScrollTrack = Color3.fromRGB(222, 222, 222), -- #DEDEDE
	ScrollThumb = Color3.fromRGB(238, 238, 238), -- #EEEEEE
})

-- Exact 6 Classic Public Space Categories matching reference screenshot order
local PUBLIC_CATEGORIES: { PublicCategoryDef } = {
	{ id = "entertainment", label = "Entertainment", roomIds = { "pub_theatredrome", "pub_cinema" } },
	{ id = "cafes", label = "Restaurants & Cafes", roomIds = { "pub_cafe_ole" } },
	{ id = "lounges", label = "Lounges & Clubs", roomIds = { "pub_welcome_lounge", "pub_club_massiva" } },
	{ id = "outside", label = "Outdoors", roomIds = { "pub_sun_terrace", "pub_terrace_md", "pub_park_a", "pub_park_b" } },
	{ id = "swimming", label = "Swimming", roomIds = { "pub_pool_b", "pub_pool_tower" } },
	{ id = "hallways", label = "Hotel Corridors", roomIds = {} },
	{ id = "games", label = "Games", roomIds = {} },
}

-- Exact 10 Classic Guest Room Categories matching reference screenshot order (preserving test category IDs)
local GUEST_CATEGORIES: { GuestCategoryDef } = {
	{
		id = "chill",
		label = "Hangouts: Sit around and chat",
		keywords = { "chill", "chat", "lounge", "hang", "talk", "meet", "room", "studio" },
	},
	{
		id = "staff_hq",
		label = "Organizations: Gather your groups here",
		keywords = { "staff", "hq", "mod", "office", "org", "agency", "group", "army" },
	},
	{
		id = "salons",
		label = "Themed: Pretty scenery",
		keywords = { "theme", "salon", "hair", "model", "fashion", "park", "garden", "beach" },
	},
	{
		id = "gaming",
		label = "Interactive: Games and events",
		keywords = { "game", "race", "falling", "kick", "wobble", "battle", "maze", "event", "quest" },
	},
	{ id = "misc", label = "Others: All other rooms", keywords = {} },
	{
		id = "help",
		label = "Polls: Questionnaires and feedback queries",
		keywords = { "poll", "help", "centre", "center", "guide", "welcome", "quiz" },
	},
	{
		id = "maze",
		label = "Embassies: Represent your country",
		keywords = { "embassy", "country", "uk", "usa", "canada", "finland" },
	},
	{
		id = "restaurants",
		label = "Music & Clubs: Trax songs & lounges",
		keywords = { "trax", "music", "disco", "bar", "club", "pub", "cafe", "restaurant", "diner" },
	},
	{
		id = "giveaways",
		label = "Donations & Giveaways: Junk disposal area",
		keywords = { "giveaway", "free", "donat", "junk", "drop" },
	},
	{
		id = "trade",
		label = "Trading: Exchange or gamble",
		keywords = { "trade", "shop", "rare", "furni", "casino", "market", "grabber" },
	},
}

local PUBLIC_THUMBS: { [string]: string } = {
	pub_welcome_lounge = "thumb_welcome_lounge",
	pub_cafe_ole = "thumb_cafe_ole",
	pub_sun_terrace = "thumb_habbo_lido",
	pub_club_massiva = "thumb_club_massiva",
	pub_theatredrome = "thumb_theatredrome",
	pub_pool_b = "thumb_habbo_lido",
	pub_pool_tower = "thumb_habbo_lido",
	pub_park_a = "thumb_habbo_lido",
	pub_park_b = "thumb_habbo_lido",
	pub_terrace_md = "thumb_habbo_lido",
	pub_cinema = "thumb_theatredrome",
}

local NavigatorWindow = {}
NavigatorWindow.__index = NavigatorWindow

local function addCorner(parent: GuiObject, radius: number)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, radius)
	corner.Parent = parent
end

local function addStroke(parent: GuiObject, color: Color3?, thickness: number?, cornerRadius: number?)
	if parent:IsA("TextButton") then
		local borderFrame = Instance.new("Frame")
		borderFrame.Name = "BorderOverlay"
		borderFrame.Size = UDim2.fromScale(1, 1)
		borderFrame.BackgroundTransparency = 1
		borderFrame.BorderSizePixel = 0
		borderFrame.Active = false
		borderFrame:SetAttribute("ZOffset", (parent:GetAttribute("ZOffset") or 4) + 1)
		if cornerRadius ~= nil and cornerRadius > 0 then
			addCorner(borderFrame, cornerRadius)
		end
		local stroke = Instance.new("UIStroke")
		stroke.Color = color or NAV_COL.BorderDark
		stroke.Thickness = thickness or 1
		stroke.Parent = borderFrame
		borderFrame.Parent = parent
		return
	end
	local stroke = Instance.new("UIStroke")
	stroke.Color = color or NAV_COL.BorderDark
	stroke.Thickness = thickness or 1
	stroke.Parent = parent
end

-- Exact 1:1 authentic Habbo beveled light button ("Create Own Room", "Add to favourites", "Modify", "Search")
-- 17px tall, #EFEFEF face, 1px #000000 rounded border (r=3), 1px #C0C0C0 bottom-right inner bevel, bold 9px Volter
local function createHabboBevelButton(
	parent: Instance,
	name: string,
	text: string,
	width: number,
	height: number,
	posX: number,
	posY: number,
	zOff: number
): TextButton
	local btn = Instance.new("TextButton")
	btn.Name = name
	btn.Size = UDim2.fromOffset(width, height)
	btn.Position = UDim2.fromOffset(posX, posY)
	btn.BackgroundColor3 = NAV_COL.ButtonBg
	btn.BorderSizePixel = 0
	btn.AutoButtonColor = false
	btn.Font = Enum.Font.SourceSansBold
	btn.TextSize = 11
	btn.TextColor3 = NAV_COL.TextDark
	btn.TextXAlignment = Enum.TextXAlignment.Center
	btn.TextYAlignment = Enum.TextYAlignment.Center
	btn.Text = text
	btn:SetAttribute("ZOffset", zOff)
	addCorner(btn, 3)
	addStroke(btn, NAV_COL.BorderDark, 1, 3)

	-- Inner bottom bevel line (#C0C0C0) matching authentic Habbo button depth
	local bevelB = Instance.new("Frame")
	bevelB.Name = "BevelB"
	bevelB.Size = UDim2.new(1, -4, 0, 1)
	bevelB.Position = UDim2.new(0, 2, 1, -2)
	bevelB.BackgroundColor3 = NAV_COL.ButtonBevelDark
	bevelB.BorderSizePixel = 0
	bevelB.Active = false
	bevelB:SetAttribute("ZOffset", zOff)
	bevelB.Parent = btn

	local bevelR = Instance.new("Frame")
	bevelR.Name = "BevelR"
	bevelR.Size = UDim2.new(0, 1, 1, -4)
	bevelR.Position = UDim2.new(1, -2, 0, 2)
	bevelR.BackgroundColor3 = NAV_COL.ButtonBevelDark
	bevelR.BorderSizePixel = 0
	bevelR.Active = false
	bevelR:SetAttribute("ZOffset", zOff)
	bevelR.Parent = btn

	btn.Parent = parent
	return btn
end

-- Exact 1:1 authentic Habbo double-ringed default primary button ("Go" in bottom room card)
-- Outer 36x23 black 2px ring -> 1px #EFEFEF gap -> inner 30x17 1px black beveled button!
local function createHabboPrimaryGoButton(
	parent: Instance,
	name: string,
	posX: number,
	posY: number,
	zOff: number
): (Frame, TextButton)
	local outer = Instance.new("Frame")
	outer.Name = name .. "Frame"
	outer.Size = UDim2.fromOffset(38, 23)
	outer.Position = UDim2.fromOffset(posX, posY)
	outer.BackgroundColor3 = NAV_COL.ButtonBg
	outer.BorderSizePixel = 0
	outer:SetAttribute("ZOffset", zOff)
	addCorner(outer, 5)
	addStroke(outer, NAV_COL.BorderDark, 2)
	outer.Parent = parent

	local btn = createHabboBevelButton(outer, name, "Go", 32, 17, 3, 3, zOff + 1)
	return outer, btn
end

local function createUnderlinedLink(
	parent: Instance,
	name: string,
	text: string,
	rightEdgeX: number,
	posY: number,
	color: Color3,
	zOff: number
): (TextButton, Frame)
	local textW = VolterText.measureText(text, false, 1)
	local btnW = math.max(textW + 6, 76)
	local btn = Instance.new("TextButton")
	btn.Name = name
	btn.AutoButtonColor = false
	btn.Size = UDim2.fromOffset(btnW, 13)
	btn.Position = UDim2.fromOffset(rightEdgeX - btnW, posY)
	btn.BackgroundTransparency = 1
	btn.BorderSizePixel = 0
	btn.Font = Enum.Font.SourceSans
	btn.TextSize = 11
	btn.TextColor3 = color
	btn.TextXAlignment = Enum.TextXAlignment.Right
	btn.Text = text
	btn:SetAttribute("ZOffset", zOff)
	btn.Parent = parent

	local line = Instance.new("Frame")
	line.Name = name .. "Line"
	line.Size = UDim2.fromOffset(textW, 1)
	line.Position = UDim2.fromOffset(rightEdgeX - textW, posY + 11)
	line.BackgroundColor3 = color
	line.BorderSizePixel = 0
	line.Active = false
	line:SetAttribute("ZOffset", zOff)
	line.Parent = parent

	return btn, line
end

local function updateUnderlinedLink(btn: TextButton, line: Frame, text: string, rightEdgeX: number)
	btn.Text = text
	local textW = VolterText.measureText(text, false, 1)
	local btnW = math.max(textW + 6, 76)
	btn.Size = UDim2.fromOffset(btnW, 13)
	btn.Position = UDim2.fromOffset(rightEdgeX - btnW, btn.Position.Y.Offset)
	line.Size = UDim2.fromOffset(textW, 1)
	line.Position = UDim2.fromOffset(rightEdgeX - textW, line.Position.Y.Offset)
end

-- Strict Habbo occupancy color coding:
-- Empty (0) -> Gray (#C0C0C0) | Some players (1..69%) -> Green (#63C07F) | Almost full (70..99%) -> Yellow | Full (100%) -> Red
local function getOccupancyColor(occ: number, maxU: number): Color3
	if occ <= 0 then
		return NAV_COL.PillSilver
	end
	if maxU > 0 then
		local ratio = occ / maxU
		if ratio >= 1 then
			return NAV_COL.PillRed
		elseif ratio >= 0.70 then
			return NAV_COL.PillYellow
		end
	end
	return NAV_COL.PillGreen
end

local function getRoomThumbKey(roomId: string): string
	return PUBLIC_THUMBS[roomId] or "thumb_welcome_lounge"
end

local function getDoorSpriteKey(accessMode: string?): (string, number, number)
	if accessMode == "password" then
		return "door_password", 48, 64
	elseif accessMode == "doorbell" then
		return "door_closed", 48, 64
	end
	return "door_open", 30, 61
end

local function classifyGuestCategory(room: any): string
	if type(room.category) == "string" and room.category ~= "" then
		for _, cat in GUEST_CATEGORIES do
			if cat.id == room.category then
				return cat.id
			end
		end
	end
	local haystack = string.lower((room.name or "") .. " " .. (room.description or ""))
	for _, cat in GUEST_CATEGORIES do
		for _, kw in cat.keywords do
			if string.find(haystack, kw, 1, true) ~= nil then
				return cat.id
			end
		end
	end
	return "chill"
end

local function getGuestCategoryById(catId: string?): GuestCategoryDef?
	if catId == nil then
		return nil
	end
	for _, cat in GUEST_CATEGORIES do
		if cat.id == catId then
			return cat
		end
	end
	return nil
end

local function isRoomOwnedByLocal(self: NavigatorState, room: any): boolean
	if room.roomType ~= "private" then
		return false
	end
	local localUid = self._callbacks.localUserId
	local localName = self._callbacks.localUserName
	if localUid ~= nil and room.ownerUserId == localUid then
		return true
	end
	if localName ~= nil and localName ~= "" and room.ownerName == localName then
		return true
	end
	return false
end

-- Exact 1:1 authentic 15px Habbo scrollbar (`scroll_up` 15x14, `scroll_down` 15x14, `scroll_lift` 15x15)
local function buildV7Scrollbar(
	parent: Instance,
	name: string,
	scroll: ScrollingFrame,
	posX: number,
	posY: number,
	height: number,
	zOff: number
): ScrollbarWidget
	local bar = Instance.new("Frame")
	bar.Name = name
	bar.Size = UDim2.fromOffset(15, height)
	bar.Position = UDim2.fromOffset(posX, posY)
	bar.BackgroundTransparency = 1
	bar.BorderSizePixel = 0
	bar:SetAttribute("ZOffset", zOff)
	bar.Parent = parent

	-- Center vertical track (#DEDEDE with crisp 1px black left/right rails connecting scroll_up & scroll_down)
	local track = Instance.new("Frame")
	track.Name = "Track"
	track.Size = UDim2.new(0, 15, 1, -28)
	track.Position = UDim2.fromOffset(0, 14)
	track.BackgroundColor3 = NAV_COL.ScrollTrack
	track.BorderSizePixel = 0
	track:SetAttribute("ZOffset", zOff + 1)
	track.Parent = bar

	local railL = Instance.new("Frame")
	railL.Size = UDim2.new(0, 1, 1, 0)
	railL.Position = UDim2.fromOffset(0, 0)
	railL.BackgroundColor3 = NAV_COL.BorderDark
	railL.BorderSizePixel = 0
	railL:SetAttribute("ZOffset", zOff + 2)
	railL.Parent = track

	local railR = Instance.new("Frame")
	railR.Size = UDim2.new(0, 1, 1, 0)
	railR.Position = UDim2.fromOffset(14, 0)
	railR.BackgroundColor3 = NAV_COL.BorderDark
	railR.BorderSizePixel = 0
	railR:SetAttribute("ZOffset", zOff + 2)
	railR.Parent = track

	local upBtn = Instance.new("TextButton")
	upBtn.Name = "ScrollUp"
	upBtn.Text = ""
	upBtn.AutoButtonColor = false
	upBtn.Size = UDim2.fromOffset(15, 14)
	upBtn.Position = UDim2.fromOffset(0, 0)
	upBtn.BackgroundTransparency = 1
	upBtn.BorderSizePixel = 0
	upBtn:SetAttribute("ZOffset", zOff + 2)
	upBtn.Parent = bar

	local upImg = Instance.new("ImageLabel")
	upImg.Size = UDim2.fromOffset(15, 14)
	upImg.BackgroundTransparency = 1
	upImg.ResampleMode = Enum.ResamplerMode.Pixelated
	upImg:SetAttribute("ZOffset", zOff + 3)
	RealV7SpriteCache.applySprite(upImg, "ui_chrome", "scroll_up")
	upImg.Parent = upBtn

	local downBtn = Instance.new("TextButton")
	downBtn.Name = "ScrollDown"
	downBtn.Text = ""
	downBtn.AutoButtonColor = false
	downBtn.Size = UDim2.fromOffset(15, 14)
	downBtn.Position = UDim2.new(0, 0, 1, -14)
	downBtn.BackgroundTransparency = 1
	downBtn.BorderSizePixel = 0
	downBtn:SetAttribute("ZOffset", zOff + 2)
	downBtn.Parent = bar

	local downImg = Instance.new("ImageLabel")
	downImg.Size = UDim2.fromOffset(15, 14)
	downImg.BackgroundTransparency = 1
	downImg.ResampleMode = Enum.ResamplerMode.Pixelated
	downImg:SetAttribute("ZOffset", zOff + 3)
	RealV7SpriteCache.applySprite(downImg, "ui_chrome", "scroll_down")
	downImg.Parent = downBtn

	local thumb = Instance.new("Frame")
	thumb.Name = "Thumb"
	thumb.Size = UDim2.fromOffset(15, 15)
	thumb.Position = UDim2.fromOffset(0, 0)
	thumb.BackgroundColor3 = NAV_COL.ScrollThumb
	thumb.BorderSizePixel = 0
	thumb:SetAttribute("ZOffset", zOff + 3)
	thumb.Parent = track

	local thumbBdrT = Instance.new("Frame")
	thumbBdrT.Size = UDim2.new(1, 0, 0, 1)
	thumbBdrT.Position = UDim2.fromOffset(0, 0)
	thumbBdrT.BackgroundColor3 = NAV_COL.BorderDark
	thumbBdrT.BorderSizePixel = 0
	thumbBdrT:SetAttribute("ZOffset", zOff + 4)
	thumbBdrT.Parent = thumb

	local thumbBdrB = Instance.new("Frame")
	thumbBdrB.Size = UDim2.new(1, 0, 0, 1)
	thumbBdrB.Position = UDim2.new(0, 0, 1, -1)
	thumbBdrB.BackgroundColor3 = NAV_COL.BorderDark
	thumbBdrB.BorderSizePixel = 0
	thumbBdrB:SetAttribute("ZOffset", zOff + 4)
	thumbBdrB.Parent = thumb

	local thumbBdrL = Instance.new("Frame")
	thumbBdrL.Size = UDim2.new(0, 1, 1, 0)
	thumbBdrL.Position = UDim2.fromOffset(0, 0)
	thumbBdrL.BackgroundColor3 = NAV_COL.BorderDark
	thumbBdrL.BorderSizePixel = 0
	thumbBdrL:SetAttribute("ZOffset", zOff + 4)
	thumbBdrL.Parent = thumb

	local thumbBdrR = Instance.new("Frame")
	thumbBdrR.Size = UDim2.new(0, 1, 1, 0)
	thumbBdrR.Position = UDim2.fromOffset(14, 0)
	thumbBdrR.BackgroundColor3 = NAV_COL.BorderDark
	thumbBdrR.BorderSizePixel = 0
	thumbBdrR:SetAttribute("ZOffset", zOff + 4)
	thumbBdrR.Parent = thumb

	local grip = Instance.new("ImageLabel")
	grip.Name = "Grip"
	grip.Size = UDim2.fromOffset(15, 15)
	grip.Position = UDim2.new(0, 0, 0.5, -7)
	grip.BackgroundTransparency = 1
	grip.ResampleMode = Enum.ResamplerMode.Pixelated
	grip:SetAttribute("ZOffset", zOff + 4)
	RealV7SpriteCache.applySprite(grip, "ui_chrome", "scroll_lift")
	grip.Parent = thumb

	local widget: ScrollbarWidget = {
		bar = bar,
		scroll = scroll,
		track = track,
		thumb = thumb,
		sync = function() end,
	}

	local function syncThumb()
		local curTrackH = math.max(15, bar.Size.Y.Offset - 28)
		local canvasH = math.max(1, scroll.CanvasSize.Y.Offset)
		local viewH = math.max(1, scroll.Size.Y.Offset)
		local maxScroll = math.max(0, canvasH - viewH)
		if maxScroll <= 0 then
			thumb.Size = UDim2.fromOffset(15, 15)
			thumb.Position = UDim2.fromOffset(0, 0)
			return
		end
		local curPosY = if scroll.CanvasPosition ~= nil then scroll.CanvasPosition.Y else 0
		local thumbH = math.clamp(math.floor((viewH / canvasH) * curTrackH), 15, curTrackH)
		local ratio = math.clamp(curPosY / maxScroll, 0, 1)
		local thumbY = math.floor(ratio * (curTrackH - thumbH))
		thumb.Size = UDim2.fromOffset(15, thumbH)
		thumb.Position = UDim2.fromOffset(0, thumbY)
	end
	widget.sync = syncThumb

	upBtn.MouseButton1Click:Connect(function()
		local curPosY = if scroll.CanvasPosition ~= nil then scroll.CanvasPosition.Y else 0
		scroll.CanvasPosition = Vector2.new(0, math.max(0, curPosY - 36))
		syncThumb()
	end)
	downBtn.MouseButton1Click:Connect(function()
		local curPosY = if scroll.CanvasPosition ~= nil then scroll.CanvasPosition.Y else 0
		local maxScroll = math.max(0, scroll.CanvasSize.Y.Offset - scroll.Size.Y.Offset)
		scroll.CanvasPosition = Vector2.new(0, math.min(maxScroll, curPosY + 36))
		syncThumb()
	end)
	scroll:GetPropertyChangedSignal("CanvasPosition"):Connect(syncThumb)
	scroll:GetPropertyChangedSignal("CanvasSize"):Connect(syncThumb)

	return widget
end

local function findRoomById(self: NavigatorState, roomId: string?): any?
	if roomId == nil then
		return nil
	end
	for _, r in self._rooms do
		if r.roomId == roomId then
			return r
		end
	end
	return nil
end

local function refreshBottomInfo(self: NavigatorState)
	self._infoPanel.Visible = self._showBottomInfo
	if not self._showBottomInfo then
		return
	end

	if self._mainTab == "public" then
		local selRoom = findRoomById(self, self._selectedPublicRoomId)
		if selRoom ~= nil then
			local thumbKey = getRoomThumbKey(selRoom.roomId)
			local prototypePreview = PublicRoomPreviewMeta.getPrototypePreview(selRoom.roomId)
			local previewApplied = false
			if prototypePreview ~= nil then
				-- Keep the landscape reference inside the existing Navigator card without stretching it
				-- into the legacy portrait thumbnail shape; use the older atlas art if allocation fails.
				self._infoArt.Size = UDim2.fromOffset(57, 67)
				self._infoArt.Position = UDim2.fromOffset(15, 21)
				previewApplied = RealV7SpriteCache.applySprite(
					self._infoArt,
					PublicRoomPreviewMeta.atlasName,
					prototypePreview.spriteKey
				) ~= nil
				if previewApplied then
					self._infoArt.ScaleType = Enum.ScaleType.Fit
				end
			end
			if not previewApplied then
				self._infoArt.Size = UDim2.fromOffset(57, 67)
				self._infoArt.Position = UDim2.fromOffset(15, 21)
				RealV7SpriteCache.applySprite(self._infoArt, "ui_chrome", thumbKey)
			end
			self._infoArtBorder.Visible = true
			self._infoArtBorder.Size = UDim2.fromOffset(59, 69)
			self._infoArtBorder.Position = UDim2.fromOffset(14, 20)

			local occ = selRoom.occupantCount or 0
			local maxU = selRoom.maxUsers or 50
			local isFull = occ >= maxU
			self._infoTitle.Position = UDim2.fromOffset(85, 17)
			self._infoTitle.Size = UDim2.fromOffset(230, 12)
			self._infoTitle.Text = selRoom.name or "Public Space"

			self._infoSubline.Visible = true
			self._infoSubline.Position = UDim2.fromOffset(85, 28)
			self._infoSubline.Size = UDim2.fromOffset(230, 12)
			self._infoSubline.Text = if previewApplied
				then string.format("(%d/%d) Prototype / reference only", occ, maxU)
				elseif prototypePreview ~= nil then string.format("(%d/%d) Prototype / default art", occ, maxU)
				else string.format("(%d/%d) Public Space", occ, maxU)

			self._infoBody.Position = UDim2.fromOffset(85, 40)
			self._infoBody.Size = UDim2.fromOffset(236, 32)
			self._infoBody.Text = if selRoom.description ~= nil and selRoom.description ~= ""
				then selRoom.description
				else "Meet and greet with your fellow Habbos!"

			self._infoModifyBtn.Visible = false
			self._infoFavBtn.Visible = true
			local isFav = self._favourites[selRoom.roomId] == true
			self._infoFavBtn.Text = if isFav then "Remove favourite" else "Add to favourites"
			self._infoFavBtn.Position = UDim2.fromOffset(115, 76)

			self._infoGoOuter.Visible = true
			self._infoGoBtn.Text = if isFull then "Full" else "Go"
			self._infoGoBtn.BackgroundColor3 = if isFull then NAV_COL.PillRed else NAV_COL.ButtonBg
			self._infoGoBtn.TextColor3 = if isFull then NAV_COL.TextWhite else NAV_COL.TextDark
		else
			-- Exact 1:1 Public Spaces default footer (`image-40.png`): Traffic Light Bellhop (49x70)
			self._infoArt.Size = UDim2.fromOffset(49, 70)
			self._infoArt.Position = UDim2.fromOffset(19, 19)
			RealV7SpriteCache.applySprite(self._infoArt, "ui_chrome", "nav_bellhop")
			self._infoArtBorder.Visible = false

			self._infoTitle.Position = UDim2.fromOffset(85, 18)
			self._infoTitle.Size = UDim2.fromOffset(230, 12)
			self._infoTitle.Text = "Public Spaces"

			self._infoSubline.Visible = false
			self._infoBody.Position = UDim2.fromOffset(85, 30)
			self._infoBody.Size = UDim2.fromOffset(232, 60)
			self._infoBody.Text = "These are hotel's public rooms. What are you waiting for? Go and have a look around!"

			self._infoModifyBtn.Visible = false
			self._infoFavBtn.Visible = false
			self._infoGoOuter.Visible = false
		end
	else
		local selRoom = findRoomById(self, self._selectedGuestRoomId)
		self._infoArtBorder.Visible = false
		if selRoom ~= nil then
			-- Exact 1:1 Selected Guest Room Detail Card (`image-43.png`)
			local doorKey, dw, dh = getDoorSpriteKey(selRoom.accessMode)
			self._infoArt.Size = UDim2.fromOffset(dw, dh)
			self._infoArt.Position = UDim2.fromOffset(if dw <= 34 then 29 else 18, 6 + math.floor((97 - dh) * 0.5))
			RealV7SpriteCache.applySprite(self._infoArt, "ui_chrome", doorKey)

			local occ = selRoom.occupantCount or 0
			local maxU = selRoom.maxUsers or 25
			local isFull = occ >= maxU
			local ownerStr = if selRoom.showOwner == false then "-" else (selRoom.ownerName or "Habbo")
			local ownedByMe = isRoomOwnedByLocal(self, selRoom)

			self._infoTitle.Position = UDim2.fromOffset(85, 17)
			self._infoTitle.Size = UDim2.fromOffset(230, 12)
			self._infoTitle.Text = selRoom.name or "Guest Room"

			self._infoSubline.Visible = true
			self._infoSubline.Position = UDim2.fromOffset(85, 28)
			self._infoSubline.Size = UDim2.fromOffset(232, 12)
			self._infoSubline.Text = string.format("(%d/%d) Owner: %s", occ, maxU, ownerStr)

			self._infoBody.Position = UDim2.fromOffset(85, 40)
			self._infoBody.Size = UDim2.fromOffset(238, 32)
			self._infoBody.Text = if selRoom.description ~= nil and selRoom.description ~= ""
				then selRoom.description
				else "Guest Room in Habbo Hotel."

			self._infoModifyBtn.Visible = ownedByMe
			self._infoModifyBtn.Position = UDim2.fromOffset(85, 76)

			self._infoFavBtn.Visible = true
			local isFav = self._favourites[selRoom.roomId] == true
			self._infoFavBtn.Text = if isFav then "Remove favourite" else "Add to favourites"
			self._infoFavBtn.Position = UDim2.fromOffset(if ownedByMe then 144 else 115, 76)

			self._infoGoOuter.Visible = true
			self._infoGoBtn.Text = if isFull then "Full" else "Go"
			self._infoGoBtn.BackgroundColor3 = if isFull then NAV_COL.PillRed else NAV_COL.ButtonBg
			self._infoGoBtn.TextColor3 = if isFull then NAV_COL.TextWhite else NAV_COL.TextDark
		elseif self._roomsSubTab == "own" then
			-- Exact 1:1 Own Room(s) default footer (`image-42.png`): Big Golden Key (54x56)!
			self._infoArt.Size = UDim2.fromOffset(54, 56)
			self._infoArt.Position = UDim2.fromOffset(18, 22)
			RealV7SpriteCache.applySprite(self._infoArt, "ui_chrome", "nav_own_key")

			self._infoTitle.Position = UDim2.fromOffset(85, 18)
			self._infoTitle.Size = UDim2.fromOffset(230, 12)
			self._infoTitle.Text = "Rooms"

			self._infoSubline.Visible = false
			self._infoBody.Position = UDim2.fromOffset(85, 30)
			self._infoBody.Size = UDim2.fromOffset(234, 60)
			self._infoBody.Text =
				"If you didn't know, these are your rooms. Here you can modify your rooms or create new ones should you feel like it."

			self._infoModifyBtn.Visible = false
			self._infoFavBtn.Visible = false
			self._infoGoOuter.Visible = false
		else
			-- Exact 1:1 Guest Rooms default footer (`image-41.png`): Two Habbos at table (55x57)!
			self._infoArt.Size = UDim2.fromOffset(55, 57)
			self._infoArt.Position = UDim2.fromOffset(15, 26)
			RealV7SpriteCache.applySprite(self._infoArt, "ui_chrome", "nav_guest_couple")

			self._infoTitle.Position = UDim2.fromOffset(85, 18)
			self._infoTitle.Size = UDim2.fromOffset(230, 12)
			self._infoTitle.Text = "Guest Rooms"

			self._infoSubline.Visible = false
			self._infoBody.Position = UDim2.fromOffset(85, 30)
			self._infoBody.Size = UDim2.fromOffset(234, 60)
			self._infoBody.Text =
				"These are the rooms owned and controlled by users. Select a category first and then browse some rooms and meet some people!"

			self._infoModifyBtn.Visible = false
			self._infoFavBtn.Visible = false
			self._infoGoOuter.Visible = false
		end
	end
end

local function clearChildren(container: Instance)
	for _, child in container:GetChildren() do
		child:Destroy()
	end
end

-- Exact 1:1 Habbo 16px-tall Category Pill (`+ Label ... Open >>>`)
local function createCategoryPill(
	parent: ScrollingFrame,
	name: string,
	label: string,
	yPos: number,
	pillColor: Color3,
	expanded: boolean,
	onClick: () -> ()
): number
	local isDarkBg = (pillColor == NAV_COL.PillRed)
	local txtColor = if isDarkBg then NAV_COL.TextWhite else NAV_COL.TextDark

	local catRow = Instance.new("TextButton")
	catRow.Name = name
	catRow.Text = ""
	catRow.AutoButtonColor = false
	catRow.Size = UDim2.fromOffset(310, 16)
	catRow.Position = UDim2.fromOffset(0, yPos)
	catRow.BackgroundColor3 = pillColor
	catRow.BorderSizePixel = 0
	catRow:SetAttribute("ZOffset", 7)
	addCorner(catRow, 8)
	catRow.Parent = parent

	-- Crisp 8x8 pixel `+` / `−` icon at (6, 4)
	local signImg = Instance.new("ImageLabel")
	signImg.Name = "ToggleSign"
	signImg.Size = UDim2.fromOffset(8, 8)
	signImg.Position = UDim2.fromOffset(6, 4)
	signImg.BackgroundTransparency = 1
	signImg.ResampleMode = Enum.ResamplerMode.Pixelated
	signImg:SetAttribute("ZOffset", 8)
	RealV7SpriteCache.applySprite(signImg, "ui_chrome", if expanded then "nav_glyph_minus" else "nav_glyph_plus")
	signImg.Parent = catRow

	local titleLbl = ClassicTheme.createLabel(
		catRow,
		"CatLabel",
		label,
		UDim2.fromOffset(226, 14),
		UDim2.fromOffset(17, 1),
		11,
		false,
		txtColor
	)
	titleLbl.TextTruncate = Enum.TextTruncate.AtEnd
	titleLbl:SetAttribute("ZOffset", 8)

	local openWord = if expanded then "Close" else "Open"
	local openW = VolterText.measureText(openWord, false, 1)
	local openRightX = 281
	local openLbl = ClassicTheme.createLabel(
		catRow,
		"OpenTxt",
		openWord,
		UDim2.fromOffset(34, 14),
		UDim2.fromOffset(openRightX - 34, 1),
		11,
		false,
		txtColor,
		Enum.TextXAlignment.Right
	)
	openLbl:SetAttribute("ZOffset", 8)

	local underline = Instance.new("Frame")
	underline.Name = "Underline"
	underline.Size = UDim2.fromOffset(openW, 1)
	underline.Position = UDim2.fromOffset(openRightX - openW, 12)
	underline.BackgroundColor3 = txtColor
	underline.BorderSizePixel = 0
	underline:SetAttribute("ZOffset", 8)
	underline.Parent = catRow

	-- Crisp 21x8 pixel `>>>` chevrons at (285, 4)
	local chevImg = Instance.new("ImageLabel")
	chevImg.Name = "Chevrons"
	chevImg.Size = UDim2.fromOffset(21, 8)
	chevImg.Position = UDim2.fromOffset(285, 4)
	chevImg.BackgroundTransparency = 1
	chevImg.ResampleMode = Enum.ResamplerMode.Pixelated
	chevImg:SetAttribute("ZOffset", 8)
	RealV7SpriteCache.applySprite(chevImg, "ui_chrome", "nav_glyph_chev3")
	chevImg.Parent = catRow

	catRow.MouseButton1Click:Connect(onClick)
	return yPos + 18
end

-- Exact 1:1 Habbo Split Two-Pill Room Row (`image-42.png` & `image-43.png`!):
-- Left pill: 250x16 #DADADA (#C2D6E4 when selected) + 2px #EFEFEF gap + Right pill: 58x16 occupancy-colored `Go >`!
local function createSplitRoomRow(
	parent: ScrollingFrame,
	rowName: string,
	room: any,
	yPos: number,
	indentX: number,
	isSelected: boolean,
	showOwnerInLabel: boolean,
	maxCapFallback: number,
	onSelect: () -> (),
	onEnter: () -> ()
): number
	local totalW = 310 - indentX
	local goPillW = 58
	local gapW = 2
	local leftPillW = totalW - goPillW - gapW

	local occ = room.occupantCount or 0
	local maxU = room.maxUsers or maxCapFallback
	local isFull = occ >= maxU and maxU > 0
	local occColor = getOccupancyColor(occ, maxU)
	local goTxtCol = if isFull then NAV_COL.TextWhite else NAV_COL.TextDark

	-- Wrapper button with rowName (so clicking anywhere on the left pill selects the room!)
	local row = Instance.new("TextButton")
	row.Name = rowName
	row.Text = ""
	row.AutoButtonColor = false
	row.Size = UDim2.fromOffset(leftPillW, 16)
	row.Position = UDim2.fromOffset(indentX, yPos)
	row.BackgroundColor3 = if isSelected then NAV_COL.RowSelected else NAV_COL.RowNeutral
	row.BorderSizePixel = 0
	row:SetAttribute("ZOffset", 7)
	addCorner(row, 8)
	row.Parent = parent

	local roomLabel = room.name or room.roomId
	if showOwnerInLabel and room.showOwner ~= false and room.ownerName ~= nil and room.ownerName ~= "" then
		roomLabel = roomLabel .. " (" .. room.ownerName .. ")"
	end
	local nameLbl = ClassicTheme.createLabel(
		row,
		"Name",
		roomLabel,
		UDim2.fromOffset(leftPillW - 28, 14),
		UDim2.fromOffset(17, 1),
		11,
		isSelected,
		NAV_COL.TextDark
	)
	nameLbl.TextTruncate = Enum.TextTruncate.AtEnd
	nameLbl:SetAttribute("ZOffset", 8)

	if room.accessMode == "doorbell" or room.accessMode == "password" then
		local lockKey = if room.accessMode == "password" then "lock_password" else "lock_doorbell"
		local lockIcon = Instance.new("ImageLabel")
		lockIcon.Name = "LockIcon"
		lockIcon.Size = UDim2.fromOffset(6, 7)
		lockIcon.Position = UDim2.fromOffset(leftPillW - 14, 4)
		lockIcon.BackgroundTransparency = 1
		lockIcon.ResampleMode = Enum.ResamplerMode.Pixelated
		lockIcon:SetAttribute("ZOffset", 8)
		RealV7SpriteCache.applySprite(lockIcon, "ui_chrome", lockKey)
		lockIcon.Parent = row
	end

	-- Right occupancy-colored `Go >` pill (58x16, r=8) right beside the left pill!
	local goPill = Instance.new("TextButton")
	goPill.Name = "GoBtn"
	goPill.Text = ""
	goPill.AutoButtonColor = false
	goPill.Size = UDim2.fromOffset(goPillW, 16)
	goPill.Position = UDim2.fromOffset(leftPillW + gapW, 0)
	goPill.BackgroundColor3 = occColor
	goPill.BorderSizePixel = 0
	goPill:SetAttribute("ZOffset", 8)
	addCorner(goPill, 8)
	goPill.Parent = row

	local goWord = if isFull then "Full" else "Go"
	local goW = VolterText.measureText(goWord, false, 1)
	local goRightX = 41
	local goLbl = ClassicTheme.createLabel(
		goPill,
		"GoTxt",
		goWord,
		UDim2.fromOffset(26, 14),
		UDim2.fromOffset(goRightX - 26, 1),
		11,
		false,
		goTxtCol,
		Enum.TextXAlignment.Right
	)
	goLbl:SetAttribute("ZOffset", 9)

	local goUnderline = Instance.new("Frame")
	goUnderline.Name = "Underline"
	goUnderline.Size = UDim2.fromOffset(goW, 1)
	goUnderline.Position = UDim2.fromOffset(goRightX - goW, 12)
	goUnderline.BackgroundColor3 = goTxtCol
	goUnderline.BorderSizePixel = 0
	goUnderline:SetAttribute("ZOffset", 9)
	goUnderline.Parent = goPill

	local chevImg = Instance.new("ImageLabel")
	chevImg.Name = "GoChevron"
	chevImg.Size = UDim2.fromOffset(7, 8)
	chevImg.Position = UDim2.fromOffset(45, 4)
	chevImg.BackgroundTransparency = 1
	chevImg.ResampleMode = Enum.ResamplerMode.Pixelated
	chevImg:SetAttribute("ZOffset", 9)
	RealV7SpriteCache.applySprite(chevImg, "ui_chrome", "nav_glyph_chev1")
	chevImg.Parent = goPill

	row.MouseButton1Click:Connect(onSelect)
	goPill.MouseButton1Click:Connect(onEnter)

	return yPos + 18
end

local function rebuildPublicList(self: NavigatorState)
	clearChildren(self._publicScroll)

	local publicById: { [string]: any } = {}
	local publicOrder: { any } = {}
	for _, r in self._rooms do
		if r.roomType == "public" then
			publicById[r.roomId] = r
			table.insert(publicOrder, r)
		end
	end

	local consumed: { [string]: boolean } = {}
	local y = 0

	-- 6 Classic Collapsible Public Space Categories (exact `image-40.png`!)
	for _, cat in PUBLIC_CATEGORIES do
		local catRooms: { any } = {}
		local totalOcc = 0
		local totalMax = 0
		for _, rid in cat.roomIds do
			local r = publicById[rid]
			if r ~= nil then
				consumed[rid] = true
				local isFull = (r.occupantCount or 0) >= (r.maxUsers or 50)
				if not (self._hideFullRooms and isFull) then
					table.insert(catRooms, r)
				end
				totalOcc += (r.occupantCount or 0)
				totalMax += (r.maxUsers or 50)
			end
		end

		local expanded = self._expandedCategories[cat.id] == true
		local pillColor = getOccupancyColor(totalOcc, totalMax)

		y = createCategoryPill(self._publicScroll, "Cat_" .. cat.id, cat.label, y, pillColor, expanded, function()
			self._expandedCategories[cat.id] = not expanded
			rebuildPublicList(self)
		end)

		if expanded then
			if #catRooms == 0 then
				local emptyRow = ClassicTheme.createLabel(
					self._publicScroll,
					"Empty_" .. cat.id,
					"No rooms currently open in " .. cat.label .. ".",
					UDim2.fromOffset(290, 14),
					UDim2.fromOffset(18, y + 1),
					10,
					false,
					NAV_COL.TextMuted
				)
				emptyRow:SetAttribute("ZOffset", 7)
				y += 18
			else
				for _, cr in catRooms do
					y = createSplitRoomRow(
						self._publicScroll,
						"PubRoom_" .. cr.roomId,
						cr,
						y,
						8,
						self._selectedPublicRoomId == cr.roomId,
						false,
						50,
						function()
							self._selectedPublicRoomId = cr.roomId
							self._showBottomInfo = true
							refreshBottomInfo(self)
							rebuildPublicList(self)
						end,
						function()
							self._selectedPublicRoomId = cr.roomId
							self._showBottomInfo = true
							refreshBottomInfo(self)
							self._callbacks.onEnterRoom(cr.roomId)
						end
					)
				end
			end
		end
	end

	-- Any additional uncategorized public rooms
	for _, r in publicOrder do
		if not consumed[r.roomId] then
			local isFull = (r.occupantCount or 0) >= (r.maxUsers or 50)
			if not (self._hideFullRooms and isFull) then
				y = createSplitRoomRow(
					self._publicScroll,
					"PubRoom_" .. r.roomId,
					r,
					y,
					0,
					self._selectedPublicRoomId == r.roomId,
					false,
					50,
					function()
						self._selectedPublicRoomId = r.roomId
						self._showBottomInfo = true
						refreshBottomInfo(self)
						rebuildPublicList(self)
					end,
					function()
						self._selectedPublicRoomId = r.roomId
						self._showBottomInfo = true
						refreshBottomInfo(self)
						self._callbacks.onEnterRoom(r.roomId)
					end
				)
			end
		end
	end

	self._publicScroll.CanvasSize = UDim2.fromOffset(0, math.max(y + 4, self._publicScroll.Size.Y.Offset))
	self._publicScrollbar.sync()
end

local function rebuildRoomsList(self: NavigatorState)
	clearChildren(self._roomsScroll)

	-- 1. CATEGORIES HOME (`image-41.png`) OR CATEGORY DRILL-DOWN (`image-43.png`)
	if self._roomsSubTab == "categories" then
		local buckets: { [string]: { any } } = {}
		for _, cat in GUEST_CATEGORIES do
			buckets[cat.id] = {}
		end
		for _, r in self._rooms do
			if r.roomType == "private" then
				local isFull = (r.occupantCount or 0) >= (r.maxUsers or 25)
				if not (self._hideFullRooms and isFull) then
					local cid = classifyGuestCategory(r)
					table.insert(buckets[cid], r)
				end
			end
		end

		-- 1B. CATEGORY DRILL-DOWN VIEW (`image-43.png`!): shows rooms inside the chosen category
		if self._selectedGuestCatId ~= nil then
			local catRooms: { any } = buckets[self._selectedGuestCatId] or {}
			table.sort(catRooms, function(a, b)
				local ao = a.occupantCount or 0
				local bo = b.occupantCount or 0
				if ao ~= bo then
					return ao > bo
				end
				return (a.name or "") < (b.name or "")
			end)

			local y = 0
			if #catRooms == 0 then
				local emptyLbl = ClassicTheme.createLabel(
					self._roomsScroll,
					"EmptyCategoryRooms",
					"No rooms currently open in this category.",
					UDim2.fromOffset(296, 20),
					UDim2.fromOffset(12, 8),
					11,
					false,
					NAV_COL.TextMuted
				)
				emptyLbl:SetAttribute("ZOffset", 8)
			else
				for _, cr in catRooms do
					y = createSplitRoomRow(
						self._roomsScroll,
						"GuestRoom_" .. cr.roomId,
						cr,
						y,
						0,
						self._selectedGuestRoomId == cr.roomId,
						false,
						25,
						function()
							self._selectedGuestRoomId = cr.roomId
							self._showBottomInfo = true
							refreshBottomInfo(self)
							rebuildRoomsList(self)
						end,
						function()
							self._selectedGuestRoomId = cr.roomId
							self._showBottomInfo = true
							refreshBottomInfo(self)
							self._callbacks.onEnterRoom(cr.roomId)
						end
					)
				end
			end

			self._roomsScroll.CanvasSize = UDim2.fromOffset(0, math.max(y + 4, self._roomsScroll.Size.Y.Offset))
			self._roomsScrollbar.sync()
			return
		end

		-- 1A. CATEGORIES HOME VIEW (`image-41.png`!): 10 classic rounded category pills
		local y = 0
		for _, cat in GUEST_CATEGORIES do
			local catRooms = buckets[cat.id]
			local totalOcc = 0
			local totalMax = 0
			for _, cr in catRooms do
				totalOcc += (cr.occupantCount or 0)
				totalMax += (cr.maxUsers or 25)
			end
			local pillColor = getOccupancyColor(totalOcc, totalMax)

			y = createCategoryPill(self._roomsScroll, "GuestCat_" .. cat.id, cat.label, y, pillColor, false, function()
				self._selectedGuestCatId = cat.id
				self._selectedGuestRoomId = nil
				self._showBottomInfo = true
				-- Refresh full sub-view layout so the `<< Guest Rooms` breadcrumb strip appears!
				self._roomsBreadcrumbStrip.Visible = true
				self._roomsListCard.Position = UDim2.fromOffset(0, 98)
				self._roomsListCard.Size = UDim2.fromOffset(342, 219)
				self._roomsListHeader.Text = cat.label
				self._roomsListHeader.Position = UDim2.fromOffset(21, 9)
				self._roomsCardHideBtn.Visible = false
				self._roomsCardHideLine.Visible = false
				self._roomsScroll.Position = UDim2.fromOffset(4, 27)
				self._roomsScroll.Size = UDim2.fromOffset(312, 188)
				self._roomsScrollbar.bar.Position = UDim2.fromOffset(320, 27)
				self._roomsScrollbar.bar.Size = UDim2.fromOffset(15, 188)
				rebuildRoomsList(self)
				refreshBottomInfo(self)
			end)
		end

		self._roomsScroll.CanvasSize = UDim2.fromOffset(0, math.max(y + 4, self._roomsScroll.Size.Y.Offset))
		self._roomsScrollbar.sync()
		return
	end

	-- 2. SEARCH / OWN ROOM(S) / FAVOURITES SUB-VIEWS
	local filtered: { any } = {}
	local q = string.lower(self._searchQuery)

	for _, r in self._rooms do
		if self._roomsSubTab == "own" then
			if isRoomOwnedByLocal(self, r) then
				table.insert(filtered, r)
			end
		elseif self._roomsSubTab == "favourites" then
			if self._favourites[r.roomId] == true then
				table.insert(filtered, r)
			end
		else
			if r.roomType == "private" then
				local isFull = (r.occupantCount or 0) >= (r.maxUsers or 25)
				if not (self._hideFullRooms and isFull) then
					if q == "" then
						table.insert(filtered, r)
					else
						local nMatch = string.find(string.lower(r.name or ""), q, 1, true) ~= nil
						local oMatch = string.find(string.lower(r.ownerName or ""), q, 1, true) ~= nil
						if nMatch or oMatch then
							table.insert(filtered, r)
						end
					end
				end
			end
		end
	end

	if self._roomsSubTab == "search" then
		table.sort(filtered, function(a, b)
			local ao = a.occupantCount or 0
			local bo = b.occupantCount or 0
			if ao ~= bo then
				return ao > bo
			end
			return (a.name or "") < (b.name or "")
		end)
	end

	local y = 0
	if #filtered == 0 then
		local emptyMsg = if self._roomsSubTab == "own"
			then "You have not created any rooms yet.\nClick 'Create Own Room' above to build one!"
			elseif self._roomsSubTab == "favourites" then "No favourite rooms yet.\nSelect any room and click 'Add to favourites' to save it."
			else "No guest rooms matched your search."
		local emptyLbl = ClassicTheme.createLabel(
			self._roomsScroll,
			"EmptyRooms",
			emptyMsg,
			UDim2.fromOffset(296, 40),
			UDim2.fromOffset(8, 12),
			11,
			false,
			NAV_COL.TextMuted,
			Enum.TextXAlignment.Center
		)
		emptyLbl.TextWrapped = true
		emptyLbl:SetAttribute("ZOffset", 8)
		self._roomsScroll.CanvasSize = UDim2.fromOffset(0, self._roomsScroll.Size.Y.Offset)
		self._roomsScrollbar.sync()
		return
	end

	for _, room in filtered do
		y = createSplitRoomRow(
			self._roomsScroll,
			"GuestRoom_" .. room.roomId,
			room,
			y,
			0,
			self._selectedGuestRoomId == room.roomId,
			self._roomsSubTab == "search",
			25,
			function()
				self._selectedGuestRoomId = room.roomId
				self._showBottomInfo = true
				refreshBottomInfo(self)
				rebuildRoomsList(self)
			end,
			function()
				self._selectedGuestRoomId = room.roomId
				self._showBottomInfo = true
				refreshBottomInfo(self)
				self._callbacks.onEnterRoom(room.roomId)
			end
		)
	end

	self._roomsScroll.CanvasSize = UDim2.fromOffset(0, math.max(y + 4, self._roomsScroll.Size.Y.Offset))
	self._roomsScrollbar.sync()
end

local function refreshCreateSelectors(self: NavigatorState)
	for mId, btn in self._modelButtons do
		local active = (mId == self._selectedModelId)
		btn.BackgroundColor3 = if active then ClassicTheme.Colors.TitleBarBg else NAV_COL.ButtonBg
		btn.TextColor3 = if active then NAV_COL.TextWhite else NAV_COL.TextDark
	end
	for cap, btn in self._capButtons do
		local active = (cap == self._selectedCap)
		btn.BackgroundColor3 = if active then ClassicTheme.Colors.TitleBarBg else NAV_COL.ButtonBg
		btn.TextColor3 = if active then NAV_COL.TextWhite else NAV_COL.TextDark
	end
end

local function refreshPublicLayout(self: NavigatorState)
	local showStrip = self._currentRoomId ~= nil
	self._pubActionStrip.Visible = showStrip
	if showStrip then
		self._pubInnerCard.Position = UDim2.fromOffset(0, 75)
		self._pubInnerCard.Size = UDim2.fromOffset(342, 242)
		self._publicHideFullBtn.Visible = false
		self._publicHideFullLine.Visible = false
		self._publicScroll.Position = UDim2.fromOffset(4, 22)
		self._publicScroll.Size = UDim2.fromOffset(312, 215)
		self._publicScrollbar.bar.Position = UDim2.fromOffset(320, 22)
		self._publicScrollbar.bar.Size = UDim2.fromOffset(15, 215)
	else
		-- Exact 1:1 `image-40.png` geometry: #EFEFEF card flush at y=57..316 (260px tall)!
		self._pubInnerCard.Position = UDim2.fromOffset(0, 57)
		self._pubInnerCard.Size = UDim2.fromOffset(342, 260)
		self._publicHideFullBtn.Visible = true
		self._publicHideFullLine.Visible = true
		self._publicScroll.Position = UDim2.fromOffset(4, 23)
		self._publicScroll.Size = UDim2.fromOffset(312, 232)
		self._publicScrollbar.bar.Position = UDim2.fromOffset(320, 23)
		self._publicScrollbar.bar.Size = UDim2.fromOffset(15, 232)
	end
end

local function refreshRoomsSubView(self: NavigatorState)
	local isCat = self._roomsSubTab == "categories"
	local isSearch = self._roomsSubTab == "search"
	local isOwn = self._roomsSubTab == "own"
	local isFav = self._roomsSubTab == "favourites"
	local inDrilldown = isCat and self._selectedGuestCatId ~= nil

	self._subTabSearchBtn.BackgroundColor3 = if isSearch then NAV_COL.TabActive else NAV_COL.TabInactive
	self._subTabOwnBtn.BackgroundColor3 = if isOwn then NAV_COL.TabActive else NAV_COL.TabInactive
	self._subTabFavBtn.BackgroundColor3 = if isFav then NAV_COL.TabActive else NAV_COL.TabInactive

	-- Seamless tab-to-band merge (no black bottom line under active Search / Own Room(s) sub-tab, exact `image-42.png`!)
	self._subTabSearchSeam.Visible = isSearch
	self._subTabOwnSeam.Visible = isOwn and not self._creatingRoom
	self._subTabFavSeam.Visible = false

	RealV7SpriteCache.applySprite(self._subTabSearchIcon, "ui_chrome", if isSearch then "nav_ico_act_sr" else "nav_ico_sr")
	RealV7SpriteCache.applySprite(self._subTabOwnIcon, "ui_chrome", if isOwn then "nav_ico_act_or" else "nav_ico_or")
	RealV7SpriteCache.applySprite(self._subTabFavIcon, "ui_chrome", if isFav then "nav_ico_act_fv" else "nav_ico_fv")

	if self._creatingRoom then
		self._roomsBreadcrumbStrip.Visible = false
		self._ownCreateBanner.Visible = false
		self._searchBarFrame.Visible = false
		self._roomsListCard.Visible = false
		self._createPanel.Visible = true
		return
	end

	self._createPanel.Visible = false
	self._roomsListCard.Visible = true
	self._roomsBreadcrumbStrip.Visible = inDrilldown
	self._ownCreateBanner.Visible = isOwn
	self._searchBarFrame.Visible = isSearch

	if inDrilldown then
		-- Exact 1:1 `image-43.png` Category Drill-Down!
		local catDef = getGuestCategoryById(self._selectedGuestCatId)
		self._roomsListCard.Position = UDim2.fromOffset(0, 98)
		self._roomsListCard.Size = UDim2.fromOffset(342, 219)
		self._roomsListHeader.Text = if catDef ~= nil then catDef.label else "Guest Rooms"
		self._roomsListHeader.Position = UDim2.fromOffset(21, 9)
		self._roomsCardHideBtn.Visible = false
		self._roomsCardHideLine.Visible = false
		self._roomsScroll.Position = UDim2.fromOffset(4, 27)
		self._roomsScroll.Size = UDim2.fromOffset(312, 188)
		self._roomsScrollbar.bar.Position = UDim2.fromOffset(320, 27)
		self._roomsScrollbar.bar.Size = UDim2.fromOffset(15, 188)
	elseif isCat then
		-- Exact 1:1 `image-41.png` Categories Home!
		self._roomsListCard.Position = UDim2.fromOffset(0, 80)
		self._roomsListCard.Size = UDim2.fromOffset(342, 237)
		self._roomsListHeader.Text = "Guest Rooms"
		self._roomsListHeader.Position = UDim2.fromOffset(11, 6)
		self._roomsCardHideBtn.Visible = true
		self._roomsCardHideLine.Visible = true
		self._roomsScroll.Position = UDim2.fromOffset(4, 21)
		self._roomsScroll.Size = UDim2.fromOffset(312, 212)
		self._roomsScrollbar.bar.Position = UDim2.fromOffset(320, 21)
		self._roomsScrollbar.bar.Size = UDim2.fromOffset(15, 212)
	elseif isOwn then
		-- Exact 1:1 `image-42.png` Own Room(s)!
		self._roomsListCard.Position = UDim2.fromOffset(0, 125)
		self._roomsListCard.Size = UDim2.fromOffset(342, 192)
		self._roomsListHeader.Text = "Your Rooms."
		self._roomsListHeader.Position = UDim2.fromOffset(21, 7)
		self._roomsCardHideBtn.Visible = false
		self._roomsCardHideLine.Visible = false
		self._roomsScroll.Position = UDim2.fromOffset(4, 21)
		self._roomsScroll.Size = UDim2.fromOffset(312, 167)
		self._roomsScrollbar.bar.Position = UDim2.fromOffset(320, 21)
		self._roomsScrollbar.bar.Size = UDim2.fromOffset(15, 167)
	elseif isSearch then
		self._roomsListCard.Position = UDim2.fromOffset(0, 110)
		self._roomsListCard.Size = UDim2.fromOffset(342, 207)
		self._roomsListHeader.Text = if self._searchQuery ~= "" then "Search Results" else "Popular Guest Rooms"
		self._roomsListHeader.Position = UDim2.fromOffset(11, 6)
		self._roomsCardHideBtn.Visible = true
		self._roomsCardHideLine.Visible = true
		self._roomsScroll.Position = UDim2.fromOffset(4, 21)
		self._roomsScroll.Size = UDim2.fromOffset(312, 182)
		self._roomsScrollbar.bar.Position = UDim2.fromOffset(320, 21)
		self._roomsScrollbar.bar.Size = UDim2.fromOffset(15, 182)
	else
		self._roomsListCard.Position = UDim2.fromOffset(0, 80)
		self._roomsListCard.Size = UDim2.fromOffset(342, 237)
		self._roomsListHeader.Text = "Favourite Rooms"
		self._roomsListHeader.Position = UDim2.fromOffset(11, 6)
		self._roomsCardHideBtn.Visible = false
		self._roomsCardHideLine.Visible = false
		self._roomsScroll.Position = UDim2.fromOffset(4, 21)
		self._roomsScroll.Size = UDim2.fromOffset(312, 212)
		self._roomsScrollbar.bar.Position = UDim2.fromOffset(320, 21)
		self._roomsScrollbar.bar.Size = UDim2.fromOffset(15, 212)
	end

	rebuildRoomsList(self)
end

local function refreshAll(self: NavigatorState)
	local isPublic = self._mainTab == "public"
	local roomsTopActive = (not isPublic) and (self._roomsSubTab ~= "own")

	self._pubTabBtn.BackgroundColor3 = if isPublic then NAV_COL.TabActive else NAV_COL.TabInactive
	self._pubTabBevel.BackgroundColor3 = if isPublic then NAV_COL.TabActiveBevel else NAV_COL.TabInactiveBevel
	RealV7SpriteCache.applySprite(self._pubTabIcon, "ui_chrome", if isPublic then "nav_ico_act_pr" else "nav_ico_pr")

	-- Notice in `image-42.png`, when `Own Room(s)` sub-tab is active, both top tabs render in inactive #88ADBD!
	self._roomsTabBtn.BackgroundColor3 = if roomsTopActive then NAV_COL.TabActive else NAV_COL.TabInactive
	self._roomsTabBevel.BackgroundColor3 = if roomsTopActive then NAV_COL.TabActiveBevel else NAV_COL.TabInactiveBevel
	RealV7SpriteCache.applySprite(self._roomsTabIcon, "ui_chrome", if roomsTopActive then "nav_ico_act_gr" else "nav_ico_gr")

	local hideLabel = if self._hideFullRooms then "Show Full Rooms" else "Hide Full Rooms"
	updateUnderlinedLink(self._publicHideFullBtn, self._publicHideFullLine, hideLabel, 335)
	updateUnderlinedLink(self._pubActionHideBtn, self._pubActionHideLine, hideLabel, 335)
	updateUnderlinedLink(self._roomsCardHideBtn, self._roomsCardHideLine, hideLabel, 335)
	updateUnderlinedLink(self._roomsStripHideBtn, self._roomsStripHideLine, hideLabel, 335)

	self._publicView.Visible = isPublic
	self._roomsView.Visible = not isPublic

	if isPublic then
		refreshPublicLayout(self)
		rebuildPublicList(self)
	else
		refreshRoomsSubView(self)
	end
	refreshBottomInfo(self)
end

function NavigatorWindow.new(
	windowManager: WindowManager.WindowManagerInstance,
	callbacks: NavigatorCallbacks
): NavigatorInstance
	-- Exact 1:1 Habbo Hotel Navigator dimensions from references: 362x452!
	-- Exact 10px left/right/bottom steel-blue margins & 29px titlebar -> inner 342x413 at (10, 29)!
	local win = windowManager:createWindow("navigator", "Hotel Navigator", 362, 452, 345, 28)
	local body = win.body
	local contentWell = body.Parent
	if contentWell ~= nil and contentWell:IsA("Frame") then
		contentWell.BackgroundTransparency = 1
		contentWell.Position = UDim2.fromOffset(10, 29)
		contentWell.Size = UDim2.fromOffset(342, 413)
		for _, ch in contentWell:GetChildren() do
			if ch ~= body and ch:IsA("GuiObject") then
				ch.Visible = false
			end
		end
	end
	body.Position = UDim2.fromOffset(0, 0)
	body.Size = UDim2.fromOffset(342, 413)

	-- =========================================================================
	-- 1. TOP PRIMARY TABS ("Public Spaces" & "Rooms", y=0..57, h=58)
	-- =========================================================================
	local pubTabBtn = Instance.new("TextButton")
	pubTabBtn.Name = "TabPublicSpaces"
	pubTabBtn.Text = ""
	pubTabBtn.AutoButtonColor = false
	pubTabBtn.Size = UDim2.fromOffset(172, 62)
	pubTabBtn.Position = UDim2.fromOffset(0, 0)
	pubTabBtn.BackgroundColor3 = NAV_COL.TabActive
	pubTabBtn.BorderSizePixel = 0
	pubTabBtn:SetAttribute("ZOffset", 4)
	addCorner(pubTabBtn, 6)
	addStroke(pubTabBtn, NAV_COL.BorderDark, 1, 6)
	pubTabBtn.Parent = body

	local pubTabIcon = Instance.new("ImageLabel")
	pubTabIcon.Name = "PubIcon"
	pubTabIcon.Size = UDim2.fromOffset(47, 49)
	pubTabIcon.Position = UDim2.fromOffset(13, 5)
	pubTabIcon.BackgroundTransparency = 1
	pubTabIcon.ResampleMode = Enum.ResamplerMode.Pixelated
	pubTabIcon:SetAttribute("ZOffset", 7)
	RealV7SpriteCache.applySprite(pubTabIcon, "ui_chrome", "nav_ico_act_pr")
	pubTabIcon.Parent = pubTabBtn

	local pubTabLbl = ClassicTheme.createLabel(
		pubTabBtn,
		"PubLabel",
		"Public Spaces",
		UDim2.fromOffset(104, 16),
		UDim2.fromOffset(65, 13),
		11,
		true,
		NAV_COL.TextDark
	)
	pubTabLbl:SetAttribute("ZOffset", 7)

	-- Exact 2px bottom bevel strip inside Public Spaces tab (y=55..56)
	local pubTabBevel = Instance.new("Frame")
	pubTabBevel.Name = "PubTabBevel"
	pubTabBevel.Size = UDim2.fromOffset(170, 2)
	pubTabBevel.Position = UDim2.fromOffset(1, 55)
	pubTabBevel.BackgroundColor3 = NAV_COL.TabActiveBevel
	pubTabBevel.BorderSizePixel = 0
	pubTabBevel.Active = false
	pubTabBevel:SetAttribute("ZOffset", 6)
	pubTabBevel.Parent = pubTabBtn

	local roomsTabBtn = Instance.new("TextButton")
	roomsTabBtn.Name = "TabRooms"
	roomsTabBtn.Text = ""
	roomsTabBtn.AutoButtonColor = false
	roomsTabBtn.Size = UDim2.fromOffset(171, 62)
	roomsTabBtn.Position = UDim2.fromOffset(171, 0)
	roomsTabBtn.BackgroundColor3 = NAV_COL.TabInactive
	roomsTabBtn.BorderSizePixel = 0
	roomsTabBtn:SetAttribute("ZOffset", 4)
	addCorner(roomsTabBtn, 6)
	addStroke(roomsTabBtn, NAV_COL.BorderDark, 1, 6)
	roomsTabBtn.Parent = body

	local roomsTabIcon = Instance.new("ImageLabel")
	roomsTabIcon.Name = "RoomsIcon"
	roomsTabIcon.Size = UDim2.fromOffset(38, 41)
	roomsTabIcon.Position = UDim2.fromOffset(14, 8)
	roomsTabIcon.BackgroundTransparency = 1
	roomsTabIcon.ResampleMode = Enum.ResamplerMode.Pixelated
	roomsTabIcon:SetAttribute("ZOffset", 7)
	RealV7SpriteCache.applySprite(roomsTabIcon, "ui_chrome", "nav_ico_gr")
	roomsTabIcon.Parent = roomsTabBtn

	local roomsTabLbl = ClassicTheme.createLabel(
		roomsTabBtn,
		"RoomsLabel",
		"Rooms",
		UDim2.fromOffset(100, 16),
		UDim2.fromOffset(64, 13),
		11,
		true,
		NAV_COL.TextDark
	)
	roomsTabLbl:SetAttribute("ZOffset", 7)

	local roomsTabBevel = Instance.new("Frame")
	roomsTabBevel.Name = "RoomsTabBevel"
	roomsTabBevel.Size = UDim2.fromOffset(169, 2)
	roomsTabBevel.Position = UDim2.fromOffset(1, 55)
	roomsTabBevel.BackgroundColor3 = NAV_COL.TabInactiveBevel
	roomsTabBevel.BorderSizePixel = 0
	roomsTabBevel.Active = false
	roomsTabBevel:SetAttribute("ZOffset", 6)
	roomsTabBevel.Parent = roomsTabBtn

	-- =========================================================================
	-- 2A. PUBLIC SPACES VIEW (`image-40.png`: y=57..316, flush edge-to-edge!)
	-- =========================================================================
	local publicView = Instance.new("Frame")
	publicView.Name = "PublicSpacesView"
	publicView.Size = UDim2.fromScale(1, 1)
	publicView.BackgroundTransparency = 1
	publicView:SetAttribute("ZOffset", 6)
	publicView.Parent = body

	-- Optional 18px #D4DDE1 `<< Hotel view` strip shown ONLY when inside a room (hidden on Hotel View to match image-40.png 1:1!)
	local pubActionStrip = Instance.new("Frame")
	pubActionStrip.Name = "PubActionStrip"
	pubActionStrip.Size = UDim2.fromOffset(342, 19)
	pubActionStrip.Position = UDim2.fromOffset(0, 57)
	pubActionStrip.BackgroundColor3 = NAV_COL.TabActive
	pubActionStrip.BorderSizePixel = 0
	pubActionStrip.Visible = false
	pubActionStrip:SetAttribute("ZOffset", 6)
	addStroke(pubActionStrip, NAV_COL.BorderDark, 1)
	pubActionStrip.Parent = publicView

	local pubActionBevel = Instance.new("Frame")
	pubActionBevel.Size = UDim2.fromOffset(340, 2)
	pubActionBevel.Position = UDim2.fromOffset(1, 16)
	pubActionBevel.BackgroundColor3 = NAV_COL.TabActiveBevel
	pubActionBevel.BorderSizePixel = 0
	pubActionBevel:SetAttribute("ZOffset", 7)
	pubActionBevel.Parent = pubActionStrip

	local pubBackIcon = Instance.new("ImageLabel")
	pubBackIcon.Name = "BackArrows"
	pubBackIcon.Size = UDim2.fromOffset(14, 8)
	pubBackIcon.Position = UDim2.fromOffset(20, 5)
	pubBackIcon.BackgroundTransparency = 1
	pubBackIcon.ResampleMode = Enum.ResamplerMode.Pixelated
	pubBackIcon:SetAttribute("ZOffset", 7)
	RealV7SpriteCache.applySprite(pubBackIcon, "ui_chrome", "nav_glyph_back2")
	pubBackIcon.Parent = pubActionStrip

	local pubActionLeftBtn = Instance.new("TextButton")
	pubActionLeftBtn.Name = "PubHotelViewBtn"
	pubActionLeftBtn.AutoButtonColor = false
	pubActionLeftBtn.Size = UDim2.fromOffset(110, 14)
	pubActionLeftBtn.Position = UDim2.fromOffset(38, 2)
	pubActionLeftBtn.BackgroundTransparency = 1
	pubActionLeftBtn.BorderSizePixel = 0
	pubActionLeftBtn.Font = Enum.Font.SourceSansBold
	pubActionLeftBtn.TextSize = 11
	pubActionLeftBtn.TextColor3 = NAV_COL.ActionLink
	pubActionLeftBtn.TextXAlignment = Enum.TextXAlignment.Left
	pubActionLeftBtn.TextYAlignment = Enum.TextYAlignment.Center
	pubActionLeftBtn.Text = "Hotel view"
	pubActionLeftBtn:SetAttribute("ZOffset", 7)
	pubActionLeftBtn.Parent = pubActionStrip

	local pubActionHideBtn, pubActionHideLine =
		createUnderlinedLink(pubActionStrip, "PubStripHideFullBtn", "Hide Full Rooms", 335, 3, NAV_COL.HideFullLink, 7)

	-- Main #EFEFEF Public Rooms list card (flush y=57..316 on Hotel View, y=75..316 in room!)
	local pubInnerCard = Instance.new("Frame")
	pubInnerCard.Name = "PublicListCard"
	pubInnerCard.Size = UDim2.fromOffset(342, 260)
	pubInnerCard.Position = UDim2.fromOffset(0, 57)
	pubInnerCard.BackgroundColor3 = NAV_COL.ListCardBg
	pubInnerCard.BorderSizePixel = 0
	pubInnerCard:SetAttribute("ZOffset", 6)
	addCorner(pubInnerCard, 6)
	addStroke(pubInnerCard, NAV_COL.BorderDark, 1)
	pubInnerCard.Parent = publicView

	local pubHdr = ClassicTheme.createLabel(
		pubInnerCard,
		"PublicRoomsHeader",
		"Public Rooms",
		UDim2.fromOffset(160, 14),
		UDim2.fromOffset(11, 6),
		11,
		true,
		NAV_COL.TextDark
	)
	pubHdr:SetAttribute("ZOffset", 7)

	local publicHideFullBtn, publicHideFullLine =
		createUnderlinedLink(pubInnerCard, "HideFullRoomsBtn", "Hide Full Rooms", 335, 6, NAV_COL.HideFullLink, 7)

	local publicScroll = Instance.new("ScrollingFrame")
	publicScroll.Name = "PublicScroll"
	publicScroll.Size = UDim2.fromOffset(312, 232)
	publicScroll.Position = UDim2.fromOffset(4, 23)
	publicScroll.BackgroundTransparency = 1
	publicScroll.BorderSizePixel = 0
	publicScroll.ScrollBarThickness = 0
	publicScroll.CanvasPosition = Vector2.new(0, 0)
	publicScroll.CanvasSize = UDim2.fromOffset(0, 232)
	publicScroll:SetAttribute("ZOffset", 7)
	publicScroll.Parent = pubInnerCard

	local publicScrollbar = buildV7Scrollbar(pubInnerCard, "PublicScrollbar", publicScroll, 320, 23, 232, 7)

	-- =========================================================================
	-- 2B. ROOMS VIEW (3 Sub-Tabs + Breadcrumb / Create Banner + List Card)
	-- =========================================================================
	local roomsView = Instance.new("Frame")
	roomsView.Name = "RoomsView"
	roomsView.Size = UDim2.fromScale(1, 1)
	roomsView.BackgroundTransparency = 1
	roomsView.Visible = false
	roomsView:SetAttribute("ZOffset", 6)
	roomsView.Parent = body

	local function createRoomsSubTab(
		name: string,
		iconKey: string,
		iconW: number,
		iconH: number,
		label: string,
		posX: number,
		width: number
	): (TextButton, ImageLabel, Frame)
		local btn = Instance.new("TextButton")
		btn.Name = name
		btn.Text = ""
		btn.AutoButtonColor = false
		btn.Size = UDim2.fromOffset(width, 24)
		btn.Position = UDim2.fromOffset(posX, 57)
		btn.BackgroundColor3 = NAV_COL.TabInactive
		btn.BorderSizePixel = 0
		btn:SetAttribute("ZOffset", 7)
		addCorner(btn, 6)
		addStroke(btn, NAV_COL.BorderDark, 1, 6)
		btn.Parent = roomsView

		local ico = Instance.new("ImageLabel")
		ico.Name = "Icon"
		ico.Size = UDim2.fromOffset(iconW, iconH)
		ico.Position = UDim2.fromOffset(6, math.floor((24 - iconH) * 0.5))
		ico.BackgroundTransparency = 1
		ico.ResampleMode = Enum.ResamplerMode.Pixelated
		ico:SetAttribute("ZOffset", 9)
		RealV7SpriteCache.applySprite(ico, "ui_chrome", iconKey)
		ico.Parent = btn

		local lbl = ClassicTheme.createLabel(
			btn,
			"Label",
			label,
			UDim2.fromOffset(width - (iconW + 10), 16),
			UDim2.fromOffset(iconW + 10, 4),
			11,
			false,
			NAV_COL.TextDark
		)
		lbl.TextYAlignment = Enum.TextYAlignment.Center
		lbl.TextTruncate = Enum.TextTruncate.AtEnd
		lbl:SetAttribute("ZOffset", 9)

		-- Seamless bottom cover hiding the 1px black bottom edge when active (exact `image-42.png`!)
		local seam = Instance.new("Frame")
		seam.Name = "ActiveSeam"
		seam.Size = UDim2.fromOffset(width - 2, 6)
		seam.Position = UDim2.fromOffset(1, 20)
		seam.BackgroundColor3 = NAV_COL.TabActive
		seam.BorderSizePixel = 0
		seam.Visible = false
		seam.Active = false
		seam:SetAttribute("ZOffset", 9)
		seam.Parent = btn

		return btn, ico, seam
	end

	-- Exact 3 Sub-Tabs spanning 0..342 (115 + 115 + 114 sharing 1px borders)
	local subTabSearchBtn, subTabSearchIcon, subTabSearchSeam =
		createRoomsSubTab("SubTabSearch", "nav_ico_sr", 14, 14, "Search", 0, 115)
	local subTabOwnBtn, subTabOwnIcon, subTabOwnSeam =
		createRoomsSubTab("SubTabOwn", "nav_ico_or", 15, 15, "Own Room(s)", 114, 115)
	local subTabFavBtn, subTabFavIcon, subTabFavSeam =
		createRoomsSubTab("SubTabFav", "nav_ico_fv", 13, 14, "Favourites", 228, 114)

	-- Exact 1:1 `image-43.png` Category Drill-Down Breadcrumb Strip (`<< Guest Rooms` + `Hide Full Rooms`, y=80..98)
	local roomsBreadcrumbStrip = Instance.new("Frame")
	roomsBreadcrumbStrip.Name = "RoomsBreadcrumbStrip"
	roomsBreadcrumbStrip.Size = UDim2.fromOffset(342, 24)
	roomsBreadcrumbStrip.Position = UDim2.fromOffset(0, 79)
	roomsBreadcrumbStrip.BackgroundColor3 = NAV_COL.TabActive
	roomsBreadcrumbStrip.BorderSizePixel = 0
	roomsBreadcrumbStrip.Visible = false
	roomsBreadcrumbStrip:SetAttribute("ZOffset", 5)
	addCorner(roomsBreadcrumbStrip, 6)
	addStroke(roomsBreadcrumbStrip, NAV_COL.BorderDark, 1)
	roomsBreadcrumbStrip.Parent = roomsView

	local roomsStripBevel = Instance.new("Frame")
	roomsStripBevel.Size = UDim2.fromOffset(340, 2)
	roomsStripBevel.Position = UDim2.fromOffset(1, 17)
	roomsStripBevel.BackgroundColor3 = NAV_COL.TabActiveBevel
	roomsStripBevel.BorderSizePixel = 0
	roomsStripBevel:SetAttribute("ZOffset", 6)
	roomsStripBevel.Parent = roomsBreadcrumbStrip

	local roomsBackIcon = Instance.new("ImageLabel")
	roomsBackIcon.Name = "BackArrows"
	roomsBackIcon.Size = UDim2.fromOffset(14, 8)
	roomsBackIcon.Position = UDim2.fromOffset(20, 6)
	roomsBackIcon.BackgroundTransparency = 1
	roomsBackIcon.ResampleMode = Enum.ResamplerMode.Pixelated
	roomsBackIcon:SetAttribute("ZOffset", 6)
	RealV7SpriteCache.applySprite(roomsBackIcon, "ui_chrome", "nav_glyph_back2")
	roomsBackIcon.Parent = roomsBreadcrumbStrip

	local roomsActionLeftBtn = Instance.new("TextButton")
	roomsActionLeftBtn.Name = "RoomsHotelViewBtn"
	roomsActionLeftBtn.AutoButtonColor = false
	roomsActionLeftBtn.Size = UDim2.fromOffset(120, 14)
	roomsActionLeftBtn.Position = UDim2.fromOffset(38, 3)
	roomsActionLeftBtn.BackgroundTransparency = 1
	roomsActionLeftBtn.BorderSizePixel = 0
	roomsActionLeftBtn.Font = Enum.Font.SourceSansBold
	roomsActionLeftBtn.TextSize = 11
	roomsActionLeftBtn.TextColor3 = NAV_COL.ActionLink
	roomsActionLeftBtn.TextXAlignment = Enum.TextXAlignment.Left
	roomsActionLeftBtn.TextYAlignment = Enum.TextYAlignment.Center
	roomsActionLeftBtn.Text = "Guest Rooms"
	roomsActionLeftBtn:SetAttribute("ZOffset", 6)
	roomsActionLeftBtn.Parent = roomsBreadcrumbStrip

	local roomsStripHideBtn, roomsStripHideLine =
		createUnderlinedLink(roomsBreadcrumbStrip, "RoomsHideFullBtn", "Hide Full Rooms", 335, 4, NAV_COL.HideFullLink, 6)

	-- Exact 1:1 `image-42.png` Own Room(s) Top Create Banner (`y=80..125`, height 46px, merges seamlessly with SubTabOwn!)
	local ownCreateBanner = Instance.new("Frame")
	ownCreateBanner.Name = "OwnCreateBanner"
	ownCreateBanner.Size = UDim2.fromOffset(342, 52)
	ownCreateBanner.Position = UDim2.fromOffset(0, 80)
	ownCreateBanner.BackgroundColor3 = NAV_COL.TabActive
	ownCreateBanner.BorderSizePixel = 0
	ownCreateBanner.Visible = false
	ownCreateBanner:SetAttribute("ZOffset", 5)
	addCorner(ownCreateBanner, 6)
	addStroke(ownCreateBanner, NAV_COL.BorderDark, 1)
	ownCreateBanner.Parent = roomsView

	local ownPrompt = ClassicTheme.createLabel(
		ownCreateBanner,
		"CreatePrompt",
		"Here you can create your own room!",
		UDim2.fromOffset(250, 14),
		UDim2.fromOffset(11, 6),
		11,
		false,
		NAV_COL.TextDark
	)
	ownPrompt:SetAttribute("ZOffset", 6)

	local createOwnRoomBtn =
		createHabboBevelButton(ownCreateBanner, "CreateOwnRoomBtn", "Create Own Room", 112, 17, 7, 22, 6)

	local romIcon = Instance.new("ImageLabel")
	romIcon.Name = "RoomOMaticIcon"
	romIcon.Size = UDim2.fromOffset(19, 36)
	romIcon.Position = UDim2.fromOffset(306, 5)
	romIcon.BackgroundTransparency = 1
	romIcon.ResampleMode = Enum.ResamplerMode.Pixelated
	romIcon:SetAttribute("ZOffset", 6)
	RealV7SpriteCache.applySprite(romIcon, "ui_chrome", "nav_ico_roomomatic")
	romIcon.Parent = ownCreateBanner

	-- Seamless #D4DDE1 Search sub-tab bar (y=80..110, height 31px)
	local searchBarFrame = Instance.new("Frame")
	searchBarFrame.Name = "SearchBarFrame"
	searchBarFrame.Size = UDim2.fromOffset(342, 36)
	searchBarFrame.Position = UDim2.fromOffset(0, 80)
	searchBarFrame.BackgroundColor3 = NAV_COL.TabActive
	searchBarFrame.BorderSizePixel = 0
	searchBarFrame.Visible = false
	searchBarFrame:SetAttribute("ZOffset", 5)
	addCorner(searchBarFrame, 6)
	addStroke(searchBarFrame, NAV_COL.BorderDark, 1)
	searchBarFrame.Parent = roomsView

	local searchBox = ClassicTheme.createTextBox(
		searchBarFrame,
		"SearchBox",
		"Search room name or owner...",
		UDim2.fromOffset(256, 18),
		UDim2.fromOffset(8, 6)
	)
	searchBox:SetAttribute("ZOffset", 6)

	local searchGoBtn = createHabboBevelButton(searchBarFrame, "SearchGoBtn", "Search", 66, 17, 268, 6, 6)

	-- Inner #EFEFEF Guest Rooms / Sub-view List Card
	local roomsListCard = Instance.new("Frame")
	roomsListCard.Name = "RoomsListCard"
	roomsListCard.Size = UDim2.fromOffset(342, 237)
	roomsListCard.Position = UDim2.fromOffset(0, 80)
	roomsListCard.BackgroundColor3 = NAV_COL.ListCardBg
	roomsListCard.BorderSizePixel = 0
	roomsListCard:SetAttribute("ZOffset", 6)
	addCorner(roomsListCard, 6)
	addStroke(roomsListCard, NAV_COL.BorderDark, 1)
	roomsListCard.Parent = roomsView

	local roomsListHeader = ClassicTheme.createLabel(
		roomsListCard,
		"RoomsListHeader",
		"Guest Rooms",
		UDim2.fromOffset(230, 14),
		UDim2.fromOffset(11, 6),
		11,
		true,
		NAV_COL.TextDark
	)
	roomsListHeader.TextTruncate = Enum.TextTruncate.AtEnd
	roomsListHeader:SetAttribute("ZOffset", 8)

	local roomsCardHideBtn, roomsCardHideLine =
		createUnderlinedLink(roomsListCard, "RoomsCardHideFullBtn", "Hide Full Rooms", 335, 6, NAV_COL.HideFullLink, 8)

	local roomsScroll = Instance.new("ScrollingFrame")
	roomsScroll.Name = "RoomsScroll"
	roomsScroll.Size = UDim2.fromOffset(312, 212)
	roomsScroll.Position = UDim2.fromOffset(4, 21)
	roomsScroll.BackgroundTransparency = 1
	roomsScroll.BorderSizePixel = 0
	roomsScroll.ScrollBarThickness = 0
	roomsScroll.CanvasPosition = Vector2.new(0, 0)
	roomsScroll.CanvasSize = UDim2.fromOffset(0, 212)
	roomsScroll:SetAttribute("ZOffset", 8)
	roomsScroll.Parent = roomsListCard

	local roomsScrollbar = buildV7Scrollbar(roomsListCard, "RoomsScrollbar", roomsScroll, 320, 21, 212, 8)

	-- -------------------------------------------------------------------------
	-- 2C. ROOM-O-MATIC CREATE GUEST ROOM VIEW
	-- -------------------------------------------------------------------------
	local createPanel = Instance.new("Frame")
	createPanel.Name = "CreatePanel"
	createPanel.Size = UDim2.fromOffset(342, 237)
	createPanel.Position = UDim2.fromOffset(0, 80)
	createPanel.BackgroundColor3 = NAV_COL.ListCardBg
	createPanel.BorderSizePixel = 0
	createPanel.Visible = false
	createPanel:SetAttribute("ZOffset", 9)
	addCorner(createPanel, 6)
	addStroke(createPanel, NAV_COL.BorderDark, 1)
	createPanel.Parent = roomsView

	local crHdr = ClassicTheme.createLabel(
		createPanel,
		"CrHdr",
		"Room-o-Matic: Create Your Own Room",
		UDim2.fromOffset(240, 14),
		UDim2.fromOffset(10, 7),
		11,
		true,
		ClassicTheme.Colors.TitleBarBg
	)
	crHdr:SetAttribute("ZOffset", 10)

	local backCreateBtn = createHabboBevelButton(createPanel, "BackCreateBtn", "< Back", 54, 17, 279, 5, 10)

	local nmLbl = ClassicTheme.createLabel(createPanel, "NmLbl", "Room Name:", UDim2.fromOffset(100, 13), UDim2.fromOffset(10, 28), 10, true)
	nmLbl:SetAttribute("ZOffset", 10)
	local nameInput = ClassicTheme.createTextBox(createPanel, "NameInput", "My Classic Lounge", UDim2.fromOffset(322, 20), UDim2.fromOffset(10, 42))
	nameInput:SetAttribute("ZOffset", 10)

	local dsLbl = ClassicTheme.createLabel(createPanel, "DsLbl", "Description:", UDim2.fromOffset(100, 13), UDim2.fromOffset(10, 66), 10, true)
	dsLbl:SetAttribute("ZOffset", 10)
	local descInput = ClassicTheme.createTextBox(createPanel, "DescInput", "Come hang out & trade!", UDim2.fromOffset(322, 20), UDim2.fromOffset(10, 80))
	descInput:SetAttribute("ZOffset", 10)

	local flLbl = ClassicTheme.createLabel(createPanel, "FlLbl", "Floorplan:", UDim2.fromOffset(120, 13), UDim2.fromOffset(10, 105), 10, true)
	flLbl:SetAttribute("ZOffset", 10)

	local modelButtons: { [string]: TextButton } = {}
	for idx, mId in { "model_a", "model_b", "model_c" } do
		local def = RoomModels[mId]
		local mb = createHabboBevelButton(
			createPanel,
			"Model_" .. mId,
			if def ~= nil then def.displayName else mId,
			102,
			19,
			10 + (idx - 1) * 110,
			119,
			10
		)
		mb.TextSize = 10
		modelButtons[mId] = mb
	end

	local cpLbl = ClassicTheme.createLabel(createPanel, "CpLbl", "Max Visitors:", UDim2.fromOffset(120, 13), UDim2.fromOffset(10, 145), 10, true)
	cpLbl:SetAttribute("ZOffset", 10)

	local capButtons: { [number]: TextButton } = {}
	for idx, cap in { 10, 25, 50 } do
		local cb = createHabboBevelButton(
			createPanel,
			"Cap_" .. tostring(cap),
			tostring(cap) .. " Habbos",
			102,
			19,
			10 + (idx - 1) * 110,
			159,
			10
		)
		cb.TextSize = 10
		capButtons[cap] = cb
	end

	local statusLabel = ClassicTheme.createLabel(
		createPanel,
		"Status",
		"",
		UDim2.fromOffset(178, 16),
		UDim2.fromOffset(10, 194),
		10,
		false,
		ClassicTheme.Colors.RedFull
	)
	statusLabel:SetAttribute("ZOffset", 10)

	local submitBtn = createHabboBevelButton(createPanel, "CreateBtn", "Create & Enter Room", 140, 20, 192, 192, 10)
	submitBtn.BackgroundColor3 = ClassicTheme.Colors.ButtonPrimary
	submitBtn.TextColor3 = NAV_COL.TextWhite

	-- =========================================================================
	-- 3. BOTTOM INFO / SELECTED ROOM DETAIL PANEL (y=310..412, Z=5 behind list card's r=6 bottom corners!)
	-- =========================================================================
	local infoPanel = Instance.new("Frame")
	infoPanel.Name = "InfoPanel"
	infoPanel.Size = UDim2.fromOffset(342, 103)
	infoPanel.Position = UDim2.fromOffset(0, 310)
	infoPanel.BackgroundColor3 = NAV_COL.TabActive
	infoPanel.BorderSizePixel = 0
	infoPanel:SetAttribute("ZOffset", 5)
	addCorner(infoPanel, 6)
	addStroke(infoPanel, NAV_COL.BorderDark, 1)
	infoPanel.Parent = body

	-- Exact 2px #9BBCC7 top bevel right below y=316 (`y=7` inside infoPanel = `y=317` in body, exact `image-40..43`!)
	local infoTopBevel = Instance.new("Frame")
	infoTopBevel.Size = UDim2.fromOffset(340, 2)
	infoTopBevel.Position = UDim2.fromOffset(1, 7)
	infoTopBevel.BackgroundColor3 = NAV_COL.TabActiveBevel
	infoTopBevel.BorderSizePixel = 0
	infoTopBevel:SetAttribute("ZOffset", 5)
	infoTopBevel.Parent = infoPanel

	local infoArtBorder = Instance.new("Frame")
	infoArtBorder.Name = "ArtBorder"
	infoArtBorder.Size = UDim2.fromOffset(59, 69)
	infoArtBorder.Position = UDim2.fromOffset(14, 20)
	infoArtBorder.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
	infoArtBorder.BorderSizePixel = 0
	infoArtBorder.Visible = false
	infoArtBorder:SetAttribute("ZOffset", 7)
	infoArtBorder.Parent = infoPanel

	local infoArt = Instance.new("ImageLabel")
	infoArt.Name = "InfoArt"
	infoArt.Size = UDim2.fromOffset(49, 70)
	infoArt.Position = UDim2.fromOffset(19, 19)
	infoArt.BackgroundTransparency = 1
	infoArt.ResampleMode = Enum.ResamplerMode.Pixelated
	infoArt:SetAttribute("ZOffset", 8)
	RealV7SpriteCache.applySprite(infoArt, "ui_chrome", "nav_bellhop")
	infoArt.Parent = infoPanel

	local infoTitle = ClassicTheme.createLabel(
		infoPanel,
		"InfoTitle",
		"Public Spaces",
		UDim2.fromOffset(230, 12),
		UDim2.fromOffset(85, 18),
		11,
		true,
		NAV_COL.TextDark
	)
	infoTitle.TextTruncate = Enum.TextTruncate.AtEnd
	infoTitle:SetAttribute("ZOffset", 8)

	local infoSubline = ClassicTheme.createLabel(
		infoPanel,
		"InfoSubline",
		"",
		UDim2.fromOffset(232, 12),
		UDim2.fromOffset(85, 28),
		11,
		true,
		NAV_COL.TextDark
	)
	infoSubline.Visible = false
	infoSubline:SetAttribute("ZOffset", 8)

	local infoBody = ClassicTheme.createLabel(
		infoPanel,
		"InfoBody",
		"These are hotel's public rooms. What are you waiting for? Go and have a look around!",
		UDim2.fromOffset(232, 60),
		UDim2.fromOffset(85, 30),
		11,
		false,
		NAV_COL.TextDark
	)
	infoBody.TextWrapped = true
	infoBody.TextYAlignment = Enum.TextYAlignment.Top
	infoBody:SetAttribute("ZOffset", 8)

	local infoModifyBtn = createHabboBevelButton(infoPanel, "InfoModifyBtn", "Modify", 54, 17, 85, 76, 9)
	infoModifyBtn.Visible = false

	local infoFavBtn = createHabboBevelButton(infoPanel, "InfoFavBtn", "Add to favourites", 115, 17, 115, 76, 9)
	infoFavBtn.Visible = false

	local infoGoOuter, infoGoBtn = createHabboPrimaryGoButton(infoPanel, "InfoGoBtn", 281, 73, 9)
	infoGoOuter.Visible = false

	local infoCloseBtn = Instance.new("TextButton")
	infoCloseBtn.Name = "InfoCloseBtn"
	infoCloseBtn.Text = ""
	infoCloseBtn.AutoButtonColor = false
	infoCloseBtn.Size = UDim2.fromOffset(13, 13)
	infoCloseBtn.Position = UDim2.fromOffset(322, 14)
	infoCloseBtn.BackgroundTransparency = 1
	infoCloseBtn.BorderSizePixel = 0
	infoCloseBtn:SetAttribute("ZOffset", 9)
	infoCloseBtn.Parent = infoPanel

	local infoCloseImg = Instance.new("ImageLabel")
	infoCloseImg.Size = UDim2.fromOffset(13, 13)
	infoCloseImg.BackgroundTransparency = 1
	infoCloseImg.ResampleMode = Enum.ResamplerMode.Pixelated
	infoCloseImg:SetAttribute("ZOffset", 10)
	RealV7SpriteCache.applySprite(infoCloseImg, "ui_chrome", "btn_close_down")
	infoCloseImg.Parent = infoCloseBtn

	-- =========================================================================
	-- STATE & EVENT WIRING
	-- =========================================================================
	local self: NavigatorState = {
		window = win,
		_callbacks = callbacks,
		_mainTab = "public",
		_roomsSubTab = "categories",
		_selectedGuestCatId = nil,
		_creatingRoom = false,
		_hideFullRooms = false,
		_searchQuery = "",
		_rooms = {},
		_currentRoomId = nil,
		_selectedPublicRoomId = nil,
		_selectedGuestRoomId = nil,
		_expandedCategories = {},
		_expandedGuestCats = {},
		_favourites = {},
		_showBottomInfo = true,
		_pubTabBtn = pubTabBtn,
		_pubTabIcon = pubTabIcon,
		_pubTabBevel = pubTabBevel,
		_roomsTabBtn = roomsTabBtn,
		_roomsTabIcon = roomsTabIcon,
		_roomsTabBevel = roomsTabBevel,
		_publicView = publicView,
		_pubActionStrip = pubActionStrip,
		_pubActionHideBtn = pubActionHideBtn,
		_pubActionHideLine = pubActionHideLine,
		_pubInnerCard = pubInnerCard,
		_publicHideFullBtn = publicHideFullBtn,
		_publicHideFullLine = publicHideFullLine,
		_publicScroll = publicScroll,
		_publicScrollbar = publicScrollbar,
		_roomsView = roomsView,
		_subTabSearchBtn = subTabSearchBtn,
		_subTabSearchIcon = subTabSearchIcon,
		_subTabSearchSeam = subTabSearchSeam,
		_subTabOwnBtn = subTabOwnBtn,
		_subTabOwnIcon = subTabOwnIcon,
		_subTabOwnSeam = subTabOwnSeam,
		_subTabFavBtn = subTabFavBtn,
		_subTabFavIcon = subTabFavIcon,
		_subTabFavSeam = subTabFavSeam,
		_roomsBreadcrumbStrip = roomsBreadcrumbStrip,
		_roomsActionLeftBtn = roomsActionLeftBtn,
		_roomsStripHideBtn = roomsStripHideBtn,
		_roomsStripHideLine = roomsStripHideLine,
		_ownCreateBanner = ownCreateBanner,
		_searchBarFrame = searchBarFrame,
		_searchBox = searchBox,
		_roomsListCard = roomsListCard,
		_roomsListHeader = roomsListHeader,
		_roomsCardHideBtn = roomsCardHideBtn,
		_roomsCardHideLine = roomsCardHideLine,
		_roomsScroll = roomsScroll,
		_roomsScrollbar = roomsScrollbar,
		_createPanel = createPanel,
		_selectedModelId = "model_a",
		_selectedCap = 25,
		_modelButtons = modelButtons,
		_capButtons = capButtons,
		_nameInput = nameInput,
		_descInput = descInput,
		_statusLabel = statusLabel,
		_infoPanel = infoPanel,
		_infoArt = infoArt,
		_infoArtBorder = infoArtBorder,
		_infoTitle = infoTitle,
		_infoSubline = infoSubline,
		_infoBody = infoBody,
		_infoModifyBtn = infoModifyBtn,
		_infoFavBtn = infoFavBtn,
		_infoGoOuter = infoGoOuter,
		_infoGoBtn = infoGoBtn,
		_infoCloseBtn = infoCloseBtn,
	}

	pubTabBtn.MouseButton1Click:Connect(function()
		self._mainTab = "public"
		self._creatingRoom = false
		self._showBottomInfo = true
		refreshAll(self)
	end)

	roomsTabBtn.MouseButton1Click:Connect(function()
		self._mainTab = "rooms"
		self._roomsSubTab = "categories"
		self._selectedGuestCatId = nil
		self._selectedGuestRoomId = nil
		self._creatingRoom = false
		self._showBottomInfo = true
		refreshAll(self)
	end)

	pubActionLeftBtn.MouseButton1Click:Connect(function()
		if callbacks.onHotelView ~= nil then
			callbacks.onHotelView()
		end
	end)

	roomsActionLeftBtn.MouseButton1Click:Connect(function()
		if self._selectedGuestCatId ~= nil or self._roomsSubTab ~= "categories" or self._creatingRoom then
			self._roomsSubTab = "categories"
			self._selectedGuestCatId = nil
			self._selectedGuestRoomId = nil
			self._creatingRoom = false
			refreshAll(self)
		elseif callbacks.onHotelView ~= nil then
			callbacks.onHotelView()
		end
	end)

	local function toggleHideFull()
		self._hideFullRooms = not self._hideFullRooms
		refreshAll(self)
	end
	publicHideFullBtn.MouseButton1Click:Connect(toggleHideFull)
	pubActionHideBtn.MouseButton1Click:Connect(toggleHideFull)
	roomsCardHideBtn.MouseButton1Click:Connect(toggleHideFull)
	roomsStripHideBtn.MouseButton1Click:Connect(toggleHideFull)

	subTabSearchBtn.MouseButton1Click:Connect(function()
		self._roomsSubTab = "search"
		self._selectedGuestCatId = nil
		self._selectedGuestRoomId = nil
		self._creatingRoom = false
		self._showBottomInfo = true
		refreshAll(self)
	end)
	subTabOwnBtn.MouseButton1Click:Connect(function()
		self._roomsSubTab = "own"
		self._selectedGuestCatId = nil
		self._selectedGuestRoomId = nil
		self._creatingRoom = false
		self._showBottomInfo = true
		refreshAll(self)
	end)
	subTabFavBtn.MouseButton1Click:Connect(function()
		self._roomsSubTab = "favourites"
		self._selectedGuestCatId = nil
		self._selectedGuestRoomId = nil
		self._creatingRoom = false
		self._showBottomInfo = true
		refreshAll(self)
	end)

	createOwnRoomBtn.MouseButton1Click:Connect(function()
		if callbacks.onOpenRoomOMatic ~= nil then
			callbacks.onOpenRoomOMatic()
		else
			self._creatingRoom = true
			refreshRoomsSubView(self)
		end
	end)
	backCreateBtn.MouseButton1Click:Connect(function()
		self._creatingRoom = false
		refreshRoomsSubView(self)
	end)

	searchBox:GetPropertyChangedSignal("Text"):Connect(function()
		self._searchQuery = searchBox.Text
		if self._mainTab == "rooms" and self._roomsSubTab == "search" then
			refreshRoomsSubView(self)
		end
	end)
	searchGoBtn.MouseButton1Click:Connect(function()
		self._searchQuery = searchBox.Text
		callbacks.onRefresh()
		refreshRoomsSubView(self)
	end)

	for mId, btn in modelButtons do
		btn.MouseButton1Click:Connect(function()
			self._selectedModelId = mId
			refreshCreateSelectors(self)
		end)
	end
	for cap, btn in capButtons do
		btn.MouseButton1Click:Connect(function()
			self._selectedCap = cap
			refreshCreateSelectors(self)
		end)
	end

	submitBtn.MouseButton1Click:Connect(function()
		local rName = string.match(nameInput.Text, "^%s*(.-)%s*$") or ""
		if #rName < 2 then
			statusLabel.Text = "Enter a name (2+ chars)."
			return
		end
		statusLabel.Text = ""
		callbacks.onCreateRoom(rName, descInput.Text, self._selectedModelId, self._selectedCap)
		nameInput.Text = ""
		descInput.Text = ""
		self._creatingRoom = false
		self._roomsSubTab = "own"
		refreshAll(self)
	end)

	infoGoBtn.MouseButton1Click:Connect(function()
		local rid = if self._mainTab == "public" then self._selectedPublicRoomId else self._selectedGuestRoomId
		if rid ~= nil then
			callbacks.onEnterRoom(rid)
		end
	end)

	infoModifyBtn.MouseButton1Click:Connect(function()
		if self._selectedGuestRoomId ~= nil and callbacks.onModifyRoom ~= nil then
			callbacks.onModifyRoom(self._selectedGuestRoomId)
		end
	end)

	infoFavBtn.MouseButton1Click:Connect(function()
		local rid = if self._mainTab == "public" then self._selectedPublicRoomId else self._selectedGuestRoomId
		if rid ~= nil then
			self._favourites[rid] = if self._favourites[rid] then nil else true
			refreshBottomInfo(self)
			if self._mainTab == "rooms" and self._roomsSubTab == "favourites" then
				rebuildRoomsList(self)
			end
		end
	end)

	infoCloseBtn.MouseButton1Down:Connect(function()
		RealV7SpriteCache.applySprite(infoCloseImg, "ui_chrome", "btn_close_up")
	end)
	infoCloseBtn.MouseButton1Up:Connect(function()
		RealV7SpriteCache.applySprite(infoCloseImg, "ui_chrome", "btn_close_down")
	end)
	infoCloseBtn.MouseButton1Click:Connect(function()
		if self._mainTab == "public" and self._selectedPublicRoomId ~= nil then
			self._selectedPublicRoomId = nil
			refreshAll(self)
		elseif self._mainTab == "rooms" and self._selectedGuestRoomId ~= nil then
			self._selectedGuestRoomId = nil
			refreshAll(self)
		else
			self._showBottomInfo = false
			refreshBottomInfo(self)
		end
	end)

	refreshCreateSelectors(self)
	refreshAll(self)

	setmetatable(self :: any, NavigatorWindow)
	return (self :: any) :: NavigatorInstance
end

function NavigatorWindow.setRooms(self: NavigatorState, rooms: { any }, currentRoomId: string?)
	self._rooms = rooms
	self._currentRoomId = currentRoomId
	if not self._creatingRoom then
		refreshAll(self)
	end
end

function NavigatorWindow.setMainTab(self: NavigatorState, tab: NavigatorMainTab)
	self._mainTab = tab
	self._creatingRoom = false
	self._showBottomInfo = true
	refreshAll(self)
end

function NavigatorWindow.setRoomsSubTab(self: NavigatorState, subTab: NavigatorRoomsSubTab)
	self._mainTab = "rooms"
	self._roomsSubTab = subTab
	self._selectedGuestCatId = nil
	self._creatingRoom = false
	self._showBottomInfo = true
	refreshAll(self)
end

function NavigatorWindow.toggleCategory(self: NavigatorState, categoryId: string)
	self._expandedCategories[categoryId] = not (self._expandedCategories[categoryId] == true)
	if self._mainTab == "public" then
		rebuildPublicList(self)
	end
end

function NavigatorWindow.toggleFavourite(self: NavigatorState, roomId: string): boolean
	local nextVal = not (self._favourites[roomId] == true)
	self._favourites[roomId] = if nextVal then true else nil
	refreshAll(self)
	return nextVal
end

function NavigatorWindow.getActiveMainTab(self: NavigatorState): NavigatorMainTab
	return self._mainTab
end

function NavigatorWindow.getActiveRoomsSubTab(self: NavigatorState): NavigatorRoomsSubTab
	return self._roomsSubTab
end

function NavigatorWindow.show(self: NavigatorState)
	self._showBottomInfo = true
	self.window:show()
	self._callbacks.onRefresh()
end

function NavigatorWindow.hide(self: NavigatorState)
	self.window:hide()
end

function NavigatorWindow.isOpen(self: NavigatorState): boolean
	return self.window:isVisible()
end

function NavigatorWindow.toggle(self: NavigatorState)
	if self.window:isVisible() then
		self.window:hide()
	else
		NavigatorWindow.show(self)
	end
end

return NavigatorWindow
