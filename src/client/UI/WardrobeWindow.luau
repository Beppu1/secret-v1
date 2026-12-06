--!strict
--[[
	WardrobeWindow.luau
	Authentic 2005 Habbo Hotel "Habbo Details" figure editor panel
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
	_activePart: PartKey,
	_previewDir: number,
	_nameValueLabel: TextLabel,
	_mottoInput: TextBox,
	_partButtons: { [PartKey]: TextButton },
	_boyRadioImg: ImageLabel,
	_girlRadioImg: ImageLabel,
	_styleLabel: TextLabel,
	_swatchContainer: Frame,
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
			-- Baked std_sd alpha is 51/255 (~20%); 0.20 ImageTransparency yields exact 16% (Human Class EX.ls pShadowSpr.blend = 16)
			layer.img.ImageTransparency = if part == "sd" then 0.20 else 0
			layer.img:SetAttribute("ZOffset", 6 + (zRank[part] or 1))
		else
			layer.img.Visible = false
		end
	end

	-- Re-apply recursive ZIndex ordering inside window when layer zRanks change across rotation dirs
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

local function rebuildSwatches(self: WardrobeState)
	for _, child in self._swatchContainer:GetChildren() do
		if child:IsA("TextButton") then
			child:Destroy()
		end
	end

	local catalog = FigureCodec.getGenderCatalog(self._gender)
	local cat = catalog[self._activePart]
	local current = self._parts[self._activePart]

	local styleIdx = 1
	for i, s in cat.sets do
		if s == current.setId then
			styleIdx = i
			break
		end
	end
	self._styleLabel.Text = string.format("%s %d/%d (#%03d)", cat.label, styleIdx, #cat.sets, current.setId)

	for pk, btn in self._partButtons do
		local active = (pk == self._activePart)
		btn.BackgroundColor3 = if active then ClassicTheme.Colors.ButtonPrimary else ClassicTheme.Colors.ButtonBg
		btn.TextColor3 = if active then ClassicTheme.Colors.TitleText else ClassicTheme.Colors.TextDark
	end

	local colsPerRow = 5
	for i, colorId in cat.colors do
		local col = (i - 1) % colsPerRow
		local row = math.floor((i - 1) / colsPerRow)
		local sw = Instance.new("TextButton")
		sw.Name = "C_" .. tostring(colorId)
		sw.Text = ""
		sw.Size = UDim2.fromOffset(32, 22)
		sw.Position = UDim2.fromOffset(8 + col * 36, 8 + row * 26)
		sw.BackgroundColor3 = rgbColor(self._activePart, colorId)
		sw.BorderSizePixel = if colorId == current.colorId then 2 else 1
		sw.BorderColor3 = if colorId == current.colorId
			then Color3.fromRGB(255, 214, 0)
			else Color3.fromRGB(0, 0, 0)
		sw:SetAttribute("ZOffset", 7)
		sw.ZIndex = self.window.root.ZIndex + 7
		sw.Parent = self._swatchContainer

		sw.MouseButton1Click:Connect(function()
			self._parts[self._activePart].colorId = colorId
			updatePreview(self)
			rebuildSwatches(self)
		end)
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
	rebuildSwatches(self)
end


local function makeArrowBtn(parent: Instance, name: string, key: string, pos: UDim2, zOff: number): TextButton
	local btn = Instance.new("TextButton")
	btn.Name = name
	btn.Text = ""
	btn.Size = UDim2.fromOffset(17, 17)
	btn.Position = pos
	btn.BackgroundTransparency = 1
	btn.BorderSizePixel = 0
	btn:SetAttribute("ZOffset", zOff)
	btn.Parent = parent

	local img = Instance.new("ImageLabel")
	img.Size = UDim2.fromOffset(17, 17)
	img.BackgroundTransparency = 1
	img:SetAttribute("ZOffset", zOff + 1)
	RealV7SpriteCache.applySprite(img, "ui_chrome", key)
	img.Parent = btn
	return btn
end

function WardrobeWindow.new(wm: WindowManager.WindowManagerInstance, callbacks: WardrobeCallbacks): WardrobeInstance
	local win = wm:createWindow("wardrobe", "Habbo Details", 362, 356, 360, 44, nil)
	local body = win.body

	-- =========================================================================
	-- PAGE 1: HABBO DETAILS (Name, Your Mission, Boy/Girl, Avatar Editor)
	-- =========================================================================
	local page1 = Instance.new("Frame")
	page1.Name = "HabboDetailsPage1"
	page1.Size = UDim2.fromScale(1, 1)
	page1.BackgroundTransparency = 1
	page1.BorderSizePixel = 0
	page1:SetAttribute("ZOffset", 3)
	page1.Parent = body

	-- Top identity strip: Habbo name + editable "Your Mission:" (verbatim 2005 external_texts)
	local idBox = ClassicTheme.createContentBox(
		page1,
		"IdentityBox",
		UDim2.new(1, 0, 0, 44),
		UDim2.fromOffset(0, 0),
		Color3.fromRGB(244, 246, 248),
		4
	)

	local nameLbl = ClassicTheme.createLabel(
		idBox,
		"NameHdr",
		"Habbo name:",
		UDim2.fromOffset(74, 16),
		UDim2.fromOffset(6, 3),
		10,
		true,
		ClassicTheme.Colors.TextDark
	)
	nameLbl:SetAttribute("ZOffset", 5)

	local nameValueLabel = ClassicTheme.createLabel(
		idBox,
		"NameVal",
		"Habbo",
		UDim2.new(1, -86, 0, 16),
		UDim2.fromOffset(80, 3),
		10,
		false,
		ClassicTheme.Colors.TextDark
	)
	nameValueLabel:SetAttribute("ZOffset", 5)

	local missionLbl = ClassicTheme.createLabel(
		idBox,
		"MissionHdr",
		"Your Mission:",
		UDim2.fromOffset(74, 18),
		UDim2.fromOffset(6, 21),
		10,
		true,
		ClassicTheme.Colors.TextDark
	)
	missionLbl:SetAttribute("ZOffset", 5)

	local mottoInput = Instance.new("TextBox")
	mottoInput.Name = "MissionInput"
	mottoInput.Size = UDim2.new(1, -88, 0, 18)
	mottoInput.Position = UDim2.fromOffset(80, 21)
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

	-- Left preview pedestal (recessed blue-grey card + real `info_plate` + 13-layer avatar!)
	local editorY = 50
	local previewBox = ClassicTheme.createContentBox(
		page1,
		"PreviewBox",
		UDim2.fromOffset(118, 220),
		UDim2.fromOffset(0, editorY),
		Color3.fromRGB(218, 232, 240),
		4
	)

	local plateImg = Instance.new("ImageLabel")
	plateImg.Name = "InfoPlate"
	plateImg.Size = UDim2.fromOffset(94, 50)
	plateImg.Position = UDim2.fromOffset(12, 104)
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

	local rotLeft = makeArrowBtn(previewBox, "RotL", "char_btn_left", UDim2.fromOffset(22, 162), 20)
	local rotLbl = ClassicTheme.createLabel(
		previewBox,
		"RotLbl",
		"Turn",
		UDim2.fromOffset(40, 17),
		UDim2.fromOffset(39, 162),
		9,
		true,
		ClassicTheme.Colors.TextDark,
		Enum.TextXAlignment.Center
	)
	rotLbl:SetAttribute("ZOffset", 20)
	local rotRight = makeArrowBtn(previewBox, "RotR", "char_btn_right", UDim2.fromOffset(79, 162), 20)

	local function makeRadio(name: string, label: string, x: number): (TextButton, ImageLabel)
		local btn = Instance.new("TextButton")
		btn.Name = name
		btn.Text = ""
		btn.Size = UDim2.fromOffset(52, 20)
		btn.Position = UDim2.fromOffset(x, 190)
		btn.BackgroundTransparency = 1
		btn.BorderSizePixel = 0
		btn:SetAttribute("ZOffset", 20)
		btn.Parent = previewBox

		local rImg = Instance.new("ImageLabel")
		rImg.Size = UDim2.fromOffset(16, 16)
		rImg.Position = UDim2.fromOffset(2, 2)
		rImg.BackgroundTransparency = 1
		rImg:SetAttribute("ZOffset", 21)
		RealV7SpriteCache.applySprite(rImg, "ui_chrome", "radio_off")
		rImg.Parent = btn

		local lbl = ClassicTheme.createLabel(
			btn,
			"Lbl",
			label,
			UDim2.fromOffset(32, 16),
			UDim2.fromOffset(20, 2),
			10,
			true,
			Color3.fromRGB(0, 0, 0)
		)
		lbl:SetAttribute("ZOffset", 21)
		return btn, rImg
	end

	local boyBtn, boyRadioImg = makeRadio("BoyBtn", "Boy", 6)
	local girlBtn, girlRadioImg = makeRadio("GirlBtn", "Girl", 60)

	-- Right editor tabs & swatches
	local rightX = 124
	local partButtons: { [PartKey]: TextButton } = {}
	local defaultCat = FigureCodec.PART_CATALOG_M
	for i, pk in PART_KEYS do
		local tb = ClassicTheme.createButton(
			page1,
			"Part_" .. pk,
			defaultCat[pk].label,
			UDim2.fromOffset(42, 22),
			UDim2.fromOffset(rightX + (i - 1) * 44, editorY)
		)
		tb.TextSize = 9
		tb:SetAttribute("ZOffset", 5)
		partButtons[pk] = tb
	end

	local prevStyle = makeArrowBtn(page1, "PrevStyle", "char_btn_left", UDim2.fromOffset(rightX + 2, editorY + 28), 6)
	local styleLabel = ClassicTheme.createLabel(
		page1,
		"StyleLbl",
		"Hair 1/4 (#100)",
		UDim2.fromOffset(176, 18),
		UDim2.fromOffset(rightX + 22, editorY + 28),
		10,
		true,
		ClassicTheme.Colors.TextDark,
		Enum.TextXAlignment.Center
	)
	styleLabel:SetAttribute("ZOffset", 6)
	local nextStyle = makeArrowBtn(page1, "NextStyle", "char_btn_right", UDim2.fromOffset(rightX + 201, editorY + 28), 6)

	local swatchContainer = ClassicTheme.createContentBox(
		page1,
		"Swatches",
		UDim2.fromOffset(220, 168),
		UDim2.fromOffset(rightX, editorY + 52),
		Color3.fromRGB(255, 255, 255),
		5
	)

	-- Bottom Page 1 bar: [Randomize] [Cancel] [Next >>] [Save]
	local bottomY = 278
	local randomBtn = ClassicTheme.createRealButton(page1, "RandomBtn", "Randomize", 84, UDim2.fromOffset(0, bottomY), 6)
	local cancelBtn = ClassicTheme.createRealButton(page1, "CancelBtn", "Cancel", 68, UDim2.fromOffset(90, bottomY), 6)
	local saveBtn = ClassicTheme.createRealButton(page1, "SaveBtn", "Save Changes", 96, UDim2.fromOffset(248, bottomY), 6)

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
		_activePart = "hr",
		_previewDir = 2,
		_nameValueLabel = nameValueLabel,
		_mottoInput = mottoInput,
		_partButtons = partButtons,
		_boyRadioImg = boyRadioImg,
		_girlRadioImg = girlRadioImg,
		_styleLabel = styleLabel,
		_swatchContainer = swatchContainer,
		_avatarLayers = avatarLayers,
	}

	for pk, btn in partButtons do
		btn.MouseButton1Click:Connect(function()
			self._activePart = pk
			rebuildSwatches(self)
		end)
	end

	local function stepStyle(delta: number)
		local catalog = FigureCodec.getGenderCatalog(self._gender)
		local sets = catalog[self._activePart].sets
		local currentSet = self._parts[self._activePart].setId
		local found = 1
		for i, s in sets do
			if s == currentSet then
				found = i
				break
			end
		end
		local nextIdx = ((found - 1 + delta) % #sets) + 1
		self._parts[self._activePart].setId = sets[nextIdx]
		updatePreview(self)
		rebuildSwatches(self)
	end

	prevStyle.MouseButton1Click:Connect(function()
		stepStyle(-1)
	end)
	nextStyle.MouseButton1Click:Connect(function()
		stepStyle(1)
	end)

	rotLeft.MouseButton1Click:Connect(function()
		self._previewDir = (self._previewDir + 7) % 8
		updatePreview(self)
	end)
	rotRight.MouseButton1Click:Connect(function()
		self._previewDir = (self._previewDir + 1) % 8
		updatePreview(self)
	end)

	boyBtn.MouseButton1Click:Connect(function()
		switchGender(self, "M")
	end)
	girlBtn.MouseButton1Click:Connect(function()
		switchGender(self, "F")
	end)

	randomBtn.MouseButton1Click:Connect(function()
		local catalog = FigureCodec.getGenderCatalog(self._gender)
		for _, pk in PART_KEYS do
			local cat = catalog[pk]
			self._parts[pk].setId = cat.sets[math.random(1, #cat.sets)]
			self._parts[pk].colorId = cat.colors[math.random(1, #cat.colors)]
		end
		updatePreview(self)
		rebuildSwatches(self)
	end)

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
	rebuildSwatches(self)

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
	rebuildSwatches(self)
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
