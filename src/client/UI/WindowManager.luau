--!strict
--[[
	WindowManager.luau
	Authentic 2005-2006 Habbo Hotel V7-V9 Shockwave floating window manager.
	- Standard windows match hh_interface.cst `habbo_full.window` 1:1:
	  +4px 30% drop shadow, #6794A7 steel-blue outer border with 1px pixel bevel,
	  real dotted titlebar grille (grid_tl / grid_tm / grid_tr), centered #6794A7 title pill
	  with #EEEEEE text, real 13x13 button.close.up/down [X], and crisp inset content box.
	- `createCustomWindow` allows exact 1:1 shaped Sulake windows (Leather Purse, Yellow PDA
	  Console, Spiral-Bound Catalogue, Giant Hand) to participate in focus, drag & clamping.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Shared = ReplicatedStorage:WaitForChild("Shared")

local WindowLayoutLogic = require(Shared.UI.WindowLayoutLogic)
local ClassicTheme = require(script.Parent.ClassicTheme)
local RealV7SpriteCache = require(script.Parent.Parent.Render.RealV7SpriteCache)
local VolterText = require(script.Parent.Parent.Render.VolterText)

export type WindowHandle = {
	id: string,
	root: Frame,
	body: Frame,
	titleLabel: TextLabel,
	show: (self: WindowHandle) -> (),
	hide: (self: WindowHandle) -> (),
	toggle: (self: WindowHandle) -> (),
	isVisible: (self: WindowHandle) -> boolean,
	setTitle: (self: WindowHandle, title: string) -> (),
	focus: (self: WindowHandle) -> (),
	attachDragHandle: (self: WindowHandle, dragArea: GuiObject) -> (),
}

export type ManagedWindow = WindowHandle

type InternalWindow = {
	id: string,
	root: Frame,
	titleBar: Frame?,
	titlePill: Frame?,
	titleLabel: TextLabel,
	body: Frame,
	width: number,
	height: number,
	isCustom: boolean,
	onClose: (() -> ())?,
}

type ManagerState = {
	_parent: GuiObject,
	_layout: WindowLayoutLogic.WindowLayoutInstance,
	_windows: { [string]: InternalWindow },
	_dragging: {
		win: InternalWindow,
		startMouseX: number,
		startMouseY: number,
		startPosX: number,
		startPosY: number,
	}?,
	_connections: { RBXScriptConnection },
}

export type WindowManagerInstance = {
	createWindow: (
		self: WindowManagerInstance,
		id: string,
		title: string,
		width: number,
		height: number,
		initialX: number,
		initialY: number,
		onClose: (() -> ())?,
		customContent: boolean?
	) -> WindowHandle,
	createCustomWindow: (
		self: WindowManagerInstance,
		id: string,
		width: number,
		height: number,
		initialX: number,
		initialY: number,
		onClose: (() -> ())?
	) -> WindowHandle,
	focusWindow: (self: WindowManagerInstance, id: string) -> (),
	closeTopWindow: (self: WindowManagerInstance) -> boolean,
	clampAllToViewport: (self: WindowManagerInstance) -> (),
	hideAll: (self: WindowManagerInstance) -> (),
	destroy: (self: WindowManagerInstance) -> (),
}

local WindowManager = {}
WindowManager.__index = WindowManager

local TITLE_BAR_H = 24
local FRAME_PAD = 6

local function resolveZOffset(inst: Instance, stopRoot: Instance): number
	local cur: Instance? = inst
	while cur ~= nil do
		local off = cur:GetAttribute("ZOffset")
		if type(off) == "number" then
			return off
		end
		if cur == stopRoot then
			break
		end
		cur = cur.Parent
	end
	return 2
end

local function applyRecursiveZ(root: Instance, baseZ: number, stopRoot: Instance?)
	local boundRoot = stopRoot or root
	if root:IsA("GuiObject") then
		root.ZIndex = baseZ + resolveZOffset(root, boundRoot)
	end
	for _, desc in root:GetDescendants() do
		if desc:IsA("GuiObject") then
			desc.ZIndex = baseZ + resolveZOffset(desc, boundRoot)
		end
	end
end

local function refreshZOrder(self: ManagerState)
	for id, win in self._windows do
		local rect = self._layout:getWindow(id)
		local z = if rect ~= nil then rect.zBase else 601000
		applyRecursiveZ(win.root, z)
		if not win.isCustom and win.titlePill ~= nil then
			-- hh_interface.cst habbo_full.window fixes window_title #bgColor: "#6794A7" unconditionally
			win.titlePill.BackgroundColor3 = ClassicTheme.Colors.TitleBarBg
		end
	end
end

function WindowManager.new(parent: GuiObject, _baseZ: number?): WindowManagerInstance
	local self: ManagerState = {
		_parent = parent,
		_layout = WindowLayoutLogic.new(),
		_windows = {},
		_dragging = nil,
		_connections = {},
	}

	table.insert(
		self._connections,
		UserInputService.InputChanged:Connect(function(input: InputObject)
			if self._dragging == nil then
				return
			end
			if
				input.UserInputType ~= Enum.UserInputType.MouseMovement
				and input.UserInputType ~= Enum.UserInputType.Touch
			then
				return
			end
			local drag = self._dragging
			local dx = input.Position.X - drag.startMouseX
			local dy = input.Position.Y - drag.startMouseY
			local vp = self._parent.AbsoluteSize
			local cx, cy = self._layout:moveWindow(
				drag.win.id,
				drag.startPosX + dx,
				drag.startPosY + dy,
				vp.X,
				vp.Y
			)
			drag.win.root.Position = UDim2.fromOffset(cx, cy)
		end)
	)

	table.insert(
		self._connections,
		UserInputService.InputEnded:Connect(function(input: InputObject)
			if
				input.UserInputType == Enum.UserInputType.MouseButton1
				or input.UserInputType == Enum.UserInputType.Touch
			then
				self._dragging = nil
			end
		end)
	)

	setmetatable(self :: any, WindowManager)
	return (self :: any) :: WindowManagerInstance
end

function WindowManager.clampAllToViewport(self: ManagerState)
	local vp = self._parent.AbsoluteSize
	if vp.X <= 0 or vp.Y <= 0 then
		return
	end
	self._layout:clampAllToViewport(vp.X, vp.Y)
	for id, win in self._windows do
		local rect = self._layout:getWindow(id)
		if rect ~= nil then
			win.root.Position = UDim2.fromOffset(rect.x, rect.y)
		end
	end
end

function WindowManager.focusWindow(self: ManagerState, id: string)
	self._layout:bringToFront(id)
	refreshZOrder(self)
end

local function buildHandle(self: ManagerState, managed: InternalWindow): WindowHandle
	local id = managed.id
	local root = managed.root
	local width = managed.width
	local height = managed.height

	local function bindDrag(dragArea: GuiObject)
		dragArea.Active = true
		dragArea.InputBegan:Connect(function(input: InputObject)
			if
				input.UserInputType == Enum.UserInputType.MouseButton1
				or input.UserInputType == Enum.UserInputType.Touch
			then
				WindowManager.focusWindow(self, id)
				self._dragging = {
					win = managed,
					startMouseX = input.Position.X,
					startMouseY = input.Position.Y,
					startPosX = root.Position.X.Offset,
					startPosY = root.Position.Y.Offset,
				}
			end
		end)
	end

	local function getBaseZ(): number
		local rect = self._layout:getWindow(id)
		return if rect ~= nil then rect.zBase else 601000
	end

	local function bindDescendantZ(desc: Instance)
		if desc:IsA("GuiObject") then
			applyRecursiveZ(desc, getBaseZ(), root)
			desc:GetAttributeChangedSignal("ZOffset"):Connect(function()
				applyRecursiveZ(desc, getBaseZ(), root)
			end)
		end
	end

	for _, existing in root:GetDescendants() do
		bindDescendantZ(existing)
	end
	root.DescendantAdded:Connect(bindDescendantZ)
	applyRecursiveZ(root, getBaseZ(), root)

	root.InputBegan:Connect(function(input: InputObject)
		if
			input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch
		then
			WindowManager.focusWindow(self, id)
		end
	end)

	local handle: WindowHandle = {
		id = id,
		root = root,
		body = managed.body,
		titleLabel = managed.titleLabel,
		show = function(_self: WindowHandle)
			local vp = self._parent.AbsoluteSize
			local cx, cy = self._layout:moveWindow(
				id,
				root.Position.X.Offset,
				root.Position.Y.Offset,
				math.max(vp.X, width + 32),
				math.max(vp.Y, height + 80)
			)
			root.Position = UDim2.fromOffset(cx, cy)
			root.Visible = true
			self._layout:setVisible(id, true)
			refreshZOrder(self)
		end,
		hide = function(_self: WindowHandle)
			root.Visible = false
			self._layout:setVisible(id, false)
			refreshZOrder(self)
		end,
		toggle = function(h: WindowHandle)
			if root.Visible then
				h:hide()
			else
				h:show()
			end
		end,
		isVisible = function(_self: WindowHandle): boolean
			return root.Visible
		end,
		setTitle = function(_self: WindowHandle, newTitle: string)
			managed.titleLabel.Text = newTitle
			if managed.titlePill ~= nil then
				local measuredW = VolterText.measureText(newTitle, true, 1)
				local pillW = math.clamp(measuredW + 14, 36, math.max(80, width - 64))
				managed.titlePill.Size = UDim2.fromOffset(pillW, 15)
				managed.titlePill.Position = UDim2.fromOffset(math.floor((width - pillW) / 2), 5)
			end
		end,
		focus = function(_self: WindowHandle)
			WindowManager.focusWindow(self, id)
		end,
		attachDragHandle = function(_self: WindowHandle, dragArea: GuiObject)
			bindDrag(dragArea)
		end,
	}

	return handle
end

function WindowManager.createWindow(
	self: ManagerState,
	id: string,
	title: string,
	width: number,
	height: number,
	initialX: number,
	initialY: number,
	onClose: (() -> ())?,
	customContent: boolean?
): WindowHandle
	-- Authentic habbo_full.window transparent root hosting TRUE 9-slice steel-blue stepped-pixel chrome!
	local root = Instance.new("Frame")
	root.Name = "Win_" .. id
	root.Size = UDim2.fromOffset(width, height)
	root.Position = UDim2.fromOffset(initialX, initialY)
	root.BackgroundTransparency = 1
	root.BorderSizePixel = 0
	root.Active = true
	root.Visible = false
	root:SetAttribute("ZOffset", 1)
	root.Parent = self._parent

	-- Authentic +4px 30% rounded drop shadow (`shadow_tr`, `shadow_bl`, `shadow_br` + edges, habbo_full.window)
	local shRight = Instance.new("Frame")
	shRight.Name = "ShadowR"
	shRight.Size = UDim2.new(0, 6, 1, -14)
	shRight.Position = UDim2.new(1, -2, 0, 12)
	shRight.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
	shRight.BackgroundTransparency = 0.70
	shRight.BorderSizePixel = 0
	shRight:SetAttribute("ZOffset", 0)
	shRight.Parent = root

	local shBot = Instance.new("Frame")
	shBot.Name = "ShadowB"
	shBot.Size = UDim2.new(1, -14, 0, 6)
	shBot.Position = UDim2.new(0, 12, 1, -2)
	shBot.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
	shBot.BackgroundTransparency = 0.70
	shBot.BorderSizePixel = 0
	shBot:SetAttribute("ZOffset", 0)
	shBot.Parent = root

	local function addShadowCorner(cName: string, key: string, pos: UDim2)
		local img = Instance.new("ImageLabel")
		img.Name = cName
		img.Size = UDim2.fromOffset(11, 11)
		img.Position = pos
		img.BackgroundTransparency = 1
		img.ImageTransparency = 0.70
		img:SetAttribute("ZOffset", 0)
		RealV7SpriteCache.applySprite(img, "ui_chrome", key)
		img.Parent = root
	end
	addShadowCorner("ShTR", "shadow_tr", UDim2.new(1, -7, 0, 4))
	addShadowCorner("ShBL", "shadow_bl", UDim2.new(0, 4, 1, -7))
	addShadowCorner("ShBR", "shadow_br", UDim2.new(1, -7, 1, -7))

	-- EXACT 9-slice `window.*` stepped-pixel rounded steel-blue shell (hh_interface.cst `habbo_full.window`!)
	local function addShellSlice(sName: string, key: string, sz: UDim2, pos: UDim2, stretch: boolean)
		local img = Instance.new("ImageLabel")
		img.Name = sName
		img.Size = sz
		img.Position = pos
		img.BackgroundTransparency = 1
		img:SetAttribute("ZOffset", 1)
		RealV7SpriteCache.applySprite(img, "ui_chrome", key)
		if stretch then
			img.ScaleType = Enum.ScaleType.Stretch
		end
		img.Parent = root
	end
	addShellSlice("WinTL", "win_tl", UDim2.fromOffset(11, 11), UDim2.fromOffset(1, 1), false)
	addShellSlice("WinTM", "win_tm", UDim2.new(1, -24, 0, 12), UDim2.fromOffset(12, 0), true)
	addShellSlice("WinTR", "win_tr", UDim2.fromOffset(11, 11), UDim2.new(1, -12, 0, 1), false)
	addShellSlice("WinML", "win_ml", UDim2.new(0, 12, 1, -24), UDim2.fromOffset(0, 12), true)
	addShellSlice("WinMM", "win_mm", UDim2.new(1, -24, 1, -24), UDim2.fromOffset(12, 12), true)
	addShellSlice("WinMR", "win_mr", UDim2.new(0, 12, 1, -24), UDim2.new(1, -12, 0, 12), true)
	addShellSlice("WinBL", "win_bl", UDim2.fromOffset(11, 11), UDim2.new(0, 1, 1, -12), false)
	addShellSlice("WinBM", "win_bm", UDim2.new(1, -24, 0, 12), UDim2.new(0, 12, 1, -12), true)
	addShellSlice("WinBR", "win_br", UDim2.fromOffset(11, 11), UDim2.new(1, -12, 1, -12), false)

	-- Title Bar with hh_interface.cst habbo_full.window dotted grille (`grid.top.*` at y=4)
	local titleBar = Instance.new("Frame")
	titleBar.Name = "TitleBar"
	titleBar.Size = UDim2.new(1, 0, 0, TITLE_BAR_H)
	titleBar.Position = UDim2.fromOffset(0, 0)
	titleBar.BackgroundTransparency = 1
	titleBar.BorderSizePixel = 0
	titleBar.Active = true
	titleBar:SetAttribute("ZOffset", 2)
	titleBar.Parent = root

	local gridL = Instance.new("ImageLabel")
	gridL.Name = "GridLeft"
	gridL.Size = UDim2.fromOffset(16, 17)
	gridL.Position = UDim2.fromOffset(3, 4)
	gridL.BackgroundTransparency = 1
	gridL:SetAttribute("ZOffset", 3)
	RealV7SpriteCache.applySprite(gridL, "ui_chrome", "grid_tl")
	gridL.Parent = titleBar

	-- Tiled white dot grille (`grid_tm_tile`, NEVER stretched)
	local rawMidW = math.max(2, width - 39)
	local evenMidW = rawMidW - (rawMidW % 2)
	local tileRect = RealV7SpriteCache.getRect("ui_chrome", "grid_tm_tile")
	local gridM = Instance.new("ImageLabel")
	gridM.Name = "GridMid"
	gridM.Size = UDim2.fromOffset(evenMidW, 17)
	gridM.Position = UDim2.fromOffset(19, 4)
	gridM.BackgroundTransparency = 1
	gridM:SetAttribute("ZOffset", 3)
	if tileRect ~= nil then
		RealV7SpriteCache.applyAtlasRect(gridM, "ui_chrome", tileRect.x, tileRect.y, math.min(evenMidW, tileRect.w), 17)
	else
		RealV7SpriteCache.applySprite(gridM, "ui_chrome", "grid_tm")
	end
	gridM.Parent = titleBar

	local gridR = Instance.new("ImageLabel")
	gridR.Name = "GridRight"
	gridR.Size = UDim2.fromOffset(17, 17)
	gridR.Position = UDim2.fromOffset(19 + evenMidW, 4)
	gridR.BackgroundTransparency = 1
	gridR:SetAttribute("ZOffset", 3)
	RealV7SpriteCache.applySprite(gridR, "ui_chrome", "grid_tr")
	gridR.Parent = titleBar

	-- Centered #6794A7 title pill over the dotted grille (measured via Volter Bold glyph width)
	local measuredTitleW = VolterText.measureText(title, true, 1)
	local pillW = math.clamp(measuredTitleW + 14, 36, math.max(80, width - 64))
	local titlePill = Instance.new("Frame")
	titlePill.Name = "TitlePill"
	titlePill.Size = UDim2.fromOffset(pillW, 15)
	titlePill.Position = UDim2.fromOffset(math.floor((width - pillW) / 2), 5)
	titlePill.BackgroundColor3 = ClassicTheme.Colors.TitleBarBg
	titlePill.BorderSizePixel = 0
	titlePill:SetAttribute("ZOffset", 4)
	titlePill.Parent = titleBar

	local titleLabel = ClassicTheme.createLabel(
		titlePill,
		"TitleLabel",
		title,
		UDim2.fromScale(1, 1),
		UDim2.fromOffset(0, 0),
		9,
		true,
		ClassicTheme.Colors.TitleText,
		Enum.TextXAlignment.Center
	)
	titleLabel:SetAttribute("ZOffset", 5)

	-- 13x13 hh_interface.cst button.close.up/down [X] at (w-25, 6)
	local closeBtn = Instance.new("TextButton")
	closeBtn.Name = "CloseBtn"
	closeBtn.Text = ""
	closeBtn.Size = UDim2.fromOffset(15, 15)
	closeBtn.Position = UDim2.new(1, -26, 0, 5)
	closeBtn.BackgroundTransparency = 1
	closeBtn.BorderSizePixel = 0
	closeBtn:SetAttribute("ZOffset", 6)
	closeBtn.Parent = titleBar

	local closeImg = Instance.new("ImageLabel")
	closeImg.Name = "CloseSprite"
	closeImg.Size = UDim2.fromOffset(13, 13)
	closeImg.Position = UDim2.fromOffset(1, 1)
	closeImg.BackgroundTransparency = 1
	closeImg:SetAttribute("ZOffset", 7)
	RealV7SpriteCache.applySprite(closeImg, "ui_chrome", "btn_close_up")
	closeImg.Parent = closeBtn

	closeBtn.MouseButton1Down:Connect(function()
		RealV7SpriteCache.applySprite(closeImg, "ui_chrome", "btn_close_down")
	end)
	closeBtn.MouseButton1Up:Connect(function()
		RealV7SpriteCache.applySprite(closeImg, "ui_chrome", "btn_close_up")
	end)
	closeBtn.MouseLeave:Connect(function()
		RealV7SpriteCache.applySprite(closeImg, "ui_chrome", "btn_close_up")
	end)

	-- Inset rounded 9-slice content container inside steel-blue border (habbo_full.window `content.*`)
	local contentWell = if customContent then root else ClassicTheme.createContentBox(
		root,
		"ContentWell",
		UDim2.new(1, -(FRAME_PAD * 2), 1, -(TITLE_BAR_H + FRAME_PAD + 3)),
		UDim2.fromOffset(FRAME_PAD, TITLE_BAR_H + 1),
		ClassicTheme.Colors.WindowBg,
		2
	)

	local body = Instance.new("Frame")
	body.Name = "Body"
	body.Size = UDim2.new(1, -8, 1, -8)
	if customContent then
		body.Size = UDim2.fromOffset(width - 2 * FRAME_PAD - 8, height - TITLE_BAR_H - FRAME_PAD - 11)
		body.Position = UDim2.fromOffset(FRAME_PAD + 4, TITLE_BAR_H + 5)
	else
		body.Position = UDim2.fromOffset(4, 4)
	end
	body.BackgroundTransparency = 1
	body.BorderSizePixel = 0
	body:SetAttribute("ZOffset", 4)
	body.Parent = contentWell

	local managed: InternalWindow = {
		id = id,
		root = root,
		titleBar = titleBar,
		titlePill = titlePill,
		titleLabel = titleLabel,
		body = body,
		width = width,
		height = height,
		isCustom = false,
		onClose = onClose,
	}
	self._windows[id] = managed
	self._layout:register(id, initialX, initialY, width, height)

	local handle = buildHandle(self, managed)
	handle:attachDragHandle(titleBar)

	closeBtn.MouseButton1Click:Connect(function()
		handle:hide()
		if managed.onClose ~= nil then
			managed.onClose()
		end
	end)

	return handle
end

function WindowManager.createCustomWindow(
	self: ManagerState,
	id: string,
	width: number,
	height: number,
	initialX: number,
	initialY: number,
	onClose: (() -> ())?
): WindowHandle
	local root = Instance.new("Frame")
	root.Name = "Win_" .. id
	root.Size = UDim2.fromOffset(width, height)
	root.Position = UDim2.fromOffset(initialX, initialY)
	root.BackgroundTransparency = 1
	root.BorderSizePixel = 0
	root.Active = true
	root.Visible = false
	root:SetAttribute("ZOffset", 1)
	root.Parent = self._parent

	local body = Instance.new("Frame")
	body.Name = "Body"
	body.Size = UDim2.fromScale(1, 1)
	body.Position = UDim2.fromOffset(0, 0)
	body.BackgroundTransparency = 1
	body.BorderSizePixel = 0
	body:SetAttribute("ZOffset", 2)
	body.Parent = root

	local dummyTitle = Instance.new("TextLabel")
	dummyTitle.Name = "HiddenTitle"
	dummyTitle.Visible = false
	dummyTitle.Parent = root

	local managed: InternalWindow = {
		id = id,
		root = root,
		titleBar = nil,
		titlePill = nil,
		titleLabel = dummyTitle,
		body = body,
		width = width,
		height = height,
		isCustom = true,
		onClose = onClose,
	}
	self._windows[id] = managed
	self._layout:register(id, initialX, initialY, width, height)

	return buildHandle(self, managed)
end

function WindowManager.closeTopWindow(self: ManagerState): boolean
	local topId = self._layout:getTopVisibleWindowId()
	if topId == nil then
		return false
	end
	local win = self._windows[topId]
	if win == nil or not win.root.Visible then
		return false
	end
	win.root.Visible = false
	self._layout:setVisible(topId, false)
	if win.onClose ~= nil then
		win.onClose()
	end
	refreshZOrder(self)
	return true
end

function WindowManager.hideAll(self: ManagerState)
	for id, win in self._windows do
		win.root.Visible = false
		self._layout:setVisible(id, false)
	end
end

function WindowManager.destroy(self: ManagerState)
	for _, conn in self._connections do
		conn:Disconnect()
	end
	table.clear(self._connections)
	for _, win in self._windows do
		win.root:Destroy()
	end
	table.clear(self._windows)
end

return WindowManager
