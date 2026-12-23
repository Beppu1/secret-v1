--!strict
--[[
	RoomRenderer.luau
	Client-side 2D Habbo room render orchestrator (Milestones 1, 2 & 3).
	Owns the integer-aligned Stage Frame, SpritePool, FloorWallView (dynamic RoomStyles + hiliter),
	AvatarViews, FurniViews, unified DepthSortEngine (interleaving avatars + multi-tile stacked furni),
	real-time Placement/Move Ghost preview, avatar & furni hit-testing, and zoom/pan layout.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")

local Constants = require(Shared.Config.Constants)
local HeightmapParser = require(Shared.Room.HeightmapParser)
local RoomGeometry = require(Shared.Room.RoomGeometry)
local IsoCoord = require(Shared.Isometric.IsoCoord)
local DepthSortEngine = require(Shared.Isometric.DepthSortEngine)
local FurniCatalog = require(Shared.Furniture.FurniCatalog)
local FurniPlacement = require(Shared.Furniture.FurniPlacement)

local RealV7SpriteCache = require(script.Parent.RealV7SpriteCache)
local SpritePool = require(script.Parent.SpritePool)
local FloorWallView = require(script.Parent.FloorWallView)
local FurniView = require(script.Parent.FurniView)
local AvatarView = require(script.Parent.Parent.Avatar.AvatarView)
local PublicRoomRenderer = require(script.Parent.PublicRoomRenderer)
local PublicRoomProjection = require(Shared.Isometric.PublicRoomProjection)

export type PlacementGhostState = {
	mode: "place" | "move",
	itemId: string,
	defId: string,
	dir: number,
	valid: boolean,
	hoverX: number?,
	hoverY: number?,
	resolvedZ: number,
}

export type RoomRendererInstance = {
	loadRoom: (self: RoomRendererInstance, snapshot: any) -> (),
	clearRoom: (self: RoomRendererInstance) -> (),
	setVisible: (self: RoomRendererInstance, visible: boolean) -> (),
	toggleZoom: (self: RoomRendererInstance) -> number,
	onViewportResized: (self: RoomRendererInstance) -> (),
	addAvatar: (self: RoomRendererInstance, avatarData: any) -> (),
	removeAvatar: (self: RoomRendererInstance, userId: number) -> (),
	handleAvatarStep: (self: RoomRendererInstance, packet: any, nowSec: number) -> (),
	handleAvatarStop: (self: RoomRendererInstance, packet: any) -> (),
	handleAvatarUpdated: (self: RoomRendererInstance, packet: any) -> (),
	addFurni: (self: RoomRendererInstance, furniData: any) -> (),
	updateFurni: (self: RoomRendererInstance, furniData: any) -> (),
	removeFurni: (self: RoomRendererInstance, itemId: string) -> (),
	applyRoomStyle: (self: RoomRendererInstance, wallId: string, floorId: string) -> (),
	setHoverTile: (self: RoomRendererInstance, x: number?, y: number?) -> (),
	setSelectedUser: (self: RoomRendererInstance, userId: number?) -> (),
	setSelectedFurni: (self: RoomRendererInstance, itemId: string?) -> (),
	startPlacementGhost: (self: RoomRendererInstance, mode: "place" | "move", itemId: string, defId: string, initialDir: number?) -> (),
	rotatePlacementGhost: (self: RoomRendererInstance) -> number?,
	clearPlacementGhost: (self: RoomRendererInstance) -> (),
	validateGhostAt: (self: RoomRendererInstance, x: number, y: number) -> (boolean, number),
	getPlacementGhost: (self: RoomRendererInstance) -> PlacementGhostState?,
	pickAvatarAtScreen: (self: RoomRendererInstance, screenX: number, screenY: number) -> number?,
	pickFurniAtScreen: (self: RoomRendererInstance, screenX: number, screenY: number) -> string?,
	pickTileAtScreen: (self: RoomRendererInstance, screenX: number, screenY: number) -> (number?, number?),
	isTileHoverWalkable: (self: RoomRendererInstance, tx: number, ty: number) -> boolean,
	screenToStage: (self: RoomRendererInstance, screenX: number, screenY: number) -> (number, number),
	getDoorTile: (self: RoomRendererInstance) -> (number?, number?),
	getAvatarInspectData: (self: RoomRendererInstance, userId: number) -> any?,
	getFurniInspectData: (self: RoomRendererInstance, itemId: string) -> any?,
	getAvatarScreenHead: (self: RoomRendererInstance, userId: number) -> (number?, number?),
	getAvatarShirtRgb: (self: RoomRendererInstance, userId: number) -> { number },
	getAvatarCount: (self: RoomRendererInstance) -> number,
	getAvatarList: (self: RoomRendererInstance) -> { any },
	getPoolStats: (self: RoomRendererInstance) -> SpritePool.PoolStats,
	updateAndRender: (self: RoomRendererInstance, nowSec: number, dt: number) -> (),
	destroy: (self: RoomRendererInstance) -> (),
}

type RendererState = {
	_viewport: Frame,
	_stage: Frame,
	_camera: any,
	_pool: SpritePool.SpritePoolInstance,
	_floorWallView: FloorWallView.FloorWallViewInstance,
	_depthSorter: DepthSortEngine.DepthSortEngineInstance,
	_avatars: { [number]: AvatarView.AvatarViewInstance },
	_avatarCount: number,
	_furniViews: { [string]: FurniView.FurniViewInstance },
	_furniData: { [string]: any },
	_wallId: string,
	_floorId: string,
	_heightmap: HeightmapParser.ParsedHeightmap?,
	_geometry: RoomGeometry.BuiltRoomGeometry?,
	_stairTiles: { [string]: number },
	_doorX: number?,
	_doorY: number?,
	_doorSide: ("left" | "right")?,
	_hoverX: number?,
	_hoverY: number?,
	_selectedUserId: number?,
	_selectedFurniId: string?,
	_ghostState: PlacementGhostState?,
	_ghostView: FurniView.FurniViewInstance?,
	_dragIcon: ImageLabel?,
	_pointer: Vector2?,
	_publicRenderer: PublicRoomRenderer.PublicRoomRendererInstance?,
	_isPublicRoom: boolean,
	_publicProjection: PublicRoomProjection.Projection?,
}

local RoomRenderer = {}
RoomRenderer.__index = RoomRenderer

function RoomRenderer.new(viewport: Frame, camera: any): RoomRendererInstance
	local stage = Instance.new("Frame")
	stage.Name = "RoomStage"
	stage.BackgroundTransparency = 1
	stage.BorderSizePixel = 0
	stage.Size = UDim2.fromOffset(0, 0)
	stage.Parent = viewport

	local pool = SpritePool.new()
	local floorWallView = FloorWallView.new(pool, stage)
	local depthSorter = DepthSortEngine.new()

	local self: RendererState = {
		_viewport = viewport,
		_stage = stage,
		_camera = camera,
		_pool = pool,
		_floorWallView = floorWallView,
		_depthSorter = depthSorter,
		_avatars = {},
		_avatarCount = 0,
		_furniViews = {},
		_furniData = {},
		_wallId = "201",
		_floorId = "203",
		_heightmap = nil,
		_geometry = nil,
		_stairTiles = {},
		_doorX = nil,
		_doorY = nil,
		_doorSide = nil,
		_hoverX = nil,
		_hoverY = nil,
		_selectedUserId = nil,
		_selectedFurniId = nil,
		_ghostState = nil,
		_ghostView = nil,
		_dragIcon = nil,
		_pointer = nil,
		_publicRenderer = nil,
		_isPublicRoom = false,
		_publicProjection = nil,
	}

	setmetatable(self :: any, RoomRenderer)
	return (self :: any) :: RoomRendererInstance
end

function RoomRenderer.clearPlacementGhost(self: RendererState)
	if self._ghostState ~= nil and self._ghostState.mode == "move" then
		local origView = self._furniViews[self._ghostState.itemId]
		if origView ~= nil then
			origView:setMoveGhosted(false)
		end
	end
	if self._ghostView ~= nil then
		self._ghostView:destroy()
		self._ghostView = nil
	end
	if self._dragIcon then self._dragIcon:Destroy() end
	self._dragIcon = nil
	self._pointer = nil
	self._ghostState = nil
end

function RoomRenderer.clearRoom(self: RendererState)
	if self._publicRenderer ~= nil then
		self._publicRenderer:clear()
		self._publicRenderer = nil
	end
	self._isPublicRoom = false
	self._publicProjection = nil
	self._stage.ClipsDescendants = false

	RoomRenderer.clearPlacementGhost(self)
	for _, av in self._avatars do
		av:destroy()
	end
	table.clear(self._avatars)
	self._avatarCount = 0

	for _, fv in self._furniViews do
		fv:destroy()
	end
	table.clear(self._furniViews)
	table.clear(self._furniData)

	self._depthSorter:clear()
	self._floorWallView:clear()
	self._floorWallView:updateHiliter(nil, nil, self._camera.zoom)
	self._heightmap = nil
	self._geometry = nil
	table.clear(self._stairTiles)
	self._doorX = nil
	self._doorY = nil
	self._doorSide = nil
	self._hoverX = nil
	self._hoverY = nil
	self._selectedUserId = nil
	self._selectedFurniId = nil
end

-- Public rooms are the fixed 720x540 v7 stage, centred in the viewport. The camera origin is
-- kept equal to the stage position so screenToStage / stageToScreen (tile picking, avatar
-- clicks, chat bubbles) use the same transform the sprites are drawn with.
local function centerPublicStage(self: RendererState, vpSize: Vector2)
	local pub = self._publicRenderer
	if pub == nil then
		return
	end
	local zoom = self._camera.zoom
	local stageW, stageH = pub:getStageSize()
	self._stage.Size = UDim2.fromOffset(stageW * zoom, stageH * zoom)
	self._camera.originX = math.floor((vpSize.X - stageW * zoom) / 2)
	self._camera.originY = math.floor((vpSize.Y - stageH * zoom) / 2)
	self._camera:applyToStage(self._stage)
end

function RoomRenderer.setVisible(self: RendererState, visible: boolean)
	self._stage.Visible = visible
end

function RoomRenderer.loadRoom(self: RendererState, snapshot: any)
	RoomRenderer.clearRoom(self)

	if snapshot.roomType == "public" then
		local pubRenderer = PublicRoomRenderer.new(snapshot.modelId)
		if pubRenderer ~= nil then
			self._publicRenderer = pubRenderer
			self._isPublicRoom = true
			self._publicProjection = pubRenderer:getProjection()
			-- The v7 room is drawn on the 720x540 Shockwave stage; anything past its edge is not shown.
			self._stage.ClipsDescendants = true
			pubRenderer:load(self._stage, self._camera.zoom)
			local vpSize = self._viewport.AbsoluteSize
			if vpSize.X <= 0 or vpSize.Y <= 0 then
				vpSize = Vector2.new(1280, 720)
			end
			centerPublicStage(self, vpSize)

			-- Parse heightmap for public rooms so avatars can walk and depth-sort
			if type(snapshot.heightmap) == "string" and snapshot.heightmap ~= "" then
				local parsed = HeightmapParser.parse(snapshot.heightmap)
				local geom = RoomGeometry.build(parsed, snapshot.doorX, snapshot.doorY)
				self._heightmap = parsed
				self._geometry = geom
				table.clear(self._stairTiles)
				for _, tile in ipairs(geom.tiles) do
					if tile.stairDir ~= "none" then
						self._stairTiles[string.format("%d_%d", tile.x, tile.y)] = tile.z
					end
				end
				self._doorX = snapshot.doorX
				self._doorY = snapshot.doorY
				self._doorSide = nil
				for _, w in ipairs(geom.walls) do
					if w.isDoorCutout and (w.side == "left" or w.side == "right") then
						self._doorSide = w.side
						break
					end
				end
			end

			if type(snapshot.avatars) == "table" then
				for _, avData in snapshot.avatars do
					RoomRenderer.addAvatar(self, avData)
				end
			end
			return
		end
	end

	local parsed = HeightmapParser.parse(snapshot.heightmap)
	local geom = RoomGeometry.build(parsed, snapshot.doorX, snapshot.doorY)
	self._heightmap = parsed
	self._geometry = geom
	table.clear(self._stairTiles)
	for _, tile in ipairs(geom.tiles) do
		if tile.stairDir ~= "none" then
			self._stairTiles[string.format("%d_%d", tile.x, tile.y)] = tile.z
		end
	end
	self._doorX = snapshot.doorX
	self._doorY = snapshot.doorY
	self._doorSide = nil
	for _, w in ipairs(geom.walls) do
		if w.isDoorCutout and (w.side == "left" or w.side == "right") then
			self._doorSide = w.side
			break
		end
	end
	self._wallId = snapshot.wallId or "201"
	self._floorId = snapshot.floorId or "203"

	local vpSize = self._viewport.AbsoluteSize
	if vpSize.X <= 0 or vpSize.Y <= 0 then
		vpSize = Vector2.new(1280, 720)
	end
	self._camera:centerOnBounds(geom.bounds, vpSize)
	self._camera:applyToStage(self._stage)
	self._floorWallView:build(geom, self._camera.zoom, self._wallId, self._floorId)

	if type(snapshot.furni) == "table" then
		for _, fData in snapshot.furni do
			RoomRenderer.addFurni(self, fData)
		end
	end
	if type(snapshot.avatars) == "table" then
		for _, avData in snapshot.avatars do
			RoomRenderer.addAvatar(self, avData)
		end
	end
end

function RoomRenderer.applyRoomStyle(self: RendererState, wallId: string, floorId: string)
	self._wallId = wallId
	self._floorId = floorId
	if self._geometry ~= nil then
		self._floorWallView:build(self._geometry, self._camera.zoom, self._wallId, self._floorId)
	end
end

function RoomRenderer.toggleZoom(self: RendererState): number
	local nextZoom = if self._camera.zoom == 1 then 2 else 1
	local vpSize = self._viewport.AbsoluteSize
	if vpSize.X <= 0 or vpSize.Y <= 0 then
		vpSize = Vector2.new(1280, 720)
	end
	self._camera:setZoom(nextZoom, vpSize)
	self._camera:applyToStage(self._stage)
	if self._isPublicRoom and self._publicRenderer ~= nil then
		self._publicRenderer:load(self._stage, nextZoom)
		centerPublicStage(self, vpSize)
	elseif self._geometry ~= nil then
		self._floorWallView:build(self._geometry, self._camera.zoom, self._wallId, self._floorId)
	end
	return self._camera.zoom
end

function RoomRenderer.onViewportResized(self: RendererState)
	local vpSize = self._viewport.AbsoluteSize
	if vpSize.X <= 0 or vpSize.Y <= 0 then
		return
	end
	if self._isPublicRoom and self._publicRenderer ~= nil then
		centerPublicStage(self, vpSize)
		return
	end
	if self._geometry == nil then
		return
	end
	self._camera:centerOnBounds(self._geometry.bounds, vpSize)
	self._camera:applyToStage(self._stage)
end

function RoomRenderer.addAvatar(self: RendererState, avatarData: any)
	local existing = self._avatars[avatarData.userId]
	if existing ~= nil then
		existing:destroy()
		self._depthSorter:remove("a:" .. tostring(avatarData.userId))
		self._avatarCount = math.max(0, self._avatarCount - 1)
	end
	local view = AvatarView.new(self._stage, avatarData)
	if self._isPublicRoom and self._publicProjection ~= nil then
		view:setPublicProjection(self._publicProjection)
	end
	self._avatars[avatarData.userId] = view
	self._avatarCount += 1
end

function RoomRenderer.removeAvatar(self: RendererState, userId: number)
	local existing = self._avatars[userId]
	if existing ~= nil then
		existing:destroy()
		self._avatars[userId] = nil
		self._depthSorter:remove("a:" .. tostring(userId))
		self._avatarCount = math.max(0, self._avatarCount - 1)
	end
	if self._selectedUserId == userId then
		self._selectedUserId = nil
	end
end

function RoomRenderer.handleAvatarStep(self: RendererState, packet: any, nowSec: number)
	local av = self._avatars[packet.userId]
	if av == nil then
		return
	end
	av:startStep(
		packet.fromX,
		packet.fromY,
		packet.fromZ,
		packet.toX,
		packet.toY,
		packet.toZ,
		packet.bodyDir,
		packet.headDir,
		packet.durationMs or Constants.WALK_TICK_MS,
		nowSec
	)
end

function RoomRenderer.handleAvatarStop(self: RendererState, packet: any)
	local av = self._avatars[packet.userId]
	if av == nil then
		return
	end
	av:stopAt(packet.x, packet.y, packet.z, packet.bodyDir, packet.headDir, packet.action or "std")
end

function RoomRenderer.handleAvatarUpdated(self: RendererState, packet: any)
	local av = self._avatars[packet.userId]
	if av == nil then
		return
	end
	av:applyUpdate(packet)
end

-- =========================================================================
-- Milestone 3: Furni lifecycle & Ghost Preview
-- =========================================================================

function RoomRenderer.addFurni(self: RendererState, furniData: any)
	local existing = self._furniViews[furniData.itemId]
	if existing ~= nil then
		existing:destroy()
		self._depthSorter:remove("f:" .. furniData.itemId)
	end
	local view = FurniView.new(self._stage, furniData, false)
	if view ~= nil then
		self._furniViews[furniData.itemId] = view
		self._furniData[furniData.itemId] = {
			itemId = furniData.itemId,
			defId = furniData.defId,
			dedication = furniData.dedication,
			ownerUserId = furniData.ownerUserId,
			ownerName = furniData.ownerName,
			x = furniData.x,
			y = furniData.y,
			z = furniData.z,
			dir = furniData.dir,
			state = furniData.state or 0,
		}
		if self._selectedFurniId == furniData.itemId then
			view:setSelected(true)
		end
	end
end

function RoomRenderer.updateFurni(self: RendererState, furniData: any)
	local view = self._furniViews[furniData.itemId]
	if view == nil then
		RoomRenderer.addFurni(self, furniData)
		return
	end
	view:updateData(furniData)
	self._furniData[furniData.itemId] = {
		itemId = furniData.itemId,
		defId = furniData.defId,
		dedication = furniData.dedication or self._furniData[furniData.itemId].dedication,
		ownerUserId = furniData.ownerUserId,
		ownerName = furniData.ownerName,
		x = furniData.x,
		y = furniData.y,
		z = furniData.z,
		dir = furniData.dir,
		state = furniData.state or 0,
	}
end

function RoomRenderer.removeFurni(self: RendererState, itemId: string)
	local view = self._furniViews[itemId]
	if view ~= nil then
		view:destroy()
		self._furniViews[itemId] = nil
	end
	self._furniData[itemId] = nil
	self._depthSorter:remove("f:" .. itemId)
	if self._selectedFurniId == itemId then
		self._selectedFurniId = nil
	end
end

function RoomRenderer.startPlacementGhost(
	self: RendererState,
	mode: "place" | "move",
	itemId: string,
	defId: string,
	initialDir: number?
)
	RoomRenderer.clearPlacementGhost(self)
	local def = FurniCatalog.get(defId)
	if def == nil then
		return
	end
	local dir = initialDir or def.allowedDirs[1] or 0
	if not FurniCatalog.isAllowedDirection(def, dir) then
		dir = def.allowedDirs[1] or 0
	end
	local original = if mode == "move" then self._furniData[itemId] else nil
	local gv = FurniView.new(self._stage, {
		itemId = itemId,
		defId = defId,
		x = self._hoverX or 1,
		y = self._hoverY or 1,
		z = 0,
		dir = dir,
		state = if original then original.state else 0,
	}, true)
	if gv == nil then
		return
	end
	gv:setVisible(false)
	self._ghostView = gv
	-- Object Mover Class uses the small member at 60% blend off the floor.
	local icon = Instance.new("ImageLabel")
	icon.Name = "MovingFurniIcon"
	icon.Visible = false
	icon.BackgroundTransparency = 1
	icon.ResampleMode = Enum.ResamplerMode.Pixelated
	icon.ZIndex = DepthSortEngine.overlayZIndex(61)
	local tint = FurniCatalog.getTintRGB(def)
	local rect = RealV7SpriteCache.applySprite(icon, "furni_small", FurniCatalog.getSpriteId(def) .. "_small",
		if tint then Color3.fromRGB(tint[1],tint[2],tint[3]) else nil)
	if rect then
		icon.Size = UDim2.fromOffset(rect.w, rect.h)
		icon.AnchorPoint = Vector2.new(0.5, 0.5)
		icon.ImageTransparency = 0.4
		icon.Parent = self._viewport
		self._dragIcon = icon
	else
		icon:Destroy()
	end
	if mode == "move" then
		local origView = self._furniViews[itemId]
		if origView ~= nil then
			origView:setMoveGhosted(true)
		end
	end
	self._ghostState = {
		mode = mode,
		itemId = itemId,
		defId = defId,
		dir = dir,
		valid = false,
		hoverX = self._hoverX,
		hoverY = self._hoverY,
		resolvedZ = 0,
	}
end

function RoomRenderer.rotatePlacementGhost(self: RendererState): number?
	local gs = self._ghostState
	if gs == nil then
		return nil
	end
	local def = FurniCatalog.get(gs.defId)
	if def == nil then
		return nil
	end
	gs.dir = FurniCatalog.nextAllowedDirection(def, gs.dir)
	if self._ghostView ~= nil then
		self._ghostView:updateData({ dir = gs.dir })
	end
	return gs.dir
end

function RoomRenderer.getPlacementGhost(self: RendererState): PlacementGhostState?
	return self._ghostState
end

-- Confirmations can arrive before the first render, or after a rotation
-- or pointer change. Validate the actual target against the current snapshot.
function RoomRenderer.validateGhostAt(self: RendererState, x: number, y: number): (boolean, number)
	local gs, hm = self._ghostState, self._heightmap
	if gs == nil or hm == nil then return false, 0 end
	local def = FurniCatalog.get(gs.defId)
	if def == nil then return false, 0 end
	local positions = {}
	for userId, av in self._avatars do
		positions[userId] = { x = av.gridX, y = av.gridY }
	end
	local ok, z = FurniPlacement.validatePlacement(
		hm, self._furniData, positions, def, x, y, gs.dir,
		self._doorX or -1, self._doorY or -1, if gs.mode == "move" then gs.itemId else nil
	)
	return ok, z
end

function RoomRenderer.setHoverTile(self: RendererState, x: number?, y: number?)
	self._hoverX = x
	self._hoverY = y
end

function RoomRenderer.setSelectedUser(self: RendererState, userId: number?)
	self._selectedUserId = userId
	for uid, av in self._avatars do
		av:setSelected(uid == userId)
	end
end

function RoomRenderer.setSelectedFurni(self: RendererState, itemId: string?)
	self._selectedFurniId = itemId
	for fid, fv in self._furniViews do
		fv:setSelected(fid == itemId)
	end
end

function RoomRenderer.screenToStage(self: RendererState, screenX: number, screenY: number): (number, number)
	-- screenX, screenY are in Roblox's canonical GuiInset-relative space (input.Position, or
	-- GetMouseLocation() - GuiService:GetGuiInset()). self._viewport.AbsolutePosition is in
	-- that exact same GuiInset-relative space (e.g. (0, -58) when IgnoreGuiInset=true), so
	-- subtracting (vpAbs + origin) cancels GuiInset identically to 0.0px across Studio & live!
	local ox = self._camera.originX
	local oy = self._camera.originY
	local vpAbs = self._viewport.AbsolutePosition
	if vpAbs ~= nil then
		ox += vpAbs.X
		oy += vpAbs.Y
	end
	return (screenX - ox) / self._camera.zoom, (screenY - oy) / self._camera.zoom
end

function RoomRenderer.isTileHoverWalkable(self: RendererState, tx: number, ty: number): boolean
	local hm = self._heightmap
	if hm == nil then
		return false
	end
	if hm:getHeight(tx, ty) == nil then
		return false
	end
	if self._doorX == tx and self._doorY == ty then
		return true
	end
	-- Determine whether the topmost furniture covering (tx, ty) allows walking/sitting/laying
	local topFurni: any = nil
	local topZ = -math.huge
	for _, f in self._furniData do
		local def = FurniCatalog.get(f.defId)
		if def ~= nil then
			local cells = FurniPlacement.getFootprintTiles(f.x, f.y, def.width, def.length, f.dir)
			for _, cell in ipairs(cells) do
				if cell.x == tx and cell.y == ty then
					local topSurface = (f.z or 0) + (def.stackHeight or 0)
					if topSurface >= topZ then
						topZ = topSurface
						topFurni = f
					end
					break
				end
			end
		end
	end
	if topFurni == nil then
		return true
	end
	local topDef = FurniCatalog.get(topFurni.defId)
	if topDef == nil then
		return true
	end
	if topDef.canWalk or topDef.isRug or topDef.canSit or topDef.canLay then
		return true
	end
	if topDef.interactionType == "gate" and (topFurni.state or 0) == 1 then
		return true
	end
	return false
end

function RoomRenderer.pickAvatarAtScreen(self: RendererState, screenX: number, screenY: number): number?
	local stageX, stageY = RoomRenderer.screenToStage(self, screenX, screenY)
	local bestId: number? = nil
	local bestDepth = -math.huge
	for uid, av in self._avatars do
		if av:hitTestStage(stageX, stageY) then
			-- Match exact rendered DepthSortEngine painter's order (falling back to full-weight x + y + z)
			local rz = self._depthSorter:getZIndex("a:" .. tostring(uid))
			local depth = if rz ~= nil then rz else (av.renderX + av.renderY + av.renderZ)
			if depth > bestDepth then
				bestDepth = depth
				bestId = uid
			end
		end
	end
	return bestId
end

function RoomRenderer.pickFurniAtScreen(self: RendererState, screenX: number, screenY: number): string?
	local stageX, stageY = RoomRenderer.screenToStage(self, screenX, screenY)
	local bestId: string? = nil
	local bestDepth = -math.huge
	for fid, fv in self._furniViews do
		if fv:hitTestStage(stageX, stageY) then
			local def = FurniCatalog.get(fv.defId)
			local isRug = def ~= nil and def.isRug
			-- Prefer exact rendered DepthSortEngine ZIndex (front-most & top-stacked item always wins!),
			-- falling back cleanly to isometric depth + z height before first render pass.
			local rz = fv:getRenderZIndex()
			local depth = if rz >= 0
				then rz + (if isRug then -100000 else 0)
				else fv.x + fv.y + fv.z * 2.0 + (if isRug then -100 else 0)
			if depth > bestDepth then
				bestDepth = depth
				bestId = fid
			end
		end
	end
	return bestId
end

function RoomRenderer.pickTileAtScreen(self: RendererState, screenX: number, screenY: number): (number?, number?)
	local hm = self._heightmap
	if hm == nil then
		return nil, nil
	end
	local stageX, stageY = RoomRenderer.screenToStage(self, screenX, screenY)
	local proj = self._publicProjection
	if self._isPublicRoom and proj ~= nil then
		-- Room Geometry Class.getWorldCoordinate on the template's projection.
		local tx, ty = PublicRoomProjection.world(proj, function(x: number, y: number): number?
			return hm:getHeight(x, y)
		end, stageX, stageY)
		return tx, ty
	end
	-- A click on a raised tabletop projects onto a different floor tile.
	-- Test each support at its own height before falling back to the floor.
	local ghost = self._ghostState
	if ghost then self._pointer = Vector2.new(screenX, screenY) end
	local moving = if ghost then FurniCatalog.get(ghost.defId) else nil
	if ghost and moving and not moving.isRug then
		local bestZ, bestX, bestY = -math.huge, nil, nil
		for id, item in self._furniData do
			if ghost.mode == "move" and id == ghost.itemId then continue end
			local support = FurniCatalog.get(item.defId)
			if not support or not support.canStack or support.isRug then continue end
			local top = item.z + support.stackHeight
			if top <= bestZ then continue end
			local x, y = IsoCoord.stageToTilePlane(stageX, stageY, top)
			local w, h = IsoCoord.rotateFootprint(support.width, support.length, item.dir)
			if x >= item.x and x < item.x + w and y >= item.y and y < item.y + h then
				bestZ, bestX, bestY = top, x, y
			end
		end
		if bestX and bestY then return bestX, bestY end
	end
	local stairTiles = self._stairTiles

	-- Top-to-bottom elevation pick: higher elevations always win over lower stairs/floors,
	-- and stairs match their exact -8px (+0.25 z) visual render elevation!
	for i = 1, #hm.distinctHeightsDesc do
		local h = hm.distinctHeightsDesc[i]
		local sx, sy = IsoCoord.stageToTilePlane(stageX, stageY, h + 0.25)
		local stairZ = stairTiles[string.format("%d_%d", sx, sy)]
		if stairZ ~= nil and math.abs(stairZ - h) < 1e-4 then
			return sx, sy
		end
		local tx, ty = IsoCoord.stageToTilePlane(stageX, stageY, h)
		local actualH = hm:getHeight(tx, ty)
		if actualH ~= nil and math.abs(actualH - h) < 1e-4 then
			return tx, ty
		end
	end
	return nil, nil
end

function RoomRenderer.getDoorTile(self: RendererState): (number?, number?)
	return self._doorX, self._doorY
end

function RoomRenderer.getAvatarInspectData(self: RendererState, userId: number): any?
	local av = self._avatars[userId]
	if av == nil then
		return nil
	end
	return {
		userId = av.userId,
		name = av.name,
		figure = av.figure,
		gender = av.gender,
		motto = av.motto,
		badgeCode = av.badgeCode,
		badgeVisible = av.badgeVisible,
		ownedBadges = av.ownedBadges,
		x = av.gridX,
		y = av.gridY,
		action = av.action,
		danceStyle = av.danceStyle,
	}
end

function RoomRenderer.getFurniInspectData(self: RendererState, itemId: string): any?
	local d = self._furniData[itemId]
	if d == nil then
		return nil
	end
	local def = FurniCatalog.get(d.defId)
	return {
		itemId = d.itemId,
		defId = d.defId,
		dedication = d.dedication,
		ownerUserId = d.ownerUserId,
		ownerName = d.ownerName,
		x = d.x,
		y = d.y,
		z = d.z,
		dir = d.dir,
		state = d.state,
		def = def,
	}
end

function RoomRenderer.getAvatarScreenHead(self: RendererState, userId: number): (number?, number?)
	local av = self._avatars[userId]
	if av == nil then
		return nil, nil
	end
	local hx, hy = av:getStageHeadPosition()
	return self._camera:stageToScreen(hx, hy)
end

function RoomRenderer.getAvatarShirtRgb(self: RendererState, userId: number): { number }
	local av = self._avatars[userId]
	if av == nil then
		return { 220, 224, 232 }
	end
	return av:getShirtRgb()
end

function RoomRenderer.getAvatarCount(self: RendererState): number
	return self._avatarCount
end

type PublicDepthEntry = {
	locZ: number,
	kind: number, -- 0 = template sprite, 1 = avatar sprite (avatars take later sprite channels)
	order: number,
	label: ImageLabel?,
	avatar: AvatarView.AvatarViewInstance?,
	isShadow: boolean,
}

local function publicDepthLess(a: PublicDepthEntry, b: PublicDepthEntry): boolean
	if a.locZ ~= b.locZ then
		return a.locZ < b.locZ
	end
	if a.kind ~= b.kind then
		return a.kind < b.kind
	end
	if a.order ~= b.order then
		return a.order < b.order
	end
	-- An avatar's shadow (locZ - 3) never ties its own figure; this only keeps the sort strict.
	return a.isShadow and not b.isShadow
end

-- Public rooms draw like Director's score: every template sprite and every avatar sprite is
-- ordered by locZ (template locZ; Human Class EX figure = screen locZ + tOffZ, shadow = figure - 3).
-- The order becomes dense ZIndex values from the backdrop band up, so the template's high locZ
-- values (up to 1,000,000) never reach the overlay / UI bands.
local function renderPublicRoom(self: RendererState, nowSec: number, dt: number)
	local pub = self._publicRenderer
	local hm = self._heightmap

	if pub ~= nil then
		pub:update(dt)
		local hx, hy = self._hoverX, self._hoverY
		local h: number? = nil
		if hx ~= nil and hy ~= nil and hm ~= nil then
			h = hm:getHeight(hx, hy)
		end
		pub:setHiliterTile(hx, hy, h)
	end

	local entries: { PublicDepthEntry } = {}
	if pub ~= nil then
		for _, item in pub:getDepthItems() do
			table.insert(entries, { locZ = item.locZ, kind = 0, order = item.order, label = item.label, avatar = nil, isShadow = false })
		end
	end
	for userId, av in self._avatars do
		av:update(nowSec, dt)
		local locZ = av:getPublicLocZ() or 0
		table.insert(entries, { locZ = locZ, kind = 1, order = userId, label = nil, avatar = av, isShadow = false })
		table.insert(entries, { locZ = locZ - 3, kind = 1, order = userId, label = nil, avatar = av, isShadow = true })
	end
	table.sort(entries, publicDepthLess)

	local bodyZ: { [any]: number } = {}
	local shadowZ: { [any]: number } = {}
	local z = Constants.Z_BANDS.BACKDROP_MIN
	for _, e in entries do
		local label = e.label
		local av = e.avatar
		if label ~= nil then
			if label.ZIndex ~= z then
				label.ZIndex = z
			end
			z += 1
		elseif av ~= nil and e.isShadow then
			shadowZ[av] = z
			z += 1
		elseif av ~= nil then
			bodyZ[av] = z
			z += Constants.Z_BANDS.ENTITY_STRIDE
		end
	end

	local zoom = self._camera.zoom
	for _, av in self._avatars do
		av:render(zoom, bodyZ[av] or Constants.Z_BANDS.BACKDROP_MIN, shadowZ[av])
	end
end

function RoomRenderer.updateAndRender(self: RendererState, nowSec: number, dt: number)
	local hm = self._heightmap
	if self._isPublicRoom then
		renderPublicRoom(self, nowSec, dt)
		return
	end
	if hm == nil then
		return
	end

	do
		self._camera:applyToStage(self._stage)

		-- Classic 2:1 diamond hover hiliter (lifts +0.25 z = -8px on stairs so it sits flush on stair treads)
		if self._hoverX ~= nil and self._hoverY ~= nil then
			local h = hm:getHeight(self._hoverX, self._hoverY)
			if h ~= nil then
				local hoverZ = h
				local stairZ = self._stairTiles[string.format("%d_%d", self._hoverX, self._hoverY)]
				if stairZ ~= nil then
					hoverZ = h + 0.25
				end
				local hx, hy = IsoCoord.gridToStage(self._hoverX, self._hoverY, hoverZ)
				self._floorWallView:updateHiliter(hx, hy, self._camera.zoom)
			else
				self._floorWallView:updateHiliter(nil, nil, self._camera.zoom)
			end
		else
			self._floorWallView:updateHiliter(nil, nil, self._camera.zoom)
		end
	end

	-- Unified DepthSortEngine pass across ALL 3D furniture + ALL avatars;
	-- Floor-flat rugs (`def.isRug`) render in the dedicated `FLOOR_FLAT_MIN` band (40000..49999)
	-- matching 2005 Shockwave `rug*.props` (`#zshift = -9000`) so avatars walking behind/beside rugs never clip!
	for itemId, fv in self._furniViews do
		fv:update(nowSec, dt)
		local def = FurniCatalog.get(fv.defId)
		if def ~= nil and def.isRug then
			self._depthSorter:remove("f:" .. itemId)
			local flatZ = DepthSortEngine.floorFlatZIndex(fv.renderX, fv.renderY, fv.renderZ)
			fv:render(self._camera.zoom, flatZ)
		else
			local minX, maxX, minY, maxY, minZ, maxZ = fv:getBounds3D()
			self._depthSorter:upsert({
				id = "f:" .. itemId,
				minX = minX,
				maxX = maxX,
				minY = minY,
				maxY = maxY,
				minZ = minZ,
				maxZ = maxZ,
				zShift = 0,
			})
		end
	end

	for userId, av in self._avatars do
		av:update(nowSec, dt)

		self._depthSorter:upsert({
			id = "a:" .. tostring(userId),
			minX = av.renderX,
			maxX = av.renderX + 1,
			minY = av.renderY,
			maxY = av.renderY + 1,
			minZ = av.renderZ,
			maxZ = av.renderZ + 1.8,
			zShift = 1,
		})
	end

	local sortResult = self._depthSorter:solve()
	for itemId, fv in self._furniViews do
		local def = FurniCatalog.get(fv.defId)
		if def == nil or not def.isRug then
			local zIndex = sortResult.zIndexById["f:" .. itemId] or Constants.Z_BANDS.ENTITY_MIN
			fv:render(self._camera.zoom, zIndex)
		end
	end
	for userId, av in self._avatars do
		local zIndex = sortResult.zIndexById["a:" .. tostring(userId)] or Constants.Z_BANDS.ENTITY_MIN
		-- Authentic Wall Door Class.ls recessed doorway framing: avatars standing strictly inside (doorX, doorY)
		-- render between DoorOpen/DoorMask (+1/+2) and WallDoorCut (+40) until they step into the room!
		-- Bounded tightly around (doorX, doorY) so multi-wing rooms (model_q/r) never clip other floor tiles!
		if
			self._doorX ~= nil
			and self._doorY ~= nil
			and self._doorSide ~= nil
			and math.abs(av.renderX - self._doorX) < 0.55
			and math.abs(av.renderY - self._doorY) < 0.55
		then
			if self._doorSide == "right" then
				zIndex = DepthSortEngine.wallZIndex(self._doorX, self._doorY + 1) + 5
			else
				zIndex = DepthSortEngine.wallZIndex(self._doorX + 1, self._doorY) + 5
			end
		end
		av:render(self._camera.zoom, zIndex)
	end

	-- Object Mover switches between the actual sprite at the snapped
	-- coordinates and the small Hand image following the pointer.
	local gs, gv = self._ghostState, self._ghostView
	if gs and gv then
		local x, y = self._hoverX, self._hoverY
		gs.hoverX, gs.hoverY = x, y
		gs.valid = false
		if x and y then
			local ok, z = RoomRenderer.validateGhostAt(self, x, y)
			gs.valid, gs.resolvedZ = ok, z
			if ok then
				gv:updateData({x=x, y=y, z=z, dir=gs.dir})
			end
		end
		gv:setVisible(gs.valid)
		if gs.valid then gv:render(self._camera.zoom, DepthSortEngine.overlayZIndex(60)) end
		local icon, pointer = self._dragIcon, self._pointer
		if icon and pointer then
			icon.Visible = not gs.valid
			local origin = self._viewport.AbsolutePosition
			icon.Position = UDim2.fromOffset(pointer.X - origin.X, pointer.Y - origin.Y)
		end
	end
end

function RoomRenderer.getAvatarList(self: RendererState): { any }
	local out: { any } = {}
	for userId, av in self._avatars do
		table.insert(out, {
			userId = userId,
			name = av.name,
		})
	end
	table.sort(out, function(a: any, b: any): boolean
		return a.userId < b.userId
	end)
	return out
end

function RoomRenderer.getPoolStats(self: RendererState): SpritePool.PoolStats
	return self._pool:getStats()
end

function RoomRenderer.destroy(self: RendererState)
	RoomRenderer.clearRoom(self)
	self._floorWallView:destroy()
	self._pool:destroy()
	self._stage:Destroy()
end

return RoomRenderer
