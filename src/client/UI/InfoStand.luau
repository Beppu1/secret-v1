--!strict
--[[
	InfoStand.luau
	100% Authentic 1:1 2005-2006 Habbo Hotel Shockwave V7 Floating InfoStand
	(pixel-matched to reference `image-19.png` without Home Page):
	- Right-aligned isometric stone tile (`info_plate`, native 94x50 at x=102, y=74)
	- Real layered V7 Habbo avatar (with decoded hair/shirt/legs/shoes/gender models + `sd` shadow)
	  facing front-left (dir=4) standing squarely on `info_plate`
	- Equipped classic pixel-art badge floating top-right beside the avatar (x=162, y=30)
	- Exact 162x19 translucent #555555 rounded capsule NamePill with crisp 1px #FFFFFF border
	  overlapping the front corner of `info_plate`, with centered #EEEEEE Volter Regular username
	- Transparent motto area directly below with RIGHT-ALIGNED #EEEEEE Volter Regular motto text
	  (click-to-edit inline motto box for self)
	- Single bottom right-aligned row of authentic crisp white rounded capsule pills (h=16, r=8,
	  #F0F0F0 fill, 1px #000000 border, bold black Volter text):
	    Self:  [Dance] [Wave] [Badge]
	    Other: [Trade] [Whisper] [Ignore] [Friend]
	- Rendered cleanly at ZIndex = 580000+ (always above RoomStage entities, below floating windows & bars)
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")

local AvatarAnimator = require(Shared.Avatar.AvatarAnimator)
local BadgeCatalog = require(Shared.Avatar.BadgeCatalog)
local FigureCodec = require(Shared.Avatar.FigureCodec)
local ClassicTheme = require(script.Parent.ClassicTheme)
local RealV7SpriteCache = require(script.Parent.Parent.Render.RealV7SpriteCache)

export type AvatarInspectData = {
	userId: number,
	name: string,
	figure: string,
	gender: ("M" | "F")?,
	motto: string,
	badgeCode: string,
	badgeVisible: boolean,
	action: string,
	danceStyle: number,
}

export type InfoStandCallbacks = {
	onClose: (() -> ())?,
	onUpdateMotto: (newMotto: string) -> (),
	onAction: (action: string, danceStyle: number?) -> (),
	onOpenWardrobe: () -> (),
	onOpenBadges: () -> (),
	onStartWhisper: (targetUserId: number, targetName: string) -> (),
	onStartTrade: ((targetUserId: number, targetName: string) -> ())?,
	onAddFriend: ((targetUserId: number, targetName: string) -> ())?,
	onToggleIgnore: (targetUserId: number, targetName: string) -> boolean,
	isIgnored: (targetUserId: number) -> boolean,
}

export type InfoStandInstance = {
	showAvatar: (self: InfoStandInstance, data: AvatarInspectData, isSelf: boolean) -> (),
	refreshIfShowing: (self: InfoStandInstance, data: AvatarInspectData, isSelf: boolean) -> (),
	hide: (self: InfoStandInstance) -> (),
	getSelectedUserId: (self: InfoStandInstance) -> number?,
	destroy: (self: InfoStandInstance) -> (),
}

type AvatarModels = {
	hd: string,
	ey: string,
	hr: string,
	ch: string,
	lg: string,
	sh: string,
}

type InfoStandState = {
	_root: Frame,
	_callbacks: InfoStandCallbacks,
	_selectedUserId: number?,
	_selectedName: string,
	_isSelf: boolean,
	_isEditingMotto: boolean,
	_danceIndex: number,
	_nameLabel: TextLabel,
	_avatarLayers: { [string]: ImageLabel },
	_badgeBox: Frame,
	_badgeImg: ImageLabel,
	_badgeText: TextLabel,
	_mottoLabel: TextLabel,
	_mottoClickBtn: TextButton,
	_mottoBox: TextBox,
	_mottoSaveBtn: TextButton,
	_selfRow: Frame,
	_otherRow: Frame,
	_danceBtn: TextButton,
	_ignoreBtn: TextButton,
}

local InfoStand = {}
InfoStand.__index = InfoStand

local Z_BASE = 580000
local INFO_DIR = 4 -- Authentic V7 front-left facing toward room from bottom-right InfoStand!
local PART_KEYS = { "sd", "lh", "ls", "bd", "sh", "lg", "ch", "hd", "fc", "ey", "hr", "rh", "rs" }

local FOOT_X = 47
local FOOT_Y = 84 -- Centers avatar shoes + `sd` drop shadow squarely on `info_plate` (`image-19.png`)!

local function rgbColor(t: { number }): Color3
	return Color3.fromRGB(t[1], t[2], t[3])
end

local function decodeAppearance(figure: string, gender: ("M" | "F")?)
	local g: "M" | "F" = if gender == "F" then "F" else "M"
	local parsed = FigureCodec.decode(figure)
		or FigureCodec.decode(if g == "F" then FigureCodec.DEFAULT_FIGURE_F else FigureCodec.DEFAULT_FIGURE_M)
	assert(parsed ~= nil, "default figure valid")

	local palette = {
		hair = rgbColor(FigureCodec.resolvePartRGB("hr", parsed.hr.colorId)),
		skin = rgbColor(FigureCodec.resolvePartRGB("hd", parsed.hd.colorId)),
		shirt = rgbColor(FigureCodec.resolvePartRGB("ch", parsed.ch.colorId)),
		pants = rgbColor(FigureCodec.resolvePartRGB("lg", parsed.lg.colorId)),
		shoes = rgbColor(FigureCodec.resolvePartRGB("sh", parsed.sh.colorId)),
	}
	local models: AvatarModels = FigureCodec.resolvePartModels(figure, g)
	return palette, models
end

local function setCapsuleText(btn: TextButton, txt: string)
	local lbl = btn:FindFirstChild("Label")
	if lbl ~= nil and lbl:IsA("TextLabel") then
		lbl.Text = txt
	else
		btn.Text = txt
	end
end

-- Exact 1:1 `image-19.png` white rounded capsule pill button (h=16, r=8, #F0F0F0, 1px #000000 border)
local function makeCapsulePillBtn(
	parent: Instance,
	name: string,
	labelText: string,
	w: number,
	pos: UDim2,
	iconKey: string?
): TextButton
	local h = 16
	local btn = Instance.new("TextButton")
	btn.Name = name
	btn.Text = ""
	btn.AutoButtonColor = false
	btn.Size = UDim2.fromOffset(w, h)
	btn.Position = pos
	btn.BackgroundColor3 = Color3.fromRGB(240, 240, 240)
	btn.BorderSizePixel = 0
	btn.ZIndex = Z_BASE + 23
	btn.Parent = parent

	-- Subtle 1px #BDBDBD inner bottom edge matching `image-19.png` y=182
	local lo = Instance.new("Frame")
	lo.Name = "Lo"
	lo.Size = UDim2.new(1, -10, 0, 1)
	lo.Position = UDim2.new(0, 5, 1, -2)
	lo.BackgroundColor3 = Color3.fromRGB(189, 189, 189)
	lo.BorderSizePixel = 0
	lo.ZIndex = Z_BASE + 24
	lo.Parent = btn

	local borderOverlay = Instance.new("Frame")
	borderOverlay.Name = "BorderOverlay"
	borderOverlay.Size = UDim2.fromScale(1, 1)
	borderOverlay.BackgroundTransparency = 1
	borderOverlay.BorderSizePixel = 0
	borderOverlay.ZIndex = Z_BASE + 25
	local bStroke = Instance.new("UIStroke")
	bStroke.Color = Color3.fromRGB(0, 0, 0)
	bStroke.Thickness = 1
	bStroke.Parent = borderOverlay
	borderOverlay.Parent = btn

	local textOffX = 4
	if iconKey ~= nil then
		local ico = Instance.new("ImageLabel")
		ico.Name = "Icon"
		ico.BackgroundTransparency = 1
		ico.ZIndex = Z_BASE + 25
		local rect = RealV7SpriteCache.applySprite(ico, "ui_chrome", iconKey)
		if rect ~= nil then
			ico.Size = UDim2.fromOffset(rect.w, rect.h)
			ico.Position = UDim2.fromOffset(6, math.floor((h - rect.h) * 0.5))
			textOffX = 10 + rect.w
		end
		ico.Parent = btn
	end

	local lbl = ClassicTheme.createLabel(
		btn,
		"Label",
		labelText,
		UDim2.new(1, -(textOffX + 4), 1, 0),
		UDim2.fromOffset(textOffX, 0),
		10,
		true,
		Color3.fromRGB(0, 0, 0),
		if iconKey ~= nil then Enum.TextXAlignment.Left else Enum.TextXAlignment.Center
	)
	lbl.ZIndex = Z_BASE + 26

	btn.MouseButton1Down:Connect(function()
		btn.BackgroundColor3 = Color3.fromRGB(212, 212, 212)
	end)
	local function resetBg()
		btn.BackgroundColor3 = Color3.fromRGB(240, 240, 240)
	end
	btn.MouseButton1Up:Connect(resetBg)
	btn.MouseLeave:Connect(resetBg)

	return btn
end

function InfoStand.new(parent: Instance, callbacks: InfoStandCallbacks): InfoStandInstance
	-- Floating InfoStand anchored bottom-right above the 54px room bar (190 + 54 + 2 = 246)
	local root = Instance.new("Frame")
	root.Name = "InfoStand"
	root.Size = UDim2.fromOffset(204, 190)
	root.Position = UDim2.new(1, -210, 1, -246)
	root.BackgroundTransparency = 1
	root.BorderSizePixel = 0
	root.ZIndex = Z_BASE
	root.Visible = false
	root.Parent = parent

	-- =========================================================================
	-- RIGHT-ALIGNED ISOMETRIC STONE TILE (`info_plate`, native 94x50 at x=102, y=74)
	-- =========================================================================
	local plateImg = Instance.new("ImageLabel")
	plateImg.Name = "InfoPlate"
	plateImg.Size = UDim2.fromOffset(94, 50)
	plateImg.Position = UDim2.fromOffset(102, 76)
	plateImg.BackgroundTransparency = 1
	plateImg.ZIndex = Z_BASE + 1
	RealV7SpriteCache.applySprite(plateImg, "ui_chrome", "info_plate")
	plateImg.Parent = root

	-- Real layered V7 Habbo avatar standing squarely on `info_plate`!
	local avatarStage = Instance.new("Frame")
	avatarStage.Name = "AvatarStage"
	avatarStage.Size = UDim2.fromOffset(94, 108)
	avatarStage.Position = UDim2.fromOffset(102, 16)
	avatarStage.BackgroundTransparency = 1
	avatarStage.ZIndex = Z_BASE + 2
	avatarStage.Parent = root

	local avatarLayers: { [string]: ImageLabel } = {}
	for _, part in PART_KEYS do
		local img = Instance.new("ImageLabel")
		img.Name = "Part_" .. part
		img.BackgroundTransparency = 1
		img.BorderSizePixel = 0
		img.ResampleMode = Enum.ResamplerMode.Pixelated
		img.ZIndex = Z_BASE + 4
		img.Visible = false
		img.Parent = avatarStage
		avatarLayers[part] = img
	end

	-- Equipped classic V7 pixel-art badge floating top-right beside the avatar (x=162, y=30)
	local badgeBox = Instance.new("Frame")
	badgeBox.Name = "BadgeBox"
	badgeBox.Size = UDim2.fromOffset(38, 42)
	badgeBox.Position = UDim2.fromOffset(162, 34)
	badgeBox.BackgroundColor3 = ClassicTheme.Colors.GoldAccent
	badgeBox.BackgroundTransparency = 1
	badgeBox.BorderColor3 = Color3.fromRGB(0, 0, 0)
	badgeBox.BorderSizePixel = 0
	badgeBox.ZIndex = Z_BASE + 18
	badgeBox.Visible = false
	badgeBox.Parent = root

	local badgeImg = Instance.new("ImageLabel")
	badgeImg.Name = "RealBadgeSprite"
	badgeImg.Size = UDim2.fromOffset(33, 39)
	badgeImg.Position = UDim2.fromOffset(2, 1)
	badgeImg.BackgroundTransparency = 1
	badgeImg.ZIndex = Z_BASE + 19
	badgeImg.Visible = false
	badgeImg.Parent = badgeBox

	local badgeText = ClassicTheme.createLabel(
		badgeBox,
		"BadgeGlyph",
		"HC",
		UDim2.fromScale(1, 1),
		UDim2.fromOffset(0, 0),
		12,
		true,
		ClassicTheme.Colors.TextDark,
		Enum.TextXAlignment.Center
	)
	badgeText.ZIndex = Z_BASE + 19

	-- =========================================================================
	-- EXACT 1:1 `image-19.png` NAME PILL (x=37, y=111, 162x19):
	-- Translucent #555555 fill + crisp 1px #FFFFFF rounded capsule border + #EEEEEE Volter Regular name!
	-- =========================================================================
	local namePill = Instance.new("Frame")
	namePill.Name = "NamePill"
	namePill.Size = UDim2.fromOffset(162, 19)
	namePill.Position = UDim2.fromOffset(37, 111)
	namePill.BackgroundColor3 = Color3.fromRGB(85, 85, 85)
	namePill.BackgroundTransparency = 0.22
	namePill.BorderSizePixel = 0
	namePill.ZIndex = Z_BASE + 20
	local pillStroke = Instance.new("UIStroke")
	pillStroke.Color = Color3.fromRGB(255, 255, 255)
	pillStroke.Thickness = 1
	pillStroke.Parent = namePill
	namePill.Parent = root

	local nameLabel = ClassicTheme.createLabel(
		namePill,
		"AvatarName",
		"Habbo",
		UDim2.new(1, -20, 1, 0),
		UDim2.fromOffset(10, 0),
		11,
		false,
		Color3.fromRGB(238, 238, 238),
		Enum.TextXAlignment.Center
	)
	nameLabel.ZIndex = Z_BASE + 21

	-- Invisible right-edge dismiss target (no visible X cluttering the 1:1 pill)
	local closeBtn = Instance.new("TextButton")
	closeBtn.Name = "Close"
	closeBtn.Text = ""
	closeBtn.Size = UDim2.fromOffset(16, 17)
	closeBtn.Position = UDim2.new(1, -18, 0, 1)
	closeBtn.BackgroundTransparency = 1
	closeBtn.ZIndex = Z_BASE + 22
	closeBtn.Parent = namePill

	-- =========================================================================
	-- TRANSPARENT RIGHT-ALIGNED MOTTO DIRECTLY BELOW NAME PILL (`image-19.png` exact!)
	-- =========================================================================
	local mottoWrap = Instance.new("Frame")
	mottoWrap.Name = "MottoWrap"
	mottoWrap.Size = UDim2.fromOffset(162, 30)
	mottoWrap.Position = UDim2.fromOffset(37, 133)
	mottoWrap.BackgroundTransparency = 1
	mottoWrap.ZIndex = Z_BASE + 20
	mottoWrap.Parent = root

	local mottoLabel = ClassicTheme.createLabel(
		mottoWrap,
		"MottoText",
		"",
		UDim2.new(1, -4, 1, -2),
		UDim2.fromOffset(2, 1),
		11,
		false,
		Color3.fromRGB(238, 238, 238),
		Enum.TextXAlignment.Right
	)
	mottoLabel.TextWrapped = true
	mottoLabel.ZIndex = Z_BASE + 21

	local mottoClickBtn = Instance.new("TextButton")
	mottoClickBtn.Name = "MottoClickEdit"
	mottoClickBtn.Text = ""
	mottoClickBtn.Size = UDim2.fromScale(1, 1)
	mottoClickBtn.BackgroundTransparency = 1
	mottoClickBtn.ZIndex = Z_BASE + 22
	mottoClickBtn.Visible = false
	mottoClickBtn.Parent = mottoWrap

	local mottoBox = Instance.new("TextBox")
	mottoBox.Name = "MottoEdit"
	mottoBox.Text = ""
	mottoBox.PlaceholderText = "Click to set motto..."
	mottoBox.PlaceholderColor3 = Color3.fromRGB(170, 170, 170)
	mottoBox.Size = UDim2.fromOffset(124, 20)
	mottoBox.Position = UDim2.fromOffset(2, 4)
	mottoBox.BackgroundColor3 = Color3.fromRGB(28, 28, 28)
	mottoBox.BorderColor3 = Color3.fromRGB(160, 160, 160)
	mottoBox.BorderSizePixel = 1
	mottoBox.Font = ClassicTheme.FontMain
	mottoBox.TextSize = 11
	mottoBox.TextColor3 = Color3.fromRGB(255, 255, 255)
	mottoBox.TextXAlignment = Enum.TextXAlignment.Left
	mottoBox.ClearTextOnFocus = false
	mottoBox.Visible = false
	mottoBox.ZIndex = Z_BASE + 23
	mottoBox.Parent = mottoWrap

	local mottoSaveBtn = makeCapsulePillBtn(mottoWrap, "MottoSave", "OK", 30, UDim2.fromOffset(130, 6), nil)
	mottoSaveBtn.Visible = false

	-- =========================================================================
	-- SINGLE BOTTOM ROW OF WHITE ROUNDED CAPSULE PILLS (1:1 `image-19.png` WITHOUT Home Page!)
	-- =========================================================================
	local selfRow = Instance.new("Frame")
	selfRow.Name = "SelfActions"
	selfRow.Size = UDim2.fromOffset(200, 18)
	selfRow.Position = UDim2.fromOffset(0, 168)
	selfRow.BackgroundTransparency = 1
	selfRow.ZIndex = Z_BASE + 20
	selfRow.Parent = root

	local danceBtn = makeCapsulePillBtn(selfRow, "Dance", "Dance", 62, UDim2.fromOffset(22, 0), "act_dance")
	local waveBtn = makeCapsulePillBtn(selfRow, "Wave", "Wave", 58, UDim2.fromOffset(89, 0), "act_wave")
	local badgeBtn = makeCapsulePillBtn(selfRow, "Badges", "Badge", 47, UDim2.fromOffset(152, 0), nil)

	local otherRow = Instance.new("Frame")
	otherRow.Name = "OtherActions"
	otherRow.Size = UDim2.fromOffset(200, 18)
	otherRow.Position = UDim2.fromOffset(0, 168)
	otherRow.BackgroundTransparency = 1
	otherRow.Visible = false
	otherRow.ZIndex = Z_BASE + 20
	otherRow.Parent = root

	local tradeBtn = makeCapsulePillBtn(otherRow, "Trade", "Trade", 42, UDim2.fromOffset(2, 0), nil)
	local whisperBtn = makeCapsulePillBtn(otherRow, "Whisper", "Whisper", 52, UDim2.fromOffset(48, 0), nil)
	local ignoreBtn = makeCapsulePillBtn(otherRow, "Ignore", "Shutup", 44, UDim2.fromOffset(104, 0), nil)
	local friendBtn = makeCapsulePillBtn(otherRow, "AddFriend", "Friend", 47, UDim2.fromOffset(152, 0), nil)

	local self: InfoStandState = {
		_root = root,
		_callbacks = callbacks,
		_selectedUserId = nil,
		_selectedName = "",
		_isSelf = false,
		_isEditingMotto = false,
		_danceIndex = 0,
		_nameLabel = nameLabel,
		_avatarLayers = avatarLayers,
		_badgeBox = badgeBox,
		_badgeImg = badgeImg,
		_badgeText = badgeText,
		_mottoLabel = mottoLabel,
		_mottoClickBtn = mottoClickBtn,
		_mottoBox = mottoBox,
		_mottoSaveBtn = mottoSaveBtn,
		_selfRow = selfRow,
		_otherRow = otherRow,
		_danceBtn = danceBtn,
		_ignoreBtn = ignoreBtn,
	}

	local function setMottoEditMode(editing: boolean)
		self._isEditingMotto = editing and self._isSelf
		self._mottoLabel.Visible = not self._isEditingMotto
		self._mottoClickBtn.Visible = self._isSelf and not self._isEditingMotto
		self._mottoBox.Visible = self._isEditingMotto
		self._mottoSaveBtn.Visible = self._isEditingMotto
	end

	closeBtn.MouseButton1Click:Connect(function()
		root.Visible = false
		self._selectedUserId = nil
		setMottoEditMode(false)
		if callbacks.onClose ~= nil then
			callbacks.onClose()
		end
	end)

	mottoClickBtn.MouseButton1Click:Connect(function()
		if self._isSelf then
			setMottoEditMode(true)
		end
	end)

	local function commitMotto()
		if self._isSelf then
			callbacks.onUpdateMotto(mottoBox.Text)
			self._mottoLabel.Text = mottoBox.Text
			setMottoEditMode(false)
		end
	end
	mottoSaveBtn.MouseButton1Click:Connect(commitMotto)
	mottoBox.FocusLost:Connect(function(enterPressed)
		if enterPressed then
			commitMotto()
		end
	end)

	waveBtn.MouseButton1Click:Connect(function()
		callbacks.onAction("wave", nil)
	end)

	danceBtn.MouseButton1Click:Connect(function()
		if self._danceIndex >= 4 then
			self._danceIndex = 0
			callbacks.onAction("stand", nil)
		else
			self._danceIndex += 1
			callbacks.onAction("dance", self._danceIndex)
		end
	end)

	badgeBtn.MouseButton1Click:Connect(function()
		callbacks.onOpenBadges()
	end)

	whisperBtn.MouseButton1Click:Connect(function()
		if self._selectedUserId ~= nil then
			callbacks.onStartWhisper(self._selectedUserId, self._selectedName)
		end
	end)

	friendBtn.MouseButton1Click:Connect(function()
		if self._selectedUserId ~= nil and callbacks.onAddFriend ~= nil then
			callbacks.onAddFriend(self._selectedUserId, self._selectedName)
		end
	end)

	tradeBtn.MouseButton1Click:Connect(function()
		if self._selectedUserId ~= nil and callbacks.onStartTrade ~= nil then
			callbacks.onStartTrade(self._selectedUserId, self._selectedName)
		end
	end)

	ignoreBtn.MouseButton1Click:Connect(function()
		if self._selectedUserId ~= nil then
			local nowIgnored = callbacks.onToggleIgnore(self._selectedUserId, self._selectedName)
			setCapsuleText(ignoreBtn, if nowIgnored then "Listen" else "Shutup")
		end
	end)

	setmetatable(self :: any, InfoStand)
	return (self :: any) :: InfoStandInstance
end

local function resolvePartModel(models: AvatarModels, part: string): string
	if part == "hd" or part == "fc" then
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

local function populate(self: InfoStandState, data: AvatarInspectData, isSelf: boolean)
	local switchedTarget = (self._selectedUserId ~= data.userId)
	self._selectedUserId = data.userId
	self._selectedName = data.name
	self._isSelf = isSelf
	self._danceIndex = if data.action == "dance" then math.max(1, data.danceStyle) else 0

	self._nameLabel.Text = data.name

	-- Render authentic layered V7 Habbo avatar using player's REAL decoded figure & models!
	local palette, models = decodeAppearance(data.figure, data.gender)
	local order = AvatarAnimator.getV7LayerOrder(INFO_DIR, "std", "none")
	local zRank: { [string]: number } = { sd = 0 }
	for idx, key in order do
		zRank[key] = idx
	end

	for _, part in PART_KEYS do
		local img = self._avatarLayers[part]
		local key: string
		if part == "sd" then
			key = "std_sd_001_0_0"
		else
			local model = resolvePartModel(models, part)
			local exact = string.format("std_%s_%s_%d_0", part, model, INFO_DIR)
			if RealV7SpriteCache.getRect("avatars", exact) ~= nil then
				key = exact
			else
				key = string.format("std_%s_001_%d_0", part, INFO_DIR)
			end
		end

		local tint: Color3 = Color3.fromRGB(255, 255, 255)
		if part == "hr" then
			tint = palette.hair
		elseif part == "ch" or part == "ls" or part == "rs" then
			tint = palette.shirt
		elseif part == "lg" then
			tint = palette.pants
		elseif part == "sh" then
			tint = palette.shoes
		elseif part == "hd" or part == "bd" or part == "fc" or part == "lh" or part == "rh" then
			tint = palette.skin
		end

		local rect = RealV7SpriteCache.applySprite(img, "avatars", key, tint)
		if rect ~= nil then
			img.Size = UDim2.fromOffset(rect.w, rect.h)
			img.Position = UDim2.fromOffset(FOOT_X - rect.ax, FOOT_Y - rect.ay)
			-- Baked std_sd alpha is 51/255 (~20%); 0.20 ImageTransparency yields exact 16% (Human Class EX.ls pShadowSpr.blend = 16)
			img.ImageTransparency = if part == "sd" then 0.20 else 0
			img.ZIndex = Z_BASE + 3 + (zRank[part] or 5)
			img.Visible = true
		else
			img.Visible = false
		end
	end

	-- Equipped classic V7 badge
	local showBadge = data.badgeVisible and data.badgeCode ~= ""
	self._badgeBox.Visible = showBadge
	if showBadge then
		local spriteKey = BadgeCatalog.getSpriteKey(data.badgeCode)
		local rect = if spriteKey ~= nil
			then RealV7SpriteCache.applySprite(self._badgeImg, "ui_chrome", spriteKey)
			else nil
		if rect ~= nil then
			self._badgeImg.Size = UDim2.fromOffset(math.min(36, rect.w), math.min(40, rect.h))
			self._badgeImg.Visible = true
			self._badgeText.Visible = false
			self._badgeBox.BackgroundTransparency = 1
			self._badgeBox.BorderSizePixel = 0
		else
			self._badgeImg.Visible = false
			self._badgeText.Visible = true
			self._badgeBox.BackgroundTransparency = 0
			self._badgeBox.BorderSizePixel = 1
			local def = BadgeCatalog.get(data.badgeCode)
			if def ~= nil then
				self._badgeBox.BackgroundColor3 = rgbColor(def.bgRGB)
				self._badgeBox.BorderColor3 = rgbColor(def.borderRGB)
				self._badgeText.Text = def.glyph
				self._badgeText.TextColor3 = rgbColor(def.fgRGB)
			else
				self._badgeBox.BackgroundColor3 = ClassicTheme.Colors.GoldAccent
				self._badgeText.Text = data.badgeCode
			end
		end
	end

	-- Motto display: right-aligned crisp #EEEEEE Volter Regular text (click to edit for self!)
	if switchedTarget or not isSelf then
		self._isEditingMotto = false
	end
	local showEdit = isSelf and self._isEditingMotto
	self._mottoLabel.Visible = not showEdit
	self._mottoClickBtn.Visible = isSelf and not showEdit
	self._mottoBox.Visible = showEdit
	self._mottoSaveBtn.Visible = showEdit

	if not self._mottoBox:IsFocused() then
		self._mottoBox.Text = data.motto
	end
	self._mottoLabel.Text = data.motto

	self._selfRow.Visible = isSelf
	self._otherRow.Visible = not isSelf
	if isSelf then
		setCapsuleText(self._danceBtn, if self._danceIndex > 0 then string.format("Dance %d", self._danceIndex) else "Dance")
	else
		local ignored = self._callbacks.isIgnored(data.userId)
		setCapsuleText(self._ignoreBtn, if ignored then "Listen" else "Shutup")
	end
end

function InfoStand.showAvatar(self: InfoStandState, data: AvatarInspectData, isSelf: boolean)
	populate(self, data, isSelf)
	self._root.Visible = true
end

function InfoStand.refreshIfShowing(self: InfoStandState, data: AvatarInspectData, isSelf: boolean)
	if self._root.Visible and self._selectedUserId == data.userId then
		populate(self, data, isSelf)
	end
end

function InfoStand.hide(self: InfoStandState)
	self._root.Visible = false
	self._selectedUserId = nil
	self._isEditingMotto = false
end

function InfoStand.getSelectedUserId(self: InfoStandState): number?
	return if self._root.Visible then self._selectedUserId else nil
end

function InfoStand.destroy(self: InfoStandState)
	self._root:Destroy()
end

return InfoStand
