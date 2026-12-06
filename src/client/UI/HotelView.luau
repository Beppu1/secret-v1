--!strict
--[[
	HotelView.luau
	100% Authentic 1:1 Habbo Hotel View (exact pixel layout matching reference `image-11.png`
	& classic Shockwave `hh_entry_uk.cst` / `entry.visual`):
	- Pure-black 52px top letterbox band (`TopBlackBar`) with gold hotel spire tip poking above horizon
	- Full-width seamless sky band (`#84CCE8` left / `#6FAECA` right) with real Shockwave drifting pixel clouds
	- Exact aspect-preserving 720x434 Habbo UK isometric Hotel Tower, Gardens, Red Bus & Hedge Maze
	  anchored left so the entire tower, spire, and front red-awning entrance remain 100% uncropped
	  on every screen size (4:3, 16:9, 4K, Mobile)
	- Iconic flush top-left yellow diagonal HABBO HOTEL corner ribbon (`corner_element`, 182x168)
	  overlapping TopBlackBar & hotel sky
	- Exact 56px pure-black bottom dock (`HotelBlackBar`) with ALL 6 authentic functional elements:
	    1. Real layered V7 player avatar head portrait + Username + underlined `Update my Habbo ID >>` (opens Wardrobe)
	    2. Yellow Handheld Console PDA (`icon_console`) + live `N New Message(s)` / `N Friend Request(s)` (opens Console)
	    3. Leather Purse (`icon_purse`) + live `N Credits` / underlined `How to get?` (opens Purse)
	    4. Blue/Gold 4-Arrow Navigator icon (`icon_hotel`) (toggles Hotel Navigator)
	    5. Gold/Brown Habbo Club crest (`icon_hc`) + `Habbo Club` / `Join!` (opens Badges / HC)
	    6. Blue pixel Help `?` button (`icon_help`) (opens classic Habbo Help window)
	- Rendered cleanly at ZIndex = 550000..550020 (strictly BELOW WindowManager 601000+ so Navigator,
	  Console, Purse, Wardrobe, Badges, and Help float crisp & interactive on top of the Hotel View!)
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")

local FigureCodec = require(Shared.Avatar.FigureCodec)
local ClassicTheme = require("./ClassicTheme")
local RealV7SpriteCache = require("../Render/RealV7SpriteCache")

export type HotelViewCallbacks = {
	onOpenNavigator: () -> (),
	onOpenConsole: (() -> ())?,
	onOpenPurse: (() -> ())?,
	onOpenWardrobe: (() -> ())?,
	onOpenBadges: (() -> ())?,
	onOpenHelp: (() -> ())?,
}

export type HotelViewInstance = {
	setVisible: (self: HotelViewInstance, visible: boolean) -> (),
	playEntryAnimation: (self: HotelViewInstance) -> (),
	setHotelStats: (self: HotelViewInstance, totalUsers: number, roomCount: number) -> (),
	setPlayerInfo: (
		self: HotelViewInstance,
		name: string,
		motto: string?,
		credits: number?,
		unreadPMs: number?,
		friendRequests: number?
	) -> (),
	setAvatarLook: (self: HotelViewInstance, figure: string, gender: ("M" | "F")?) -> (),
	update: (self: HotelViewInstance, dt: number) -> (),
	destroy: (self: HotelViewInstance) -> (),
}

type CloudItem = {
	sprite: ImageLabel,
	side: "left" | "right",
	localX: number, -- Native scene pixels relative to container left edge (0 for left sky, SKY_SPLIT_X for right sky)
	baseY: number, -- Native y (relative to backdrop top) at localX == 0
	speedPx: number, -- Native horizontal drift pixels per second (dy = -0.5*dx left, +0.5*dx right)
	baseW: number,
	baseH: number,
}

type RoadSegment = {
	x0: number,
	y0: number,
	x1: number,
	y1: number,
	useRightEdgeX0: boolean?,
	useRightEdgeX1: boolean?,
	spriteKey: string,
	w: number,
	h: number,
}

type VehicleItem = {
	sprite: ImageLabel,
	segments: { RoadSegment },
	segIndex: number,
	t: number,
	speedPx: number, -- native backdrop pixels per second
	currentKey: string,
}

type HotelViewState = {
	_root: Frame,
	_sceneBand: Frame,
	_leftSky: Frame,
	_rightCloudClip: Frame,
	_bgArt: ImageLabel,
	_rightTiles: { ImageLabel },
	_flagsSprite: ImageLabel,
	_flagFrame: number,
	_flagAccum: number,
	_cornerRibbon: ImageLabel,
	_cornerShadow: ImageLabel,
	_blackBar: Frame,
	_shutterTop: Frame,
	_shutterBottom: Frame,
	_entryPhase: "idle" | "delay" | "shutter" | "sign",
	_entryElapsed: number,
	_entryTickAccum: number,
	_signY: number,
	_barSlideOffset: number,
	_headPortrait: Frame,
	_nameLabel: TextLabel,
	_missionLabel: TextLabel,
	_conIco: ImageLabel,
	_creditsLine: TextLabel,
	_msgLine1: TextLabel,
	_msgLine1Underline: Frame,
	_msgLine2: TextLabel,
	_msgLine2Underline: Frame,
	_hcLine2: TextLabel,
	_unreadPMs: number,
	_friendRequests: number,
	_msgFlashAccum: number,
	_msgFlashLit: boolean,
	_clouds: { CloudItem },
	_vehicles: { VehicleItem },
	_scale: number,
	_bgX: number,
	_bgY: number,
	_rightExitX: number,
	_lastFigure: string,
	_lastGender: "M" | "F",
}

local HotelView = {}
HotelView.__index = HotelView

local HV_Z = 550000 -- Strictly below InfoStand (580000) & WindowManager floating windows (601000+)!
local TOP_BAR_H = 54 -- hh_entry_uk.cst entry.visual `box_top` height = 54
local BOT_BAR_H = 54 -- hh_entry.cst entry_bar.window rect [0, 486, 720, 540] => height = 54
local BACKDROP_W = 720
local BACKDROP_H = 434
local RIGHT_EXT_W = 300
local SKY_SPLIT_X = 331 -- Exact x column where #84CCE8 left sky meets #6FAECA right sky

local WHITE = Color3.fromRGB(255, 255, 255)
local MSG_FLASH_SEC = 0.50 -- Entry Interface Class.ls: createTimeout(#flash_messenger_icon, 500, ...)
local TEMPO_HZ = 24 -- fuse_client.cst System Props: system.tempo = 24
local FLAG_STEP_SEC = 1 / 12 -- Entry Interface Class.ls `prepare`: pAnimUpdate toggles every frame (24Hz / 2 = 12Hz)
local FLAG_X = 53 -- entry.visual locH=63 - hotel_flags regPointX=10
local FLAG_Y = 173 -- entry.visual locV=390 - V_OFF(203) - hotel_flags regPointY=14
local FLAG_H = 14
local FLAG_KEYS: { string } = {
	"hotel_flags1",
	"hotel_flags2",
	"hotel_flags3",
	"hotel_flags4",
	"hotel_flags5",
	"hotel_flags6",
}
local FLAG_WIDTHS: { number } = { 20, 20, 20, 20, 18, 19 }
local SHADOW_REG_Y = 57 -- hh_entry_uk.cst corner_element_shadow regPointY = -57 => top-left y = signY + 57
local SHUTTER_DELAY_SEC = 0.50 -- Entry Interface Class.ls: me.delay(500, #addAnimTask, #openView)
local SHUTTER_OPEN_SEC = 0.50 -- Entry Interface Class.ls: pViewMaxTime = 500
local SIGN_START_Y = -150 -- entry.visual rect top = -150; animSign moves +30px/frame to 0
local SIGN_STEP_PX = 30
local BAR_START_OFFSET = 50 -- Entry Interface Class.ls: entry_bar.window created at y=535, moves -5px/frame to y=485
local BAR_STEP_PX = 5

local function rgbColor(t: { number }): Color3
	return Color3.fromRGB(t[1], t[2], t[3])
end

-- Renders ONLY the crisp front-facing (dir=3) Habbo V7 Avatar Head Portrait (NO torso/shirt box!)
local function populateHeadPortrait(box: Frame, figure: string, gender: "M" | "F")
	for _, ch in box:GetChildren() do
		ch:Destroy()
	end

	local decoded = FigureCodec.decode(figure)
		or FigureCodec.decode(if gender == "F" then FigureCodec.DEFAULT_FIGURE_F else FigureCodec.DEFAULT_FIGURE_M)
	if decoded == nil then
		return
	end

	local skin = rgbColor(FigureCodec.resolvePartRGB("hd", decoded.hd.colorId))
	local hair = rgbColor(FigureCodec.resolvePartRGB("hr", decoded.hr.colorId))
	local models = FigureCodec.resolvePartModels(figure, gender)

	local parts: { { key: string, tint: Color3?, zOff: number } } = {
		{ key = "std_hd_" .. models.hd .. "_3_0", tint = skin, zOff = 1 },
		{ key = "std_fc_001_3_0", tint = skin, zOff = 2 },
		{ key = "std_ey_" .. models.ey .. "_3_0", tint = nil, zOff = 3 },
		{ key = "std_hr_" .. models.hr .. "_3_0", tint = hair, zOff = 4 },
	}

	local anchorX = 19
	local anchorY = 72
	for _, p in parts do
		local img = Instance.new("ImageLabel")
		img.Name = "Head_" .. p.key
		img.BackgroundTransparency = 1
		img.BorderSizePixel = 0
		img.ResampleMode = Enum.ResamplerMode.Pixelated
		img.ZIndex = HV_Z + 8 + p.zOff
		local rect = RealV7SpriteCache.applySprite(img, "avatars", p.key, p.tint)
		if rect == nil then
			-- Fallback to base 001 model if variant missing
			local fallbackKey = string.gsub(p.key, "_%d%d%d_", "_001_")
			rect = RealV7SpriteCache.applySprite(img, "avatars", fallbackKey, p.tint)
		end
		if rect ~= nil then
			img.Size = UDim2.fromOffset(rect.w, rect.h)
			img.Position = UDim2.fromOffset(anchorX - rect.ax, anchorY - rect.ay)
			img.Parent = box
		else
			img:Destroy()
		end
	end
end

local function resolveSegEndpoints(self: HotelViewState, seg: RoadSegment): (number, number, number, number)
	local x0 = if seg.useRightEdgeX0 then self._rightExitX else seg.x0
	local x1 = if seg.useRightEdgeX1 then self._rightExitX else seg.x1
	return x0, seg.y0, x1, seg.y1
end

local function syncCloudTransform(self: HotelViewState, c: CloudItem)
	local s = self._scale
	local slope = if c.side == "left" then -0.5 else 0.5
	local nativeY = c.baseY + c.localX * slope
	c.sprite.Size = UDim2.fromOffset(c.baseW * s, c.baseH * s)
	c.sprite.Position = UDim2.fromOffset(
		math.floor(c.localX * s + 0.5),
		math.floor(self._bgY + nativeY * s + 0.5)
	)
end

local function syncVehicleTransform(self: HotelViewState, v: VehicleItem)
	local seg = v.segments[v.segIndex]
	if seg == nil then
		return
	end
	if v.currentKey ~= seg.spriteKey then
		v.currentKey = seg.spriteKey
		RealV7SpriteCache.applySprite(v.sprite, "hotel_view", seg.spriteKey)
	end
	local s = self._scale
	local x0, y0, x1, y1 = resolveSegEndpoints(self, seg)
	local nx = x0 + (x1 - x0) * v.t
	local ny = y0 + (y1 - y0) * v.t
	v.sprite.Size = UDim2.fromOffset(seg.w * s, seg.h * s)
	v.sprite.Position = UDim2.fromOffset(
		math.floor(self._bgX + (nx - seg.w * 0.5) * s + 0.5),
		math.floor(self._bgY + (ny - seg.h + 4) * s + 0.5)
	)
end

local function updateSceneLayout(self: HotelViewState)
	local abs = self._sceneBand.AbsoluteSize
	local sw = if abs ~= nil and abs.X > 0 then abs.X else 720
	local sh = if abs ~= nil and abs.Y > 0 then abs.Y else 434

	-- STRICT INTEGER PIXEL SCALE (1x on <=867px, 2x on 868..1301px, 3x on 1302px+)!
	-- Zero fractional nearest-neighbor stretching = razor-sharp 2:1 isometric Habbo pixel art!
	local scale = math.max(1, math.floor(sh / BACKDROP_H))
	local bgW = BACKDROP_W * scale
	local bgH = BACKDROP_H * scale
	local bgX = 0
	-- Anchor flush to bottom of SceneBand (right on top of HotelBlackBar) so road/maze never float!
	local bgY = math.floor(sh - bgH)

	self._scale = scale
	self._bgX = bgX
	self._bgY = bgY
	self._rightExitX = math.max(BACKDROP_W + 48, math.ceil(sw / scale) + 48)

	-- Exact sky color corner seam (#84CCE8 left / #6FAECA right) aligned to pixel 331 * scale
	-- Both sky containers clip descendants at the corner seam so left/right clouds never cross the isometric wall!
	local splitPx = SKY_SPLIT_X * scale
	self._leftSky.Size = UDim2.new(0, splitPx, 1, 0)
	self._leftSky.Position = UDim2.fromOffset(bgX, 0)

	self._rightCloudClip.Position = UDim2.fromOffset(bgX + splitPx, 0)
	self._rightCloudClip.Size = UDim2.new(1, -(bgX + splitPx), 1, 0)

	self._bgArt.Size = UDim2.fromOffset(bgW, bgH)
	self._bgArt.Position = UDim2.fromOffset(bgX, bgY)

	-- Seamless pixel-art isometric skyline/park/road extension tiles to fill wide viewports at exact integer scale
	local tileW = RIGHT_EXT_W * scale
	for i, tile in ipairs(self._rightTiles) do
		local tx = bgX + bgW + (i - 1) * tileW
		tile.Size = UDim2.fromOffset(tileW, bgH)
		tile.Position = UDim2.fromOffset(tx, bgY)
		tile.Visible = tx < sw
	end

	-- Keep clouds scaled crisply at integer pixel scale & locked to their 2:1 isometric sky wall
	for _, c in self._clouds do
		syncCloudTransform(self, c)
	end

	-- Keep animated vehicles locked to the exact isometric road lanes
	for _, v in self._vehicles do
		syncVehicleTransform(self, v)
	end

	-- Keep animated UK roof flags locked to exact entry.visual flagpole anchor (63-10, 390-203-14)
	local fw = FLAG_WIDTHS[self._flagFrame] or 20
	self._flagsSprite.Position = UDim2.fromOffset(bgX + FLAG_X * scale, bgY + FLAG_Y * scale)
	self._flagsSprite.Size = UDim2.fromOffset(fw * scale, FLAG_H * scale)
end

function HotelView.new(parent: Instance, callbacks: HotelViewCallbacks): HotelViewInstance
	-- Full-viewport Hotel View rooted in pure #000000 for seamless top & bottom Shockwave bars
	local root = Instance.new("Frame")
	root.Name = "HotelView"
	root.Size = UDim2.fromScale(1, 1)
	root.Position = UDim2.fromOffset(0, 0)
	root.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
	root.BorderSizePixel = 0
	root.ZIndex = HV_Z
	root.Parent = parent

	-- =========================================================================
	-- 1. AUTHENTIC 52PX PURE-BLACK TOP BAND (`image-11.png` exact!)
	-- =========================================================================
	local topBlackBar = Instance.new("Frame")
	topBlackBar.Name = "TopBlackBar"
	topBlackBar.Size = UDim2.new(1, 0, 0, TOP_BAR_H)
	topBlackBar.Position = UDim2.fromOffset(0, 0)
	topBlackBar.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
	topBlackBar.BorderSizePixel = 0
	topBlackBar.ZIndex = HV_Z + 4
	topBlackBar.Parent = root

	-- =========================================================================
	-- 2. MIDDLE HOTEL SCENE BAND (y=52 to 1,-56): SKY + CLOUDS + 720x434 BACKDROP
	-- =========================================================================
	local sceneBand = Instance.new("Frame")
	sceneBand.Name = "HotelSceneBand"
	sceneBand.Size = UDim2.new(1, 0, 1, -(TOP_BAR_H + BOT_BAR_H))
	sceneBand.Position = UDim2.fromOffset(0, TOP_BAR_H)
	sceneBand.BackgroundColor3 = Color3.fromRGB(111, 174, 202) -- Exact #6FAECA right sky continuation
	sceneBand.BorderSizePixel = 0
	sceneBand.ClipsDescendants = true
	sceneBand.ZIndex = HV_Z + 1
	sceneBand.Parent = root

	-- Left sky fill (#84CCE8) matching left half of hh_entry_uk backdrop up to exact pixel 331
	-- Clips left-wall isometric clouds cleanly at the x=331 sky corner seam!
	local leftSky = Instance.new("Frame")
	leftSky.Name = "LeftSkyFill"
	leftSky.Size = UDim2.new(0, SKY_SPLIT_X, 1, 0)
	leftSky.Position = UDim2.fromOffset(0, 0)
	leftSky.BackgroundColor3 = Color3.fromRGB(132, 204, 232)
	leftSky.BorderSizePixel = 0
	leftSky.ClipsDescendants = true
	leftSky.ZIndex = HV_Z + 1
	leftSky.Parent = sceneBand

	-- Right sky cloud clipping container (starts at x = SKY_SPLIT_X * scale, sits behind skyline!)
	local rightCloudClip = Instance.new("Frame")
	rightCloudClip.Name = "RightCloudClip"
	rightCloudClip.Size = UDim2.new(1, -SKY_SPLIT_X, 1, 0)
	rightCloudClip.Position = UDim2.fromOffset(SKY_SPLIT_X, 0)
	rightCloudClip.BackgroundTransparency = 1
	rightCloudClip.BorderSizePixel = 0
	rightCloudClip.ClipsDescendants = true
	rightCloudClip.ZIndex = HV_Z + 1
	rightCloudClip.Parent = sceneBand

	-- Real Shockwave drifting pixel-art clouds (`cloud_0/1/2`) drifting BEHIND the Hotel Tower & Skyline!
	-- Left clouds slant UP-RIGHT (dy = -0.5 * dx) inside LeftSkyFill; right clouds slant DOWN-RIGHT (dy = +0.5 * dx) inside RightCloudClip!
	local clouds: { CloudItem } = {}
	local cloudConfigs: { { spriteKey: string, side: "left" | "right", localX: number, baseY: number, speedPx: number } } = {
		{ spriteKey = "cloud_0_left",  side = "left",  localX = 48,  baseY = 82,  speedPx = 9.0 },
		{ spriteKey = "cloud_1_left",  side = "left",  localX = 240, baseY = 148, speedPx = 7.2 },
		{ spriteKey = "cloud_0_right", side = "right", localX = 95,  baseY = -12, speedPx = 10.5 },
		{ spriteKey = "cloud_2_right", side = "right", localX = 285, baseY = -58, speedPx = 7.8 },
		{ spriteKey = "cloud_0_right", side = "right", localX = 470, baseY = -182, speedPx = 9.2 },
	}
	for i, cfg in ipairs(cloudConfigs) do
		local cImg = Instance.new("ImageLabel")
		cImg.Name = "SkyCloud_" .. tostring(i)
		cImg.BackgroundTransparency = 1
		cImg.BorderSizePixel = 0
		cImg.ScaleType = Enum.ScaleType.Stretch
		cImg.ResampleMode = Enum.ResamplerMode.Pixelated
		cImg.ZIndex = HV_Z + 2
		local rect = RealV7SpriteCache.applySprite(cImg, "ui_chrome", cfg.spriteKey)
		local cw = if rect ~= nil then rect.w else 42
		local ch = if rect ~= nil then rect.h else 31
		cImg.Size = UDim2.fromOffset(cw, ch)
		cImg.Parent = if cfg.side == "left" then leftSky else rightCloudClip
		table.insert(clouds, {
			sprite = cImg,
			side = cfg.side,
			localX = cfg.localX,
			baseY = cfg.baseY,
			speedPx = cfg.speedPx,
			baseW = cw,
			baseH = ch,
		})
	end

	-- REAL 720x434 October 2005 Habbo UK Isometric Hotel View artwork (transparent sky so clouds drift BEHIND the Hotel!)
	local bgArt = Instance.new("ImageLabel")
	bgArt.Name = "HabboUKBackdrop"
	bgArt.Size = UDim2.fromOffset(BACKDROP_W, BACKDROP_H)
	bgArt.Position = UDim2.fromOffset(0, 0)
	bgArt.BackgroundTransparency = 1
	bgArt.ScaleType = Enum.ScaleType.Stretch
	bgArt.ResampleMode = Enum.ResamplerMode.Pixelated
	bgArt.ZIndex = HV_Z + 3
	RealV7SpriteCache.applySprite(bgArt, "hotel_view", "backdrop")
	bgArt.Parent = sceneBand

	-- Seamless pixel-art widescreen right-extension tiles (exact integer pixel scale, transparent sky!)
	local rightTiles: { ImageLabel } = {}
	for i = 1, 4 do
		local tile = Instance.new("ImageLabel")
		tile.Name = "HabboBackdropRight_" .. tostring(i)
		tile.Size = UDim2.fromOffset(RIGHT_EXT_W, BACKDROP_H)
		tile.Position = UDim2.fromOffset(BACKDROP_W + (i - 1) * RIGHT_EXT_W, 0)
		tile.BackgroundTransparency = 1
		tile.ScaleType = Enum.ScaleType.Stretch
		tile.ResampleMode = Enum.ResamplerMode.Pixelated
		tile.ZIndex = HV_Z + 3
		RealV7SpriteCache.applySprite(tile, "hotel_view", "backdrop_right")
		tile.Parent = sceneBand
		table.insert(rightTiles, tile)
	end

	-- Live Animated London Vehicles (Red Double-Decker Buses + Black London Cabs) cruising continuous UK left-hand routes!
	-- Eastbound (NE -> SE -> E): upper-left diagonal -> T-intersection (490,300) -> upper-right diagonal -> (710,410) -> east road
	-- Westbound (W -> NW -> SW): west road -> (700,425) -> lower-left diagonal -> T-intersection (491,320.5) -> lower-right diagonal
	local vehicles: { VehicleItem } = {}
	local vehicleDefs: { { name: string, speedPx: number, startSeg: number, startT: number, segments: { RoadSegment } } } = {
		{
			name = "HotelBus_1",
			speedPx = 28,
			startSeg = 3,
			startT = 0.36,
			segments = {
				{ x0 = 1320, y0 = 425, x1 = 700, y1 = 425, useRightEdgeX0 = true, spriteKey = "hv_bus_w", w = 32, h = 21 },
				{ x0 = 700, y0 = 425, x1 = 491, y1 = 320.5, spriteKey = "hv_bus_nw", w = 32, h = 31 },
				{ x0 = 491, y0 = 320.5, x1 = 220, y1 = 456, spriteKey = "hv_bus_sw", w = 32, h = 31 },
			},
		},
		{
			name = "HotelBus_2",
			speedPx = 26,
			startSeg = 1,
			startT = 0.52,
			segments = {
				{ x0 = 190, y0 = 450, x1 = 490, y1 = 300, spriteKey = "hv_bus_ne", w = 32, h = 31 },
				{ x0 = 490, y0 = 300, x1 = 710, y1 = 410, spriteKey = "hv_bus_se", w = 32, h = 31 },
				{ x0 = 710, y0 = 410, x1 = 1320, y1 = 410, useRightEdgeX1 = true, spriteKey = "hv_bus_e", w = 32, h = 21 },
			},
		},
		{
			name = "HotelTaxi_1",
			speedPx = 42,
			startSeg = 2,
			startT = 0.38,
			segments = {
				{ x0 = 190, y0 = 450, x1 = 490, y1 = 300, spriteKey = "hv_taxi_ne", w = 21, h = 16 },
				{ x0 = 490, y0 = 300, x1 = 710, y1 = 410, spriteKey = "hv_taxi_se", w = 21, h = 16 },
				{ x0 = 710, y0 = 410, x1 = 1320, y1 = 410, useRightEdgeX1 = true, spriteKey = "hv_taxi_e", w = 22, h = 11 },
			},
		},
		{
			name = "HotelTaxi_2",
			speedPx = 38,
			startSeg = 2,
			startT = 0.50,
			segments = {
				{ x0 = 1320, y0 = 425, x1 = 700, y1 = 425, useRightEdgeX0 = true, spriteKey = "hv_taxi_w", w = 22, h = 11 },
				{ x0 = 700, y0 = 425, x1 = 491, y1 = 320.5, spriteKey = "hv_taxi_nw", w = 21, h = 16 },
				{ x0 = 491, y0 = 320.5, x1 = 220, y1 = 456, spriteKey = "hv_taxi_sw", w = 21, h = 16 },
			},
		},
	}
	for _, vd in ipairs(vehicleDefs) do
		local vImg = Instance.new("ImageLabel")
		vImg.Name = vd.name
		vImg.BackgroundTransparency = 1
		vImg.BorderSizePixel = 0
		vImg.ScaleType = Enum.ScaleType.Stretch
		vImg.ResampleMode = Enum.ResamplerMode.Pixelated
		vImg.ZIndex = HV_Z + 4
		local initSeg = vd.segments[vd.startSeg]
		RealV7SpriteCache.applySprite(vImg, "hotel_view", initSeg.spriteKey)
		vImg.Size = UDim2.fromOffset(initSeg.w, initSeg.h)
		vImg.Parent = sceneBand
		table.insert(vehicles, {
			sprite = vImg,
			segments = vd.segments,
			segIndex = vd.startSeg,
			t = vd.startT,
			speedPx = vd.speedPx,
			currentKey = initSeg.spriteKey,
		})
	end

	-- Animated UK Hotel roof flags (`hotel_flags1..6`, 12Hz memberSwap per Entry Interface Class.ls)
	local flagsSprite = Instance.new("ImageLabel")
	flagsSprite.Name = "HotelFlags"
	flagsSprite.BackgroundTransparency = 1
	flagsSprite.BorderSizePixel = 0
	flagsSprite.ScaleType = Enum.ScaleType.Stretch
	flagsSprite.ResampleMode = Enum.ResamplerMode.Pixelated
	flagsSprite.Position = UDim2.fromOffset(FLAG_X, FLAG_Y)
	flagsSprite.Size = UDim2.fromOffset(FLAG_WIDTHS[1], FLAG_H)
	flagsSprite.ZIndex = HV_Z + 4
	RealV7SpriteCache.applySprite(flagsSprite, "hotel_view", "hotel_flags1")
	flagsSprite.Parent = sceneBand

	-- =========================================================================
	-- 3. TOP-LEFT YELLOW `HABBO HOTEL` CORNER RIBBON + 20% SHADOW (`entry_sign` / `entry_sign_sd`)
	-- =========================================================================
	local cornerShadow = Instance.new("ImageLabel")
	cornerShadow.Name = "HabboCornerRibbonShadow"
	cornerShadow.Size = UDim2.fromOffset(177, 122)
	cornerShadow.Position = UDim2.fromOffset(0, SHADOW_REG_Y)
	cornerShadow.BackgroundTransparency = 1
	cornerShadow.BorderSizePixel = 0
	cornerShadow.ImageTransparency = 0.80 -- entry.visual: #ink: 41, #blend: 20
	cornerShadow.ResampleMode = Enum.ResamplerMode.Pixelated
	cornerShadow.ZIndex = HV_Z + 5
	RealV7SpriteCache.applySprite(cornerShadow, "hotel_view", "corner_element_shadow")
	cornerShadow.Parent = root

	local cornerRibbon = Instance.new("ImageLabel")
	cornerRibbon.Name = "HabboCornerRibbon"
	cornerRibbon.Size = UDim2.fromOffset(182, 168)
	cornerRibbon.Position = UDim2.fromOffset(0, 0)
	cornerRibbon.BackgroundTransparency = 1
	cornerRibbon.BorderSizePixel = 0
	cornerRibbon.ResampleMode = Enum.ResamplerMode.Pixelated
	cornerRibbon.ZIndex = HV_Z + 6
	RealV7SpriteCache.applySprite(cornerRibbon, "ui_chrome", "corner_element")
	cornerRibbon.Parent = root

	-- Vertical reveal shutter panels (`box_top` / `box_bottom` per entry.visual + Entry Interface Class.ls)
	local shutterTop = Instance.new("Frame")
	shutterTop.Name = "EntryShutterTop"
	shutterTop.Size = UDim2.new(1, 0, 0.5, 0)
	shutterTop.Position = UDim2.fromOffset(0, 0)
	shutterTop.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
	shutterTop.BorderSizePixel = 0
	shutterTop.Visible = false
	shutterTop.ZIndex = HV_Z + 12
	shutterTop.Parent = root

	local shutterBottom = Instance.new("Frame")
	shutterBottom.Name = "EntryShutterBottom"
	shutterBottom.Size = UDim2.new(1, 0, 0.5, 0)
	shutterBottom.Position = UDim2.new(0, 0, 0.5, 0)
	shutterBottom.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
	shutterBottom.BorderSizePixel = 0
	shutterBottom.Visible = false
	shutterBottom.ZIndex = HV_Z + 12
	shutterBottom.Parent = root

	-- =========================================================================
	-- 4. EXACT 1:1 `image-11.png` 56PX PURE-BLACK BOTTOM DOCK (`HotelBlackBar`)
	-- =========================================================================
	local blackBar = Instance.new("Frame")
	blackBar.Name = "HotelBlackBar"
	blackBar.Size = UDim2.new(1, 0, 0, BOT_BAR_H)
	blackBar.Position = UDim2.new(0, 0, 1, -BOT_BAR_H)
	blackBar.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
	blackBar.BorderSizePixel = 0
	blackBar.ZIndex = HV_Z + 6
	blackBar.Parent = root

	-- Element 1 (Left, ~2%): Real Layered V7 Avatar Head Portrait + Name + underlined "Update my Habbo ID >>"
	local profileZone = Instance.new("TextButton")
	profileZone.Name = "HotelProfileZone"
	profileZone.Size = UDim2.fromOffset(186, 48)
	profileZone.Position = UDim2.fromOffset(13, 4)
	profileZone.BackgroundTransparency = 1
	profileZone.BorderSizePixel = 0
	profileZone.AutoButtonColor = false
	profileZone.Text = ""
	profileZone.ZIndex = HV_Z + 7
	profileZone.Parent = blackBar

	local headPortrait = Instance.new("Frame")
	headPortrait.Name = "HotelHeadPortrait"
	headPortrait.Size = UDim2.fromOffset(38, 48)
	headPortrait.Position = UDim2.fromOffset(0, 0)
	headPortrait.BackgroundTransparency = 1
	headPortrait.ClipsDescendants = true
	headPortrait.ZIndex = HV_Z + 8
	headPortrait.Parent = profileZone

	-- `entry_bar.window`: 3 stacked lines at locH=49 (locV=9 name, locV=21 mission, locV=33 underlined update link)
	local nameLabel = ClassicTheme.createLabel(
		profileZone,
		"PlayerName",
		"Habbo",
		UDim2.fromOffset(147, 11),
		UDim2.fromOffset(42, 5),
		10,
		false,
		WHITE,
		Enum.TextXAlignment.Left
	)
	nameLabel.ZIndex = HV_Z + 8

	local missionLabel = ClassicTheme.createLabel(
		profileZone,
		"PlayerMission",
		"",
		UDim2.fromOffset(147, 11),
		UDim2.fromOffset(42, 17),
		10,
		false,
		WHITE,
		Enum.TextXAlignment.Left
	)
	missionLabel.ZIndex = HV_Z + 8

	local updateIdLabel = ClassicTheme.createLabel(
		profileZone,
		"UpdateIdLink",
		"Update My Habbo ID >>",
		UDim2.fromOffset(147, 11),
		UDim2.fromOffset(42, 29),
		10,
		false,
		WHITE,
		Enum.TextXAlignment.Left
	)
	updateIdLabel.ZIndex = HV_Z + 8

	local updateIdUnderline = Instance.new("Frame")
	updateIdUnderline.Name = "UpdateIdUnderline"
	updateIdUnderline.Size = UDim2.fromOffset(115, 1)
	updateIdUnderline.Position = UDim2.fromOffset(42, 41)
	updateIdUnderline.BackgroundColor3 = WHITE
	updateIdUnderline.BorderSizePixel = 0
	updateIdUnderline.ZIndex = HV_Z + 8
	updateIdUnderline.Parent = profileZone

	profileZone.MouseButton1Click:Connect(function()
		if callbacks.onOpenWardrobe ~= nil then
			callbacks.onOpenWardrobe()
		end
	end)

	-- Element 2 (~28.5%): Console PDA (`mes_dark_icon` default, `mes_lite_icon` flashing 500ms on unread PMs)
	local consoleZone = Instance.new("TextButton")
	consoleZone.Name = "HotelConsoleZone"
	consoleZone.Size = UDim2.fromOffset(146, 48)
	consoleZone.Position = UDim2.fromOffset(205, 3)
	consoleZone.BackgroundTransparency = 1
	consoleZone.BorderSizePixel = 0
	consoleZone.AutoButtonColor = false
	consoleZone.Text = ""
	consoleZone.ZIndex = HV_Z + 7
	consoleZone.Parent = blackBar

	local conIco = Instance.new("ImageLabel")
	conIco.Name = "ConsoleIcon"
	conIco.Size = UDim2.fromOffset(20, 35)
	conIco.Position = UDim2.fromOffset(0, 6)
	conIco.BackgroundTransparency = 1
	conIco.ResampleMode = Enum.ResamplerMode.Pixelated
	conIco.ZIndex = HV_Z + 8
	RealV7SpriteCache.applySprite(conIco, "ui_chrome", "icon_console_dark")
	conIco.Parent = consoleZone

	local msgLine1 = ClassicTheme.createLabel(
		consoleZone,
		"HotelMsgLine1",
		"0 New Message(s)",
		UDim2.fromOffset(120, 11),
		UDim2.fromOffset(26, 14),
		10,
		false,
		WHITE,
		Enum.TextXAlignment.Left
	)
	msgLine1.ZIndex = HV_Z + 8

	local msgLine1Underline = Instance.new("Frame")
	msgLine1Underline.Name = "HotelMsgLine1Underline"
	msgLine1Underline.Size = UDim2.fromOffset(92, 1)
	msgLine1Underline.Position = UDim2.fromOffset(26, 25)
	msgLine1Underline.BackgroundColor3 = WHITE
	msgLine1Underline.BorderSizePixel = 0
	msgLine1Underline.Visible = false
	msgLine1Underline.ZIndex = HV_Z + 8
	msgLine1Underline.Parent = consoleZone

	local msgLine2 = ClassicTheme.createLabel(
		consoleZone,
		"HotelMsgLine2",
		"0 Friend Request(s)",
		UDim2.fromOffset(120, 11),
		UDim2.fromOffset(26, 26),
		10,
		false,
		WHITE,
		Enum.TextXAlignment.Left
	)
	msgLine2.ZIndex = HV_Z + 8

	local msgLine2Underline = Instance.new("Frame")
	msgLine2Underline.Name = "HotelMsgLine2Underline"
	msgLine2Underline.Size = UDim2.fromOffset(98, 1)
	msgLine2Underline.Position = UDim2.fromOffset(26, 37)
	msgLine2Underline.BackgroundColor3 = WHITE
	msgLine2Underline.BorderSizePixel = 0
	msgLine2Underline.Visible = false
	msgLine2Underline.ZIndex = HV_Z + 8
	msgLine2Underline.Parent = consoleZone

	consoleZone.MouseButton1Click:Connect(function()
		if callbacks.onOpenConsole ~= nil then
			callbacks.onOpenConsole()
		end
	end)

	-- Element 3 (~49.5%): Leather Purse (`icon_purse`) + "200 Credits" / underlined "How To get?"
	local purseZone = Instance.new("TextButton")
	purseZone.Name = "HotelPurseZone"
	purseZone.Size = UDim2.fromOffset(122, 48)
	purseZone.Position = UDim2.fromOffset(356, 3)
	purseZone.BackgroundTransparency = 1
	purseZone.BorderSizePixel = 0
	purseZone.AutoButtonColor = false
	purseZone.Text = ""
	purseZone.ZIndex = HV_Z + 7
	purseZone.Parent = blackBar

	local purseIco = Instance.new("ImageLabel")
	purseIco.Name = "PurseIcon"
	purseIco.Size = UDim2.fromOffset(27, 31)
	purseIco.Position = UDim2.fromOffset(0, 8)
	purseIco.BackgroundTransparency = 1
	purseIco.ResampleMode = Enum.ResamplerMode.Pixelated
	purseIco.ZIndex = HV_Z + 8
	RealV7SpriteCache.applySprite(purseIco, "ui_chrome", "icon_purse")
	purseIco.Parent = purseZone

	local creditsLine = ClassicTheme.createLabel(
		purseZone,
		"HotelCreditsText",
		"200 Credits",
		UDim2.fromOffset(88, 11),
		UDim2.fromOffset(33, 14),
		10,
		false,
		WHITE,
		Enum.TextXAlignment.Left
	)
	creditsLine.ZIndex = HV_Z + 8

	local howToGetLabel = ClassicTheme.createLabel(
		purseZone,
		"HowToGetLink",
		"How To get?",
		UDim2.fromOffset(88, 11),
		UDim2.fromOffset(33, 26),
		10,
		false,
		WHITE,
		Enum.TextXAlignment.Left
	)
	howToGetLabel.ZIndex = HV_Z + 8

	local howToGetUnderline = Instance.new("Frame")
	howToGetUnderline.Name = "HowToGetUnderline"
	howToGetUnderline.Size = UDim2.fromOffset(62, 1)
	howToGetUnderline.Position = UDim2.fromOffset(33, 37)
	howToGetUnderline.BackgroundColor3 = WHITE
	howToGetUnderline.BorderSizePixel = 0
	howToGetUnderline.ZIndex = HV_Z + 8
	howToGetUnderline.Parent = purseZone

	purseZone.MouseButton1Click:Connect(function()
		if callbacks.onOpenPurse ~= nil then
			callbacks.onOpenPurse()
		end
	end)

	-- Element 4 (~69.0%): Authentic Blue/Gold 4-Arrow Navigator Icon (`icon_hotel`, 35x35)
	local navZone = Instance.new("TextButton")
	navZone.Name = "OpenNavBtn"
	navZone.Size = UDim2.fromOffset(42, 44)
	navZone.Position = UDim2.fromOffset(497, 6)
	navZone.BackgroundTransparency = 1
	navZone.BorderSizePixel = 0
	navZone.AutoButtonColor = false
	navZone.Text = ""
	navZone.ZIndex = HV_Z + 7
	navZone.Parent = blackBar

	local navIco = Instance.new("ImageLabel")
	navIco.Name = "NavigatorIcon"
	navIco.Size = UDim2.fromOffset(35, 35)
	navIco.Position = UDim2.fromOffset(3, 5)
	navIco.BackgroundTransparency = 1
	navIco.ResampleMode = Enum.ResamplerMode.Pixelated
	navIco.ZIndex = HV_Z + 8
	RealV7SpriteCache.applySprite(navIco, "ui_chrome", "icon_hotel")
	navIco.Parent = navZone

	navZone.MouseButton1Click:Connect(function()
		callbacks.onOpenNavigator()
	end)

	-- Element 5 (~76.5%): Authentic Habbo Club Crest (`icon_hc`, 33x39) + "Habbo Club" / "Join!"
	local hcZone = Instance.new("TextButton")
	hcZone.Name = "HotelHCZone"
	hcZone.Size = UDim2.fromOffset(112, 48)
	hcZone.Position = UDim2.fromOffset(551, 4)
	hcZone.BackgroundTransparency = 1
	hcZone.BorderSizePixel = 0
	hcZone.AutoButtonColor = false
	hcZone.Text = ""
	hcZone.ZIndex = HV_Z + 7
	hcZone.Parent = blackBar

	local hcIco = Instance.new("ImageLabel")
	hcIco.Name = "HCIcon"
	hcIco.Size = UDim2.fromOffset(33, 39)
	hcIco.Position = UDim2.fromOffset(0, 5)
	hcIco.BackgroundTransparency = 1
	hcIco.ResampleMode = Enum.ResamplerMode.Pixelated
	hcIco.ZIndex = HV_Z + 8
	RealV7SpriteCache.applySprite(hcIco, "ui_chrome", "icon_hc")
	hcIco.Parent = hcZone

	local hcLine1 = ClassicTheme.createLabel(
		hcZone,
		"HCLine1",
		"Habbo Club",
		UDim2.fromOffset(74, 14),
		UDim2.fromOffset(40, 10),
		11,
		false,
		WHITE,
		Enum.TextXAlignment.Left
	)
	hcLine1.ZIndex = HV_Z + 8

	local hcLine2 = ClassicTheme.createLabel(
		hcZone,
		"HCLine2",
		"Join!",
		UDim2.fromOffset(74, 14),
		UDim2.fromOffset(40, 25),
		11,
		false,
		WHITE,
		Enum.TextXAlignment.Left
	)
	hcLine2.ZIndex = HV_Z + 8

	hcZone.MouseButton1Click:Connect(function()
		if callbacks.onOpenBadges ~= nil then
			callbacks.onOpenBadges()
		end
	end)

	-- Element 6 (Far Right): Clickable Blue Pixel Help `?` Button (`icon_help`, 20x30)
	local helpBtn = Instance.new("TextButton")
	helpBtn.Name = "HotelHelpBtn"
	helpBtn.Size = UDim2.fromOffset(28, 40)
	helpBtn.Position = UDim2.fromOffset(686, 8)
	helpBtn.BackgroundTransparency = 1
	helpBtn.BorderSizePixel = 0
	helpBtn.AutoButtonColor = false
	helpBtn.Text = ""
	helpBtn.ZIndex = HV_Z + 7
	helpBtn.Parent = blackBar

	local helpIco = Instance.new("ImageLabel")
	helpIco.Name = "HotelHelpIcon"
	helpIco.Size = UDim2.fromOffset(20, 30)
	helpIco.Position = UDim2.fromOffset(4, 5)
	helpIco.BackgroundTransparency = 1
	helpIco.ResampleMode = Enum.ResamplerMode.Pixelated
	helpIco.ZIndex = HV_Z + 8
	RealV7SpriteCache.applySprite(helpIco, "ui_chrome", "icon_help")
	helpIco.Parent = helpBtn

	helpBtn.MouseButton1Click:Connect(function()
		if callbacks.onOpenHelp ~= nil then
			callbacks.onOpenHelp()
		end
	end)

	local self: HotelViewState = {
		_root = root,
		_sceneBand = sceneBand,
		_leftSky = leftSky,
		_rightCloudClip = rightCloudClip,
		_bgArt = bgArt,
		_rightTiles = rightTiles,
		_flagsSprite = flagsSprite,
		_flagFrame = 1,
		_flagAccum = 0,
		_cornerRibbon = cornerRibbon,
		_cornerShadow = cornerShadow,
		_blackBar = blackBar,
		_shutterTop = shutterTop,
		_shutterBottom = shutterBottom,
		_entryPhase = "idle",
		_entryElapsed = 0,
		_entryTickAccum = 0,
		_signY = 0,
		_barSlideOffset = 0,
		_headPortrait = headPortrait,
		_nameLabel = nameLabel,
		_missionLabel = missionLabel,
		_conIco = conIco,
		_creditsLine = creditsLine,
		_msgLine1 = msgLine1,
		_msgLine1Underline = msgLine1Underline,
		_msgLine2 = msgLine2,
		_msgLine2Underline = msgLine2Underline,
		_hcLine2 = hcLine2,
		_unreadPMs = 0,
		_friendRequests = 0,
		_msgFlashAccum = 0,
		_msgFlashLit = false,
		_clouds = clouds,
		_vehicles = vehicles,
		_scale = 1,
		_bgX = 0,
		_bgY = 0,
		_rightExitX = BACKDROP_W + 48,
		_lastFigure = "",
		_lastGender = "M",
	}
	setmetatable(self :: any, HotelView)

	-- Initial avatar head portrait & responsive integer-scaled backdrop layout
	populateHeadPortrait(headPortrait, FigureCodec.DEFAULT_FIGURE_M, "M")
	self._lastFigure = FigureCodec.DEFAULT_FIGURE_M
	updateSceneLayout(self)

	sceneBand:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		updateSceneLayout(self)
	end)

	return (self :: any) :: HotelViewInstance
end

function HotelView.setVisible(self: HotelViewState, visible: boolean)
	self._root.Visible = visible
	if visible then
		updateSceneLayout(self)
	end
end

local function syncSignPosition(self: HotelViewState)
	self._cornerRibbon.Position = UDim2.fromOffset(0, self._signY)
	self._cornerShadow.Position = UDim2.fromOffset(0, self._signY + SHADOW_REG_Y)
end

local function syncBarSlidePosition(self: HotelViewState)
	self._blackBar.Position = UDim2.new(0, 0, 1, -BOT_BAR_H + self._barSlideOffset)
end

function HotelView.playEntryAnimation(self: HotelViewState)
	self._entryPhase = "delay"
	self._entryElapsed = 0
	self._entryTickAccum = 0
	self._signY = SIGN_START_Y
	self._barSlideOffset = BAR_START_OFFSET
	syncSignPosition(self)
	syncBarSlidePosition(self)

	local absH = self._root.AbsoluteSize.Y
	local fullH = if absH > 0 then absH else 540
	local halfH = math.ceil(fullH * 0.5)
	self._shutterTop.Size = UDim2.new(1, 0, 0, halfH)
	self._shutterTop.Position = UDim2.fromOffset(0, 0)
	self._shutterTop.Visible = true
	self._shutterBottom.Size = UDim2.new(1, 0, 0, fullH - halfH)
	self._shutterBottom.Position = UDim2.fromOffset(0, halfH)
	self._shutterBottom.Visible = true
end

function HotelView.update(self: HotelViewState, dt: number)
	if not self._root.Visible then
		return
	end
	local safeDt = math.min(dt, 0.1)

	-- Authentic Entry Interface Class.ls choreography: 500ms delay -> 500ms shutter -> animSign (+30px/frame) + bar slide (-5px/frame)
	if self._entryPhase ~= "idle" or self._barSlideOffset > 0 then
		self._entryElapsed += safeDt
		self._entryTickAccum += safeDt
		local tickSec = 1 / TEMPO_HZ
		while self._entryTickAccum >= tickSec do
			self._entryTickAccum -= tickSec
			if self._barSlideOffset > 0 then
				self._barSlideOffset = math.max(0, self._barSlideOffset - BAR_STEP_PX)
				syncBarSlidePosition(self)
			end
			if self._entryPhase == "delay" then
				if self._entryElapsed >= SHUTTER_DELAY_SEC then
					self._entryPhase = "shutter"
					self._entryElapsed = 0
				end
			elseif self._entryPhase == "shutter" then
				local absH = self._root.AbsoluteSize.Y
				local fullH = if absH > 0 then absH else 540
				local halfH = math.ceil(fullH * 0.5)
				local frac = math.clamp(self._entryElapsed / SHUTTER_OPEN_SEC, 0, 1)
				local travel = math.floor(halfH * frac + 0.5)
				self._shutterTop.Position = UDim2.fromOffset(0, -travel)
				self._shutterBottom.Position = UDim2.fromOffset(0, halfH + travel)
				if frac >= 1 then
					self._shutterTop.Visible = false
					self._shutterBottom.Visible = false
					self._entryPhase = "sign"
				end
			elseif self._entryPhase == "sign" then
				self._signY = math.min(0, self._signY + SIGN_STEP_PX)
				syncSignPosition(self)
				if self._signY >= 0 then
					self._entryPhase = "idle"
				end
			end
		end
	end

	-- 12 Hz animated roof flags (`hotel_flags1..6` per Entry Interface Class.ls `prepare`)
	self._flagAccum += safeDt
	if self._flagAccum >= FLAG_STEP_SEC then
		self._flagAccum -= FLAG_STEP_SEC
		self._flagFrame = (self._flagFrame % 6) + 1
		RealV7SpriteCache.applySprite(self._flagsSprite, "hotel_view", FLAG_KEYS[self._flagFrame])
		local fw = FLAG_WIDTHS[self._flagFrame] or 20
		self._flagsSprite.Size = UDim2.fromOffset(fw * self._scale, FLAG_H * self._scale)
	end
	local rightSpan = math.max(540, self._rightExitX - SKY_SPLIT_X)
	for _, c in self._clouds do
		c.localX += c.speedPx * safeDt
		if c.side == "left" then
			if c.localX > SKY_SPLIT_X + 12 then
				c.localX = -c.baseW - 12
			end
		else
			local nativeY = c.baseY + c.localX * 0.5
			if c.localX > rightSpan + 16 or nativeY > 210 then
				c.localX = -c.baseW - 12
			end
		end
		syncCloudTransform(self, c)
	end
	for _, v in self._vehicles do
		local seg = v.segments[v.segIndex]
		if seg ~= nil then
			local x0, y0, x1, y1 = resolveSegEndpoints(self, seg)
			local dx = x1 - x0
			local dy = y1 - y0
			local dist = math.sqrt(dx * dx + dy * dy)
			if dist > 0 then
				v.t += (v.speedPx * safeDt) / dist
			end
			if v.t >= 1 then
				v.t -= 1
				v.segIndex = (v.segIndex % #v.segments) + 1
			end
			syncVehicleTransform(self, v)
		end
	end
	-- Authentic 500ms Console PDA icon flash on unread messages (Entry Interface Class.ls `flashMessengerIcon`)
	if self._unreadPMs > 0 then
		self._msgFlashAccum += safeDt
		if self._msgFlashAccum >= MSG_FLASH_SEC then
			self._msgFlashAccum -= MSG_FLASH_SEC
			self._msgFlashLit = not self._msgFlashLit
			RealV7SpriteCache.applySprite(
				self._conIco,
				"ui_chrome",
				if self._msgFlashLit then "icon_console" else "icon_console_dark"
			)
		end
	end
end

function HotelView.setHotelStats(_self: HotelViewState, _totalUsers: number, _roomCount: number)
	-- Authentic 2005 `entry_bar.window` keeps "Habbo Club / Join!" clean on the bottom dock
end

local function refreshConsoleIconState(self: HotelViewState)
	self._msgLine1Underline.Visible = (self._unreadPMs > 0)
	self._msgLine2Underline.Visible = (self._friendRequests > 0)
	if self._unreadPMs > 0 then
		self._msgFlashLit = true
		self._msgFlashAccum = 0
		RealV7SpriteCache.applySprite(self._conIco, "ui_chrome", "icon_console")
	elseif self._friendRequests > 0 then
		self._msgFlashLit = true
		RealV7SpriteCache.applySprite(self._conIco, "ui_chrome", "icon_console")
	else
		self._msgFlashLit = false
		RealV7SpriteCache.applySprite(self._conIco, "ui_chrome", "icon_console_dark")
	end
end

function HotelView.setPlayerInfo(
	self: HotelViewState,
	name: string,
	motto: string?,
	credits: number?,
	unreadPMs: number?,
	friendRequests: number?
)
	if name ~= "" then
		self._nameLabel.Text = name
	end
	if motto ~= nil then
		self._missionLabel.Text = motto
	end
	if credits ~= nil then
		self._creditsLine.Text = string.format("%d Credits", math.max(0, math.floor(credits)))
	end
	if unreadPMs ~= nil then
		self._unreadPMs = math.max(0, math.floor(unreadPMs))
		self._msgLine1.Text = string.format("%d New Message(s)", self._unreadPMs)
	end
	if friendRequests ~= nil then
		self._friendRequests = math.max(0, math.floor(friendRequests))
		self._msgLine2.Text = string.format("%d Friend Request(s)", self._friendRequests)
	end
	if unreadPMs ~= nil or friendRequests ~= nil then
		refreshConsoleIconState(self)
	end
end

function HotelView.setAvatarLook(self: HotelViewState, figure: string, gender: ("M" | "F")?)
	local g: "M" | "F" = if gender == "F" then "F" else "M"
	if figure ~= "" and (figure ~= self._lastFigure or g ~= self._lastGender) then
		self._lastFigure = figure
		self._lastGender = g
		populateHeadPortrait(self._headPortrait, figure, g)
	end
end

function HotelView.destroy(self: HotelViewState)
	self._root:Destroy()
end

return HotelView
