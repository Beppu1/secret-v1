--!strict
--[[
	HandWindow.luau
	100% Authentic 1:1 2005-2006 Habbo Hotel Giant Hand Inventory
	(exact artwork, 9 palm registration coordinates, 3 rounded pill buttons & diagonal 2:1
	 pop-out/retract animation from Sulake's hh_room.cst `room_hand_2`/`room_hand_3` +
	 hh_room_utils `Container Hand Class.ls`).
	- Anchored flush to the TOP-RIGHT corner (`AnchorPoint = (1, 0), Position = (1, 0, 0, 0)`)
	  inside a `ClipsDescendants = true` emergence viewport — NEVER drifts or gets clamped!
	- Smooth diagonal 2:1 isometric pop-out animation matching Sulake's exact `pAnimLocs`
	  deceleration curve: (-54,27), (-42,21), (-36,18), (-28,14), (-22,11), (-18,9), (-12,6), (-10,5), (-8,4)
	  (total travel `(+230, -115)` -> `(0, 0)`), unfolding from `room_hand` into `room_hand_open`
	  mid-emergence, then revealing palm items and popping in `[<<<]`, `[>>>]`, `[Close]`!
	- Exact 9 isometric diamond palm slots (`#EEEEEE` markers from `habbo_hand.visual`):
	  single-click any furni directly on the palm to place it in the room!
	- Exact pixel-art rounded pill buttons (`hand_btn_prev`, `hand_btn_next`, `hand_btn_close`):
	  disabled pagination buttons render at exact 50% transparency (`ImageTransparency = 0.50`).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")

local FurniCatalog = require(Shared.Furniture.FurniCatalog)
local RoomStyles = require(Shared.Config.RoomStyles)
local ClassicTheme = require(script.Parent.ClassicTheme)
local RealV7SpriteCache = require(script.Parent.Parent.Render.RealV7SpriteCache)

export type HandCallbacks = {
	onStartPlace: (itemId: string, defId: string) -> (),
	onOpenCatalog: (() -> ())?,
	onVisibilityChanged: ((isOpen: boolean) -> ())?,
}

export type HandWindowInstance = {
	root: Frame,
	setItems: (self: HandWindowInstance, items: { any }) -> (),
	toggle: (self: HandWindowInstance) -> (),
	show: (self: HandWindowInstance) -> (),
	hide: (self: HandWindowInstance) -> (),
	isOpen: (self: HandWindowInstance) -> boolean,
	getAnimProgress: (self: HandWindowInstance) -> number,
	update: (self: HandWindowInstance, dt: number) -> (),
	destroy: (self: HandWindowInstance) -> (),
}

type AnimMode = "closed" | "opening" | "open" | "closing"

type SlotWidget = {
	btn: TextButton,
	sprite: ImageLabel,
	baseX: number,
	baseY: number,
	spriteY: number,
	itemId: string?,
	defId: string?,
}

type HandState = {
	root: Frame,
	_slideFrame: Frame,
	_handArt: ImageLabel,
	_itemsLayer: Frame,
	_buttonsLayer: Frame,
	_prevBtn: TextButton,
	_prevImg: ImageLabel,
	_nextBtn: TextButton,
	_nextImg: ImageLabel,
	_closeBtn: TextButton,
	_closeImg: ImageLabel,
	_hoverPill: Frame,
	_hoverLabel: TextLabel,
	_callbacks: HandCallbacks,
	_items: { any },
	_page: number,
	_slots: { SlotWidget },
	_animMode: AnimMode,
	_animProgress: number,
	_usingOpenSprite: boolean,
}

local HandWindow = {}
HandWindow.__index = HandWindow

local HAND_W = 297
local HAND_H = 178
local SLOTS_PER_PAGE = 9
local ANIM_DURATION = 0.28 -- Crisp ~9-frame Shockwave pop-out/retract duration
local BASE_Z = 920000

-- Exact cumulative offset keyframes from Sulake `Container Hand Class.ls`:
-- pAnimLocs = [[-54,27],[-42,21],[-36,18],[-28,14],[-22,11],[-18,9],[-12,6],[-10,5],[-8,4]]
-- Total start offset = (+230, -115) -> slides diagonally down-left (-2x, +1y) to (0, 0)!
local ANIM_KEYFRAMES: { { number } } = {
	{ 230, -115 }, -- t = 0/9 (tucked off-screen top-right)
	{ 176, -88 },  -- t = 1/9 (-54, +27)
	{ 134, -67 },  -- t = 2/9 (-42, +21)
	{ 98, -49 },   -- t = 3/9 (-36, +18)
	{ 70, -35 },   -- t = 4/9 (-28, +14)
	{ 48, -24 },   -- t = 5/9 (-22, +11)
	{ 30, -15 },   -- t = 6/9 (-18, +9)
	{ 18, -9 },    -- t = 7/9 (-12, +6)
	{ 8, -4 },     -- t = 8/9 (-10, +5)
	{ 0, 0 },      -- t = 9/9 (-8, +4) -> resting flush top-right!
}

-- Exact 9 isometric 3x3 diamond palm slot centers extracted from Sulake `habbo_hand.visual`
-- (`#EEEEEE` single-pixel registration markers inside the 297x178 open palm), ordered back-to-front!
local PALM_SLOTS: { { number } } = {
	{ 154, 47 },  -- slot 1: back-top
	{ 132, 61 },  -- slot 2: mid-back-left
	{ 186, 63 },  -- slot 3: mid-back-right
	{ 112, 77 },  -- slot 4: front-left
	{ 161, 80 },  -- slot 5: center palm
	{ 218, 79 },  -- slot 6: right palm
	{ 141, 96 },  -- slot 7: mid-front-left
	{ 190, 97 },  -- slot 8: mid-front-right
	{ 165, 112 }, -- slot 9: front-bottom palm
}

-- Sample Sulake's exact 9-step ease-out diagonal 2:1 curve smoothly for any progress in [0, 1]
local function sampleAnimOffset(progress: number): (number, number)
	local p = math.clamp(progress, 0, 1)
	local scaled = p * (#ANIM_KEYFRAMES - 1)
	local idx = math.floor(scaled) + 1
	if idx >= #ANIM_KEYFRAMES then
		return 0, 0
	end
	local frac = scaled - (idx - 1)
	local a = ANIM_KEYFRAMES[idx]
	local b = ANIM_KEYFRAMES[idx + 1]
	local ox = math.round(a[1] + (b[1] - a[1]) * frac)
	local oy = math.round(a[2] + (b[2] - a[2]) * frac)
	return ox, oy
end

-- Selects the most recognizable front-facing 3/4 isometric sprite for display in the Giant Hand palm
local function resolveHandSpriteKey(defId: string): string
	for _, tryDir in { 2, 4, 0, 6 } do
		local key = string.format("%s_%d_0", defId, tryDir)
		if RealV7SpriteCache.getRect("furni", key) ~= nil then
			return key
		end
	end
	return defId .. "_0_0"
end

local function applyFurniOnPalm(slot: SlotWidget, defId: string)
	-- 1. Primary: Official 1:1 Sulake hh_furni_small.cst hand icon (ALL icons <= 32x33px!)
	-- Rendered at EXACT 1:1 native pixel dimensions with Shockwave Ink-41 color tinting!
	local def = FurniCatalog.get(defId)
	local spriteBase = if def ~= nil then FurniCatalog.getSpriteId(def) else defId
	local tintRGB = if def ~= nil then FurniCatalog.getTintRGB(def) else nil
	local tintColor: Color3? = if tintRGB ~= nil
		then Color3.fromRGB(tintRGB[1], tintRGB[2], tintRGB[3])
		else nil

	local smallKey = spriteBase .. "_small"
	local rect = RealV7SpriteCache.applySprite(slot.sprite, "furni_small", smallKey, tintColor)
	if rect ~= nil then
		local sw = rect.w
		local sh = rect.h
		slot.sprite.Size = UDim2.fromOffset(sw, sh)
		local sx = math.floor((44 - sw) * 0.5)
		local sy = math.max(0, 38 - sh)
		slot.spriteY = sy
		slot.sprite.Position = UDim2.fromOffset(sx, sy)
		slot.sprite.Visible = true
		return
	end

	-- 2. Fallback: full room sprite (only for any future custom item without a _small icon)
	local key = resolveHandSpriteKey(spriteBase)
	local fbRect = RealV7SpriteCache.applySprite(slot.sprite, "furni", key, tintColor)
	if fbRect ~= nil then
		local maxW = 36
		local maxH = 34
		local scale = math.min(1.0, maxW / math.max(1, fbRect.w), maxH / math.max(1, fbRect.h))
		local sw = math.max(16, math.round(fbRect.w * scale))
		local sh = math.max(14, math.round(fbRect.h * scale))
		slot.sprite.Size = UDim2.fromOffset(sw, sh)
		local sx = math.floor((44 - sw) * 0.5)
		local sy = math.max(0, 38 - sh)
		slot.spriteY = sy
		slot.sprite.Position = UDim2.fromOffset(sx, sy)
		slot.sprite.Visible = true
	else
		slot.sprite.Visible = false
	end
end

local function applyStyleOnPalm(slot: SlotWidget, info: RoomStyles.HandStyleDisplayInfo)
	local spriteKey = if info.kind == "wall" then "hand_wallpaper_icon" else "hand_floor_icon"
	local tint = Color3.fromRGB(info.rgb[1], info.rgb[2], info.rgb[3])
	local rect = RealV7SpriteCache.applySprite(slot.sprite, "room_arch", spriteKey, tint)
	if rect ~= nil then
		local sw = rect.w
		local sh = rect.h
		slot.sprite.Size = UDim2.fromOffset(sw, sh)
		local sx = math.floor((44 - sw) * 0.5)
		local sy = math.max(0, 38 - sh)
		slot.spriteY = sy
		slot.sprite.Position = UDim2.fromOffset(sx, sy)
		slot.sprite.Visible = true
	else
		slot.sprite.Visible = false
	end
end

local function applyHandPose(self: HandState, openPose: boolean)
	if self._usingOpenSprite == openPose then
		return
	end
	self._usingOpenSprite = openPose
	if openPose then
		RealV7SpriteCache.applySprite(self._handArt, "ui_chrome", "room_hand_open")
		self._handArt.Size = UDim2.fromOffset(HAND_W, HAND_H)
		self._handArt.Position = UDim2.fromOffset(0, 0)
	else
		-- Mid-emergence unfolding frame (`room_hand_2` from hh_room.cst) aligned to exact wrist diagonal!
		RealV7SpriteCache.applySprite(self._handArt, "ui_chrome", "room_hand")
		self._handArt.Size = UDim2.fromOffset(337, 176)
		self._handArt.Position = UDim2.fromOffset(-12, -24)
	end
end

local function applyAnimFrame(self: HandState)
	local ox, oy = sampleAnimOffset(self._animProgress)
	self._slideFrame.Position = UDim2.fromOffset(ox, oy)

	-- Authentic 3-stage Shockwave hand unfolding: folded -> open palm -> items appear -> buttons pop in!
	applyHandPose(self, self._animProgress >= 0.45)
	self._itemsLayer.Visible = (self._animProgress >= 0.62)
	self._buttonsLayer.Visible = (self._animMode == "open" and self._animProgress >= 1)
end

local function refreshPaginationButtons(self: HandState)
	local totalPages = math.max(1, math.ceil(#self._items / SLOTS_PER_PAGE))
	local canPrev = (self._page > 1)
	local canNext = (self._page < totalPages)

	-- Exact 50% Shockwave `blend = 50` transparency when disabled (grey on black, cream on peach!)
	self._prevBtn.Active = canPrev
	self._prevImg.ImageTransparency = if canPrev then 0 else 0.50

	self._nextBtn.Active = canNext
	self._nextImg.ImageTransparency = if canNext then 0 else 0.50
end

local function refreshGrid(self: HandState)
	local totalPages = math.max(1, math.ceil(#self._items / SLOTS_PER_PAGE))
	if self._page > totalPages then
		self._page = totalPages
	end
	if self._page < 1 then
		self._page = 1
	end

	local startIdx = (self._page - 1) * SLOTS_PER_PAGE + 1
	for i = 1, SLOTS_PER_PAGE do
		local slot = self._slots[i]
		local item = self._items[startIdx + i - 1]
		if item ~= nil then
			local def = FurniCatalog.get(item.defId)
			slot.itemId = item.itemId
			slot.defId = item.defId
			if def ~= nil then
				applyFurniOnPalm(slot, def.defId)
			else
				local styleInfo = RoomStyles.getHandStyleDisplayInfo(item.defId)
				if styleInfo ~= nil then
					applyStyleOnPalm(slot, styleInfo)
				else
					slot.sprite.Visible = false
				end
			end
			slot.btn.Visible = true
		else
			slot.itemId = nil
			slot.defId = nil
			slot.sprite.Visible = false
			slot.btn.Visible = false
		end
	end

	refreshPaginationButtons(self)
end

local function bindPixelPillPress(btn: TextButton, img: ImageLabel, baseY: number)
	btn.MouseButton1Down:Connect(function()
		if btn.Active then
			img.Position = UDim2.fromOffset(0, 1)
		end
	end)
	local function release()
		img.Position = UDim2.fromOffset(0, baseY)
	end
	btn.MouseButton1Up:Connect(release)
	btn.MouseLeave:Connect(release)
end

function HandWindow.new(parent: GuiObject, callbacks: HandCallbacks): HandWindowInstance
	-- Flush TOP-RIGHT emergence viewport (`297x178`, exact 1:1 image-9 & image-10!)
	local root = Instance.new("Frame")
	root.Name = "Win_hand"
	root.Size = UDim2.fromOffset(HAND_W, HAND_H)
	root.AnchorPoint = Vector2.new(1, 0)
	root.Position = UDim2.new(1, 0, 0, 0)
	root.BackgroundTransparency = 1
	root.BorderSizePixel = 0
	root.ClipsDescendants = true
	root.Active = false
	root.Visible = false
	root.ZIndex = BASE_Z
	root.Parent = parent

	-- Animated sliding arm container (moves diagonally along exact 2:1 Sulake pAnimLocs!)
	local slideFrame = Instance.new("Frame")
	slideFrame.Name = "HandSlideFrame"
	slideFrame.Size = UDim2.fromOffset(HAND_W, HAND_H)
	slideFrame.Position = UDim2.fromOffset(230, -115)
	slideFrame.BackgroundTransparency = 1
	slideFrame.BorderSizePixel = 0
	slideFrame.Active = false
	slideFrame.ZIndex = BASE_Z + 1
	slideFrame.Parent = root

	-- 100% lossless 1:1 Habbo Giant Hand pixel art (`room_hand_open` 297x178 / `room_hand` unfold frame)
	local handArt = Instance.new("ImageLabel")
	handArt.Name = "GiantHandSprite"
	handArt.Size = UDim2.fromOffset(HAND_W, HAND_H)
	handArt.Position = UDim2.fromOffset(0, 0)
	handArt.BackgroundTransparency = 1
	handArt.ResampleMode = Enum.ResamplerMode.Pixelated
	handArt.Active = false
	handArt.ZIndex = BASE_Z + 2
	RealV7SpriteCache.applySprite(handArt, "ui_chrome", "room_hand_open")
	handArt.Parent = slideFrame

	-- Palm items layer (moves seamlessly with the sliding hand!)
	local itemsLayer = Instance.new("Frame")
	itemsLayer.Name = "PalmItemsLayer"
	itemsLayer.Size = UDim2.fromOffset(HAND_W, HAND_H)
	itemsLayer.Position = UDim2.fromOffset(0, 0)
	itemsLayer.BackgroundTransparency = 1
	itemsLayer.BorderSizePixel = 0
	itemsLayer.Active = false
	itemsLayer.Visible = false
	itemsLayer.ZIndex = BASE_Z + 5
	itemsLayer.Parent = slideFrame

	local slots: { SlotWidget } = {}
	for idx = 1, SLOTS_PER_PAGE do
		local pt = PALM_SLOTS[idx]
		-- Center hitbox (44x44) so furni feet rest squarely on Sulake's exact `(pt[1], pt[2])` palm dot
		-- with generous headroom below the `<<<` / `>>>` navigation buttons!
		local bx = pt[1] - 22
		local by = pt[2] - 34

		local btn = Instance.new("TextButton")
		btn.Name = "Slot_" .. tostring(idx)
		btn.Text = ""
		btn.Size = UDim2.fromOffset(44, 44)
		btn.Position = UDim2.fromOffset(bx, by)
		btn.BackgroundTransparency = 1
		btn.BorderSizePixel = 0
		btn.AutoButtonColor = false
		btn.Visible = false
		btn.ZIndex = BASE_Z + 10 + idx
		btn.Parent = itemsLayer

		local sprite = Instance.new("ImageLabel")
		sprite.Name = "FurniSprite"
		sprite.BackgroundTransparency = 1
		sprite.ScaleType = Enum.ScaleType.Stretch
		sprite.ResampleMode = Enum.ResamplerMode.Pixelated
		sprite.Visible = false
		sprite.ZIndex = BASE_Z + 10 + idx
		sprite.Parent = btn

		table.insert(slots, {
			btn = btn,
			sprite = sprite,
			baseX = bx,
			baseY = by,
			spriteY = 0,
			itemId = nil,
			defId = nil,
		})
	end

	-- Crisp floating mini dark pill showing the hovered furni's name (hidden until hovering a palm item)
	local hoverPill = Instance.new("Frame")
	hoverPill.Name = "HandHoverPill"
	hoverPill.Size = UDim2.fromOffset(148, 18)
	hoverPill.Position = UDim2.fromOffset(8, HAND_H - 24)
	hoverPill.BackgroundColor3 = Color3.fromRGB(56, 56, 56)
	hoverPill.BackgroundTransparency = 0.14
	hoverPill.BorderSizePixel = 0
	hoverPill.Visible = false
	hoverPill.ZIndex = BASE_Z + 35
	hoverPill.Parent = root


	local hpStroke = Instance.new("UIStroke")
	hpStroke.Color = Color3.fromRGB(255, 255, 255)
	hpStroke.Thickness = 1
	hpStroke.Parent = hoverPill

	local hoverLabel = ClassicTheme.createLabel(
		hoverPill,
		"HoverName",
		"",
		UDim2.new(1, -12, 1, 0),
		UDim2.fromOffset(6, 0),
		10,
		true,
		Color3.fromRGB(255, 255, 255),
		Enum.TextXAlignment.Center
	)
	hoverLabel.TextTruncate = Enum.TextTruncate.AtEnd
	hoverLabel.ZIndex = BASE_Z + 36

	-- =========================================================================
	-- EXACT 1:1 `habbo_hand_buttons.window` PIXEL-ART PILL BUTTONS (image-10.png!)
	-- Appears cleanly once the Giant Hand finishes popping out; hides immediately on Close!
	--   [<<<]  (29x17) at (93, 6)
	--   [>>>]  (29x17) at (143, 6)
	--   [Close](42x17) at (213, 5)
	-- =========================================================================
	local buttonsLayer = Instance.new("Frame")
	buttonsLayer.Name = "HandButtonsLayer"
	buttonsLayer.Size = UDim2.fromOffset(HAND_W, 28)
	buttonsLayer.Position = UDim2.fromOffset(0, 0)
	buttonsLayer.BackgroundTransparency = 1
	buttonsLayer.BorderSizePixel = 0
	buttonsLayer.Active = false
	buttonsLayer.Visible = false
	buttonsLayer.ZIndex = BASE_Z + 30
	buttonsLayer.Parent = root

	local function makeHandPill(name: string, spriteKey: string, w: number, h: number, x: number, y: number): (TextButton, ImageLabel)
		local btn = Instance.new("TextButton")
		btn.Name = name
		btn.Text = ""
		btn.Size = UDim2.fromOffset(w, h)
		btn.Position = UDim2.fromOffset(x, y)
		btn.BackgroundTransparency = 1
		btn.BorderSizePixel = 0
		btn.AutoButtonColor = false
		btn.ZIndex = BASE_Z + 31
		btn.Parent = buttonsLayer

		local img = Instance.new("ImageLabel")
		img.Name = "PillSprite"
		img.Size = UDim2.fromOffset(w, h)
		img.Position = UDim2.fromOffset(0, 0)
		img.BackgroundTransparency = 1
		img.ResampleMode = Enum.ResamplerMode.Pixelated
		img.ZIndex = BASE_Z + 32
		RealV7SpriteCache.applySprite(img, "ui_chrome", spriteKey)
		img.Parent = btn

		bindPixelPillPress(btn, img, 0)
		return btn, img
	end

	local prevBtn, prevImg = makeHandPill("PrevPage", "hand_btn_prev", 29, 17, 93, 6)
	local nextBtn, nextImg = makeHandPill("NextPage", "hand_btn_next", 29, 17, 143, 6)
	local closeBtn, closeImg = makeHandPill("CloseHandBtn", "hand_btn_close", 42, 17, 213, 5)

	local self: HandState = {
		root = root,
		_slideFrame = slideFrame,
		_handArt = handArt,
		_itemsLayer = itemsLayer,
		_buttonsLayer = buttonsLayer,
		_prevBtn = prevBtn,
		_prevImg = prevImg,
		_nextBtn = nextBtn,
		_nextImg = nextImg,
		_closeBtn = closeBtn,
		_closeImg = closeImg,
		_hoverPill = hoverPill,
		_hoverLabel = hoverLabel,
		_callbacks = callbacks,
		_items = {},
		_page = 1,
		_slots = slots,
		_animMode = "closed",
		_animProgress = 0,
		_usingOpenSprite = true,
	}

	-- Authentic 1:1 Habbo Hand interaction: single-click any item on the palm to place it immediately!
	for _, slot in slots do
		slot.btn.MouseEnter:Connect(function()
			if slot.sprite.Visible and slot.defId ~= nil then
				slot.sprite.Position = UDim2.fromOffset(slot.sprite.Position.X.Offset, math.max(0, slot.spriteY - 3))
				local def = FurniCatalog.get(slot.defId)
				if def ~= nil then
					hoverLabel.Text = def.name
					hoverPill.Visible = true
				else
					local styleInfo = RoomStyles.getHandStyleDisplayInfo(slot.defId)
					if styleInfo ~= nil then
						hoverLabel.Text = styleInfo.name
						hoverPill.Visible = true
					end
				end
			end
		end)
		slot.btn.MouseLeave:Connect(function()
			if slot.sprite.Visible then
				slot.sprite.Position = UDim2.fromOffset(slot.sprite.Position.X.Offset, slot.spriteY)
			end
			hoverPill.Visible = false
		end)
		slot.btn.MouseButton1Click:Connect(function()
			if slot.itemId == nil or slot.defId == nil then
				return
			end
			hoverPill.Visible = false
			callbacks.onStartPlace(slot.itemId, slot.defId)
		end)
	end

	prevBtn.MouseButton1Click:Connect(function()
		if self._page > 1 then
			self._page -= 1
			refreshGrid(self)
		end
	end)

	nextBtn.MouseButton1Click:Connect(function()
		local totalPages = math.max(1, math.ceil(#self._items / SLOTS_PER_PAGE))
		if self._page < totalPages then
			self._page += 1
			refreshGrid(self)
		end
	end)

	closeBtn.MouseButton1Click:Connect(function()
		HandWindow.hide(self)
	end)

	setmetatable(self :: any, HandWindow)
	refreshGrid(self)
	applyAnimFrame(self)
	return (self :: any) :: HandWindowInstance
end

function HandWindow.setItems(self: HandState, items: { any })
	self._items = items
	refreshGrid(self)
end

function HandWindow.show(self: HandState)
	if self._animMode == "open" or self._animMode == "opening" then
		return
	end
	self.root.Visible = true
	self._animMode = "opening"
	applyAnimFrame(self)
	if self._callbacks.onVisibilityChanged ~= nil then
		self._callbacks.onVisibilityChanged(true)
	end
end

function HandWindow.hide(self: HandState)
	if self._animMode == "closed" or self._animMode == "closing" then
		return
	end
	-- Authentic Sulake behavior: immediately hide buttons on Close, then smoothly retract arm!
	self._buttonsLayer.Visible = false
	self._hoverPill.Visible = false
	self._animMode = "closing"
	if self._callbacks.onVisibilityChanged ~= nil then
		self._callbacks.onVisibilityChanged(false)
	end
end

function HandWindow.toggle(self: HandState)
	if self._animMode == "open" or self._animMode == "opening" then
		HandWindow.hide(self)
	else
		HandWindow.show(self)
	end
end

function HandWindow.isOpen(self: HandState): boolean
	return self._animMode == "open" or self._animMode == "opening"
end

function HandWindow.getAnimProgress(self: HandState): number
	return self._animProgress
end

function HandWindow.update(self: HandState, dt: number)
	if self._animMode == "opening" then
		local step = math.clamp(dt, 0, 0.08) / ANIM_DURATION
		self._animProgress = math.min(1, self._animProgress + step)
		if self._animProgress >= 1 then
			self._animProgress = 1
			self._animMode = "open"
		end
		applyAnimFrame(self)
	elseif self._animMode == "closing" then
		local step = math.clamp(dt, 0, 0.08) / ANIM_DURATION
		self._animProgress = math.max(0, self._animProgress - step)
		applyAnimFrame(self)
		if self._animProgress <= 0 then
			self._animProgress = 0
			self._animMode = "closed"
			self.root.Visible = false
		end
	end
end

function HandWindow.destroy(self: HandState)
	self.root:Destroy()
end

return HandWindow
