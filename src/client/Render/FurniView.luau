--!strict
-- Registered floor sprites, object animation, placement and hit testing.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")

local IsoCoord = require(Shared.Isometric.IsoCoord)
local FurniCatalog = require(Shared.Furniture.FurniCatalog)
local RealV7AtlasMeta = require(Shared.Assets.RealV7AtlasMeta)
local RealV7SpriteCache = require(script.Parent.RealV7SpriteCache)

export type FurniViewInstance = {
	itemId: string,
	defId: string,
	ownerUserId: number,
	ownerName: string,
	x: number,
	y: number,
	z: number,
	dir: number,
	state: number,
	updateData: (self: FurniViewInstance, data: any) -> (),
	update: (self: FurniViewInstance, nowSec: number, dt: number) -> (),
	setSelected: (self: FurniViewInstance, selected: boolean) -> (),
	setMoveGhosted: (self: FurniViewInstance, ghosted: boolean) -> (),
	setVisible: (self: FurniViewInstance, visible: boolean) -> (),
	getBounds3D: (self: FurniViewInstance) -> (number, number, number, number, number, number),
	getRenderZIndex: (self: FurniViewInstance) -> number,
	hitTestStage: (self: FurniViewInstance, stageX: number, stageY: number) -> boolean,
	render: (self: FurniViewInstance, zoom: number, baseZIndex: number) -> (),
	destroy: (self: FurniViewInstance) -> (),
}

type SlideAnim = {
	fromX: number,
	fromY: number,
	fromZ: number,
	toX: number,
	toY: number,
	toZ: number,
	elapsed: number,
	duration: number,
}

type FurniViewState = {
	itemId: string,
	defId: string,
	ownerUserId: number,
	ownerName: string,
	x: number,
	y: number,
	z: number,
	renderX: number,
	renderY: number,
	renderZ: number,
	dir: number,
	state: number,
	_def: FurniCatalog.FurniDef,
	_isGhost: boolean,
	_moveGhosted: boolean,
	_selected: boolean,
	_visible: boolean,
	_container: Frame,
	_sprite: ImageLabel,
	_stateBadge: TextLabel?,
	_rect: RealV7AtlasMeta.SpriteRect?,
	_lastZoom: number,
	_lastBaseZ: number,
	_dirtySprite: boolean,
	_slide: SlideAnim?,
	_diceRollLeft: number,
	_diceFace: number,
	_frame: number?,
	_frameTime: number,
	_dispenseTicks: number,
	_channel: number,
	_loops: number,
	_hitLeft: number,
	_hitTop: number,
	_hitRight: number,
	_hitBottom: number,
}

local FurniView = {}
FurniView.__index = FurniView

local COLOR_WHITE = Color3.fromRGB(255, 255, 255)
local COLOR_SELECTED = Color3.fromRGB(255, 242, 178)

-- Frame counts and update intervals in 24 Hz movie ticks.
local CYCLES: {[string]: {number}} = {
	hc_tub = {3,5}, hockey_light = {4,2}, fan_blue = {3,2}, fan_red = {3,2},
	dragon_lamp = {4,2}, dragon_lamp_jade = {4,2}, dragon_lamp_blue = {4,2},
	amber_lamp = {6,3}, birdie = {3,2},
}
local RANDOM_FRAMES: {[string]: {number}} = {
	birdbath_grey = {3,6}, snow_globe = {4,6}, lodge_lantern = {4,2}, hc_oil_lamp = {4,2},
	rcandle = {4,2}, wcandle = {4,2}, skullcandle = {4,2}, rcandleset = {3,2}, wcandleset = {3,2}, menorah = {3,2},
}

local DICE_ROLL_IDS: { [string]: boolean } = {
	hc_dice_master = true,
	holodice = true,
	spin_bottle = true,
}

local function multiplyColor(a: Color3, b: Color3): Color3
	return Color3.new(a.R * b.R, a.G * b.G, a.B * b.B)
end

