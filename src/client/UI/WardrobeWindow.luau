--!strict
--[[
	WardrobeWindow.luau
	v7 "Habbo details" figurecreator in update mode (hh_registrat, Registration Interface Class),
	laid out 1:1 on docs/reference/figurecreator_en_reference.png for the figure page.

	Window art is the `figure_creator` atlas built by tools/build_figurecreator_pack.py: page 1 is
	the English capture, the frame below it and the buttons come from hh_interface (window.bottom.*,
	button.c.*), page 2 from reg_info_update.window. Element positions are the original window files'
	page coordinates plus the habbo_basic client offset (10, 29).

	Behaviour follows Registration Interface Class (update process = reg_namepage, reg_info_update):
	  - arrows step the part list with an index that starts at 1 every time the page is shown
	    (setIndexNumOfPartOrColor reset in updateAllPrewIcons), so the first click after opening
	    moves from list position 1, not from the worn set; a new set starts at its first colour
	  - Girl / Boy call createDefaultFigure(1): the sex the window opened with restores the figure it
	    opened with, the other sex gets a random set with its first colour for every part
	  - Cancel and the close box close without saving; Next goes to page 2; Back returns;
	    Done saves the figure, sex and mission (sendFigureUpdateToServer) and closes
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")

local AvatarAnimator = require(Shared.Avatar.AvatarAnimator)
local FigureCodec = require(Shared.Avatar.FigureCodec)
local ClassicTheme = require(script.Parent.ClassicTheme)
local WindowManager = require(script.Parent.WindowManager)
local RealV7SpriteCache = require(script.Parent.Parent.Render.RealV7SpriteCache)
local VolterText = require(script.Parent.Parent.Render.VolterText)

export type WardrobeCallbacks = {
	onSaveLook: (figure: string, gender: "M" | "F") -> (),
	onSaveMotto: ((motto: string) -> ())?,
}

export type WardrobeInstance = {
	window: WindowManager.WindowHandle,
	openWithLook: (
		self: WardrobeInstance,
		figure: string,
		gender: "M" | "F",
		playerName: string?,
		motto: string?
	) -> (),
	toggleWithLook: (
		self: WardrobeInstance,
		figure: string,
		gender: "M" | "F",
		playerName: string?,
		motto: string?
	) -> (),
}

type PartKey = "hr" | "hd" | "ch" | "lg" | "sh"
type Gender = "M" | "F"

type AvatarLayerWidget = {
	part: string,
	img: ImageLabel,
}

type PartState = { setId: number, colorId: number }

-- figure_creator art is applied on first open, so the atlas is only hydrated once it is needed.
type PendingSprite = { img: ImageLabel, key: string }

type WardrobeState = {
	window: WindowManager.WindowHandle,
	_callbacks: WardrobeCallbacks,
	_parts: { [PartKey]: PartState },
	_gender: Gender,
	_openFigure: string,
	_openGender: Gender,
	_modelIndex: { [PartKey]: number },
	_colorIndex: { [PartKey]: number },
	_page: number,
	_directMail: boolean,
	_playerName: string,
	_motto: string,
	_nameValueLabel: TextLabel,
	_mottoInput: TextBox,
	_boyDot: ImageLabel,
	_girlDot: ImageLabel,
	_bg: ImageLabel,
	_page1: Frame,
	_page2: Frame,
	_checkbox: ImageLabel,
	_buttons: { [string]: TextButton },
	_pageNum: ImageLabel,
	_avatarLayers: { AvatarLayerWidget },
	_pendingArt: { PendingSprite }?,
	_thumbLayers: { [PartKey]: { AvatarLayerWidget } },
	_colorFills: { [PartKey]: Frame },
}

local WardrobeWindow = {}
WardrobeWindow.__index = WardrobeWindow

-- habbo_basic frame around reg_namepage (rect 284x365) with client offset (10, 29).
local WIN_W, WIN_H = 305, 405
local CLIENT_X, CLIENT_Y = 10, 29
local ROW_PITCH = 43
local SLOT_Y = 149
local SLOT = 33
local THUMB_X = 41
local COLOR_X = 230
local ARROW_Y = 155
local ARROW_W, ARROW_H = 20, 24
local STYLE_PREV_X, STYLE_NEXT_X = 19, 76
local COLOR_PREV_X, COLOR_NEXT_X = 208, 265
local PREVIEW_DIR = 4
local PREVIEW_SCALE = 2
local PREVIEW_FOOT_X, PREVIEW_FOOT_Y = 155, 311
local NAME_COLOR = Color3.fromRGB(171, 171, 171)
local TEXT_CAPS_OFFSET = 3 -- text-member images put the Volter caps 3 rows below their top

-- Buttons (model 3, 18 tall) at page locV 347. Width is the #adjust width of the English label;
-- #left keeps locH, #center moves by (width - 61) / 2, #right by (width - 61) (Common Button Class).
type ButtonSpec = { key: string, name: string, x: number, w: number }
-- Lingo integer division truncates toward zero.
local function idiv(a: number, b: number): number
	local q = a / b
	return if q >= 0 then math.floor(q) else math.ceil(q)
end

local BUTTON_Y = CLIENT_Y + 347
local BUTTON_H = 18
local BUTTONS: { ButtonSpec } = {
	{ key = "cancel", name = "CancelBtn", x = CLIENT_X + 1, w = 66 },
	{ key = "back", name = "BackBtn", x = CLIENT_X + 1, w = 52 },
	{ key = "done", name = "DoneBtn", x = CLIENT_X + 110 - idiv(52 - 61, 2), w = 52 },
	{ key = "next", name = "NextBtn", x = CLIENT_X + 222 - (52 - 61), w = 52 },
}
local PAGE_NUM_X, PAGE_NUM_Y = CLIENT_X + 104, CLIENT_Y + 351

local PART_KEYS: { PartKey } = { "hr", "hd", "ch", "lg", "sh" }
local LAYER_ORDER = { "lh", "ls", "bd", "sh", "lg", "ch", "hd", "fc", "ey", "hr", "rh", "rs" }
-- updatePartPreview draws these parts for a row's thumbnail, in this order.
local THUMB_PARTS: { [PartKey]: { string } } = {
	hr = { "hr" },
	hd = { "hd", "ey", "fc" },
	ch = { "ls", "ch", "rs" },
	lg = { "lg" },
	sh = { "sh" },
}
local MAIN_PART_OF: { [string]: PartKey } = {
	hr = "hr",
	hd = "hd",
	ey = "hd",
	fc = "hd",
	bd = "hd",
	lh = "hd",
	rh = "hd",
	ch = "ch",
	ls = "ch",
	rs = "ch",
	lg = "lg",
	sh = "sh",
}

-- English texts for reg_info_update.window (external_texts keys reg_update_text, reg_update_text2,
-- reg_changePassword, reg_changeEmail, reg_spam).
local TEXT_UPDATE = "Never change your password or email just because somebody asks you to. "
	.. "He / she is most probably trying to steal your Habbo account and furni!"
local TEXT_UPDATE2 =
	"Only change them when you want to make sure that nobody can know or guess your password."
local TEXT_CHANGE_PWD = "Change your password"
local TEXT_CHANGE_EMAIL = "Change your email"
local TEXT_SPAM = "Yes, I want to get the occasional email from the Hotel Manager."

local function encodeCurrentFigure(self: WardrobeState): string
	return FigureCodec.encode({
		hr = self._parts.hr,
		hd = self._parts.hd,
		lg = self._parts.lg,
		sh = self._parts.sh,
		ch = self._parts.ch,
	})
end

local function currentSet(self: WardrobeState, pk: PartKey): FigureCodec.FigureSet
	local sets = FigureCodec.getPartSets(self._gender, pk)
	local idx = FigureCodec.getSetIndex(self._parts[pk].setId)
	if idx ~= nil and sets[idx] ~= nil and sets[idx].s == self._parts[pk].setId then
		return sets[idx]
	end
	return sets[1]
end

local function partColor(self: WardrobeState, pk: PartKey): Color3
	local t = FigureCodec.setColorRGB(currentSet(self, pk), self._parts[pk].colorId)
	return Color3.fromRGB(t[1], t[2], t[3])
end

local function layerTint(self: WardrobeState, part: string): Color3?
	if part == "ey" then
		return nil
	end
	local pk = MAIN_PART_OF[part]
	return if pk ~= nil then partColor(self, pk) else nil
end

local function spriteKey(models: FigureCodec.AvatarModels, part: string): string
	return string.format("std_%s_%s_%d_0", part, (models :: any)[part] or "001", PREVIEW_DIR)
end

local function updateView(self: WardrobeState)
	local models = FigureCodec.resolvePartModels(encodeCurrentFigure(self), self._gender)
	local zRank: { [string]: number } = {}
	for idx, key in AvatarAnimator.getV7LayerOrder(PREVIEW_DIR, "std", "none") do
		zRank[key] = idx
	end

	for _, layer in self._avatarLayers do
		local rect = RealV7SpriteCache.applySprite(
			layer.img,
			"avatars",
			spriteKey(models, layer.part),
			layerTint(self, layer.part)
		)
		if rect ~= nil then
			layer.img.Visible = true
			layer.img.Size = UDim2.fromOffset(rect.w * PREVIEW_SCALE, rect.h * PREVIEW_SCALE)
			layer.img.Position = UDim2.fromOffset(
				PREVIEW_FOOT_X - rect.ax * PREVIEW_SCALE,
				PREVIEW_FOOT_Y - rect.ay * PREVIEW_SCALE
			)
			layer.img:SetAttribute("ZOffset", 10 + (zRank[layer.part] or 1))
		else
			layer.img.Visible = false
		end
	end

	-- updatePartPreview: the row's parts drawn together, trimmed, then placed at
	-- (33 / 2 - w / 2, 33 / 2 - h / 2) in the 33x33 slot.
	for _, pk in PART_KEYS do
		local layers = self._thumbLayers[pk]
		local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
		local rects = {}
		for i, layer in layers do
			local rect = RealV7SpriteCache.getRect("avatars", spriteKey(models, layer.part))
			rects[i] = rect
			if rect ~= nil then
				x0 = math.min(x0, -rect.ax)
				y0 = math.min(y0, -rect.ay)
				x1 = math.max(x1, rect.w - rect.ax)
				y1 = math.max(y1, rect.h - rect.ay)
			end
		end
		local originX = idiv(SLOT, 2) - idiv(x1 - x0, 2) - x0
		local originY = idiv(SLOT, 2) - idiv(y1 - y0, 2) - y0
		for i, layer in layers do
			local rect = rects[i]
			if rect ~= nil then
				RealV7SpriteCache.applySprite(
					layer.img,
					"avatars",
					spriteKey(models, layer.part),
					layerTint(self, layer.part)
				)
				layer.img.Visible = true
				layer.img.Size = UDim2.fromOffset(rect.w, rect.h)
				layer.img.Position = UDim2.fromOffset(originX - rect.ax, originY - rect.ay)
			else
				layer.img.Visible = false
			end
		end
		self._colorFills[pk].BackgroundColor3 = partColor(self, pk)
	end

	self._boyDot.Visible = self._gender == "M"
	self._girlDot.Visible = self._gender == "F"
end

-- updateAllPrewIcons: every row's model and colour counters go back to 1.
local function resetIndices(self: WardrobeState)
	for _, pk in PART_KEYS do
		self._modelIndex[pk] = 1
		self._colorIndex[pk] = 1
	end
end

-- setIndexNumOfPartOrColor: past the end wraps to 1, before 1 wraps to the last.
local function stepIndex(current: number, delta: number, count: number): number
	local nextIndex = current + delta
	if nextIndex > count then
		return 1
	elseif nextIndex < 1 then
		return count
	end
	return nextIndex
end

-- validateFigure + checkAndFixFigure: a part whose set is not selectable for the sex falls back to
-- the part's first set with colour 1.
local function loadFigure(self: WardrobeState, figure: string, gender: Gender)
	local decoded = FigureCodec.decode(figure)
	for _, pk in PART_KEYS do
		local sets = FigureCodec.getPartSets(gender, pk)
		local entry = if decoded ~= nil then (decoded :: any)[pk] :: FigureCodec.FigurePartEntry else nil
		local idx = if entry ~= nil then FigureCodec.getSetIndex(entry.setId) else nil
		if entry ~= nil and idx ~= nil and sets[idx] ~= nil and sets[idx].s == entry.setId then
			local colorId = if entry.colorId >= 1 and entry.colorId <= #sets[idx].c then entry.colorId else 1
			self._parts[pk] = { setId = entry.setId, colorId = colorId }
		else
			self._parts[pk] = { setId = sets[1].s, colorId = 1 }
		end
	end
	self._gender = gender
end

-- createDefaultFigure(1) after a Girl / Boy click.
local function chooseSex(self: WardrobeState, sex: Gender)
	if sex == self._openGender then
		loadFigure(self, self._openFigure, sex)
	else
		self._gender = sex
		for _, pk in PART_KEYS do
			local sets = FigureCodec.getPartSets(sex, pk)
			self._parts[pk] = { setId = sets[math.random(#sets)].s, colorId = 1 }
		end
	end
	resetIndices(self)
	updateView(self)
end

local function changePart(self: WardrobeState, pk: PartKey, delta: number)
	local sets = FigureCodec.getPartSets(self._gender, pk)
	self._modelIndex[pk] = stepIndex(self._modelIndex[pk], delta, #sets)
	self._parts[pk] = { setId = sets[self._modelIndex[pk]].s, colorId = 1 }
	self._colorIndex[pk] = 1
	updateView(self)
end

local function changePartColor(self: WardrobeState, pk: PartKey, delta: number)
	local set = currentSet(self, pk)
	self._colorIndex[pk] = stepIndex(self._colorIndex[pk], delta, #set.c)
	self._parts[pk].colorId = self._colorIndex[pk]
	updateView(self)
end

local function makeHitButton(
	parent: Instance,
	name: string,
	x: number,
	y: number,
	w: number,
	h: number
): TextButton
	local btn = Instance.new("TextButton")
	btn.Name = name
	btn.Text = ""
	btn.AutoButtonColor = false
	btn.Size = UDim2.fromOffset(w, h)
	btn.Position = UDim2.fromOffset(x, y)
	btn.BackgroundTransparency = 1
	btn.BorderSizePixel = 0
	btn:SetAttribute("ZOffset", 30)
	btn.Parent = parent
	return btn
end

local function makeSpriteLayer(parent: Instance, name: string, zOff: number): ImageLabel
	local img = Instance.new("ImageLabel")
	img.Name = name
	img.BackgroundTransparency = 1
	img.BorderSizePixel = 0
	img.ResampleMode = Enum.ResamplerMode.Pixelated
	img:SetAttribute("ZOffset", zOff)
	img.Parent = parent
	return img
end

local function makePage(parent: Instance, name: string): Frame
	local page = Instance.new("Frame")
	page.Name = name
	page.Size = UDim2.fromOffset(WIN_W, WIN_H)
	page.BackgroundTransparency = 1
	page.BorderSizePixel = 0
	page:SetAttribute("ZOffset", 3)
	page.Parent = parent
	return page
end

-- A Volter text field from reg_info_update.window (window coordinates of the field's top-left).
local function makeText(
	parent: Instance,
	name: string,
	text: string,
	x: number,
	y: number,
	w: number,
	h: number,
	bold: boolean
): TextLabel
	local lbl = Instance.new("TextLabel")
	lbl.Name = name
	lbl.BackgroundTransparency = 1
	lbl.Size = UDim2.fromOffset(w, h)
	lbl.Position = UDim2.fromOffset(x, y + TEXT_CAPS_OFFSET)
	lbl.Font = if bold then ClassicTheme.FontBold else ClassicTheme.FontMain
	lbl.TextSize = 10
	lbl.TextColor3 = Color3.fromRGB(0, 0, 0)
	lbl.TextXAlignment = Enum.TextXAlignment.Left
	lbl.TextYAlignment = Enum.TextYAlignment.Top
	lbl.TextWrapped = true
	lbl.Text = text
	lbl:SetAttribute("VolterBold", bold)
	lbl:SetAttribute("ZOffset", 6)
	lbl.Parent = parent
	VolterText.attach(lbl)
	return lbl
end

-- Underlined V-font link with the " >>" enterPage appends.
local function makeLink(parent: Instance, name: string, text: string, x: number, y: number): TextButton
	local full = text .. " >>"
	local textW = VolterText.measureText(full, false, 1)
	local btn = Instance.new("TextButton")
	btn.Name = name
	btn.AutoButtonColor = false
	btn.BackgroundTransparency = 1
	btn.BorderSizePixel = 0
	btn.Size = UDim2.fromOffset(242, 10)
	btn.Position = UDim2.fromOffset(x, y + TEXT_CAPS_OFFSET)
	btn.Font = ClassicTheme.FontMain
	btn.TextSize = 10
	btn.TextColor3 = Color3.fromRGB(0, 0, 0)
	btn.TextXAlignment = Enum.TextXAlignment.Left
	btn.TextYAlignment = Enum.TextYAlignment.Top
	btn.Text = full
	btn:SetAttribute("ZOffset", 6)
	btn.Parent = parent
	VolterText.attach(btn)
	local line = Instance.new("Frame")
	line.Name = name .. "Line"
	line.Size = UDim2.fromOffset(textW, 1)
	line.Position = UDim2.fromOffset(x, y + TEXT_CAPS_OFFSET + 9)
	line.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
	line.BorderSizePixel = 0
	line.Active = false
	line:SetAttribute("ZOffset", 6)
	line.Parent = parent
	return btn
end

local function makeCommonButton(parent: Instance, spec: ButtonSpec, pending: { PendingSprite }): TextButton
	local btn = makeHitButton(parent, spec.name, spec.x, BUTTON_Y, spec.w, BUTTON_H)
	btn:SetAttribute("ZOffset", 8)
	local up = makeSpriteLayer(btn, "Up", 8)
	up.Size = UDim2.fromOffset(spec.w, BUTTON_H)
	table.insert(pending, { img = up, key = "fc_btn_" .. spec.key .. "_up" })
	local down = makeSpriteLayer(btn, "Down", 9)
	down.Size = UDim2.fromOffset(spec.w, BUTTON_H)
	down.Visible = false
	table.insert(pending, { img = down, key = "fc_btn_" .. spec.key .. "_down" })
	-- Common Button Class: #down on mouseDown, back to #up on mouseUp / mouseUpOutSide.
	btn.MouseButton1Down:Connect(function()
		down.Visible = true
	end)
	btn.MouseButton1Up:Connect(function()
		down.Visible = false
	end)
	btn.MouseLeave:Connect(function()
		down.Visible = false
	end)
	return btn
end

-- setMyDataToFields for the update process: page 1 hides Back, page 2 hides Cancel; the last page
-- swaps Next for Done (moved onto Next's locH) and shows "n/N".
local function showPage(self: WardrobeState, page: number)
	self._page = page
	self._page1.Visible = page == 1
	self._page2.Visible = page == 2
	RealV7SpriteCache.applySprite(self._bg, "figure_creator", if page == 1 then "fc_window" else "fc_page2")
	self._buttons.CancelBtn.Visible = page == 1
	self._buttons.BackBtn.Visible = page == 2
	self._buttons.NextBtn.Visible = page == 1
	self._buttons.DoneBtn.Position = UDim2.fromOffset(
		if page == 2 then self._buttons.NextBtn.Position.X.Offset else BUTTONS[3].x,
		BUTTON_Y
	)
	RealV7SpriteCache.applySprite(
		self._pageNum,
		"figure_creator",
		if page == 2 then "fc_pagenum_2" else "fc_pagenum_1"
	)
	RealV7SpriteCache.applySprite(
		self._checkbox,
		"figure_creator",
		if self._directMail then "fc_checkbox_on" else "fc_checkbox_off"
	)
	if page == 1 then
		resetIndices(self)
		updateView(self)
	end
end

function WardrobeWindow.new(
	wm: WindowManager.WindowManagerInstance,
	callbacks: WardrobeCallbacks
): WardrobeInstance
	local closeFn: (() -> ())? = nil
	local win = wm:createCustomWindow("wardrobe", WIN_W, WIN_H, 360, 44, function()
		if closeFn ~= nil then
			closeFn()
		end
	end)
	local body = win.body
	local pending: { PendingSprite } = {}

	local bg = makeSpriteLayer(body, "FigureCreatorBg", 2)
	bg.Size = UDim2.fromOffset(WIN_W, WIN_H)

	local dragBar = Instance.new("Frame")
	dragBar.Name = "TitleDragBar"
	dragBar.Size = UDim2.fromOffset(WIN_W, 29)
	dragBar.BackgroundTransparency = 1
	dragBar.Active = true
	dragBar:SetAttribute("ZOffset", 20)
	dragBar.Parent = body
	win:attachDragHandle(dragBar)

	local closeBtn = makeHitButton(body, "CloseBtn", 279, 6, 13, 13)
	local closeDown = makeSpriteLayer(closeBtn, "CloseDownSprite", 31)
	closeDown.Size = UDim2.fromOffset(13, 13)
	closeDown.Visible = false
	RealV7SpriteCache.applySprite(closeDown, "ui_chrome", "btn_close_down")
	closeBtn.MouseButton1Down:Connect(function()
		closeDown.Visible = true
	end)
	closeBtn.MouseButton1Up:Connect(function()
		closeDown.Visible = false
	end)
	closeBtn.MouseLeave:Connect(function()
		closeDown.Visible = false
	end)

	-- Page 1: reg_namepage.window
	local page1 = makePage(body, "FigurePage")

	local nameValueLabel = ClassicTheme.createLabel(
		page1,
		"NameVal",
		"",
		UDim2.fromOffset(86, 9),
		UDim2.fromOffset(33, 69),
		10,
		false,
		NAME_COLOR
	)
	nameValueLabel.TextYAlignment = Enum.TextYAlignment.Top
	nameValueLabel:SetAttribute("ZOffset", 5)

	local mottoInput = Instance.new("TextBox")
	mottoInput.Name = "MissionInput"
	mottoInput.Size = UDim2.fromOffset(242, 17)
	mottoInput.Position = UDim2.fromOffset(33, 106)
	mottoInput.BackgroundTransparency = 1
	mottoInput.BorderSizePixel = 0
	mottoInput.Font = ClassicTheme.FontMain
	mottoInput.TextSize = 10
	mottoInput.TextColor3 = Color3.fromRGB(0, 0, 0)
	mottoInput.TextXAlignment = Enum.TextXAlignment.Left
	mottoInput.TextYAlignment = Enum.TextYAlignment.Center
	mottoInput.ClearTextOnFocus = false
	mottoInput.Text = ""
	mottoInput:SetAttribute("ZOffset", 6)
	mottoInput.Parent = page1

	local girlBtn = makeHitButton(page1, "GirlBtn", 166, 50, 24, 30)
	local boyBtn = makeHitButton(page1, "BoyBtn", 220, 50, 24, 30)
	local girlDot = makeSpriteLayer(page1, "GirlRadioDot", 5)
	girlDot.Size = UDim2.fromOffset(6, 6)
	girlDot.Position = UDim2.fromOffset(175, 69)
	table.insert(pending, { img = girlDot, key = "fc_radio_dot" })
	local boyDot = makeSpriteLayer(page1, "BoyRadioDot", 5)
	boyDot.Size = UDim2.fromOffset(6, 6)
	boyDot.Position = UDim2.fromOffset(229, 69)
	table.insert(pending, { img = boyDot, key = "fc_radio_dot" })

	local avatarLayers: { AvatarLayerWidget } = {}
	for _, part in LAYER_ORDER do
		table.insert(avatarLayers, { part = part, img = makeSpriteLayer(page1, "Part_" .. part, 10) })
	end

	local thumbLayers: { [PartKey]: { AvatarLayerWidget } } = {}
	local colorFills: { [PartKey]: Frame } = {}
	local stylePrev: { [PartKey]: TextButton } = {}
	local styleNext: { [PartKey]: TextButton } = {}
	local colorPrev: { [PartKey]: TextButton } = {}
	local colorNext: { [PartKey]: TextButton } = {}

	for rowIdx, pk in PART_KEYS do
		local slotY = SLOT_Y + (rowIdx - 1) * ROW_PITCH
		local arrowY = ARROW_Y + (rowIdx - 1) * ROW_PITCH

		local thumb = Instance.new("Frame")
		thumb.Name = "Thumb_" .. pk
		thumb.Size = UDim2.fromOffset(SLOT, SLOT)
		thumb.Position = UDim2.fromOffset(THUMB_X, slotY)
		thumb.BackgroundTransparency = 1
		thumb.BorderSizePixel = 0
		thumb.ClipsDescendants = true
		thumb:SetAttribute("ZOffset", 5)
		thumb.Parent = page1
		local layers: { AvatarLayerWidget } = {}
		for i, part in THUMB_PARTS[pk] do
			table.insert(layers, { part = part, img = makeSpriteLayer(thumb, "ThumbImg_" .. part, 5 + i) })
		end
		thumbLayers[pk] = layers

		local fillFrame = Instance.new("Frame")
		fillFrame.Name = "ColorFill_" .. pk
		fillFrame.Size = UDim2.fromOffset(SLOT, SLOT)
		fillFrame.Position = UDim2.fromOffset(COLOR_X, slotY)
		fillFrame.BorderSizePixel = 0
		fillFrame:SetAttribute("ZOffset", 5)
		fillFrame.Parent = page1
		colorFills[pk] = fillFrame

		stylePrev[pk] = makeHitButton(page1, "StylePrev_" .. pk, STYLE_PREV_X, arrowY, ARROW_W, ARROW_H)
		styleNext[pk] = makeHitButton(page1, "StyleNext_" .. pk, STYLE_NEXT_X, arrowY, ARROW_W, ARROW_H)
		colorPrev[pk] = makeHitButton(page1, "ColorPrev_" .. pk, COLOR_PREV_X, arrowY, ARROW_W, ARROW_H)
		colorNext[pk] = makeHitButton(page1, "ColorNext_" .. pk, COLOR_NEXT_X, arrowY, ARROW_W, ARROW_H)
	end

	-- Page 2: reg_info_update.window (alert_note and reg_check are part of the fc_page2 art).
	local page2 = makePage(body, "InfoUpdatePage")
	page2.Visible = false
	makeText(page2, "UpdateText", TEXT_UPDATE, CLIENT_X + 60, CLIENT_Y + 25, 197, 88, true)
	makeText(page2, "UpdateText2", TEXT_UPDATE2, CLIENT_X + 21, CLIENT_Y + 119, 158, 106, false)
	-- Habbo passwords and emails do not exist here (Roblox accounts), so these two links stay inert.
	makeLink(page2, "ChangePwdLink", TEXT_CHANGE_PWD, CLIENT_X + 21, CLIENT_Y + 236)
	makeLink(page2, "ChangeEmailLink", TEXT_CHANGE_EMAIL, CLIENT_X + 21, CLIENT_Y + 251)
	local checkbox = makeSpriteLayer(page2, "SpamCheckbox", 6)
	checkbox.Size = UDim2.fromOffset(12, 12)
	checkbox.Position = UDim2.fromOffset(CLIENT_X + 21, CLIENT_Y + 284)
	local checkboxHit = makeHitButton(page2, "SpamCheckboxBtn", CLIENT_X + 21, CLIENT_Y + 284, 12, 12)
	makeText(page2, "SpamText", TEXT_SPAM, CLIENT_X + 40, CLIENT_Y + 283, 229, 34, false)

	-- Bottom row, shared by both pages; the empty page_num field sits under Done on page 1.
	local pageNum = makeSpriteLayer(body, "PageNum", 7)
	pageNum.Size = UDim2.fromOffset(70, 14)
	pageNum.Position = UDim2.fromOffset(PAGE_NUM_X, PAGE_NUM_Y)
	local buttons: { [string]: TextButton } = {}
	for _, spec in BUTTONS do
		buttons[spec.name] = makeCommonButton(body, spec, pending)
	end

	local self: WardrobeState
	self = {
		window = win,
		_callbacks = callbacks,
		_parts = {} :: any,
		_gender = "M",
		_openFigure = FigureCodec.DEFAULT_FIGURE_M,
		_openGender = "M",
		_modelIndex = {} :: any,
		_colorIndex = {} :: any,
		_page = 1,
		_directMail = false,
		_playerName = "Habbo",
		_motto = "",
		_nameValueLabel = nameValueLabel,
		_mottoInput = mottoInput,
		_boyDot = boyDot,
		_girlDot = girlDot,
		_bg = bg,
		_page1 = page1,
		_page2 = page2,
		_checkbox = checkbox,
		_buttons = buttons,
		_pageNum = pageNum,
		_avatarLayers = avatarLayers,
		_pendingArt = pending,
		_thumbLayers = thumbLayers,
		_colorFills = colorFills,
	}
	loadFigure(self, FigureCodec.DEFAULT_FIGURE_M, "M")

	local function closeWithoutSaving()
		win:hide()
	end
	closeFn = closeWithoutSaving

	local function saveAndClose()
		callbacks.onSaveLook(encodeCurrentFigure(self), self._gender)
		local trimmedMotto = string.gsub(self._mottoInput.Text, "^%s*(.-)%s*$", "%1")
		if callbacks.onSaveMotto ~= nil and trimmedMotto ~= self._motto then
			self._motto = trimmedMotto
			callbacks.onSaveMotto(trimmedMotto)
		end
		win:hide()
	end

	for _, pk in PART_KEYS do
		stylePrev[pk].MouseButton1Click:Connect(function()
			changePart(self, pk, -1)
		end)
		styleNext[pk].MouseButton1Click:Connect(function()
			changePart(self, pk, 1)
		end)
		colorPrev[pk].MouseButton1Click:Connect(function()
			changePartColor(self, pk, -1)
		end)
		colorNext[pk].MouseButton1Click:Connect(function()
			changePartColor(self, pk, 1)
		end)
	end

	boyBtn.MouseButton1Click:Connect(function()
		chooseSex(self, "M")
	end)
	girlBtn.MouseButton1Click:Connect(function()
		chooseSex(self, "F")
	end)
	checkboxHit.MouseButton1Click:Connect(function()
		self._directMail = not self._directMail
		RealV7SpriteCache.applySprite(
			checkbox,
			"figure_creator",
			if self._directMail then "fc_checkbox_on" else "fc_checkbox_off"
		)
	end)
	closeBtn.MouseButton1Click:Connect(closeWithoutSaving)
	buttons.CancelBtn.MouseButton1Click:Connect(closeWithoutSaving)
	buttons.NextBtn.MouseButton1Click:Connect(function()
		showPage(self, 2)
	end)
	buttons.BackBtn.MouseButton1Click:Connect(function()
		showPage(self, 1)
	end)
	buttons.DoneBtn.MouseButton1Click:Connect(saveAndClose)

	page2.Visible = false
	buttons.BackBtn.Visible = false

	setmetatable(self :: any, WardrobeWindow)
	return (self :: any) :: WardrobeInstance
end

function WardrobeWindow.openWithLook(
	self: WardrobeState,
	figure: string,
	gender: "M" | "F",
	playerName: string?,
	motto: string?
)
	-- validateFigure runs before the window opens, so the figure it restores is always a valid one.
	loadFigure(self, figure, gender)
	self._openFigure = encodeCurrentFigure(self)
	self._openGender = gender
	if playerName ~= nil then
		self._playerName = playerName
		self._nameValueLabel.Text = playerName
	end
	if motto ~= nil then
		self._motto = motto
	end
	self._mottoInput.Text = self._motto
	local pendingArt = self._pendingArt
	if pendingArt ~= nil then
		self._pendingArt = nil
		for _, item in pendingArt do
			RealV7SpriteCache.applySprite(item.img, "figure_creator", item.key)
		end
	end
	showPage(self, 1)
	self.window:show()
end

-- showHideFigureCreator: an open window closes without saving, a closed one opens.
function WardrobeWindow.toggleWithLook(
	self: WardrobeState,
	figure: string,
	gender: "M" | "F",
	playerName: string?,
	motto: string?
)
	if self.window:isVisible() then
		self.window:hide()
	else
		WardrobeWindow.openWithLook(self, figure, gender, playerName, motto)
	end
end

return WardrobeWindow
