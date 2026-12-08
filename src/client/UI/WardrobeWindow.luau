--!strict
--[[
	WardrobeWindow.luau
	Authentic 2005 Habbo Hotel v7 "Habbo details" avatar editor — pixel-accurate figurecreator layout.
	(Sources: Quackster/Kepler UPDATE.java + UPDATE_ACCOUNT.java, external_texts.txt `win_figurecreator`,
	`reg_mission`, `reg_boy`, `reg_girl`, `reg_update_text`, `reg_spam`, habborator.org/history/sub/clothes.html):
	- Page 1 ("Habbo details"):
	    * Row 1: "Habbo name:" input + "Girl / Boy" radios on same line
	    * Row 2: "Your mission:" motto input
	    * 3-column editor: left style thumbnails + center avatar on stripes + right color swatches
	    * 4 visible part rows: Hair, Head/Skin, Shirt, Pants (shoes preserved in state)
	    * Cancel, Save, Next >>
	- Page 2 ("Habbo details - Account"):
	    * Verbatim 2005 Hotel security warning (`reg_update_text` + `reg_update_text2`)
	    * Hotel news email preference checkbox (`reg_spam`)
	    * Roblox Account notice
	    * << Back, Cancel, Save Changes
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
	_directMail: boolean,
	_previewDir: number,
	_page: number,
	_page1: Frame,
	_page2: Frame,
	_nameValueLabel: TextLabel,
	_mottoInput: TextBox,
	_boyRadioImg: ImageLabel,
	_girlRadioImg: ImageLabel,
	_mailCheckImg: ImageLabel,
	_avatarLayers: { AvatarLayerWidget },
	_thumbImgs: { [PartKey]: ImageLabel },
	_colorSw1: { [PartKey]: TextButton },
	_colorSw2: { [PartKey]: TextButton },
}

local WardrobeWindow = {}
WardrobeWindow.__index = WardrobeWindow

local PART_KEYS: { PartKey } = { "hr", "hd", "ch", "lg", "sh" }
local VISIBLE_PARTS: { PartKey } = { "hr", "hd", "ch", "lg" }
local LAYER_ORDER = { "sd", "lh", "ls", "bd", "sh", "lg", "ch", "hd", "fc", "ey", "hr", "rh", "rs" }

local THUMB_FOOT: { [string]: { x: number, y: number } } = {
	hr = { x = 18, y = 78 },
	hd = { x = 18, y = 66 },
	ch = { x = 18, y = 48 },
	lg = { x = 18, y = 30 },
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

	local footX = 70
	local footY = 148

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
			-- Baked std_sd alpha is 51/255 (~20%); 0.20 ImageTransparency yields exact 16%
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

	for _, pk in VISIBLE_PARTS do
		local thumbImg = self._thumbImgs[pk]
		local model = resolveLayerModel(models, pk)
		local thumbKey = string.format("std_%s_%s_2_0", pk, model)
		if RealV7SpriteCache.getRect("avatars", thumbKey) == nil then
			thumbKey = string.format("std_%s_001_2_0", pk)
		end

		local tColor: Color3? = nil
		if pk == "hr" then
			tColor = hair
		elseif pk == "ch" then
			tColor = shirt
		elseif pk == "lg" then
			tColor = pants
		elseif pk == "hd" then
			tColor = skin
		end

		local foot = THUMB_FOOT[pk]
		local thumbRect = RealV7SpriteCache.applySprite(thumbImg, "avatars", thumbKey, tColor)
		if thumbRect ~= nil then
			thumbImg.Visible = true
			thumbImg.Size = UDim2.fromOffset(thumbRect.w, thumbRect.h)
			thumbImg.Position = UDim2.fromOffset(foot.x - thumbRect.ax, foot.y - thumbRect.ay)
		else
			thumbImg.Visible = false
		end
	end
end

local function updateColors(self: WardrobeState)
	local catalog = FigureCodec.getGenderCatalog(self._gender)
	for _, pk in VISIBLE_PARTS do
		local cat = catalog[pk]
		local currentColorId = self._parts[pk].colorId
		local colorIdx = 1
		for i, cid in cat.colors do
			if cid == currentColorId then
				colorIdx = i
				break
			end
		end

		self._colorSw1[pk].BackgroundColor3 = rgbColor(pk, currentColorId)
		self._colorSw1[pk].BorderColor3 = Color3.fromRGB(255, 214, 0)
		self._colorSw1[pk].BorderSizePixel = 2

		local nextIdx = (colorIdx % #cat.colors) + 1
		self._colorSw2[pk].BackgroundColor3 = rgbColor(pk, cat.colors[nextIdx])
		self._colorSw2[pk].BorderColor3 = Color3.fromRGB(0, 0, 0)
		self._colorSw2[pk].BorderSizePixel = 1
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
	updateColors(self)
end

local function setActivePage(self: WardrobeState, pageNum: number)
	self._page = if pageNum == 2 then 2 else 1
	self._page1.Visible = (self._page == 1)
	self._page2.Visible = (self._page == 2)
	self.window:setTitle(if self._page == 1 then "Habbo details" else "Habbo details - Account")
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
	local win = wm:createWindow("wardrobe", "Habbo details", 362, 356, 360, 44, nil)
	local body = win.body

	-- =========================================================================
	-- PAGE 1: HABBO DETAILS — Authentic v7 figurecreator 3-column layout
	-- =========================================================================
	local page1 = Instance.new("Frame")
	page1.Name = "HabboDetailsPage1"
	page1.Size = UDim2.fromScale(1, 1)
	page1.BackgroundTransparency = 1
	page1.BorderSizePixel = 0
	page1:SetAttribute("ZOffset", 3)
	page1.Parent = body

	-- Top identity strip: name + Girl/Boy + mission (verbatim 2005 external_texts layout)
	local idBox = ClassicTheme.createContentBox(
		page1,
		"IdentityBox",
		UDim2.new(1, 0, 0, 52),
		UDim2.fromOffset(0, 0),
		Color3.fromRGB(244, 246, 248),
		4
	)

	-- Row 1: "Habbo name:" + name value + Girl/Boy radios on same line
	local nameLbl = ClassicTheme.createLabel(
		idBox,
		"NameHdr",
		"Habbo name:",
		UDim2.fromOffset(70, 16),
		UDim2.fromOffset(8, 6),
		10,
		true,
		ClassicTheme.Colors.TextDark
	)
	nameLbl:SetAttribute("ZOffset", 5)

	local nameValueLabel = ClassicTheme.createLabel(
		idBox,
		"NameVal",
		"Habbo",
		UDim2.fromOffset(126, 14),
		UDim2.fromOffset(80, 7),
		10,
		false,
		ClassicTheme.Colors.TextDark
	)
	nameValueLabel.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	nameValueLabel.BackgroundTransparency = 0
	nameValueLabel.BorderSizePixel = 1
	nameValueLabel.BorderColor3 = Color3.fromRGB(92, 92, 92)
	nameValueLabel.TextXAlignment = Enum.TextXAlignment.Left
	nameValueLabel:SetAttribute("ZOffset", 5)

	-- Girl / Boy radios on same line as name (authentic v7 positioning)
	local function makeGenderRadio(name: string, label: string, x: number): (TextButton, ImageLabel)
		local btn = Instance.new("TextButton")
		btn.Name = name
		btn.Text = ""
		btn.Size = UDim2.fromOffset(44, 16)
		btn.Position = UDim2.fromOffset(x, 6)
		btn.BackgroundTransparency = 1
		btn.BorderSizePixel = 0
		btn:SetAttribute("ZOffset", 5)
		btn.Parent = idBox

		local lbl = ClassicTheme.createLabel(
			btn,
			"Lbl",
			label,
			UDim2.fromOffset(24, 14),
			UDim2.fromOffset(0, 1),
			10,
			true,
			Color3.fromRGB(0, 0, 0)
		)
		lbl:SetAttribute("ZOffset", 6)

		local rImg = Instance.new("ImageLabel")
		rImg.Size = UDim2.fromOffset(12, 12)
		rImg.Position = UDim2.fromOffset(26, 2)
		rImg.BackgroundTransparency = 1
		rImg:SetAttribute("ZOffset", 6)
		RealV7SpriteCache.applySprite(rImg, "ui_chrome", "radio_off")
		rImg.Parent = btn
		return btn, rImg
	end

	local girlBtn, girlRadioImg = makeGenderRadio("GirlBtn", "Girl", 220)
	local boyBtn, boyRadioImg = makeGenderRadio("BoyBtn", "Boy", 272)

	-- Row 2: "Your mission:" + motto input
	local missionLbl = ClassicTheme.createLabel(
		idBox,
		"MissionHdr",
		"Your mission:",
		UDim2.fromOffset(78, 16),
		UDim2.fromOffset(8, 28),
		10,
		true,
		ClassicTheme.Colors.TextDark
	)
	missionLbl:SetAttribute("ZOffset", 5)

	local mottoInput = Instance.new("TextBox")
	mottoInput.Name = "MissionInput"
	mottoInput.Size = UDim2.new(1, -96, 0, 14)
	mottoInput.Position = UDim2.fromOffset(88, 29)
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

	-- =========================================================================
	-- EDITOR AREA: Left style thumbnails | Center avatar | Right color swatches
	-- Authentic v7 figurecreator 3-column layout
	-- =========================================================================
	local editorY = 58
	local editorH = 210
	local ROW_H = 48
	local THUMB_SIZE = 36
	local SWATCH_SIZE = 30
	local RIGHT_X = 229

	local editorFrame = Instance.new("Frame")
	editorFrame.Name = "EditorArea"
	editorFrame.Size = UDim2.new(1, 0, 0, editorH)
	editorFrame.Position = UDim2.fromOffset(0, editorY)
	editorFrame.BackgroundTransparency = 1
	editorFrame.BorderSizePixel = 0
	editorFrame:SetAttribute("ZOffset", 3)
	editorFrame.Parent = page1

	-- Center column: striped background + avatar preview
	local centerFrame = Instance.new("Frame")
	centerFrame.Name = "CenterPreview"
	centerFrame.Size = UDim2.fromOffset(139, editorH - 10)
	centerFrame.Position = UDim2.fromOffset(83, 0)
	centerFrame.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	centerFrame.BorderSizePixel = 1
	centerFrame.BorderColor3 = Color3.fromRGB(180, 190, 198)
	centerFrame.ClipsDescendants = true
	centerFrame:SetAttribute("ZOffset", 4)
	centerFrame.Parent = editorFrame

	-- Horizontal stripes (authentic v7 figurecreator striped background)
	local stripeH = 7
	local numStripes = math.ceil((editorH - 10) / stripeH)
	for i = 0, numStripes - 1 do
		local stripe = Instance.new("Frame")
		stripe.Name = "Stripe" .. tostring(i)
		stripe.Size = UDim2.new(1, 0, 0, stripeH)
		stripe.Position = UDim2.fromOffset(0, i * stripeH)
		stripe.BackgroundColor3 = if i % 2 == 0
			then Color3.fromRGB(255, 255, 255)
			else Color3.fromRGB(230, 234, 238)
		stripe.BorderSizePixel = 0
		stripe:SetAttribute("ZOffset", 4)
		stripe.Parent = centerFrame
	end

	-- Avatar layers in center preview
	local avatarLayers: { AvatarLayerWidget } = {}
	for idx, part in LAYER_ORDER do
		local img = Instance.new("ImageLabel")
		img.Name = "Part_" .. part
		img.BackgroundTransparency = 1
		img.ResampleMode = Enum.ResamplerMode.Pixelated
		img:SetAttribute("ZOffset", 6 + idx)
		img.Parent = centerFrame
		table.insert(avatarLayers, { part = part, img = img })
	end

	-- Rotation controls below avatar
	local rotLeft = makeArrowBtn(centerFrame, "RotL", "char_btn_left", UDim2.fromOffset(26, editorH - 32), 20)
	local rotLbl = ClassicTheme.createLabel(
		centerFrame,
		"RotLbl",
		"Turn",
		UDim2.fromOffset(40, 14),
		UDim2.fromOffset(49, editorH - 30),
		9,
		true,
		ClassicTheme.Colors.TextDark,
		Enum.TextXAlignment.Center
	)
	rotLbl:SetAttribute("ZOffset", 20)
	local rotRight = makeArrowBtn(centerFrame, "RotR", "char_btn_right", UDim2.fromOffset(95, editorH - 32), 20)

	-- Left column: 4 part thumbnail rows with style step arrows
	local thumbImgs: { [PartKey]: ImageLabel } = {}
	local leftStylePrev: { [PartKey]: TextButton } = {}
	local leftStyleNext: { [PartKey]: TextButton } = {}

	for rowIdx, pk in VISIBLE_PARTS do
		local rowY = (rowIdx - 1) * ROW_H + 6

		local prevBtn = makeArrowBtn(editorFrame, "StylePrev_" .. pk, "char_btn_left", UDim2.fromOffset(0, rowY + 10), 6)
		leftStylePrev[pk] = prevBtn

		-- Thumbnail container: gray square with clipped body-part sprite
		local thumbContainer = Instance.new("Frame")
		thumbContainer.Name = "Thumb_" .. pk
		thumbContainer.Size = UDim2.fromOffset(THUMB_SIZE, THUMB_SIZE)
		thumbContainer.Position = UDim2.fromOffset(20, rowY)
		thumbContainer.BackgroundColor3 = Color3.fromRGB(200, 204, 210)
		thumbContainer.BorderSizePixel = 1
		thumbContainer.BorderColor3 = Color3.fromRGB(140, 148, 158)
		thumbContainer.ClipsDescendants = true
		thumbContainer:SetAttribute("ZOffset", 5)
		thumbContainer.Parent = editorFrame

		local thumbImg = Instance.new("ImageLabel")
		thumbImg.Name = "ThumbImg_" .. pk
		thumbImg.BackgroundTransparency = 1
		thumbImg.ResampleMode = Enum.ResamplerMode.Pixelated
		thumbImg:SetAttribute("ZOffset", 6)
		thumbImg.Parent = thumbContainer
		thumbImgs[pk] = thumbImg

		local nextBtn = makeArrowBtn(editorFrame, "StyleNext_" .. pk, "char_btn_right", UDim2.fromOffset(59, rowY + 10), 6)
		leftStyleNext[pk] = nextBtn
	end

	-- Right column: 4 color selector rows (2 swatches + arrows per row)
	local colorSw1: { [PartKey]: TextButton } = {}
	local colorSw2: { [PartKey]: TextButton } = {}
	local rightColorPrev: { [PartKey]: TextButton } = {}
	local rightColorNext: { [PartKey]: TextButton } = {}

	for rowIdx, pk in VISIBLE_PARTS do
		local rowY = (rowIdx - 1) * ROW_H + 6

		local prevBtn = makeArrowBtn(editorFrame, "ColorPrev_" .. pk, "char_btn_left", UDim2.fromOffset(RIGHT_X, rowY + 10), 6)
		rightColorPrev[pk] = prevBtn

		local sw1 = Instance.new("TextButton")
		sw1.Name = "ColorSw1_" .. pk
		sw1.Text = ""
		sw1.AutoButtonColor = false
		sw1.Size = UDim2.fromOffset(SWATCH_SIZE, SWATCH_SIZE)
		sw1.Position = UDim2.fromOffset(RIGHT_X + 19, rowY + 3)
		sw1.BackgroundColor3 = Color3.fromRGB(200, 200, 200)
		sw1.BorderSizePixel = 2
		sw1.BorderColor3 = Color3.fromRGB(255, 214, 0)
		sw1:SetAttribute("ZOffset", 5)
		sw1.Parent = editorFrame
		colorSw1[pk] = sw1

		local sw2 = Instance.new("TextButton")
		sw2.Name = "ColorSw2_" .. pk
		sw2.Text = ""
		sw2.AutoButtonColor = false
		sw2.Size = UDim2.fromOffset(SWATCH_SIZE, SWATCH_SIZE)
		sw2.Position = UDim2.fromOffset(RIGHT_X + 51, rowY + 3)
		sw2.BackgroundColor3 = Color3.fromRGB(200, 200, 200)
		sw2.BorderSizePixel = 1
		sw2.BorderColor3 = Color3.fromRGB(0, 0, 0)
		sw2:SetAttribute("ZOffset", 5)
		sw2.Parent = editorFrame
		colorSw2[pk] = sw2

		local nextBtn = makeArrowBtn(editorFrame, "ColorNext_" .. pk, "char_btn_right", UDim2.fromOffset(RIGHT_X + 83, rowY + 10), 6)
		rightColorNext[pk] = nextBtn
	end

	-- Bottom Page 1 bar: [Cancel] [Save] [Next >>]
	local bottomY = 278
	local cancelBtn = ClassicTheme.createRealButton(page1, "CancelBtn", "Cancel", 90, UDim2.fromOffset(0, bottomY), 6)
	local saveBtn = ClassicTheme.createRealButton(page1, "SaveBtn", "Save", 90, UDim2.fromOffset(118, bottomY), 6)
	local nextPageBtn = ClassicTheme.createRealButton(page1, "NextPageBtn", "Next >>", 90, UDim2.fromOffset(236, bottomY), 6)

	-- =========================================================================
	-- PAGE 2: ACCOUNT SETTINGS (verbatim 2005 security warning + preferences)
	-- =========================================================================
	local page2 = Instance.new("Frame")
	page2.Name = "HabboDetailsPage2"
	page2.Size = UDim2.fromScale(1, 1)
	page2.BackgroundTransparency = 1
	page2.BorderSizePixel = 0
	page2.Visible = false
	page2:SetAttribute("ZOffset", 3)
	page2.Parent = body

	local warnCard = ClassicTheme.createContentBox(
		page2,
		"SecurityNoticeCard",
		UDim2.new(1, 0, 0, 118),
		UDim2.fromOffset(0, 0),
		Color3.fromRGB(255, 252, 232),
		4
	)

	local warnHdr = ClassicTheme.createLabel(
		warnCard,
		"WarnTitle",
		"Warning!",
		UDim2.new(1, -16, 0, 18),
		UDim2.fromOffset(8, 6),
		12,
		true,
		Color3.fromRGB(168, 32, 32)
	)
	warnHdr:SetAttribute("ZOffset", 5)

	local warnBody = ClassicTheme.createLabel(
		warnCard,
		"WarnBody",
		"Never change your password or email just because somebody asks you to. He / she is most probably trying to steal your Habbo account and furni!\n\nOnly change them when you want to make sure that nobody can know or guess your password.",
		UDim2.new(1, -16, 0, 86),
		UDim2.fromOffset(8, 26),
		10,
		false,
		ClassicTheme.Colors.TextDark
	)
	warnBody.TextWrapped = true
	warnBody.TextYAlignment = Enum.TextYAlignment.Top
	warnBody:SetAttribute("ZOffset", 5)

	local prefCard = ClassicTheme.createContentBox(
		page2,
		"AccountPrefsCard",
		UDim2.new(1, 0, 0, 146),
		UDim2.fromOffset(0, 124),
		Color3.fromRGB(246, 248, 250),
		4
	)

	local mailToggle = Instance.new("TextButton")
	mailToggle.Name = "HotelMailToggle"
	mailToggle.Text = ""
	mailToggle.Size = UDim2.new(1, -16, 0, 32)
	mailToggle.Position = UDim2.fromOffset(8, 8)
	mailToggle.BackgroundTransparency = 1
	mailToggle.BorderSizePixel = 0
	mailToggle:SetAttribute("ZOffset", 5)
	mailToggle.Parent = prefCard

	local mailCheckImg = Instance.new("ImageLabel")
	mailCheckImg.Name = "MailCheckbox"
	mailCheckImg.Size = UDim2.fromOffset(16, 16)
	mailCheckImg.Position = UDim2.fromOffset(0, 4)
	mailCheckImg.BackgroundTransparency = 1
	mailCheckImg:SetAttribute("ZOffset", 6)
	RealV7SpriteCache.applySprite(mailCheckImg, "ui_chrome", "checkbox_on")
	mailCheckImg.Parent = mailToggle

	local mailText = ClassicTheme.createLabel(
		mailToggle,
		"MailLabel",
		"Yes, I want to get the occasional email from the Hotel Manager.",
		UDim2.new(1, -24, 1, 0),
		UDim2.fromOffset(22, 0),
		10,
		false,
		ClassicTheme.Colors.TextDark
	)
	mailText.TextWrapped = true
	mailText:SetAttribute("ZOffset", 6)

	local robloxAuthHdr = ClassicTheme.createLabel(
		prefCard,
		"RobloxAuthHdr",
		"Roblox Account Security:",
		UDim2.new(1, -16, 0, 16),
		UDim2.fromOffset(8, 52),
		10,
		true,
		ClassicTheme.Colors.TextDark
	)
	robloxAuthHdr:SetAttribute("ZOffset", 5)

	local robloxAuthNote = ClassicTheme.createLabel(
		prefCard,
		"RobloxAuthNote",
		"Your Habbo login is automatically authenticated via your Roblox account. Email address, password, and birthday are managed safely through Roblox Account Settings.",
		UDim2.new(1, -16, 0, 68),
		UDim2.fromOffset(8, 70),
		10,
		false,
		Color3.fromRGB(64, 76, 92)
	)
	robloxAuthNote.TextWrapped = true
	robloxAuthNote.TextYAlignment = Enum.TextYAlignment.Top
	robloxAuthNote:SetAttribute("ZOffset", 5)

	local backPageBtn = ClassicTheme.createRealButton(page2, "BackPageBtn", "<< Back", 84, UDim2.fromOffset(0, bottomY), 6)
	local cancelBtn2 = ClassicTheme.createRealButton(page2, "CancelBtn2", "Cancel", 74, UDim2.fromOffset(164, bottomY), 6)
	local saveBtn2 = ClassicTheme.createRealButton(page2, "SaveBtn2", "Save Changes", 98, UDim2.fromOffset(246, bottomY), 6)

	-- =========================================================================
	-- STATE INITIALIZATION
	-- =========================================================================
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
		_directMail = true,
		_previewDir = 2,
		_page = 1,
		_page1 = page1,
		_page2 = page2,
		_nameValueLabel = nameValueLabel,
		_mottoInput = mottoInput,
		_boyRadioImg = boyRadioImg,
		_girlRadioImg = girlRadioImg,
		_mailCheckImg = mailCheckImg,
		_avatarLayers = avatarLayers,
		_thumbImgs = thumbImgs,
		_colorSw1 = colorSw1,
		_colorSw2 = colorSw2,
	}

	-- =========================================================================
	-- EVENT HANDLERS
	-- =========================================================================

	local function stepStyle(pk: PartKey, delta: number)
		local catalog = FigureCodec.getGenderCatalog(self._gender)
		local sets = catalog[pk].sets
		local currentSet = self._parts[pk].setId
		local found = 1
		for i, s in sets do
			if s == currentSet then
				found = i
				break
			end
		end
		local nextIdx = ((found - 1 + delta) % #sets) + 1
		self._parts[pk].setId = sets[nextIdx]
		updatePreview(self)
		updateColors(self)
	end

	local function stepColor(pk: PartKey, delta: number)
		local catalog = FigureCodec.getGenderCatalog(self._gender)
		local colors = catalog[pk].colors
		local currentColor = self._parts[pk].colorId
		local found = 1
		for i, c in colors do
			if c == currentColor then
				found = i
				break
			end
		end
		local nextIdx = ((found - 1 + delta) % #colors) + 1
		self._parts[pk].colorId = colors[nextIdx]
		updatePreview(self)
		updateColors(self)
	end

	for _, pk in VISIBLE_PARTS do
		leftStylePrev[pk].MouseButton1Click:Connect(function()
			stepStyle(pk, -1)
		end)
		leftStyleNext[pk].MouseButton1Click:Connect(function()
			stepStyle(pk, 1)
		end)
		rightColorPrev[pk].MouseButton1Click:Connect(function()
			stepColor(pk, -1)
		end)
		rightColorNext[pk].MouseButton1Click:Connect(function()
			stepColor(pk, 1)
		end)
		colorSw2[pk].MouseButton1Click:Connect(function()
			stepColor(pk, 1)
		end)
	end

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
	saveBtn2.MouseButton1Click:Connect(commitAll)
	cancelBtn.MouseButton1Click:Connect(function()
		win:hide()
	end)
	cancelBtn2.MouseButton1Click:Connect(function()
		win:hide()
	end)
	nextPageBtn.MouseButton1Click:Connect(function()
		setActivePage(self, 2)
	end)
	backPageBtn.MouseButton1Click:Connect(function()
		setActivePage(self, 1)
	end)
	mailToggle.MouseButton1Click:Connect(function()
		self._directMail = not self._directMail
		RealV7SpriteCache.applySprite(
			self._mailCheckImg,
			"ui_chrome",
			if self._directMail then "checkbox_on" else "checkbox_off"
		)
	end)

	updatePreview(self)
	updateColors(self)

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
	setActivePage(self, 1)
	updatePreview(self)
	updateColors(self)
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