local function resolveSpriteKey(spriteBase: string, dir: number, state: number): string
	local exact = string.format("%s_%d_%d", spriteBase, dir, state)
	if RealV7SpriteCache.getRect("furni", exact) ~= nil then
		return exact
	end
	local fallbackState = string.format("%s_%d_0", spriteBase, dir)
	if RealV7SpriteCache.getRect("furni", fallbackState) ~= nil then
		return fallbackState
	end
	-- Try nearest valid direction (e.g. red_tv uses 2/4, tables/lamps/plants use 0)
	for _, tryDir in { 2, 0, 4, 6 } do
		local tryKey = string.format("%s_%d_%d", spriteBase, tryDir, state)
		if RealV7SpriteCache.getRect("furni", tryKey) ~= nil then
			return tryKey
		end
		local tryKey0 = string.format("%s_%d_0", spriteBase, tryDir)
		if RealV7SpriteCache.getRect("furni", tryKey0) ~= nil then
			return tryKey0
		end
	end
	return exact
end

local function refreshSprite(self: FurniViewState)
	local spriteBase = FurniCatalog.getSpriteId(self._def)
	local displayState = if self._diceRollLeft > 0 then self._diceFace else self._frame or self.state
	local key = resolveSpriteKey(spriteBase, self.dir, displayState)

	local baseTint = COLOR_WHITE
	local tintRGB = FurniCatalog.getTintRGB(self._def)
	if tintRGB ~= nil then
		baseTint = Color3.fromRGB(tintRGB[1], tintRGB[2], tintRGB[3])
	end

	local tint = baseTint
	if self._selected then
		tint = multiplyColor(baseTint, COLOR_SELECTED)
	end

	local rect = RealV7SpriteCache.applySprite(self._sprite, "furni", key, tint)
	self._rect = rect
	self._sprite.ImageTransparency = if self._isGhost then 0.65 elseif self._moveGhosted then 1 else 0

	-- Crisp visual readout for single-frame dice/score furni (hockey_scoreboard & spin_bottle)
	local needsStateBadge = (not self._isGhost)
		and (self._def.defId == "hockey_scoreboard" or self._def.defId == "spin_bottle")
		and (displayState > 0)
	if needsStateBadge then
		local badge = self._stateBadge
		if badge == nil then
			badge = Instance.new("TextLabel")
			badge.Name = "StateReadout"
			badge.BackgroundColor3 = Color3.fromRGB(16, 20, 26)
			badge.BackgroundTransparency = 0.15
			badge.BorderSizePixel = 1
			badge.BorderColor3 = Color3.fromRGB(0, 0, 0)
			badge.Font = Enum.Font.Code
			badge.TextSize = 11
			badge.TextColor3 = if self._def.defId == "hockey_scoreboard"
				then Color3.fromRGB(255, 224, 64)
				else Color3.fromRGB(130, 245, 175)
			badge.TextXAlignment = Enum.TextXAlignment.Center
			badge.TextYAlignment = Enum.TextYAlignment.Center
			badge.Parent = self._container
			self._stateBadge = badge
		end
		badge.Text = tostring(displayState)
		badge.Visible = true
	elseif self._stateBadge ~= nil then
		self._stateBadge.Visible = false
	end

	self._dirtySprite = false
	self._lastZoom = -1
end

function FurniView.new(parent: Frame, data: any, isGhost: boolean?): FurniViewInstance?
	local def = FurniCatalog.get(data.defId)
	if def == nil then
		return nil
	end

	local container = Instance.new("Frame")
	container.Name = (if isGhost then "GhostFurni_" else "Furni_") .. tostring(data.itemId)
	container.BackgroundTransparency = 1
	container.BorderSizePixel = 0
	container.Size = UDim2.fromOffset(0, 0)
	container.Parent = parent

	local sprite = Instance.new("ImageLabel")
	sprite.Name = "Sprite"
	sprite.BackgroundTransparency = 1
	sprite.BorderSizePixel = 0
	sprite.ResampleMode = Enum.ResamplerMode.Pixelated
	sprite.Parent = container

	local initX = data.x or 0
	local initY = data.y or 0
	local initZ = data.z or 0
	local self: FurniViewState = {
		itemId = data.itemId,
		defId = data.defId,
		ownerUserId = data.ownerUserId or 0,
		ownerName = data.ownerName or "Hotel Staff",
		x = initX,
		y = initY,
		z = initZ,
		renderX = initX,
		renderY = initY,
		renderZ = initZ,
		dir = data.dir or 0,
		state = data.state or 0,
		_def = def,
		_isGhost = isGhost == true,
		_moveGhosted = false,
		_selected = false,
		_visible = true,
		_container = container,
		_sprite = sprite,
		_stateBadge = nil,
		_rect = nil,
		_lastZoom = -1,
		_lastBaseZ = -1,
		_dirtySprite = true,
		_slide = nil,
		_diceRollLeft = 0,
		_diceFace = data.state or 0,
		_frame = nil,
		_frameTime = 0,
		_dispenseTicks = 0,
		_channel = 1,
		_loops = 0,
		_hitLeft = 0,
		_hitTop = 0,
		_hitRight = 0,
		_hitBottom = 0,
	}

	setmetatable(self :: any, FurniView)
	return (self :: any) :: FurniViewInstance
