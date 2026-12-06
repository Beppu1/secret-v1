--!strict
--[[
	WardrobeWindow.luau
	Authentic 2005 Habbo Hotel "Habbo Details" figure editor panel.
	Layout matches the v7 client: green header, top identity bar with
	name/gender/motto, centre avatar preview, left column of 5 style
	selectors with arrow buttons, right column of 5 colour selectors
	with arrow buttons, and bottom action bar.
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

type SelectorRow = {
	leftBtn: TextButton,
	rightBtn: TextButton,
	previewImg: ImageLabel,
}

type WardrobeState = {
	window: WindowManager.WindowHandle,
	_callbacks: WardrobeCallbacks,
	_parts: { [PartKey]: { setId: number, colorId: number } },
	_gender: "M" | "F",
	_playerName: string,
	_motto: string,
	_previewDir: number,
	_nameValueLabel: TextLabel,
	_mottoInput: TextBox,
	_boyRadioImg: ImageLabel,
	_girlRadioImg: ImageLabel,
	_styleRows: { [PartKey]: SelectorRow },
	_colorRows: { [PartKey]: SelectorRow },
	_avatarLayers: { AvatarLayerWidget },
}

local WardrobeWindow = {}
WardrobeWindow.__index = WardrobeWindow

local PART_KEYS: { PartKey } = { "hr", "hd", "ch", "lg", "sh" }
local LAYER_ORDER = { "sd", "lh", "ls", "bd", "sh", "lg", "ch", "hd", "fc", "ey", "hr", "rh", "rs" }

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

local function updatePreview(self: WardrobeState)
	local skin = rgbColor("hd", self._parts.hd.colorId)
	local hair = rgbColor("hr", self._parts.hr.colorId)
	local shirt = rgbColor("ch", self._parts.ch.colorId)
	local pants = rgbColor("lg", self._parts.lg.colorId)
	local shoes = rgbColor("sh", self._parts.sh.colorId)

	local dir = self._previewDir % 8
	local figureStr = encodeCurrentFigure(self)
	local models = FigureCodec.resolvePartModels(figureStr, self._gender)
	local drawOrder = AvatarAnimator.getV7LayerOrder(dir, "std", "none")
	local zRank: { [string]: number } = { sd = 0 }
	for idx, key in drawOrder do
		zRank[key] = idx
	end

	local footX = 59
	local footY = 126

	for _, layer in self._avatarLayers do
		local part = layer.part
		local key: string
		if part == "sd" then
			key = "std_sd_001_0_0"
		else
			local model = resolveLayerModel(models, part)
			local exact = string.format("std_%s_%s_%d_0", part, model, dir)
			if RealV7SpriteCache.getRect("avatars", exact) ~= nil then
				key = exact
			else
				key = string.format("std_%s_001_%d_0", part, dir)
			end
		end

		local tint: Color3? = nil
		if part == "hr" then
			tint = hair
		elseif part == "ch" or part == "ls" or part == "rs" then
			tint = shirt
		elseif part == "lg" then
			tint = pants
		elseif part == "sh" then
			tint = shoes
		elseif part == "hd" or part == "bd" or part == "fc" or part == "lh" or part == "rh" then
			tint = skin
		end

		local rect = RealV7SpriteCache.applySprite(layer.img, "avatars", key, tint)
		if rect ~= nil then
			layer.img.Visible = true
			layer.img.Size = UDim2.fromOffset(rect.w, rect.h)
			layer.img.Position = UDim2.fromOffset(footX - rect.ax, footY - rect.ay)
			layer.img.ImageTransparency = if part == "sd" then 0.20 else 0
			layer.img:SetAttribute("ZOffset", 6 + (zRank[part] or 1))
		else
			layer.img.Visible = false
		end
	end

	local baseZ = self.window.root.ZIndex
	for _, layer in self._avatarLayers do
		local zOff = layer.img:GetAttribute("ZOffset")
		if type(zOff) == "number" then
			layer.img.ZIndex = baseZ + zOff
		end
	end

	RealV7SpriteCache.applySprite(
		self._boyRadioImg,
		"ui_chrome",
		if self._gender == "M" then "radio_on" else "radio_off"
	)
	RealV7SpriteCache.applySprite(
		self._girlRadioImg,
		"ui_chrome",
		if self._gender == "F" then "radio_on" else "radio_off"
	)
end

local function updateSelectorPreviews(self: WardrobeState)
	local catalog = FigureCodec.getGenderCatalog(self._gender)
	for _, pk in PART_KEYS do
		local styleRow = self._styleRows[pk]
		RealV7SpriteCache.applySprite(styleRow.previewImg, "ui_chrome", "char_part_viewer")

		local colorRow = self._colorRows[pk]
		local c = rgbColor(pk, self._parts[pk].colorId)
		colorRow.previewImg.Image = ""
		colorRow.previewImg.ImageContent = Content.none
		colorRow.previewImg.BackgroundTransparency = 0
		colorRow.previewImg.BackgroundColor3 = c
		colorRow.previewImg.BorderSizePixel = 1
		colorRow.previewImg.BorderColor3 = Color3.fromRGB(100, 100, 100)
	end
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
		local mappedIdx = ((idx - 1) % #newSets) + 1
		self._parts[pk].setId = newSets[mappedIdx]
	end
	self._gender = nextGender
	updatePreview(self)
	updateSelectorPreviews(self)
end

local function makeArrowBtn(parent: Instance, name: string, key: string, pos: UDim2, zOff: number): TextButton
	local btn = Instance.new("TextButton")
	btn.Name = name
	btn.Text = ""
	btn.Size = UDim2.fromOffset(25, 29)
	btn.Position = pos
	btn.BackgroundTransparency = 1
	btn.BorderSizePixel = 0
	btn:SetAttribute("ZOffset", zOff)
	btn.Parent = parent

	local img = Instance.new("ImageLabel")
	img.Size = UDim2.fromOffset(25, 29)
	img.BackgroundTransparency = 1
	img:SetAttribute("ZOffset", zOff + 1)
	RealV7SpriteCache.applySprite(img, "ui_chrome", key)
	img.Parent = btn
	return btn
end

local function makeSelectorRow(parent: Instance, name: string, y: number, zOff: number, isColor: boolean): SelectorRow
	local leftBtn = makeArrowBtn(parent, name .. "_L", "char_btn_left", UDim2.fromOffset(0, y), zOff)
	local rightBtn = makeArrowBtn(parent, name .. "_R", "char_btn_right", UDim2.fromOffset(68, y), zOff)

	local preview = Instance.new("ImageLabel")
	preview.Name = name .. "_Preview"
	preview.Size = UDim2.fromOffset(43, 29)
	preview.Position = UDim2.fromOffset(25, y)
	preview.BackgroundTransparency = if isColor then 0 else 1
	preview.BorderSizePixel = if isColor then 1 else 0
	preview.BorderColor3 = Color3.fromRGB(100, 100, 100)
	preview.ResampleMode = Enum.ResamplerMode.Pixelated
	preview:SetAttribute("ZOffset", zOff + 1)
	preview.Parent = parent

	return {
		leftBtn = leftBtn,
		rightBtn = rightBtn,
		previewImg = preview,
	}
end

function WardrobeWindow.new(wm: WindowManager.WindowManagerInstance, callbacks: WardrobeCallbacks): WardrobeInstance
	local win = wm:createWindow("wardrobe", "Habbo Details", 362, 356, 360, 44, nil)
	local body = win.body

	local page = Instance.new("Frame")
	page.Name = "HabboDetailsPage"
	page.Size = UDim2.fromScale(1, 1)
	page.BackgroundTransparency = 1
	page.BorderSizePixel = 0
	page:SetAttribute("ZOffset", 3)
	page.Parent = body

	-- ── Top identity bar ───────────────────────────────────────────────
	local idBox = ClassicTheme.createContentBox(
		page,
		"IdentityBox",
		UDim2.new(1, 0, 0, 72),
		UDim2.fromOffset(0, 0),
		Color3.fromRGB(244, 246, 248),
		4
	)

	local nameLbl = ClassicTheme.createLabel(
		idBox,
		"NameHdr",
		"Habbo name:",
		UDim2.fromOffset(74, 16),
		UDim2.fromOffset(8, 8),
		10,
		true,
		ClassicTheme.Colors.TextDark
	)
	nameLbl:SetAttribute("ZOffset", 5)

	local nameValueLabel = ClassicTheme.createLabel(
		idBox,
		"NameVal",
		"Habbo",
		UDim2.fromOffset(100, 16),
		UDim2.fromOffset(84, 8),
		10,
		false,
		ClassicTheme.Colors.TextDark
	)
	nameValueLabel:SetAttribute("ZOffset", 5)

	-- Girl / Boy radio buttons on same row as name
	local function makeRadio(name: string, label: string, x: number, y: number): (TextButton, ImageLabel)
		local btn = Instance.new("TextButton")
		btn.Name = name
		btn.Text = ""
		btn.Size = UDim2.fromOffset(52, 18)
		btn.Position = UDim2.fromOffset(x, y)
		btn.BackgroundTransparency = 1
		btn.BorderSizePixel = 0
		btn:SetAttribute("ZOffset", 5)
		btn.Parent = idBox

		local rImg = Instance.new("ImageLabel")
		rImg.Size = UDim2.fromOffset(14, 14)
		rImg.Position = UDim2.fromOffset(0, 2)
		rImg.BackgroundTransparency = 1
		rImg:SetAttribute("ZOffset", 6)
		RealV7SpriteCache.applySprite(rImg, "ui_chrome", "radio_off")
		rImg.Parent = btn

		local lbl = ClassicTheme.createLabel(
			btn,
			"Lbl",
			label,
			UDim2.fromOffset(32, 14),
			UDim2.fromOffset(16, 2),
			10,
			true,
			Color3.fromRGB(0, 0, 0)
		)
		lbl:SetAttribute("ZOffset", 6)
		return btn, rImg
	end

	local girlBtn, girlRadioImg = makeRadio("GirlBtn", "Girl", 230, 8)
	local boyBtn, boyRadioImg = makeRadio("BoyBtn", "Boy", 290, 8)

	-- Your mission row
	local missionLbl = ClassicTheme.createLabel(
		idBox,
		"MissionHdr",
		"Your mission:",
		UDim2.fromOffset(78, 18),
		UDim2.fromOffset(8, 32),
		10,
		true,
		ClassicTheme.Colors.TextDark
	)
	missionLbl:SetAttribute("ZOffset", 5)

	local mottoInput = Instance.new("TextBox")
	mottoInput.Name = "MissionInput"
	mottoInput.Size = UDim2.new(1, -100, 0, 18)
	mottoInput.Position = UDim2.fromOffset(88, 32)
	mottoInput.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	mottoInput.BorderColor3 = Color3.fromRGB(92, 92, 92)
	mottoInput.BorderSizePixel = 1
	mottoInput.Font = ClassicTheme.FontMain
	mottoInput.TextSize = 10
	mottoInput.TextColor3 = Color3.fromRGB(0, 0, 0)
	mottoInput.TextXAlignment = Enum.TextXAlignment.Left
	mottoInput.ClearTextOnFocus = false
	mottoInput.PlaceholderText = "Enter your mission..."
	mottoInput.Text = ""
	mottoInput:SetAttribute("ZOffset", 6)
	mottoInput.Parent = idBox

	-- ── Centre avatar preview ──────────────────────────────────────────
	local editorY = 78
	local selectorW = 93
	local previewW = 362 - selectorW * 2
	local previewBox = ClassicTheme.createContentBox(
		page,
		"PreviewBox",
		UDim2.fromOffset(previewW, 220),
		UDim2.fromOffset(selectorW, editorY),
		Color3.fromRGB(218, 232, 240),
		4
	)

	local plateImg = Instance.new("ImageLabel")
	plateImg.Name = "InfoPlate"
	plateImg.Size = UDim2.fromOffset(94, 50)
	plateImg.Position = UDim2.fromOffset((previewW - 94) / 2, 104)
	plateImg.BackgroundTransparency = 1
	plateImg:SetAttribute("ZOffset", 5)
	RealV7SpriteCache.applySprite(plateImg, "ui_chrome", "info_plate")
	plateImg.Parent = previewBox

	local avatarLayers: { AvatarLayerWidget } = {}
	for idx, part in LAYER_ORDER do
		local img = Instance.new("ImageLabel")
		img.Name = "Part_" .. part
		img.BackgroundTransparency = 1
		img.ResampleMode = Enum.ResamplerMode.Pixelated
		img:SetAttribute("ZOffset", 6 + idx)
		img.Parent = previewBox
		table.insert(avatarLayers, { part = part, img = img })
	end

	-- Turn arrows under the avatar preview
	local turnY = 170
	local rotLeft = makeArrowBtn(previewBox, "RotL", "char_btn_left", UDim2.fromOffset(16, turnY), 20)
	local rotLbl = ClassicTheme.createLabel(
		previewBox,
		"RotLbl",
		"Turn",
		UDim2.fromOffset(40, 17),
		UDim2.fromOffset((previewW - 40) / 2, turnY + 6),
		9,
		true,
		ClassicTheme.Colors.TextDark,
		Enum.TextXAlignment.Center
	)
	rotLbl:SetAttribute("ZOffset", 20)
	local rotRight = makeArrowBtn(previewBox, "RotR", "char_btn_right", UDim2.fromOffset(previewW - 41, turnY), 20)

	-- ── Left column: style selectors ───────────────────────────────────
	local leftCol = Instance.new("Frame")
	leftCol.Name = "StyleSelectors"
	leftCol.Size = UDim2.fromOffset(selectorW, 220)
	leftCol.Position = UDim2.fromOffset(0, editorY)
	leftCol.BackgroundTransparency = 1
	leftCol.BorderSizePixel = 0
	leftCol:SetAttribute("ZOffset", 4)
	leftCol.Parent = page

	-- ── Right column: colour selectors ─────────────────────────────────
	local rightCol = Instance.new("Frame")
	rightCol.Name = "ColorSelectors"
	rightCol.Size = UDim2.fromOffset(selectorW, 220)
	rightCol.Position = UDim2.fromOffset(selectorW + previewW, editorY)
	rightCol.BackgroundTransparency = 1
	rightCol.BorderSizePixel = 0
	rightCol:SetAttribute("ZOffset", 4)
	rightCol.Parent = page

	local styleRows: { [PartKey]: SelectorRow } = {}
	local colorRows: { [PartKey]: SelectorRow } = {}
	local rowSpacing = 40
	local rowStart = 10
	for i, pk in PART_KEYS do
		local y = rowStart + (i - 1) * rowSpacing
		styleRows[pk] = makeSelectorRow(leftCol, "Style_" .. pk, y, 5, false)
		colorRows[pk] = makeSelectorRow(rightCol, "Color_" .. pk, y, 5, true)
	end

	-- ── Bottom action bar ──────────────────────────────────────────────
	local bottomY = 304
	local saveBtn = ClassicTheme.createRealButton(page, "SaveBtn", "Save", 100, UDim2.fromOffset(8, bottomY), 6)
	local cancelBtn = ClassicTheme.createRealButton(page, "CancelBtn", "Cancel", 100, UDim2.fromOffset(254, bottomY), 6)

	-- ── State ──────────────────────────────────────────────────────────
	local initial = FigureCodec.decode(FigureCodec.DEFAULT_FIGURE_M)
	assert(initial ~= nil, "default figure valid")
	local self: WardrobeState = {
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
		_previewDir = 2,
		_nameValueLabel = nameValueLabel,
		_mottoInput = mottoInput,
		_boyRadioImg = boyRadioImg,
		_girlRadioImg = girlRadioImg,
		_styleRows = styleRows,
		_colorRows = colorRows,
		_avatarLayers = avatarLayers,
	}

	-- ── Wire up style arrows: cycle through set IDs ────────────────────
	for _, pk in PART_KEYS do
		local row = styleRows[pk]
		local partKey = pk
		row.leftBtn.MouseButton1Click:Connect(function()
			local catalog = FigureCodec.getGenderCatalog(self._gender)
			local sets = catalog[partKey].sets
			local cur = self._parts[partKey].setId
			local found = 1
			for i, s in sets do
				if s == cur then found = i; break end
			end
			self._parts[partKey].setId = sets[((found - 2) % #sets) + 1]
			updatePreview(self)
			updateSelectorPreviews(self)
		end)
		row.rightBtn.MouseButton1Click:Connect(function()
			local catalog = FigureCodec.getGenderCatalog(self._gender)
			local sets = catalog[partKey].sets
			local cur = self._parts[partKey].setId
			local found = 1
			for i, s in sets do
				if s == cur then found = i; break end
			end
			self._parts[partKey].setId = sets[(found % #sets) + 1]
			updatePreview(self)
			updateSelectorPreviews(self)
		end)
	end

	-- ── Wire up colour arrows: cycle through colour IDs ────────────────
	for _, pk in PART_KEYS do
		local row = colorRows[pk]
		local partKey = pk
		row.leftBtn.MouseButton1Click:Connect(function()
			local catalog = FigureCodec.getGenderCatalog(self._gender)
			local colors = catalog[partKey].colors
			local cur = self._parts[partKey].colorId
			local found = 1
			for i, c in colors do
				if c == cur then found = i; break end
			end
			self._parts[partKey].colorId = colors[((found - 2) % #colors) + 1]
			updatePreview(self)
			updateSelectorPreviews(self)
		end)
		row.rightBtn.MouseButton1Click:Connect(function()
			local catalog = FigureCodec.getGenderCatalog(self._gender)
			local colors = catalog[partKey].colors
			local cur = self._parts[partKey].colorId
			local found = 1
			for i, c in colors do
				if c == cur then found = i; break end
			end
			self._parts[partKey].colorId = colors[(found % #colors) + 1]
			updatePreview(self)
			updateSelectorPreviews(self)
		end)
	end

	-- ── Turn avatar ────────────────────────────────────────────────────
	rotLeft.MouseButton1Click:Connect(function()
		self._previewDir = (self._previewDir + 7) % 8
		updatePreview(self)
	end)
	rotRight.MouseButton1Click:Connect(function()
		self._previewDir = (self._previewDir + 1) % 8
		updatePreview(self)
	end)

	-- ── Gender radios ──────────────────────────────────────────────────
	boyBtn.MouseButton1Click:Connect(function()
		switchGender(self, "M")
	end)
	girlBtn.MouseButton1Click:Connect(function()
		switchGender(self, "F")
	end)

	-- ── Save / Cancel ──────────────────────────────────────────────────
	local function commitAll()
		callbacks.onSaveLook(encodeCurrentFigure(self), self._gender)
		local trimmedMotto = string.gsub(self._mottoInput.Text, "^%s*(.-)%s*$", "%1")
		if callbacks.onSaveMotto ~= nil and trimmedMotto ~= self._motto then
			self._motto = trimmedMotto
			callbacks.onSaveMotto(trimmedMotto)
		end
		win:hide()
	end

	saveBtn.MouseButton1Click:Connect(commitAll)
	cancelBtn.MouseButton1Click:Connect(function()
		win:hide()
	end)

	updatePreview(self)
	updateSelectorPreviews(self)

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
		or FigureCodec.decode(if gender == "F" then FigureCodec.DEFAULT_FIGURE_F else FigureCodec.DEFAULT_FIGURE_M)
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
	updatePreview(self)
	updateSelectorPreviews(self)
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
		self.window:hide()
	else
		WardrobeWindow.openWithLook(self, figure, gender, playerName, motto)
	end
end

return WardrobeWindow
