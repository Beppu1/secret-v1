--!strict
--[[
	TradeWindow.luau
	Authentic 2005 Habbo Hotel v7 Safe Trader Window (Milestone 4).
	- Side-by-side 3x2 (6-slot) offer boxes for Your Offer & Partner's Offer
	- Renders real V7 Shockwave furni bitmaps via RealV7SpriteCache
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
	toggleHandItem: (self: TradeWindowInstance, itemId: string) -> (),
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
	_agreement: TextLabel,
	_partnerHeader: TextLabel,
	_myCheckImg: ImageLabel,
	_partnerCheckImg: ImageLabel,
	_mySlots: { TextButton },
	_partnerSlots: { Frame },
	_statusLabel: TextLabel,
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
		else
			local fbRect = RealV7SpriteCache.applySprite(img, "furni", spriteBase .. "_2_0", tintColor)
			if fbRect == nil then
				fbRect = RealV7SpriteCache.applySprite(img, "furni", spriteBase .. "_0_0", tintColor)
			end
			if fbRect ~= nil then
				local scale = math.min(1.0, 34 / math.max(1, fbRect.w), 34 / math.max(1, fbRect.h))
				local sw = math.max(1, math.round(fbRect.w * scale))
				local sh = math.max(1, math.round(fbRect.h * scale))
				img.Size = UDim2.fromOffset(sw, sh)
			else
				img.Visible = false
			end
		end
	end
	-- Clip oversized originals symmetrically, with no fractional resizing of small sprites.
	img.Position = UDim2.fromOffset(math.floor((34 - img.Size.X.Offset) / 2), math.floor((34 - img.Size.Y.Offset) / 2))
	img.Parent = parent
end

local function clearSlot(parent: Instance)
	for _, c in parent:GetChildren() do
		if c.Name == "Thumb" or c.Name == "Label" then
			c:Destroy()
		end
	end
end

function TradeWindow.toggleHandItem(self: TradeWindowState, itemId: string)
	if self._myOfferIds[itemId] then
		self._callbacks.onRemoveItem(itemId)
	else
		self._callbacks.onAddItem(itemId)
	end
end

function TradeWindow.new(wm: WindowManager.WindowManagerInstance, callbacks: TradeCallbacks): TradeWindowInstance
	local win = wm:createWindow("trade", "Habbo Safe Trader", 373, 231, 100, 86, function()
		callbacks.onCancel()
	end, true)
	local body = win.body

	ClassicTheme.addDialogArt(body, "trade_panel", 353, 190)
	local function caption(name: string, text: string, x: number, y: number, width: number): TextLabel
		local label = ClassicTheme.createLabel(body, name, text, UDim2.fromOffset(width, 10), UDim2.fromOffset(x, y), 9, true)
		label:SetAttribute("ZOffset", 6)
		return label
	end
	local function check(name: string, x: number): ImageLabel
		local image = Instance.new("ImageLabel")
		image.Name = name
		image.Size = UDim2.fromOffset(12, 12)
		image.Position = UDim2.fromOffset(x, 146)
		image.BackgroundTransparency = 1
		image:SetAttribute("ZOffset", 6)
		RealV7SpriteCache.applySprite(image, "controls", "trade_check_off")
		image.Parent = body
		return image
	end
	caption("MyHdr", "You offer", 185, 11, 148)
	local partnerHeader = caption("PartnerHdr", "Partner offers", 20, 11, 148)
	local myCheckImg = check("MyCheck", 187)
	local partnerCheckImg = check("PartnerCheck", 21)
	local agreement = caption("PartnerAgreement", "Partner agrees", 36, 148, 138)
	caption("MyAgreement", "You agree", 203, 148, 126)

	-- 3x2 grids (6 slots per side)
	local mySlots: { TextButton } = {}
	local partnerSlots: { Frame } = {}

	for idx = 1, 6 do
		local col = (idx - 1) % 3
		local row = math.floor((idx - 1) / 3)
		local sx = 199 + col * 42
		local sy = 43 + row * 54

		local myBtn = Instance.new("TextButton")
		myBtn.Name = "MySlot_" .. tostring(idx)
		myBtn.Text = ""
		myBtn.Size = UDim2.fromOffset(34, 34)
		myBtn.Position = UDim2.fromOffset(sx, sy)
		myBtn.BackgroundTransparency = 1
		myBtn.ClipsDescendants = true
		myBtn:SetAttribute("ZOffset", 5)
		myBtn.Parent = body
		mySlots[idx] = myBtn

		local pFrame = ClassicTheme.createPanel(
			body,
			"PartnerSlot_" .. tostring(idx),
			UDim2.fromOffset(34, 34),
			UDim2.fromOffset(32 + col * 42, sy),
			ClassicTheme.Colors.PanelInset
		)
		pFrame.BackgroundTransparency = 1
		pFrame.BorderSizePixel = 0
		pFrame.ClipsDescendants = true
		pFrame:SetAttribute("ZOffset", 5)
		partnerSlots[idx] = pFrame
	end

	local statusLabel = caption("Status", "", 21, 167, 247)
	local acceptBtn = Instance.new("TextButton")
	acceptBtn.Name = "AcceptBtn"
	acceptBtn.Text = ""
	acceptBtn.BackgroundTransparency = 1
	acceptBtn.Size = UDim2.fromOffset(142, 14)
	acceptBtn.Position = UDim2.fromOffset(187, 146)
	acceptBtn:SetAttribute("ZOffset", 7)
	acceptBtn.Parent = body
	local cancelBtn = ClassicTheme.createButton(body, "CancelBtn", "Cancel", UDim2.fromOffset(60, 18), UDim2.fromOffset(281, 163))
	cancelBtn:SetAttribute("ZOffset", 6)

	local self: TradeWindowState = {
		_win = win,
		_callbacks = callbacks,
		_agreement = agreement,
		_partnerHeader = partnerHeader,
		_myCheckImg = myCheckImg,
		_partnerCheckImg = partnerCheckImg,
		_mySlots = mySlots,
		_partnerSlots = partnerSlots,
		_statusLabel = statusLabel,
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

	self._partnerHeader.Text = partnerName .. " offers"
	self._agreement.Text = partnerName .. " agrees"

	RealV7SpriteCache.applySprite(self._myCheckImg, "controls", if norm.myAccepted then "trade_check_on" else "trade_check_off")
	RealV7SpriteCache.applySprite(self._partnerCheckImg, "controls", if norm.partnerAccepted then "trade_check_on" else "trade_check_off")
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

	self._statusLabel.Text = if norm.reason ~= nil and norm.reason ~= ""
		then norm.reason
		elseif norm.myAccepted then "Waiting for " .. partnerName .. " to accept..."
		else "Click items in your Hand to offer them."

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