end

function FurniView.updateData(self: FurniViewState, data: any)
	if data.defId ~= nil and data.defId ~= self.defId then
		local nextDef = FurniCatalog.get(data.defId)
		if nextDef ~= nil then
			self.defId = data.defId
			self._def = nextDef
			self._dirtySprite = true
		end
	end
	local prevX, prevY, prevZ = self.renderX, self.renderY, self.renderZ
	local nextX = if data.x ~= nil then data.x else self.x
	local nextY = if data.y ~= nil then data.y else self.y
	local nextZ = if data.z ~= nil then data.z else self.z
	local moved = (nextX ~= self.x) or (nextY ~= self.y) or (math.abs(nextZ - self.z) > 0.001)
	self.x = nextX
	self.y = nextY
	self.z = nextZ
	if moved then
		local manhattan = math.abs(nextX - prevX) + math.abs(nextY - prevY)
		-- Authentic Active Object Class.ls:22 (`pSlideTimePerTile = 500`): ONLY roller slides glide (0.50s,
		-- synchronized with WALK_TICK_SEC); manual Move snaps crisply to the destination tile!
		if (not self._isGhost) and data.isRollerSlide == true and manhattan > 0.01 and manhattan <= 1.1 then
			self._slide = {
				fromX = prevX,
				fromY = prevY,
				fromZ = prevZ,
				toX = nextX,
				toY = nextY,
				toZ = nextZ,
				elapsed = 0,
				duration = 0.50,
			}
		else
			self._slide = nil
			self.renderX = nextX
			self.renderY = nextY
			self.renderZ = nextZ
		end
	end
	if data.dir ~= nil and data.dir ~= self.dir then
		self.dir = data.dir
		self._dirtySprite = true
	end
	if data.dispensed and self._def.interactionType == "dispenser" then
		self._dispenseTicks = if self.defId == "ice_cream_maker" then 45 else 43
	end
	if data.state ~= nil and data.state ~= self.state then
		local spriteBase = FurniCatalog.getSpriteId(self._def)
		if (not self._isGhost) and DICE_ROLL_IDS[spriteBase] and data.state > 0 then
			self._diceRollLeft = if spriteBase == "hc_dice_master" then 2 else 0.60
			self._diceFace = ((self.state % 6) + 1)
		else
			self._diceRollLeft = 0
		end
		self._frame = nil
		self._frameTime = 0
		self._loops = 0
		self._channel = if spriteBase == "wood_tv" then math.random(3) else 1
		self.state = data.state
		self._dirtySprite = true
	end
end

