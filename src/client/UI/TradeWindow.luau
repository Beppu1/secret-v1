--!strict
--[[
	TradeWindow.luau
	Authentic 2005 Habbo Hotel v7 Safe Trader Window (Milestone 4).
	- Side-by-side 3x2 (6-slot) offer boxes for Your Offer & Partner's Offer
	- Renders real V7 Shockwave furni bitmaps via RealV7SpriteCache
	- Quick "Offer from Hand" shelf so you can add Hand items directly into the trade
	- Real hh_room.cst checkbox_on / checkbox_off acceptance indicators
	- Single-phase Accept: both sides accept and trade completes
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")

local FurniCatalog = require(Shared.Furniture.FurniCatalog)
local RoomStyles = require(Shared.Config.RoomStyles)
local WindowManager = require(script.Parent.WindowManager)
local ClassicTheme = require(script.Parent.ClassicTheme)
local RealV7SpriteCache = require(script.Parent.Parent.Render.RealV7SpriteCache)

export type TradeCallbacks = {
	onAddItem: (itemId: string) -> (),
	onRemoveItem: (itemId: string) -> (),
	onToggleAccept: () -> (),
	onCancel: () -> (),
}

export type TradeWindowInstance = {
	setHandItems: (self: TradeWindowInstance, items: { any }) -> (),
	updateTradeState: (self: TradeWindowInstance, packet: any) -> (),
	step: (self: TradeWindowInstance, nowSec: number) -> (),
	isOpen: (self: TradeWindowInstance) -> boolean,
	close: (self: TradeWindowInstance) -> (),
	destroy: (self: TradeWindowInstance) -> (),
}

type NormalizedTradeState = {
	state: string,
	partnerName: string,
	myItems: { any },
	partnerItems: { any },
	myAccepted: boolean,
	partnerAccepted: boolean,
	reason: string?,
}

type TradeWindowState = {
	_win: WindowManager.WindowHandle,
	_callbacks: TradeCallbacks,
	_myHeader: TextLabel,
	_partnerHeader: TextLabel,
	_myCheckImg: ImageLabel,
	_partnerCheckImg: ImageLabel,
	_mySlots: { TextButton },
	_partnerSlots: { Frame },
	_handScroll: ScrollingFrame,
	_statusLabel: TextLabel,
	_acceptBtn: TextButton,
	_handItems: { any },
	_myOfferIds: { [string]: boolean },
	_lastPacket: NormalizedTradeState?,
}

local TradeWindow = {}
TradeWindow.__index = TradeWindow

-- Normalize BOTH canonical TradeService payloads (`phase`, `selfSide`, `partnerSide`, `secondsRemaining`, `reason`)
-- and flat legacy payloads (`state`, `myItems`, `partnerItems`, `partnerName`, ...) into one consistent view model.
local function normalizeTradePacket(packet: any): NormalizedTradeState
	local selfSide = if type(packet.selfSide) == "table" then packet.selfSide else nil
	local partnerSide = if type(packet.partnerSide) == "table" then packet.partnerSide else nil

	local rawState = packet.phase
	if type(rawState) ~= "string" then
		rawState = packet.state
	end
	if type(rawState) ~= "string" then
		rawState = if packet.active == true then "open" else "cancelled"
	end

	local myItems = if selfSide ~= nil and type(selfSide.items) == "table"
		then selfSide.items
		elseif type(packet.myItems) == "table" then packet.myItems
		else {}
	local partnerItems = if partnerSide ~= nil and type(partnerSide.items) == "table"
		then partnerSide.items
		elseif type(packet.partnerItems) == "table" then packet.partnerItems
		else {}
	local partnerName = if partnerSide ~= nil and type(partnerSide.name) == "string" and partnerSide.name ~= ""
		then partnerSide.name
		elseif type(packet.partnerName) == "string" and packet.partnerName ~= "" then packet.partnerName
		else "Partner"
	local myAccepted = if selfSide ~= nil then (selfSide.accepted == true) else (packet.myAccepted == true)
	local partnerAccepted = if partnerSide ~= nil then (partnerSide.accepted == true) else (packet.partnerAccepted == true)
	local reason = if type(packet.reason) == "string"
		then packet.reason
		elseif type(packet.cancelReason) == "string" then packet.cancelReason
		else nil

	return {
		state = tostring(rawState),
		partnerName = partnerName,
		myItems = myItems,
		partnerItems = partnerItems,
		myAccepted = myAccepted,
		partnerAccepted = partnerAccepted,
		reason = reason,
	}
end

local function applyFurniThumb(parent: Instance, defId: string, zOff: number?, dimmed: boolean?)
	local z = zOff or 6
	for _, c in parent:GetChildren() do
		if c.Name == "Thumb" or c.Name == "Label" then
			c:Destroy()
		end
	end
	local def = FurniCatalog.get(defId)
	local styleInfo = if def == nil then RoomStyles.getHandStyleDisplayInfo(defId) else nil
	local img = Instance.new("ImageLabel")
	img.Name = "Thumb"
	img.Size = UDim2.fromOffset(32, 32)
	img.Position = UDim2.fromOffset(10, 4)
	img.BackgroundTransparency = 1
	img.ResampleMode = Enum.ResamplerMode.Pixelated
	img.ImageTransparency = if dimmed then 0.40 else 0
	img:SetAttribute("ZOffset", z)

	if styleInfo ~= nil then
		local spriteKey = if styleInfo.kind == "wall" then "hand_wallpaper_icon" else "hand_floor_icon"
		local tint = Color3.fromRGB(styleInfo.rgb[1], styleInfo.rgb[2], styleInfo.rgb[3])
		local rect = RealV7SpriteCache.applySprite(img, "room_arch", spriteKey, tint)
		if rect ~= nil then
			img.Size = UDim2.fromOffset(rect.w, rect.h)
			img.Position = UDim2.fromOffset(math.floor((52 - rect.w) * 0.5), math.floor((38 - rect.h) * 0.5))
		end
	else
		-- Official hh_furni_small.cst (Safe Trader Class.ls:201 createItemImg + cropToFit) with spriteId & tintRGB!
		local spriteBase = if def ~= nil then FurniCatalog.getSpriteId(def) else defId
		local tintRGB = if def ~= nil then FurniCatalog.getTintRGB(def) else nil
		local tintColor: Color3? = if tintRGB ~= nil
			then Color3.fromRGB(tintRGB[1], tintRGB[2], tintRGB[3])
			else nil

		local smallRect = RealV7SpriteCache.applySprite(img, "furni_small", spriteBase .. "_small", tintColor)
		if smallRect ~= nil then
			img.Size = UDim2.fromOffset(smallRect.w, smallRect.h)
			img.Position = UDim2.fromOffset(
				math.floor((52 - smallRect.w) * 0.5),
				math.max(2, math.floor((38 - smallRect.h) * 0.5))
			)
		else
			local fbRect = RealV7SpriteCache.applySprite(img, "furni", spriteBase .. "_2_0", tintColor)
			if fbRect == nil then
				fbRect = RealV7SpriteCache.applySprite(img, "furni", spriteBase .. "_0_0", tintColor)
			end
			if fbRect ~= nil then
				local scale = math.min(1.0, 38 / math.max(1, fbRect.w), 34 / math.max(1, fbRect.h))
				local sw = math.max(14, math.round(fbRect.w * scale))
				local sh = math.max(12, math.round(fbRect.h * scale))
				img.Size = UDim2.fromOffset(sw, sh)
				img.Position = UDim2.fromOffset(math.floor((52 - sw) * 0.5), math.max(2, math.floor((38 - sh) * 0.5)))
			else
				img.Visible = false
			end
		end
	end
	img.Parent = parent

	local lbl = ClassicTheme.createLabel(
		parent,
		"Label",
		if def ~= nil then def.name elseif styleInfo ~= nil then styleInfo.name else defId,
		UDim2.new(1, -4, 0, 12),
		UDim2.new(0, 2, 1, -13),
		8,
		false,
		ClassicTheme.Colors.TextDark,
		Enum.TextXAlignment.Center
	)
	lbl.TextTruncate = Enum.TextTruncate.AtEnd
	lbl:SetAttribute("ZOffset", z + 1)
end

local function clearSlot(parent: Instance)
	for _, c in parent:GetChildren() do
		if c.Name == "Thumb" or c.Name == "Label" then
			c:Destroy()
		end
	end
end

local function rebuildHandShelf(self: TradeWindowState)
	for _, c in self._handScroll:GetChildren() do
		c:Destroy()
	end
	local x = 4
	for _, it in self._handItems do
		local itemId = tostring(it.itemId)
		local defId = tostring(it.defId)
		local offered = (self._myOfferIds[itemId] == true)
		local btn = ClassicTheme.createButton(
			self._handScroll,
			"Hand_" .. itemId,
			"",
			UDim2.fromOffset(52, 52),
			UDim2.fromOffset(x, 4),
			if offered then Color3.fromRGB(204, 224, 194) else ClassicTheme.Colors.PanelBg
		)
		btn:SetAttribute("ZOffset", 6)
		applyFurniThumb(btn, defId, 7, false)
		btn.MouseButton1Click:Connect(function()
			if offered then
				self._callbacks.onRemoveItem(itemId)
			else
				self._callbacks.onAddItem(itemId)
			end
		end)
		x += 56
	end
	self._handScroll.CanvasSize = UDim2.fromOffset(math.max(x + 4, 340), 0)
end

function TradeWindow.new(wm: WindowManager.WindowManagerInstance, callbacks: TradeCallbacks): TradeWindowInstance
	local win = wm:createWindow("trade", "Habbo Safe Trader", 388, 326, 240, 86, function()
		callbacks.onCancel()
	end)
	local body = win.body

	-- Left (Your Offer) + Right (Partner Offer) headers with real hh_room.cst checkboxes
	local myHeader = ClassicTheme.createLabel(body, "MyHdr", "Your Offer (0/6)", UDim2.fromOffset(146, 18), UDim2.fromOffset(10, 6), 11, true)
	myHeader:SetAttribute("ZOffset", 5)
	local myCheckImg = Instance.new("ImageLabel")
	myCheckImg.Size = UDim2.fromOffset(16, 16)
	myCheckImg.Position = UDim2.fromOffset(162, 6)
	myCheckImg.BackgroundTransparency = 1
	myCheckImg.ResampleMode = Enum.ResamplerMode.Pixelated
	myCheckImg:SetAttribute("ZOffset", 5)
	RealV7SpriteCache.applySprite(myCheckImg, "ui_chrome", "checkbox_off")
	myCheckImg.Parent = body

	local partnerHeader = ClassicTheme.createLabel(body, "PartnerHdr", "Partner (0/6)", UDim2.fromOffset(146, 18), UDim2.fromOffset(202, 6), 11, true)
	partnerHeader:SetAttribute("ZOffset", 5)
	local partnerCheckImg = Instance.new("ImageLabel")
	partnerCheckImg.Size = UDim2.fromOffset(16, 16)
	partnerCheckImg.Position = UDim2.fromOffset(358, 6)
	partnerCheckImg.BackgroundTransparency = 1
	partnerCheckImg.ResampleMode = Enum.ResamplerMode.Pixelated
	partnerCheckImg:SetAttribute("ZOffset", 5)
	RealV7SpriteCache.applySprite(partnerCheckImg, "ui_chrome", "checkbox_off")
	partnerCheckImg.Parent = body

	-- 3x2 grids (6 slots per side)
	local mySlots: { TextButton } = {}
	local partnerSlots: { Frame } = {}

	for idx = 1, 6 do
		local col = (idx - 1) % 3
		local row = math.floor((idx - 1) / 3)
		local sx = 10 + col * 56
		local sy = 28 + row * 58

		local myBtn = ClassicTheme.createButton(
			body,
			"MySlot_" .. tostring(idx),
			"",
			UDim2.fromOffset(52, 54),
			UDim2.fromOffset(sx, sy),
			ClassicTheme.Colors.PanelInset
		)
		myBtn:SetAttribute("ZOffset", 5)
		mySlots[idx] = myBtn

		local pFrame = ClassicTheme.createPanel(
			body,
			"PartnerSlot_" .. tostring(idx),
			UDim2.fromOffset(52, 54),
			UDim2.fromOffset(202 + col * 56, sy),
			ClassicTheme.Colors.PanelInset
		)
		pFrame:SetAttribute("ZOffset", 5)
		partnerSlots[idx] = pFrame
	end

	-- Status + Action buttons
	local statusLabel = ClassicTheme.createLabel(
		body,
		"Status",
		"Click items in your Hand below to add them to the trade.",
		UDim2.new(1, -20, 0, 16),
		UDim2.fromOffset(10, 150),
		10,
		true,
		ClassicTheme.Colors.BlueLink,
		Enum.TextXAlignment.Center
	)
	statusLabel:SetAttribute("ZOffset", 5)

	local acceptBtn = ClassicTheme.createButton(
		body,
		"AcceptBtn",
		"Accept Trade",
		UDim2.fromOffset(114, 26),
		UDim2.fromOffset(10, 172),
		ClassicTheme.Colors.GoldAccent
	)
	acceptBtn:SetAttribute("ZOffset", 5)
	local cancelBtn = ClassicTheme.createButton(
		body,
		"CancelBtn",
		"Cancel",
		UDim2.fromOffset(114, 26),
		UDim2.new(1, -124, 0, 172),
		ClassicTheme.Colors.ButtonBg
	)
	cancelBtn:SetAttribute("ZOffset", 5)

	-- Quick Hand Strip
	local handHdr = ClassicTheme.createLabel(
		body,
		"HandHdr",
		"Your Hand (click item to offer/remove):",
		UDim2.new(1, -20, 0, 14),
		UDim2.fromOffset(10, 206),
		10,
		true,
		ClassicTheme.Colors.TextMuted
	)
	handHdr:SetAttribute("ZOffset", 5)

	local handScroll = Instance.new("ScrollingFrame")
	handScroll.Name = "HandStrip"
	handScroll.Size = UDim2.new(1, -20, 0, 68)
	handScroll.Position = UDim2.fromOffset(10, 222)
	handScroll.BackgroundColor3 = ClassicTheme.Colors.PanelInset
	handScroll.BorderSizePixel = 1
	handScroll.BorderColor3 = ClassicTheme.Colors.BorderDark
	handScroll.ScrollBarThickness = 6
	handScroll.ScrollingDirection = Enum.ScrollingDirection.X
	handScroll.CanvasSize = UDim2.fromOffset(340, 0)
	handScroll:SetAttribute("ZOffset", 5)
	handScroll.Parent = body

	local self: TradeWindowState = {
		_win = win,
		_callbacks = callbacks,
		_myHeader = myHeader,
		_partnerHeader = partnerHeader,
		_myCheckImg = myCheckImg,
		_partnerCheckImg = partnerCheckImg,
		_mySlots = mySlots,
		_partnerSlots = partnerSlots,
		_handScroll = handScroll,
		_statusLabel = statusLabel,
		_acceptBtn = acceptBtn,
		_handItems = {},
		_myOfferIds = {},
		_lastPacket = nil,
	}
	setmetatable(self :: any, TradeWindow)

	for idx = 1, 6 do
		mySlots[idx].MouseButton1Click:Connect(function()
			local pkt = self._lastPacket
			if pkt ~= nil and type(pkt.myItems) == "table" and pkt.myItems[idx] ~= nil then
				self._callbacks.onRemoveItem(tostring(pkt.myItems[idx].itemId))
			end
		end)
	end

	acceptBtn.MouseButton1Click:Connect(function()
		self._callbacks.onToggleAccept()
	end)
	cancelBtn.MouseButton1Click:Connect(function()
		self._callbacks.onCancel()
	end)

	return (self :: any) :: TradeWindowInstance
end

function TradeWindow.setHandItems(self: TradeWindowState, items: { any })
	self._handItems = items
	if self._win:isVisible() then
		rebuildHandShelf(self)
	end
end

function TradeWindow.updateTradeState(self: TradeWindowState, packet: any)
	if type(packet) ~= "table" then
		return
	end
	local norm = normalizeTradePacket(packet)
	self._lastPacket = norm
	local state = norm.state
	if state == "cancelled" or state == "completed" then
		self._myOfferIds = {}
		self._win:hide()
		return
	end

	self._win:show()
	local myItems = norm.myItems
	local partnerItems = norm.partnerItems
	local partnerName = norm.partnerName

	self._myHeader.Text = string.format("Your Offer (%d/6)", #myItems)
	self._partnerHeader.Text = string.format("%s (%d/6)", partnerName, #partnerItems)

	RealV7SpriteCache.applySprite(self._myCheckImg, "ui_chrome", if norm.myAccepted then "checkbox_on" else "checkbox_off")
	RealV7SpriteCache.applySprite(self._partnerCheckImg, "ui_chrome", if norm.partnerAccepted then "checkbox_on" else "checkbox_off")
	-- Safe Trader Class.ls:118 partner checkbox is dimmed at 50% (tBlend=128) until partner agrees
	self._partnerCheckImg.ImageTransparency = if norm.partnerAccepted then 0 else 0.50

	self._myOfferIds = {}
	for i = 1, 6 do
		local it = myItems[i]
		if it ~= nil then
			self._myOfferIds[tostring(it.itemId)] = true
			-- Safe Trader Class.ls:256 blendLockedSlots dims your offered slots to 60% opacity when accepted
			applyFurniThumb(self._mySlots[i], tostring(it.defId), 6, norm.myAccepted)
		else
			clearSlot(self._mySlots[i])
		end

		local pit = partnerItems[i]
		if pit ~= nil then
			applyFurniThumb(self._partnerSlots[i], tostring(pit.defId), 6, false)
		else
			clearSlot(self._partnerSlots[i])
		end
	end

	self._acceptBtn.Text = if norm.myAccepted then "Unaccept" else "Accept Trade"
	self._acceptBtn.BackgroundColor3 = if norm.myAccepted
		then ClassicTheme.Colors.GreenOk
		else ClassicTheme.Colors.GoldAccent
	self._statusLabel.Text = if norm.reason ~= nil and norm.reason ~= ""
		then norm.reason
		elseif norm.myAccepted then "Waiting for " .. partnerName .. " to accept..."
		else "Add furni below, then click Accept Trade."

	rebuildHandShelf(self)
end

function TradeWindow.step(self: TradeWindowState, _nowSec: number)
end

function TradeWindow.isOpen(self: TradeWindowState): boolean
	return self._win:isVisible()
end

function TradeWindow.close(self: TradeWindowState)
	self._myOfferIds = {}
	self._lastPacket = nil
	self._win:hide()
end

function TradeWindow.destroy(self: TradeWindowState)
	self._win.root:Destroy()
end

return TradeWindow
