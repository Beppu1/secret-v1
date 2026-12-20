--!strict
--[[
	PublicRoomRenderer.luau
	Draws a v7 public room from a pack built by tools/build_public_room_v7.py.

	Every pack position is a v7 stage pixel (the 720x540 Shockwave stage): the builder already applied
	Visualizer Instance Class (element loc + layout #rect origin - regpoint), the Director ink / blend /
	stretch / flip of each sprite, the room class set-up (curtains, hidden splashes, water fill, FUSE logo)
	and the public furniture (Passive Object Class). This module only places the baked images, keeps
	the per-frame animations of the room classes running at the movie tempo, and moves the hiliter.
]]

local AssetService = game:GetService("AssetService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Assets = Shared:WaitForChild("Assets")

local SpriteCodec = require(Shared.Assets.SpriteCodec)
local PublicRoomProjection = require(Shared.Isometric.PublicRoomProjection)

type ImageEntry = { w: number, h: number, data: string }
type AnimFrame = { img: string, x: number, y: number, w: number, h: number }
type CloudFrame = { img: string, regX: number, regY: number, w: number, h: number }
type ElementEntry = {
	id: string,
	member: string,
	img: string,
	x: number,
	y: number,
	w: number,
	h: number,
	locZ: number,
	order: number,
	visible: boolean,
	anim: { everyFrames: number, noRepeat: boolean, frames: { AnimFrame } }?,
	cloud: { startX: number, frames: { CloudFrame } }?,
}
type RoomPack = {
	name: string,
	format: number,
	stageWidth: number,
	stageHeight: number,
	tempo: number,
	rect: { number },
	roomdata: { [string]: number },
	hiliter: { img: string, regX: number, regY: number, locZ: number, order: number }?,
	images: { [string]: ImageEntry },
	elements: { ElementEntry },
}

-- One drawn template sprite, kept for the per-frame locZ sort that interleaves avatars.
export type DepthItem = {
	label: ImageLabel,
	locZ: number,
	order: number,
}

export type PublicRoomRendererInstance = {
	load: (self: PublicRoomRendererInstance, stage: Frame, zoom: number) -> (),
	clear: (self: PublicRoomRendererInstance) -> (),
	update: (self: PublicRoomRendererInstance, dt: number) -> (),
	getStageSize: (self: PublicRoomRendererInstance) -> (number, number),
	getProjection: (self: PublicRoomRendererInstance) -> PublicRoomProjection.Projection?,
	getDepthItems: (self: PublicRoomRendererInstance) -> { DepthItem },
	setHiliterTile: (self: PublicRoomRendererInstance, x: number?, y: number?, h: number?) -> (),
}

type DecodedImage = {
	content: Content,
	offset: Vector2,
	size: Vector2,
}

type FrameAnim = {
	label: ImageLabel,
	spec: { everyFrames: number, noRepeat: boolean, frames: { AnimFrame } },
	current: number,
	counter: number,
}

type CloudAnim = {
	label: ImageLabel,
	startX: number,
	frames: { CloudFrame },
	frame: number?, -- nil = no member (Single Cloud.prepare asks for "pilvi"..n, which hh_room_terrace lacks)
	locH: number,
	locV: number,
	speed: number,
	animFrame: number,
}

type RendererState = {
	_pack: RoomPack,
	_pages: { EditableImage },
	_images: { [string]: DecodedImage },
	_imageLabels: { ImageLabel },
	_depthItems: { DepthItem },
	_frameAnims: { FrameAnim },
	_clouds: { CloudAnim },
	_hiliter: ImageLabel?,
	_zoom: number,
	_projection: PublicRoomProjection.Projection?,
	_frameClock: number,
	_rng: Random,
}

local MODEL_TO_PACK: { [string]: string } = {
	public_terrace = "PublicRoom_pool_a",
	public_pool_b = "PublicRoom_pool_b",
	public_park_a = "PublicRoom_park_a",
	public_park_b = "PublicRoom_park_b",
	public_sun_terrace = "PublicRoom_terrace",
	public_cinema = "PublicRoom_cinema",
	public_theatredrome = "PublicRoom_theater",
}

for _, room in require(Shared.Config.ExportRooms) do
	MODEL_TO_PACK[room.id] = "PublicRoom_" .. room.template
end

local PublicRoomRenderer = {}
PublicRoomRenderer.__index = PublicRoomRenderer

-- Pack tall sprites first. A shelf can accept shorter sprites without moving
-- existing rectangles. Allocate only the occupied bounds of each page.
type Shelf = { x: number, y: number, height: number }
type Page = { width: number, height: number, shelves: { Shelf }, offsets: { [string]: Vector2 } }

local function insertSprite(page: Page, key: string, entry: ImageEntry, limit: number): boolean
	for _, shelf in page.shelves do
		if entry.h <= shelf.height and shelf.x + entry.w <= limit then
			page.offsets[key] = Vector2.new(shelf.x, shelf.y)
			shelf.x += entry.w
			page.width = math.max(page.width, shelf.x)
			return true
		end
	end
	if page.height + entry.h > 1024 then return false end
	page.offsets[key] = Vector2.new(0, page.height)
	table.insert(page.shelves, { x = entry.w, y = page.height, height = entry.h })
	page.height += entry.h
	page.width = math.max(page.width, entry.w)
	return true
end

local function packImages(images: { [string]: ImageEntry }): { Page }
	local keys: { string } = {}
	local widest = 1
	for key, entry in images do
		table.insert(keys, key)
		widest = math.max(widest, entry.w)
	end
	table.sort(keys, function(a, b)
		if images[a].h ~= images[b].h then return images[a].h > images[b].h end
		return a < b
	end)
	local best: { Page } = {}
	local cost = math.huge
	for limit = 1024, widest, -16 do
		local pages: { Page } = {}
		for _, key in keys do
			local placed = false
			for _, page in pages do
				if insertSprite(page, key, images[key], limit) then
					placed = true
					break
				end
			end
			if not placed then
				local page: Page = { width = 0, height = 0, shelves = {}, offsets = {} }
				table.insert(pages, page)
				assert(insertSprite(page, key, images[key], limit))
			end
		end
		local score = #pages * 1024 * 1024
		for _, page in pages do score += page.width * page.height end
		if score < cost then best, cost = pages, score end
	end
	return best
end

local function loadImages(self: RendererState)
	local images = self._pack.images
	for _, page in packImages(images) do
		local ok, err = pcall(function()
			local image = assert(AssetService:CreateEditableImage({ Size = Vector2.new(page.width, page.height) }))
			table.insert(self._pages, image)
			local content = Content.fromObject(image)
			for key, offset in page.offsets do
				local entry = images[key]
				local decoded = SpriteCodec.decodeAtlas(entry.data)
				assert(decoded.width == entry.w and decoded.height == entry.h, key)
				local size = Vector2.new(entry.w, entry.h)
				image:WritePixelsBuffer(offset, size, decoded.pixels)
				self._images[key] = { content = content, offset = offset, size = size }
			end
		end)
		if not ok then warn("Could not load " .. self._pack.name .. " page: " .. tostring(err)) end
	end
end

function PublicRoomRenderer.new(modelId: string): PublicRoomRendererInstance?
	local packName = MODEL_TO_PACK[modelId]
	if packName == nil then
		return nil
	end
	local moduleInstance = Assets:FindFirstChild(packName)
	if moduleInstance == nil then
		warn("[PublicRoomRenderer] Missing sprite pack: " .. packName)
		return nil
	end
	local packOk, packData = pcall(require, moduleInstance)
	if not packOk or type(packData) ~= "table" or (packData :: any).format ~= 2 then
		warn("[PublicRoomRenderer] Failed to load pack: " .. packName .. " - " .. tostring(packData))
		return nil
	end
	local pack = packData :: RoomPack

	local self: RendererState = {
		_pack = pack,
		_pages = {},
		_images = {},
		_imageLabels = {},
		_depthItems = {},
		_frameAnims = {},
		_clouds = {},
		_hiliter = nil,
		_zoom = 1,
		_projection = PublicRoomProjection.new(pack.roomdata),
		_frameClock = 0,
		_rng = Random.new(),
	}
	setmetatable(self :: any, PublicRoomRenderer)
	return (self :: any) :: PublicRoomRendererInstance
end

local function place(self: RendererState, label: ImageLabel, img: string, x: number, y: number, w: number, h: number)
	local decoded = self._images[img]
	if decoded == nil then
		label.Visible = false
		return
	end
	local zoom = self._zoom
	label.ImageContent = decoded.content
	label.ImageRectOffset = decoded.offset
	label.ImageRectSize = decoded.size
	label.Position = UDim2.fromOffset(x * zoom, y * zoom)
	label.Size = UDim2.fromOffset(w * zoom, h * zoom)
end

local function newLabel(name: string, stage: Frame): ImageLabel
	local img = Instance.new("ImageLabel")
	img.Name = name
	img.BorderSizePixel = 0
	img.BackgroundTransparency = 1
	img.ResampleMode = Enum.ResamplerMode.Pixelated
	img.ScaleType = Enum.ScaleType.Stretch
	img.Parent = stage
	return img
end

-- Lingo random(n): 1..n
local function lingoRandom(self: RendererState, n: number): number
	return self._rng:NextInteger(1, n)
end

-- Single Cloud Class.prepare
local function cloudPrepare(self: RendererState, c: CloudAnim)
	c.animFrame = 0
	local rand = lingoRandom(self, 50) - 25
	c.locH = c.startX + rand
	-- Lingo integer division truncates toward zero.
	local q = (c.startX - rand) / 2
	c.locV = if q >= 0 then math.floor(q) else -math.floor(-q)
	c.speed = lingoRandom(self, 3) - 1
	c.frame = nil
end

-- Single Cloud Class.reset
local function cloudReset(self: RendererState, c: CloudAnim)
	c.speed = lingoRandom(self, 3) - 1
	c.frame = lingoRandom(self, #c.frames)
	c.locH = c.startX
	c.locV = -40
end

local function drawCloud(self: RendererState, c: CloudAnim)
	local frame = if c.frame ~= nil then c.frames[c.frame] else nil
	if frame == nil then
		c.label.Visible = false
		return
	end
	c.label.Visible = true
	place(self, c.label, frame.img, c.locH - frame.regX, c.locV - frame.regY, frame.w, frame.h)
end

-- One movie frame of the room class scripts (prepareFrame / enterFrame both run once per frame).
local function stepFrame(self: RendererState)
	for _, a in self._frameAnims do
		a.counter += 1
		if a.counter >= a.spec.everyFrames then
			a.counter = 0
			local n = #a.spec.frames
			local nextFrame: number
			if a.spec.noRepeat and n > 1 then
				-- park_a / cinema_a Class: pick from the list that excludes the frame on show
				nextFrame = lingoRandom(self, n - 1)
				if nextFrame >= a.current then
					nextFrame += 1
				end
			else
				nextFrame = lingoRandom(self, n)
			end
			a.current = nextFrame
			local f = a.spec.frames[nextFrame]
			place(self, a.label, f.img, f.x, f.y, f.w, f.h)
		end
	end
	for _, c in self._clouds do
		c.animFrame += 1
		-- Single Cloud.update moves when (pAnimFrame mod pSpeed) = 0. pSpeed can be 0 (random(3) - 1);
		-- that case is treated as moving every frame.
		local moves = c.speed == 0 or c.animFrame % c.speed == 0
		if moves then
			c.locH += 1
			if c.locH % 2 == 0 then
				c.locV += 1
			end
			if c.locH > self._pack.stageWidth + 45 then
				cloudReset(self, c)
			end
			drawCloud(self, c)
		end
	end
end

function PublicRoomRenderer.load(self: RendererState, stage: Frame, zoom: number)
	PublicRoomRenderer.clear(self)
	loadImages(self)
	self._zoom = zoom
	local pack = self._pack

	for _, el in ipairs(pack.elements) do
		local label = newLabel(if el.id ~= "" then el.id else el.member, stage)
		table.insert(self._imageLabels, label)
		table.insert(self._depthItems, { label = label, locZ = el.locZ, order = el.order })
		local cloud = el.cloud
		if cloud ~= nil then
			local c: CloudAnim = {
				label = label,
				startX = cloud.startX,
				frames = cloud.frames,
				frame = nil,
				locH = 0,
				locV = 0,
				speed = 1,
				animFrame = 0,
			}
			cloudPrepare(self, c)
			drawCloud(self, c)
			table.insert(self._clouds, c)
			continue
		end
		place(self, label, el.img, el.x, el.y, el.w, el.h)
		label.Visible = el.visible
		local anim = el.anim
		if anim ~= nil then
			local current = 1
			for i, f in ipairs(anim.frames) do
				if f.img == el.img then
					current = i
					break
				end
			end
			-- The first change happens on the first frame for md_a (pTimer starts at 1) and after
			-- three frames for the fountains (pAnimCounter > 2).
			table.insert(self._frameAnims, {
				label = label,
				spec = anim,
				current = current,
				counter = if anim.everyFrames == 2 then 1 else 0,
			})
		end
	end

	local hil = pack.hiliter
	if hil ~= nil then
		local label = newLabel("hiliter", stage)
		local entry = pack.images[hil.img]
		if entry ~= nil then
			place(self, label, hil.img, 0, 0, entry.w, entry.h)
		end
		-- Hidden until a tile is hovered (Room Hiliter Class parks it at -10000 when no tile is hit).
		-- It keeps the template sprite's locZ, so furniture and avatars draw over it.
		label.Visible = false
		table.insert(self._imageLabels, label)
		table.insert(self._depthItems, { label = label, locZ = hil.locZ, order = hil.order })
		self._hiliter = label
	end
end

function PublicRoomRenderer.update(self: RendererState, dt: number)
	local frameTime = 1 / math.max(self._pack.tempo, 1)
	self._frameClock += dt
	local steps = 0
	while self._frameClock >= frameTime and steps < 8 do
		self._frameClock -= frameTime
		stepFrame(self)
		steps += 1
	end
	if self._frameClock > frameTime then
		self._frameClock = 0
	end
end

function PublicRoomRenderer.getStageSize(self: RendererState): (number, number)
	return self._pack.stageWidth, self._pack.stageHeight
end

function PublicRoomRenderer.getProjection(self: RendererState): PublicRoomProjection.Projection?
	return self._projection
end

function PublicRoomRenderer.getDepthItems(self: RendererState): { DepthItem }
	return self._depthItems
end

-- Room Hiliter Class.update: sprite loc = integer(getScreenCoordinate(x, y, h)); the member's
-- regpoint then places the diamond.
function PublicRoomRenderer.setHiliterTile(self: RendererState, x: number?, y: number?, h: number?)
	local img = self._hiliter
	local hil = self._pack.hiliter
	local proj = self._projection
	if img == nil or hil == nil then
		return
	end
	if x == nil or y == nil or h == nil or proj == nil then
		img.Visible = false
		return
	end
	local int = PublicRoomProjection.lingoInteger
	local locH, locV = PublicRoomProjection.screen(proj, x, y, h)
	local zoom = self._zoom
	img.Position = UDim2.fromOffset((int(locH) - hil.regX) * zoom, (int(locV) - hil.regY) * zoom)
	img.Visible = true
end

function PublicRoomRenderer.clear(self: RendererState)
	for _, img in ipairs(self._imageLabels) do
		img:Destroy()
	end
	table.clear(self._imageLabels)
	table.clear(self._depthItems)
	table.clear(self._frameAnims)
	table.clear(self._clouds)
	self._hiliter = nil
	for _, page in self._pages do page:Destroy() end
	table.clear(self._pages)
	table.clear(self._images)
	self._frameClock = 0
end

return table.freeze(PublicRoomRenderer)