function FurniView.update(self: FurniViewState, nowSec: number, dt: number)
	if self._isGhost or not self._visible then
		return
	end

	-- 1. Smooth roller slide interpolation
	local slide = self._slide
	if slide ~= nil then
		slide.elapsed += dt
		local t = math.clamp(slide.elapsed / slide.duration, 0, 1)
		self.renderX = slide.fromX + (slide.toX - slide.fromX) * t
		self.renderY = slide.fromY + (slide.toY - slide.fromY) * t
		self.renderZ = slide.fromZ + (slide.toZ - slide.fromZ) * t
		if t >= 1 then
			self._slide = nil
			self.renderX = self.x
			self.renderY = self.y
			self.renderZ = self.z
		end
	end

	-- Fridge Class holds the door open for 43 ticks. The ice cream
	-- machine switches its door and serving layers every third tick.
	if self._dispenseTicks > 0 then
		self._dispenseTicks = math.max(0, self._dispenseTicks - dt * 24)
		local frame = 1
		if self.defId == "ice_cream_maker" then
			local step = math.floor((45 - self._dispenseTicks) / 3)
			frame = if step < 1 then 0 elseif step == 1 then 7 elseif step <= 6 then step - 1 elseif step < 9 then 8 else 6
		end
		if self._dispenseTicks == 0 then frame = 0 end
		self._dirtySprite = self._dirtySprite or frame ~= self._frame
		self._frame = frame
		return
	end

	if self._diceRollLeft > 0 then
		self._diceRollLeft = math.max(0, self._diceRollLeft - dt)
		local face = if self.defId == "spin_bottle" then math.floor(nowSec * 12) % 6 + 1
			elseif math.floor(nowSec * 24) % 2 == 0 then 7 else 0
		self._dirtySprite = self._dirtySprite or face ~= self._diceFace or self._diceRollLeft == 0
		self._diceFace = face
		return
	end

	-- habbo/movie.txt runs at 24 fps. The fireplace and TV classes replace
	-- one cast member at a time. The atlas holds the corresponding composites.
	local id = self.defId
	local cycle = CYCLES[id]
	local randomFrames = RANDOM_FRAMES[id]
	if self._def.interactionType == "roller" then
		local frame = math.floor(nowSec * 12) % 3
		self._dirtySprite = self._dirtySprite or frame ~= self._frame
		self._frame = frame
		return
	end
	if self.state > 0 and (cycle or randomFrames or id == "lodge_fireplace" or id == "mode_fireplace" or id == "red_tv" or id == "wood_tv" or id == "plasma_tv") then
		self._frameTime -= dt * 24
		if self._frameTime <= 0 then
			local frame = self._frame or 0
			self._frameTime += 2
			if cycle then
				frame = frame % cycle[1] + 1
				self._frameTime += cycle[2] - 2
			elseif randomFrames then
				local nextFrame = math.random(randomFrames[1])
				if frame == nextFrame and randomFrames[2] == 2 then nextFrame = (frame + 1) % randomFrames[1] + 1 end
				frame = nextFrame
				self._frameTime += randomFrames[2] - 2
			elseif id == "mode_fireplace" then
				frame = math.random(10)
			elseif id == "lodge_fireplace" then
				-- Frame 10 is absent. The original keeps the previous member.
				local nextFrame = math.random(0, 10)
				if nextFrame < 10 then frame = nextFrame end
			elseif id == "wood_tv" then
				self._frameTime += 1
				frame = if self._channel == 1 then math.random(10) else self._channel * 5 + math.random(5)
			elseif id == "red_tv" then
				self._frameTime += math.random(36) + 10
				frame = math.random(0, 7)
			elseif frame == 13 and self._loops <= 1 then
				frame = if math.random(2) == 1 then 14 elseif self.dir == 2 then 16 else 15
				self._frameTime += math.random(100) + 48
				self._loops = 0
			else
				if self._loops == 0 then self._loops = math.random(7) end
				if frame == 13 then self._loops -= 1 end
				frame = if frame >= 13 then 1 else frame + 1
			end
			self._dirtySprite = self._dirtySprite or frame ~= self._frame
			self._frame = frame
		end
		return
	end

end

function FurniView.setSelected(self: FurniViewState, selected: boolean)
	if self._selected ~= selected then
		self._selected = selected
		self._dirtySprite = true
	end
end

function FurniView.setMoveGhosted(self: FurniViewState, ghosted: boolean)
	if self._moveGhosted ~= ghosted then
		self._moveGhosted = ghosted
		self._sprite.ImageTransparency = if self._isGhost then 0.65 elseif self._moveGhosted then 1 else 0
	end
end

function FurniView.setVisible(self: FurniViewState, visible: boolean)
	self._visible = visible
	self._container.Visible = visible
end

function FurniView.getBounds3D(self: FurniViewState): (number, number, number, number, number, number)
	local def = self._def
	local w, l = IsoCoord.rotateFootprint(def.width, def.length, self.dir)
	local topZ = self.renderZ + math.max(0.05, def.stackHeight)
	return self.renderX, self.renderX + w, self.renderY, self.renderY + l, self.renderZ, topZ
