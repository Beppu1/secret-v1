--!strict
--[[
	FurniStand.luau
	Authentic 1:1 2005-2007 Habbo Shockwave Bottom-Right Furni Info-Stand
	(pixel-exact match to classic `info_stand.window` + `object_interface.window`):
	- Floating transparent 270x124 container anchored flush bottom-right directly above the 50px bottom toolbar
	- Right-aligned isometric gray display pedestal (`info_plate`, native 94x50 pixelated)
	- Exact 1:1 native `hh_furni_small.cst` furni sprite centered cleanly on top of the gray pedestal
	- Rounded dark translucent gray nameplate pill (154x19) with crisp 1px #FFFFFF border overlapping front corner
	- Pure white (#FFFFFF) rounded pill action buttons with true 1px #000000 Frame UIStroke border,
	  crisp black pixel icons (`act_pick_blk`, `act_rotate_blk`, `act_move_blk` embedded natively in `ui_chrome`),
	  all packed tightly right-aligned on ONE single bottom row with 4px spacing and ZERO empty gaps:
	  [Hand] Pick up | [Rotate] Rotate (if rotatable) | [Move] Move | Use (if interactive)
	- Never displays secondary rows or floating state text ("Click Roll!", "Roll Dice", "Get Habbo Cola", etc.)
	- If the furni does not belong to you (`canModify == false`), ZERO buttons are displayed at all!
]]

local ClassicTheme = require(script.Parent.ClassicTheme)
local RealV7SpriteCache = require(script.Parent.Parent.Render.RealV7SpriteCache)

export type FurniStandCallbacks = {
	onMove: (itemId: string, defId: string, dir: number) -> (),
	onRotate: (itemId: string, x: number, y: number, nextDir: number) -> (),
	onPickup: (itemId: string) -> (),
	onToggle: (itemId: string) -> (),
	onClose: () -> (),
}

export type FurniStandInstance = {
	showFurni: (self: FurniStandInstance, data: any, canModify: boolean) -> (),
	refreshIfShowing: (self: FurniStandInstance, data: any, canModify: boolean) -> (),
	getSelectedItemId: (self: FurniStandInstance) -> string?,
	hide: (self: FurniStandInstance) -> (),
	destroy: (self: FurniStandInstance) -> (),
}

type StandState = {
	_callbacks: FurniStandCallbacks,
	_frame: Frame,
	_selectedItemId: string?,
	_currentData: any?,
	_titleLabel: TextLabel,
	_descLabel: TextLabel,
	_stateLabel: TextLabel,
	_furniSprite: ImageLabel,
	_useBtn: TextButton,
	_moveBtn: TextButton,
	_rotateBtn: TextButton,
	_pickupBtn: TextButton,
}

local FurniStand = {}
FurniStand.__index = FurniStand

local Z_BASE = 580000
local STAND_W = 270
local STAND_H = 124
local RIGHT_EDGE = STAND_W - 8 -- 262px (exact 16px total right margin matching classic Habbo!)
local BOTTOM_ROW_Y = 100
local BTN_GAP = 4
-- Right-aligned isometric gray display pedestal (`info_plate`, 94x50 anchored cleanly to RIGHT_EDGE)
local PLATE_W = 94
local PLATE_H = 50
local PLATE_X = RIGHT_EDGE - PLATE_W -- 168
local PLATE_Y = 12
local NAME_PILL_W = 154
local NAME_PILL_X = RIGHT_EDGE - NAME_PILL_W -- 108
local SPRITE_BASE_CX = PLATE_X + math.floor(PLATE_W * 0.5)
local SPRITE_BASE_Y = PLATE_Y + 32

-- Bottom-row white pill button widths (max 4 together = 72+4+68+4+62+4+48 = 262 <= RIGHT_EDGE!)
local PICKUP_W = 72
local ROTATE_W = 68
local MOVE_W = 62
local USE_W = 48

local function setPillText(btn: TextButton, txt: string)
	local lbl = btn:FindFirstChild("Label")
	if lbl ~= nil and lbl:IsA("TextLabel") then
		lbl.Text = txt
	else
		btn.Text = txt
	end
end

-- Authentic 1:1 2005-2007 Habbo white rounded pill command button:
-- Uses a child `Frame` (`PillBg`) for `UIStroke` so Roblox ALWAYS renders the crisp 1px #000000
-- outer border (a `UIStroke` directly on a `TextButton` defaults to Contextual text stroke!).
local function makeWhitePillBtn(
	parent: Instance,
	name: string,
	text: string,
	width: number,
	pos: UDim2,
	iconKey: string?
): TextButton
	local btn = Instance.new("TextButton")
	btn.Name = name
	btn.Text = ""
	btn.Size = UDim2.fromOffset(width, 20)
	btn.Position = pos
	btn.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	btn.BackgroundTransparency = 1
	btn.BorderSizePixel = 0
	btn.AutoButtonColor = false
	btn.ZIndex = Z_BASE + 22
	btn.Parent = parent

	local pillBg = Instance.new("Frame")
	pillBg.Name = "PillBg"
	pillBg.Size = UDim2.fromScale(1, 1)
	pillBg.Position = UDim2.fromOffset(0, 0)
	pillBg.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	pillBg.BorderSizePixel = 0
	pillBg.ZIndex = Z_BASE + 22
	pillBg.Parent = btn


	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(0, 0, 0)
	stroke.Thickness = 1
	stroke.Parent = pillBg

	-- Subtle classic 1px bottom bevel highlight inside the white pill
	local bevel = Instance.new("Frame")
	bevel.Name = "Bevel"
	bevel.Size = UDim2.new(1, -12, 0, 1)
	bevel.Position = UDim2.new(0, 6, 1, -2)
	bevel.BackgroundColor3 = Color3.fromRGB(204, 204, 204)
	bevel.BorderSizePixel = 0
	bevel.ZIndex = Z_BASE + 23
	bevel.Parent = pillBg

	local textOffsetX = 0
	local textWidthPad = 0
	if iconKey ~= nil then
		local ico = Instance.new("ImageLabel")
		ico.Name = "Icon"
		ico.BackgroundTransparency = 1
		ico.BorderSizePixel = 0
		ico.ResampleMode = Enum.ResamplerMode.Pixelated
		ico.ScaleType = Enum.ScaleType.Stretch
		ico.ZIndex = Z_BASE + 24
		local rect = RealV7SpriteCache.applySprite(ico, "ui_chrome", iconKey)
		if rect ~= nil then
			ico.Size = UDim2.fromOffset(rect.w, rect.h)
			ico.Position = UDim2.fromOffset(6, math.floor((20 - rect.h) * 0.5))
			textOffsetX = 6 + rect.w + 4
			textWidthPad = textOffsetX + 4
		else
			ico.Visible = false
		end
		ico.Parent = btn
	end

	local lbl = Instance.new("TextLabel")
	lbl.Name = "Label"
	lbl.BackgroundTransparency = 1
	lbl.BorderSizePixel = 0
	lbl.Size = UDim2.new(1, -textWidthPad, 1, -1)
	lbl.Position = UDim2.fromOffset(textOffsetX, 0)
	lbl.Font = ClassicTheme.FontBold
	lbl.TextSize = 11
	lbl.TextColor3 = Color3.fromRGB(0, 0, 0)
	lbl.TextXAlignment = if iconKey ~= nil then Enum.TextXAlignment.Left else Enum.TextXAlignment.Center
	lbl.TextYAlignment = Enum.TextYAlignment.Center
	lbl.Text = text
	lbl.ZIndex = Z_BASE + 24
	lbl.Parent = btn

	btn.MouseEnter:Connect(function()
		pillBg.BackgroundColor3 = Color3.fromRGB(234, 234, 234)
	end)
	btn.MouseLeave:Connect(function()
		pillBg.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	end)
	btn.MouseButton1Down:Connect(function()
		pillBg.BackgroundColor3 = Color3.fromRGB(214, 214, 214)
	end)
	btn.MouseButton1Up:Connect(function()
		pillBg.BackgroundColor3 = Color3.fromRGB(234, 234, 234)
	end)

	return btn
end

local function resolvePreviewSpriteKey(defId: string, dir: number?, state: number?): string
	local st = state or 0
	local d = dir or 2
	local candidates = {
		string.format("%s_%d_%d", defId, d, st),
		string.format("%s_%d_0", defId, d),
		string.format("%s_2_%d", defId, st),
		string.format("%s_2_0", defId),
		string.format("%s_4_%d", defId, st),
		string.format("%s_4_0", defId),
		string.format("%s_0_%d", defId, st),
		string.format("%s_0_0", defId),
	}
	for _, k in ipairs(candidates) do
		if RealV7SpriteCache.getRect("furni", k) ~= nil then
			return k
		end
	end
	return defId .. "_0_0"
end

function FurniStand.new(parent: Instance, callbacks: FurniStandCallbacks): FurniStandInstance
	-- Floating transparent 270x124 container anchored flush bottom-right directly above the 54px bottom toolbar
	local frame = Instance.new("Frame")
	frame.Name = "FurniInfoStand"
	frame.Size = UDim2.fromOffset(STAND_W, STAND_H)
	frame.Position = UDim2.new(1, -(STAND_W + 8), 1, -(STAND_H + 54))
	frame.BackgroundTransparency = 1
	frame.BorderSizePixel = 0
	frame.Visible = false
	frame.ZIndex = Z_BASE
	frame.Parent = parent

	-- Right-aligned isometric gray display pedestal (`info_plate`, native 94x50 pixelated)
	local plateImg = Instance.new("ImageLabel")
	plateImg.Name = "InfoPlate"
	plateImg.Size = UDim2.fromOffset(PLATE_W, PLATE_H)
	plateImg.Position = UDim2.fromOffset(PLATE_X, PLATE_Y)
	plateImg.BackgroundTransparency = 1
	plateImg.ScaleType = Enum.ScaleType.Stretch
	plateImg.ResampleMode = Enum.ResamplerMode.Pixelated
	plateImg.ZIndex = Z_BASE + 2
	RealV7SpriteCache.applySprite(plateImg, "ui_chrome", "info_plate")
	plateImg.Parent = frame

	-- Exact 1:1 native pixel-art furni icon standing cleanly centered on top of `InfoPlate`!
	local furniSprite = Instance.new("ImageLabel")
	furniSprite.Name = "FurniSprite"
	furniSprite.BackgroundTransparency = 1
	furniSprite.ScaleType = Enum.ScaleType.Stretch
	furniSprite.ResampleMode = Enum.ResamplerMode.Pixelated
	furniSprite.ZIndex = Z_BASE + 5
	furniSprite.Parent = frame

	-- Iconic rounded dark-gray translucent nameplate pill (154x19) with crisp 1px #FFFFFF border
	local namePill = Instance.new("Frame")
	namePill.Name = "NamePill"
	namePill.Size = UDim2.fromOffset(NAME_PILL_W, 19)
	namePill.Position = UDim2.fromOffset(NAME_PILL_X, 50)
	namePill.BackgroundColor3 = Color3.fromRGB(72, 72, 72)
	namePill.BackgroundTransparency = 0.22
	namePill.BorderSizePixel = 0
	namePill.ZIndex = Z_BASE + 11
	namePill.Parent = frame


	local pillStroke = Instance.new("UIStroke")
	pillStroke.Color = Color3.fromRGB(255, 255, 255)
	pillStroke.Thickness = 1
	pillStroke.Parent = namePill

	local titleLabel = ClassicTheme.createLabel(
		namePill,
		"FurniTitle",
		"Furniture",
		UDim2.new(1, -16, 1, 0),
		UDim2.fromOffset(8, 0),
		11,
		false,
		Color3.fromRGB(255, 255, 255),
		Enum.TextXAlignment.Center
	)
	titleLabel.TextTruncate = Enum.TextTruncate.AtEnd
	titleLabel.ZIndex = Z_BASE + 12

	-- A trophy inscription sits above the controls.
	local descLabel = ClassicTheme.createLabel(
		frame,
		"Desc",
		"",
		UDim2.fromOffset(210, 14),
		UDim2.fromOffset(8, 72),
		10,
		false,
		Color3.fromRGB(255, 255, 255),
		Enum.TextXAlignment.Right
	)
	descLabel.Size = UDim2.fromOffset(250, 60)
	descLabel.Position = UDim2.fromOffset(12, -62)
	descLabel.TextWrapped = true
	descLabel.TextXAlignment = Enum.TextXAlignment.Center
	descLabel.BackgroundTransparency = 0
	descLabel.BackgroundColor3 = Color3.fromRGB(72, 72, 72)
	descLabel.Visible = false
	descLabel.ZIndex = Z_BASE + 12

	local stateLabel = ClassicTheme.createLabel(
		frame,
		"State",
		"",
		UDim2.fromOffset(100, 14),
		UDim2.fromOffset(8, 78),
		9,
		true,
		Color3.fromRGB(255, 224, 110),
		Enum.TextXAlignment.Right
	)
	stateLabel.Visible = false
	stateLabel.ZIndex = Z_BASE + 12

	-- Single bottom row of white rounded pills (`y = 100`, dynamically right-packed with 4px gap & ZERO empty holes!)
	local pickupBtn = makeWhitePillBtn(frame, "Pickup", "Pick up", PICKUP_W, UDim2.fromOffset(0, BOTTOM_ROW_Y), "act_pick_blk")
	local rotateBtn = makeWhitePillBtn(frame, "Rotate", "Rotate", ROTATE_W, UDim2.fromOffset(0, BOTTOM_ROW_Y), "act_rotate_blk")
	local moveBtn = makeWhitePillBtn(frame, "Move", "Move", MOVE_W, UDim2.fromOffset(0, BOTTOM_ROW_Y), "act_move_blk")
	local useBtn = makeWhitePillBtn(frame, "Use", "Use", USE_W, UDim2.fromOffset(0, BOTTOM_ROW_Y), nil)

	local self: StandState = {
		_callbacks = callbacks,
		_frame = frame,
		_selectedItemId = nil,
		_currentData = nil,
		_titleLabel = titleLabel,
		_descLabel = descLabel,
		_stateLabel = stateLabel,
		_furniSprite = furniSprite,
		_useBtn = useBtn,
		_moveBtn = moveBtn,
		_rotateBtn = rotateBtn,
		_pickupBtn = pickupBtn,
	}

	useBtn.MouseButton1Click:Connect(function()
		if self._selectedItemId ~= nil then
			callbacks.onToggle(self._selectedItemId)
		end
	end)

	moveBtn.MouseButton1Click:Connect(function()
		local d = self._currentData
		if d ~= nil then
			callbacks.onMove(d.itemId, d.defId, d.dir)
		end
	end)

	rotateBtn.MouseButton1Click:Connect(function()
		local d = self._currentData
		if d ~= nil and d.def ~= nil then
			local dirs = d.def.allowedDirs
			local nextDir = dirs[1] or 0
			for i, allowed in dirs do
				if allowed == d.dir then
					nextDir = dirs[(i % #dirs) + 1]
					break
				end
			end
			callbacks.onRotate(d.itemId, d.x, d.y, nextDir)
		end
	end)

	pickupBtn.MouseButton1Click:Connect(function()
		if self._selectedItemId ~= nil then
			callbacks.onPickup(self._selectedItemId)
		end
	end)

	setmetatable(self :: any, FurniStand)
	return (self :: any) :: FurniStandInstance
end

function FurniStand.showFurni(self: StandState, data: any, canModify: boolean)
	local def = data.def
	if def == nil then
		return
	end
	self._selectedItemId = data.itemId
	self._currentData = data
	self._titleLabel.Text = def.name
	self._descLabel.Text = data.dedication or ""
	self._descLabel.Visible = self._descLabel.Text ~= ""
	self._stateLabel.Text = ""
	self._stateLabel.Visible = false

	-- Render EXACT 1:1 authentic Sulake hh_furni_small.cst pixel-art icon centered cleanly on top
	-- of the isometric gray `info_plate` (honoring Shockwave Ink-41 color variants via spriteId + tintRGB).
	local spriteBase = def.spriteId or def.defId
	local tintColor: Color3? = if def.tintRGB ~= nil
		then Color3.fromRGB(def.tintRGB[1], def.tintRGB[2], def.tintRGB[3])
		else nil
	local smallRect = RealV7SpriteCache.applySprite(self._furniSprite, "furni_small", spriteBase .. "_small", tintColor)
	if smallRect ~= nil then
		local sw = smallRect.w
		local sh = smallRect.h
		self._furniSprite.Size = UDim2.fromOffset(sw, sh)
		local px = math.round(SPRITE_BASE_CX - sw * 0.5)
		local py = math.max(0, SPRITE_BASE_Y - sh + (if def.isRug then 7 else 2))
		self._furniSprite.Position = UDim2.fromOffset(px, py)
		self._furniSprite.Visible = true
	else
		local key = resolvePreviewSpriteKey(spriteBase, data.dir, data.state)
		local rect = RealV7SpriteCache.applySprite(self._furniSprite, "furni", key, tintColor)
		if rect ~= nil then
			local maxW = 52
			local maxH = 44
			local scale = math.min(1.0, maxW / math.max(1, rect.w), maxH / math.max(1, rect.h))
			local sw = math.max(16, math.round(rect.w * scale))
			local sh = math.max(16, math.round(rect.h * scale))
			self._furniSprite.Size = UDim2.fromOffset(sw, sh)
			local px = math.round(SPRITE_BASE_CX - sw * 0.5)
			local py = math.max(0, SPRITE_BASE_Y - sh + 2)
			self._furniSprite.Position = UDim2.fromOffset(px, py)
			self._furniSprite.Visible = true
		else
			self._furniSprite.Visible = false
		end
	end

	-- Hide all buttons initially; pack ONLY applicable buttons tightly on the bottom row with ZERO gaps!
	self._pickupBtn.Visible = false
	self._rotateBtn.Visible = false
	self._moveBtn.Visible = false
	self._useBtn.Visible = false
	setPillText(self._useBtn, "Use")

	local isInteractive = (
		def.interactionType == "dispenser"
		or def.interactionType == "dice"
		or def.interactionType == "gate"
		or def.interactionType == "teleport"
		or (def.interactionType ~= "none" and def.interactionType ~= "roller" and def.stateCount > 1)
	)

	-- If the furni does NOT belong to you (`canModify == false`), show ZERO buttons at all!
	local visibleBtns: { { btn: TextButton, w: number } } = {}
	if canModify then
		table.insert(visibleBtns, { btn = self._pickupBtn, w = PICKUP_W })
		if #def.allowedDirs > 1 then
			table.insert(visibleBtns, { btn = self._rotateBtn, w = ROTATE_W })
		end
		table.insert(visibleBtns, { btn = self._moveBtn, w = MOVE_W })
		if isInteractive then
			table.insert(visibleBtns, { btn = self._useBtn, w = USE_W })
		end
	end

	if #visibleBtns > 0 then
		local totalW = 0
		for i, entry in visibleBtns do
			totalW += entry.w
			if i > 1 then
				totalW += BTN_GAP
			end
		end
		local cursorX = RIGHT_EDGE - totalW
		for _, entry in visibleBtns do
			entry.btn.Size = UDim2.fromOffset(entry.w, 20)
			entry.btn.Position = UDim2.fromOffset(cursorX, BOTTOM_ROW_Y)
			entry.btn.Visible = true
			cursorX += entry.w + BTN_GAP
		end
		-- Standard position with bottom-row buttons sitting 4px above the 54px toolbar
		self._frame.Position = UDim2.new(1, -(STAND_W + 8), 1, -(STAND_H + 54))
	else
		-- No buttons shown: tuck pedestal + nameplate neatly down above the 54px toolbar (no dead void!)
		self._frame.Position = UDim2.new(1, -(STAND_W + 8), 1, -(78 + 54))
	end

	self._frame.Visible = true
end

function FurniStand.refreshIfShowing(self: StandState, data: any, canModify: boolean)
	if self._frame.Visible and self._selectedItemId == data.itemId then
		FurniStand.showFurni(self, data, canModify)
	end
end

function FurniStand.getSelectedItemId(self: StandState): string?
	return self._selectedItemId
end

function FurniStand.hide(self: StandState)
	self._selectedItemId = nil
	self._currentData = nil
	self._frame.Visible = false
end

function FurniStand.destroy(self: StandState)
	self._frame:Destroy()
end

return FurniStand
