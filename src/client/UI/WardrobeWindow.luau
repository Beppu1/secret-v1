--!strict
--[[
	WardrobeWindow.luau
	v7 "Habbo details" figurecreator, laid out 1:1 on docs/reference/figurecreator_en_reference.png.
	Window art (frame, title, fields, labels, stripes, arrows, part boxes) is the `figure_creator`
	atlas built by tools/build_figurecreator_pack.py; every coordinate below is measured from the
	reference at native size. Changes are saved when the window is closed.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")

local AvatarAnimator = require(Shared.Avatar.AvatarAnimator)
local FigureCodec = require(Shared.Avatar.FigureCodec)
local ClassicTheme = require(script.Parent.ClassicTheme)
local WindowManager = require(script.Parent.WindowManager)
local RealV7SpriteCache = require(script.Parent.Parent.Render.RealV7SpriteCache)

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

type AvatarLayerWidget = {
	part: string,
	img: ImageLabel,
}

type WardrobeState = {
	window: WindowManager.WindowHandle,
	_callbacks: WardrobeCallbacks,
	_parts: { [PartKey]: { setId: number, colorId: number } },
	_gender: "M" | "F",
	_playerName: string,
	_motto: string,
	_nameValueLabel: TextLabel,
	_mottoInput: TextBox,
	_boyDot: ImageLabel,
	_girlDot: ImageLabel,
	_avatarLayers: { AvatarLayerWidget },
	_thumbLayers: { [PartKey]: { AvatarLayerWidget } },
	_colorFills: { [PartKey]: Frame },
	_save: () -> (),
}

local WardrobeWindow = {}
WardrobeWindow.__index = WardrobeWindow

local WIN_W, WIN_H = 305, 375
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

local PART_KEYS: { PartKey } = { "hr", "hd", "ch", "lg", "sh" }
local LAYER_ORDER = { "lh", "ls", "bd", "sh", "lg", "ch", "hd", "fc", "ey", "hr", "rh", "rs" }
local THUMB_PARTS: { [PartKey]: { string } } = {
	hr = { "hr" },
	hd = { "hd", "fc", "ey" },
	ch = { "ch" },
	lg = { "lg" },
	sh = { "sh" },
}

local function rgbColor(partKey: string, colorId: number): Color3
	local t = FigureCodec.resolvePartRGB(partKey, colorId)
	return Color3.fromRGB(t[1], t[2], t[3])
end

local function encodeCurrentFigure(self: WardrobeState): string
	return FigureCodec.encode({
		hr = self._parts.hr,
		hd = self._parts.hd,
		lg = self._parts.lg,
		sh = self._parts.sh,
		ch = self._parts.ch,
	})
end

local function resolveLayerModel(models: FigureCodec.AvatarModels, part: string): string
	if part == "hd" then
		return models.hd
	elseif part == "ey" then
		return models.ey
	elseif part == "hr" then
		return models.hr
	elseif part == "ch" or part == "ls" or part == "rs" then
		return models.ch
	elseif part == "lg" then
		return models.lg
	elseif part == "sh" then
		return models.sh
	end
	return "001"
end

local function layerTint(self: WardrobeState, part: string): Color3?
	if part == "hr" then
		return rgbColor("hr", self._parts.hr.colorId)
	elseif part == "ch" or part == "ls" or part == "rs" then
		return rgbColor("ch", self._parts.ch.colorId)
	elseif part == "lg" then
		return rgbColor("lg", self._parts.lg.colorId)
	elseif part == "sh" then
		return rgbColor("sh", self._parts.sh.colorId)
	elseif part == "hd" or part == "bd" or part == "fc" or part == "lh" or part == "rh" then
		return rgbColor("hd", self._parts.hd.colorId)
	end
	return nil
end

local function spriteKey(models: FigureCodec.AvatarModels, part: string): string
	local exact = string.format("std_%s_%s_%d_0", part, resolveLayerModel(models, part), PREVIEW_DIR)
	if RealV7SpriteCache.getRect("avatars", exact) ~= nil then
		return exact
	end
	return string.format("std_%s_001_%d_0", part, PREVIEW_DIR)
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

	-- Each thumbnail is centred in its 33x33 slot with floor((33 - size) / 2), anchored on its first layer.
	for _, pk in PART_KEYS do
		local layers = self._thumbLayers[pk]
		local baseRect = RealV7SpriteCache.getRect("avatars", spriteKey(models, layers[1].part))
		local footX, footY = 0, 0
		if baseRect ~= nil then
			footX = math.floor((SLOT - baseRect.w) / 2) + baseRect.ax
			footY = math.floor((SLOT - baseRect.h) / 2) + baseRect.ay
		end
		for _, layer in layers do
			local rect = RealV7SpriteCache.applySprite(
				layer.img,
				"avatars",
				spriteKey(models, layer.part),
				layerTint(self, layer.part)
			)
			if rect ~= nil and baseRect ~= nil then
				layer.img.Visible = true
				layer.img.Size = UDim2.fromOffset(rect.w, rect.h)
				layer.img.Position = UDim2.fromOffset(footX - rect.ax, footY - rect.ay)
			else
				layer.img.Visible = false
			end
		end
		self._colorFills[pk].BackgroundColor3 = rgbColor(pk, self._parts[pk].colorId)
	end

	self._boyDot.Visible = self._gender == "M"
	self._girlDot.Visible = self._gender == "F"
end

local function switchGender(self: WardrobeState, nextGender: "M" | "F")
	if self._gender == nextGender then
		return
	end
	local oldCat = FigureCodec.getGenderCatalog(self._gender)
	local newCat = FigureCodec.getGenderCatalog(nextGender)
	for _, pk in PART_KEYS do
		local oldSets = oldCat[pk].sets
		local newSets = newCat[pk].sets
		local idx = 1
		for i, s in oldSets do
			if s == self._parts[pk].setId then
				idx = i
				break
			end
		end
		self._parts[pk].setId = newSets[((idx - 1) % #newSets) + 1]
	end
	self._gender = nextGender
	updateView(self)
end

local function stepIndex(list: { number }, current: number, delta: number): number
	local found = 1
	for i, v in list do
		if v == current then
			found = i
			break
		end
	end
	return list[((found - 1 + delta) % #list) + 1]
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

function WardrobeWindow.new(
	wm: WindowManager.WindowManagerInstance,
	callbacks: WardrobeCallbacks
): WardrobeInstance
	local saveFn: (() -> ())? = nil
	local win = wm:createCustomWindow("wardrobe", WIN_W, WIN_H, 360, 44, function()
		if saveFn ~= nil then
			saveFn()
		end
	end)
	local body = win.body

	local bg = makeSpriteLayer(body, "FigureCreatorBg", 2)
	bg.Size = UDim2.fromOffset(WIN_W, WIN_H)
	RealV7SpriteCache.applySprite(bg, "figure_creator", "fc_window")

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

	local nameValueLabel = ClassicTheme.createLabel(
		body,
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
	mottoInput.Parent = body

	local girlBtn = makeHitButton(body, "GirlBtn", 166, 50, 24, 30)
	local boyBtn = makeHitButton(body, "BoyBtn", 220, 50, 24, 30)
	local girlDot = makeSpriteLayer(body, "GirlRadioDot", 5)
	girlDot.Size = UDim2.fromOffset(6, 6)
	girlDot.Position = UDim2.fromOffset(175, 69)
	RealV7SpriteCache.applySprite(girlDot, "figure_creator", "fc_radio_dot")
	local boyDot = makeSpriteLayer(body, "BoyRadioDot", 5)
	boyDot.Size = UDim2.fromOffset(6, 6)
	boyDot.Position = UDim2.fromOffset(229, 69)
	RealV7SpriteCache.applySprite(boyDot, "figure_creator", "fc_radio_dot")

	local avatarLayers: { AvatarLayerWidget } = {}
	for _, part in LAYER_ORDER do
		table.insert(avatarLayers, { part = part, img = makeSpriteLayer(body, "Part_" .. part, 10) })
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
		thumb.Parent = body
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
		fillFrame.Parent = body
		colorFills[pk] = fillFrame

		stylePrev[pk] = makeHitButton(body, "StylePrev_" .. pk, STYLE_PREV_X, arrowY, ARROW_W, ARROW_H)
		styleNext[pk] = makeHitButton(body, "StyleNext_" .. pk, STYLE_NEXT_X, arrowY, ARROW_W, ARROW_H)
		colorPrev[pk] = makeHitButton(body, "ColorPrev_" .. pk, COLOR_PREV_X, arrowY, ARROW_W, ARROW_H)
		colorNext[pk] = makeHitButton(body, "ColorNext_" .. pk, COLOR_NEXT_X, arrowY, ARROW_W, ARROW_H)
	end

	local initial = FigureCodec.decode(FigureCodec.DEFAULT_FIGURE_M)
	assert(initial ~= nil, "default figure valid")
	local self: WardrobeState
	self = {
		window = win,
		_callbacks = callbacks,
		_parts = {
			hr = { setId = initial.hr.setId, colorId = initial.hr.colorId },
			hd = { setId = initial.hd.setId, colorId = initial.hd.colorId },
			ch = { setId = initial.ch.setId, colorId = initial.ch.colorId },
			lg = { setId = initial.lg.setId, colorId = initial.lg.colorId },
			sh = { setId = initial.sh.setId, colorId = initial.sh.colorId },
		},
		_gender = "M",
		_playerName = "Habbo",
		_motto = "",
		_nameValueLabel = nameValueLabel,
		_mottoInput = mottoInput,
		_boyDot = boyDot,
		_girlDot = girlDot,
		_avatarLayers = avatarLayers,
		_thumbLayers = thumbLayers,
		_colorFills = colorFills,
		_save = function() end,
	}
	self._save = function()
		callbacks.onSaveLook(encodeCurrentFigure(self), self._gender)
		local trimmedMotto = string.gsub(self._mottoInput.Text, "^%s*(.-)%s*$", "%1")
		if callbacks.onSaveMotto ~= nil and trimmedMotto ~= self._motto then
			self._motto = trimmedMotto
			callbacks.onSaveMotto(trimmedMotto)
		end
	end
	saveFn = self._save

	for _, pk in PART_KEYS do
		local function step(isColor: boolean, delta: number)
			local cat = FigureCodec.getGenderCatalog(self._gender)[pk]
			if isColor then
				self._parts[pk].colorId = stepIndex(cat.colors, self._parts[pk].colorId, delta)
			else
				self._parts[pk].setId = stepIndex(cat.sets, self._parts[pk].setId, delta)
			end
			updateView(self)
		end
		stylePrev[pk].MouseButton1Click:Connect(function()
			step(false, -1)
		end)
		styleNext[pk].MouseButton1Click:Connect(function()
			step(false, 1)
		end)
		colorPrev[pk].MouseButton1Click:Connect(function()
			step(true, -1)
		end)
		colorNext[pk].MouseButton1Click:Connect(function()
			step(true, 1)
		end)
	end

	boyBtn.MouseButton1Click:Connect(function()
		switchGender(self, "M")
	end)
	girlBtn.MouseButton1Click:Connect(function()
		switchGender(self, "F")
	end)
	closeBtn.MouseButton1Click:Connect(function()
		self._save()
		win:hide()
	end)

	updateView(self)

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
	local decoded = FigureCodec.decode(figure)
		or FigureCodec.decode(
			if gender == "F" then FigureCodec.DEFAULT_FIGURE_F else FigureCodec.DEFAULT_FIGURE_M
		)
	assert(decoded ~= nil, "default figure valid")
	self._parts.hr = { setId = decoded.hr.setId, colorId = decoded.hr.colorId }
	self._parts.hd = { setId = decoded.hd.setId, colorId = decoded.hd.colorId }
	self._parts.ch = { setId = decoded.ch.setId, colorId = decoded.ch.colorId }
	self._parts.lg = { setId = decoded.lg.setId, colorId = decoded.lg.colorId }
	self._parts.sh = { setId = decoded.sh.setId, colorId = decoded.sh.colorId }
	self._gender = gender
	if playerName ~= nil then
		self._playerName = playerName
		self._nameValueLabel.Text = playerName
	end
	if motto ~= nil then
		self._motto = motto
		self._mottoInput.Text = motto
	end
	updateView(self)
	self.window:show()
end

function WardrobeWindow.toggleWithLook(
	self: WardrobeState,
	figure: string,
	gender: "M" | "F",
	playerName: string?,
	motto: string?
)
	if self.window:isVisible() then
		self._save()
		self.window:hide()
	else
		WardrobeWindow.openWithLook(self, figure, gender, playerName, motto)
	end
end

return WardrobeWindow