end

function FurniView.getRenderZIndex(self: FurniViewState): number
	return self._lastBaseZ
end

function FurniView.hitTestStage(self: FurniViewState, stageX: number, stageY: number): boolean
	if not self._visible or self._isGhost then
		return false
	end

	local def = self._def
	local rotW, rotL = IsoCoord.rotateFootprint(def.width, def.length, self.dir)

	-- Floor-flat rugs / walkable carpets: exact isometric footprint parallelogram test (zero corner bleed onto adjacent floor tiles!)
	if def.isRug or (def.canWalk and def.stackHeight <= 0.1) then
		local gx, gy = IsoCoord.stageToGridPlane(stageX, stageY, self.z)
		return gx >= (self.x - 0.5)
			and gx <= (self.x + rotW - 0.5)
			and gy >= (self.y - 0.5)
			and gy <= (self.y + rotL - 0.5)
	end

	-- 3D furniture: must fall inside BOTH the sprite bounds AND the exact 2D hexagonal projection of its 3D isometric volume!
	if
		stageX < self._hitLeft
		or stageX > self._hitRight
		or stageY < self._hitTop
		or stageY > self._hitBottom
	then
		return false
	end

	local minX = self.x - 0.48
	local maxX = self.x + rotW - 0.52
	local minY = self.y - 0.48
	local maxY = self.y + rotL - 0.52
	local u = stageX / 32
	if u < (minX - maxY) or u > (maxX - minY) then
		return false
	end

	local minSum = math.max(2 * minX - u, 2 * minY + u)
	local maxSum = math.min(2 * maxX - u, 2 * maxY + u)
	local visualH = math.max(def.stackHeight, 0.45)
	local minStageY = minSum * 16 - (self.z + visualH) * 32
	local maxStageY = maxSum * 16 - self.z * 32
	return stageY >= minStageY and stageY <= maxStageY
end

function FurniView.render(self: FurniViewState, zoom: number, baseZIndex: number)
	if not self._visible then
		return
	end
	if self._dirtySprite then
		refreshSprite(self)
	end

	local sx, sy = IsoCoord.gridToStage(self.renderX, self.renderY, self.renderZ)
	self._container.Position = UDim2.fromOffset(math.round(sx * zoom), math.round(sy * zoom))

	local rect = self._rect
	if rect ~= nil then
		-- Shockwave furni regPoint (ax, ay) is anchored at the tile's left-center origin (-32, 0)
		-- relative to IsoCoord's (64x32) diamond center so the sprite's bottom sits flush at y = +16!
		local relX = -32 - rect.ax
		local relY = -rect.ay
		local padX = math.min(6, math.floor(rect.w * 0.12))
		local padY = math.min(6, math.floor(rect.h * 0.12))
		self._hitLeft = sx + relX + padX
		self._hitTop = sy + relY + padY
		self._hitRight = sx + relX + rect.w - padX
		self._hitBottom = sy + relY + rect.h - padY

		if self._lastZoom ~= zoom or self._lastBaseZ ~= baseZIndex then
			self._lastZoom = zoom
			self._lastBaseZ = baseZIndex
			self._sprite.Position = UDim2.fromOffset(math.round(relX * zoom), math.round(relY * zoom))
			self._sprite.Size = UDim2.fromOffset(math.round(rect.w * zoom), math.round(rect.h * zoom))
			self._sprite.ZIndex = baseZIndex + 1
			if self._stateBadge ~= nil then
				local bw = math.round(16 * zoom)
				local bh = math.round(14 * zoom)
				self._stateBadge.Size = UDim2.fromOffset(bw, bh)
				self._stateBadge.Position = UDim2.fromOffset(
					math.round((relX + math.floor((rect.w - 16) * 0.5)) * zoom),
					math.round((relY + math.max(2, math.floor(rect.h * 0.18))) * zoom)
				)
				self._stateBadge.TextSize = math.max(10, math.round(11 * zoom))
				self._stateBadge.ZIndex = baseZIndex + 2
			end
		end
	end
end

function FurniView.destroy(self: FurniViewState)
	self._container:Destroy()
end

return FurniView
