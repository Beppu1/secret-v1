--!strict
--[[
	AvatarView.luau
	Authentic 1:1 Habbo Shockwave layered avatar renderer (hh_people_1.cst + hh_people_2.cst).
	Renders all 13 classic Human Class EX layers (sd, lh, ls, bd, sh, lg, ch, hd, fc, ey, hr, rh, rs)
	via RealV7SpriteCache with hardware GPU Shockwave Ink-41 tinting (ImageColor3 + V7 #EEEEEE clamp),
	full 8-direction facing, 4-frame walk cycle, sit, lay, wave, speaking mouth, blink/expressions,
	4-style dance offsets, independent head direction, and real Habbo badge icons.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")

local Constants = require(Shared.Config.Constants)
local FigureCodec = require(Shared.Avatar.FigureCodec)
local AvatarAnimator = require(Shared.Avatar.AvatarAnimator)
local IsoCoord = require(Shared.Isometric.IsoCoord)
local DepthSortEngine = require(Shared.Isometric.DepthSortEngine)
local RealV7SpriteCache = require(script.Parent.Parent.Render.RealV7SpriteCache)

export type AvatarStateData = {
	userId: number,
	name: string,
	figure: string,
	gender: "M" | "F",
	motto: string?,
	badgeCode: string?,
	badgeVisible: boolean?,
	ownedBadges: { string }?,
	x: number,
	y: number,
	z: number,
	bodyDir: number,
	headDir: number,
	action: string,
	danceStyle: number?,
	carryItem: string?,
	isSleeping: boolean?,
	isMoving: boolean,
}

type StepAnim = {
	fromX: number,
	fromY: number,
	fromZ: number,
	toX: number,
	toY: number,
	toZ: number,
	startSec: number,
	durationSec: number,
}

type AvatarModels = {
	hd: string,
	ey: string,
	hr: string,
	ch: string,
	lg: string,
	sh: string,
}

type AvatarViewState = {
	userId: number,
	name: string,
	figure: string,
	gender: "M" | "F",
	motto: string,
	badgeCode: string,
	badgeVisible: boolean,
	ownedBadges: { string },
	gridX: number,
	gridY: number,
	gridZ: number,
	renderX: number,
	renderY: number,
	renderZ: number,
	bodyDir: number,
	headDir: number,
	action: string,
	danceStyle: number,
	carryItem: string,
	selected: boolean,
	_animator: AvatarAnimator.AvatarAnimatorInstance,
	_animTick: number,
	_drinkTimer: number,
	_step: StepAnim?,
	_root: Frame,
	_layers: { [string]: ImageLabel },
	_zzzLabel: TextLabel,
	_selectArrow: ImageLabel,
	_models: AvatarModels,
	_palette: {
		hair: Color3,
		skin: Color3,
		shirt: Color3,
		pants: Color3,
		shoes: Color3,
		shirtRgb: { number },
	},
	_lastStageX: number,
	_lastStageY: number,
	_stageOffX: number,
	_stageOffY: number,
}

export type AvatarViewInstance = {
	userId: number,
	name: string,
	figure: string,
	gender: "M" | "F",
	motto: string,
	badgeCode: string,
	badgeVisible: boolean,
	ownedBadges: { string },
	gridX: number,
	gridY: number,
	gridZ: number,
	renderX: number,
	renderY: number,
	renderZ: number,
	bodyDir: number,
	headDir: number,
	action: string,
	danceStyle: number,
	startStep: (
		self: AvatarViewInstance,
		fromX: number,
		fromY: number,
		fromZ: number,
		toX: number,
		toY: number,
		toZ: number,
		bodyDir: number,
		headDir: number,
		durationMs: number,
		nowSec: number
	) -> (),
	stopAt: (
		self: AvatarViewInstance,
		x: number,
		y: number,
		z: number,
		bodyDir: number,
		headDir: number,
		action: string
	) -> (),
	applyUpdate: (self: AvatarViewInstance, packet: any) -> (),
	setSelected: (self: AvatarViewInstance, isSelected: boolean) -> (),
	update: (self: AvatarViewInstance, nowSec: number, dt: number) -> (),
	render: (self: AvatarViewInstance, zoom: number, baseZIndex: number) -> (),
	hitTestStage: (self: AvatarViewInstance, stageX: number, stageY: number) -> boolean,
	getShirtRgb: (self: AvatarViewInstance) -> { number },
	getStageHeadPosition: (self: AvatarViewInstance) -> (number, number),
	setStageOffset: (self: AvatarViewInstance, offX: number, offY: number) -> (),
	destroy: (self: AvatarViewInstance) -> (),
}

local AvatarView = {}
AvatarView.__index = AvatarView

local PART_KEYS = { "sd", "lh", "ls", "bd", "sh", "lg", "ch", "hd", "fc", "ey", "hr", "rh", "rs", "ri" }

-- Authentic full-color Sulake hh_people_1/2.cst hand item models (rendered with zero muddy tinting!)
local CARRY_MODEL_BY_ITEM: { [string]: string } = {
	cola = "001",
	water = "001",
	juice = "001",
	soda = "001",
	icecream = "003",
	coffee = "006",
	tea = "006",
}

local function colorFromRgb(rgb: { number }): Color3
	return Color3.fromRGB(rgb[1], rgb[2], rgb[3])
end

local function decodeAppearance(figure: string, gender: "M" | "F")
	local parsed = FigureCodec.decode(figure) or FigureCodec.decode(
		if gender == "F" then FigureCodec.DEFAULT_FIGURE_F else FigureCodec.DEFAULT_FIGURE_M
	)
	assert(parsed ~= nil, "default figure valid")

	local shirtRgb = FigureCodec.resolvePartRGB("ch", parsed.ch.colorId)
	local palette = {
		hair = colorFromRgb(FigureCodec.resolvePartRGB("hr", parsed.hr.colorId)),
		skin = colorFromRgb(FigureCodec.resolvePartRGB("hd", parsed.hd.colorId)),
		shirt = colorFromRgb(shirtRgb),
		pants = colorFromRgb(FigureCodec.resolvePartRGB("lg", parsed.lg.colorId)),
		shoes = colorFromRgb(FigureCodec.resolvePartRGB("sh", parsed.sh.colorId)),
		shirtRgb = shirtRgb,
	}
	local models: AvatarModels = FigureCodec.resolvePartModels(figure, gender)
	return palette, models
end

function AvatarView.new(stage: Frame, data: AvatarStateData): AvatarViewInstance
	local root = Instance.new("Frame")
	root.Name = "Avatar_" .. tostring(data.userId)
	root.BackgroundTransparency = 1
	root.BorderSizePixel = 0
	root.Size = UDim2.fromOffset(0, 0)
	root.Parent = stage

	local layers: { [string]: ImageLabel } = {}
	for _, key in PART_KEYS do
		local img = Instance.new("ImageLabel")
		img.Name = "Layer_" .. key
		img.BackgroundTransparency = 1
		img.BorderSizePixel = 0
		img.ResampleMode = Enum.ResamplerMode.Pixelated
		-- Baked std_sd alpha is 51/255 (~20%); 0.20 ImageTransparency yields exact 16% (Human Class EX.ls pShadowSpr.blend = 16)
		if key == "sd" then
			img.ImageTransparency = 0.20
		end
		img.Visible = false
		img.Parent = root
		layers[key] = img
	end

	-- Legacy IdleZzz placeholder (permanently hidden: 2005 Human Class EX.ls sleeps via closed `eyb` eyes, not GothamBold text)
	local zzzLabel = Instance.new("TextLabel")
	zzzLabel.Name = "IdleZzz"
	zzzLabel.BackgroundTransparency = 1
	zzzLabel.Size = UDim2.fromOffset(28, 16)
	zzzLabel.Font = Enum.Font.Code
	zzzLabel.Text = ""
	zzzLabel.TextSize = 9
	zzzLabel.Visible = false
	zzzLabel.Parent = root

	-- Real 2005 Habbo directional orange selection arrow (`hh_room.cst` Select Arrow Class :: `puppet_hilite_h_0..3`)
	local selectArrow = Instance.new("ImageLabel")
	selectArrow.Name = "SelectIndicator"
	selectArrow.BackgroundTransparency = 1
	selectArrow.BorderSizePixel = 0
	selectArrow.Visible = false
	RealV7SpriteCache.applySprite(selectArrow, "ui_chrome", "puppet_hilite_0")
	selectArrow.Parent = root

	local gender: "M" | "F" = data.gender or "M"
	local palette, models = decodeAppearance(data.figure, gender)
	local initBodyDir = data.bodyDir or 2
	local initHeadDir = data.headDir or initBodyDir
	local initPosture: AvatarAnimator.Posture = (data.action :: any) or "std"
	local animator = AvatarAnimator.new(initBodyDir)
	animator:setDirections(initBodyDir, initHeadDir)
	animator:setPosture(initPosture, data.danceStyle or 0)
	if data.isSleeping == true then
		animator:setSleeping(true)
	end

	local self: AvatarViewState = {
		userId = data.userId,
		name = data.name,
		figure = data.figure,
		gender = gender,
		motto = data.motto or "",
		badgeCode = data.badgeCode or "",
		badgeVisible = if data.badgeVisible ~= nil then data.badgeVisible else true,
		ownedBadges = data.ownedBadges or {},
		gridX = data.x,
		gridY = data.y,
		gridZ = data.z,
		renderX = data.x,
		renderY = data.y,
		renderZ = data.z,
		bodyDir = data.bodyDir,
		headDir = data.headDir,
		action = data.action,
		danceStyle = data.danceStyle or 0,
		carryItem = data.carryItem or "",
		selected = false,
		_animator = animator,
		_animTick = 0,
		_drinkTimer = 0,
		_step = nil,
		_root = root,
		_layers = layers,
		_zzzLabel = zzzLabel,
		_selectArrow = selectArrow,
		_models = models,
		_palette = palette,
		_lastStageX = 0,
		_lastStageY = 0,
		_stageOffX = 0,
		_stageOffY = 0,
	}

	setmetatable(self :: any, AvatarView)
	return (self :: any) :: AvatarViewInstance
end

function AvatarView.setStageOffset(self: AvatarViewState, offX: number, offY: number)
	self._stageOffX = offX
	self._stageOffY = offY
end

function AvatarView.startStep(
	self: AvatarViewState,
	fromX: number,
	fromY: number,
	fromZ: number,
	toX: number,
	toY: number,
	toZ: number,
	bodyDir: number,
	headDir: number,
	durationMs: number,
	nowSec: number
)
	self.gridX = toX
	self.gridY = toY
	self.gridZ = toZ
	self.bodyDir = bodyDir
	self.headDir = headDir
	self.action = "wlk"
	self.danceStyle = 0
	self._animator:setDirections(bodyDir, headDir)
	self._animator:setPosture("wlk", 0)
	-- Blend smoothly from current render position when already adjacent to fromX/fromY (zero tile-seam jitter!)
	local startX = fromX
	local startY = fromY
	local startZ = fromZ
	if math.abs(self.renderX - fromX) <= 0.45 and math.abs(self.renderY - fromY) <= 0.45 then
		startX = self.renderX
		startY = self.renderY
		startZ = self.renderZ
	end
	self._step = {
		fromX = startX,
		fromY = startY,
		fromZ = startZ,
		toX = toX,
		toY = toY,
		toZ = toZ,
		startSec = nowSec,
		durationSec = math.max(0.05, durationMs / 1000),
	}
end

function AvatarView.stopAt(
	self: AvatarViewState,
	x: number,
	y: number,
	z: number,
	bodyDir: number,
	headDir: number,
	action: string
)
	self._step = nil
	self.gridX = x
	self.gridY = y
	self.gridZ = z
	self.renderX = x
	self.renderY = y
	self.renderZ = z
	self.bodyDir = bodyDir
	self.headDir = headDir
	self.action = action
	if action ~= "dance" then
		self.danceStyle = 0
	end
	self._animator:setDirections(bodyDir, headDir)
	self._animator:setPosture((action :: any) or "std", self.danceStyle)
end

function AvatarView.applyUpdate(self: AvatarViewState, packet: any)
	if type(packet.figure) == "string" and (packet.figure ~= self.figure or packet.gender ~= self.gender) then
		self.figure = packet.figure
		if packet.gender == "M" or packet.gender == "F" then
			self.gender = packet.gender
		end
		local palette, models = decodeAppearance(self.figure, self.gender)
		self._palette = palette
		self._models = models
	end
	if type(packet.motto) == "string" then
		self.motto = packet.motto
	end
	if type(packet.badgeCode) == "string" then
		self.badgeCode = packet.badgeCode
	end
	if type(packet.badgeVisible) == "boolean" then
		self.badgeVisible = packet.badgeVisible
	end
	if type(packet.ownedBadges) == "table" then
		self.ownedBadges = packet.ownedBadges
	end

	if type(packet.bodyDir) == "number" then
		self.bodyDir = packet.bodyDir
	end
	if type(packet.headDir) == "number" then
		self.headDir = packet.headDir
	end
	self._animator:setDirections(self.bodyDir, self.headDir)

	if type(packet.danceStyle) == "number" then
		self.danceStyle = packet.danceStyle
	end
	if type(packet.action) == "string" then
		self.action = packet.action
		self._animator:setPosture((packet.action :: any), self.danceStyle)
	elseif type(packet.danceStyle) == "number" then
		if packet.danceStyle > 0 then
			self.action = "dance"
			self._animator:setPosture("dance", packet.danceStyle)
		else
			if self.action == "dance" then
				self.action = "std"
			end
			self._animator:setPosture((self.action :: any), 0)
		end
	end
	if packet.wave == true then
		self._animator:triggerWave(2.0) -- Kepler WaveTask.java: 2 seconds
	end
	if type(packet.carryItem) == "string" then
		self.carryItem = packet.carryItem
	end
	if packet.drink == true then
		self._drinkTimer = 2.0
	end
	if type(packet.speakDurationMs) == "number" and packet.speakDurationMs > 0 then
		self._animator:triggerSpeak(packet.speakDurationMs / 1000)
	elseif packet.speak == true then
		self._animator:triggerSpeak(1.6)
	end
	if type(packet.gesture) == "string" and packet.gesture ~= "" then
		self._animator:triggerGesture(packet.gesture :: AvatarAnimator.Gesture, 5.0) -- Kepler RoomEntity.java: 5 seconds
	end
	if type(packet.isSleeping) == "boolean" then
		self._animator:setSleeping(packet.isSleeping)
	end
end

function AvatarView.setSelected(self: AvatarViewState, isSelected: boolean)
	self.selected = isSelected
	self._selectArrow.Visible = isSelected
end

function AvatarView.update(self: AvatarViewState, nowSec: number, dt: number)
	self._animTick += dt * Constants.ANIM_FPS
	if self._drinkTimer > 0 then
		self._drinkTimer = math.max(0, self._drinkTimer - dt)
	end
	local step = self._step
	if step ~= nil then
		local t = math.clamp((nowSec - step.startSec) / step.durationSec, 0, 1)
		self.renderX = step.fromX + (step.toX - step.fromX) * t
		self.renderY = step.fromY + (step.toY - step.fromY) * t
		self.renderZ = step.fromZ + (step.toZ - step.fromZ) * t
		if t >= 1 then
			self._step = nil
			self.renderX = step.toX
			self.renderY = step.toY
			self.renderZ = step.toZ
		end
	end
	self._animator:step(dt)
end

local function partTint(self: AvatarViewState, part: string): Color3?
	if part == "sd" or part == "ey" then
		return nil
	elseif part == "bd" or part == "hd" or part == "fc" or part == "lh" or part == "rh" then
		return self._palette.skin
	elseif part == "hr" then
		return self._palette.hair
	elseif part == "ch" or part == "ls" or part == "rs" then
		return self._palette.shirt
	elseif part == "lg" then
		return self._palette.pants
	elseif part == "sh" then
		return self._palette.shoes
	elseif part == "ri" then
		-- Authentic hh_people_1/2.cst hand items (001 glass, 003 ice cream cone, 006 mug) are full-color!
		return nil
	end
	return nil
end

local function partModel(self: AvatarViewState, part: string): string
	if part == "hd" then
		return self._models.hd
	elseif part == "ey" then
		return self._models.ey
	elseif part == "hr" then
		return self._models.hr
	elseif part == "ch" then
		return self._models.ch
	elseif part == "lg" then
		return self._models.lg
	elseif part == "sh" then
		return self._models.sh
	end
	return "001"
end

local function resolveAvatarSpriteKey(
	self: AvatarViewState,
	part: string,
	frame: AvatarAnimator.AnimatorFrameOutput
): string?
	local model = partModel(self, part)
	local bodyDir = frame.bodyDir % 8
	local headDir = frame.headDir % 8

	if part == "sd" then
		-- Human Class EX.ls:449,532-538: no ground shadow while laying; sitting uses pFlipList[sitDir] (0->0, 2->2, 4->2 mirrored, 6->0 mirrored)
		if frame.posture == "lay" then
			return nil
		end
		if frame.posture == "sit" then
			local sitDir = (math.floor(bodyDir / 2) * 2) % 8
			local sdFlipDir = Constants.FLIP_DIRECTION_MAP[sitDir] or 0
			return string.format("sit_sd_001_%d_0", sdFlipDir)
		end
		return "std_sd_001_0_0"
	end

	if part == "ri" then
		if self.carryItem == "" or frame.posture == "lay" then
			return nil
		end
		local riModel = CARRY_MODEL_BY_ITEM[string.lower(self.carryItem)] or "006"
		local riAct = if self._drinkTimer > 0 then "drk" else "crr"
		local riKey = string.format("%s_ri_%s_%d_0", riAct, riModel, bodyDir)
		if RealV7SpriteCache.getRect("avatars", riKey) ~= nil then
			return riKey
		end
		local fbKey = string.format("%s_ri_006_%d_0", riAct, bodyDir)
		if RealV7SpriteCache.getRect("avatars", fbKey) ~= nil then
			return fbKey
		end
		return nil
	end

	local isHead = (part == "hd" or part == "fc" or part == "ey" or part == "hr")
	local dir = if isHead then headDir else bodyDir
	local act = "std"
	local frm = 0

	if frame.posture == "lay" then
		-- hh_people_1.cst only stores lay_*_2_0; dir 0/4/5/6 mirror dir 2 horizontally in render() (Human Class EX.ls:689)
		act = "lay"
		dir = 2
	elseif isHead then
		if part == "ey" and (frame.isBlinking or frame.isIdleSleep) then
			act = "eyb"
		elseif part == "fc" and frame.isSpeaking and frame.speakFrame == 1 then
			act = "spk"
			frm = 1
		elseif part == "hd" and frame.isSpeaking and frame.speakFrame == 1 then
			act = "spk"
			frm = 1
		elseif part == "fc" and (frame.gesture == "sml" or frame.gesture == "sad" or frame.gesture == "agr") then
			act = frame.gesture
		elseif part == "fc" and frame.gesture == "srp" then
			-- V7 avatars atlas lacks dedicated `srp` frames; use open-mouth `spk` frame 1 so `:o` visibly animates!
			act = "spk"
			frm = 1
		else
			act = "std"
		end
	else
		-- Body, legs, shoes, arms, sleeves
		if (part == "rh" or part == "rs") and self.carryItem ~= "" then
			-- Right arm/sleeve holds the carried drink cleanly while standing, sitting, OR walking,
			-- and lifts smoothly to the mouth whenever the 30s sip animation plays!
			act = if self._drinkTimer > 0 then "drk" else "crr"
			frm = 0
		elseif (part == "lh" or part == "ls") and frame.isWaving then
			act = "wav"
			frm = frame.waveFrame % 2
		elseif frame.posture == "sit" then
			act = "sit"
			-- Snap sit to 4 cardinal isometric directions (0,2,4,6)
			dir = (math.floor(bodyDir / 2) * 2) % 8
		elseif frame.posture == "wlk" then
			act = "wlk"
			frm = frame.walkFrame % 4
		elseif frame.posture == "dance" then
			-- Authentic Habbo 4-style dance limb animation (waving arms + rhythmic stepping feet!)
			local df = frame.danceFrame % 4
			if (part == "lh" or part == "ls") and (frame.danceStyle ~= 3 or df % 2 == 0) then
				act = "wav"
				frm = df % 2
			elseif part == "lg" or part == "sh" then
				act = "wlk"
				if frame.danceStyle == 4 then
					-- Pogo Mogo: snappy jump stance on beat 1 & 3
					frm = if df % 2 == 1 then 1 else 0
				elseif frame.danceStyle == 3 then
					-- The Rollie: smooth two-step sway
					frm = if df < 2 then 1 else 3
				else
					-- HabHop / Duck Funk: classic 4-beat groove step
					frm = df
				end
			else
				act = "std"
			end
		else
			act = "std"
		end
	end

	local exact = string.format("%s_%s_%s_%d_%d", act, part, model, dir, frm)
	if RealV7SpriteCache.getRect("avatars", exact) ~= nil then
		return exact
	end
	local fb0 = string.format("%s_%s_%s_%d_0", act, part, model, dir)
	if RealV7SpriteCache.getRect("avatars", fb0) ~= nil then
		return fb0
	end
	local stdKey = string.format("std_%s_%s_%d_0", part, model, dir)
	if RealV7SpriteCache.getRect("avatars", stdKey) ~= nil then
		return stdKey
	end
	return nil
end

local function computeDanceOffset(frame: AvatarAnimator.AnimatorFrameOutput): (number, number)
	if frame.posture ~= "dance" then
		return 0, 0
	end
	local f = frame.danceFrame % 4
	local style = frame.danceStyle
	if style == 2 then
		-- Duck Funk: bouncy side-to-side bob
		return if f == 1 then -2 elseif f == 3 then 2 else 0, if f % 2 == 1 then -2 else 0
	elseif style == 3 then
		-- The Rollie: smooth horizontal sway
		return if f == 0 then -3 elseif f == 2 then 3 else 0, if f == 1 or f == 3 then -1 else 0
	elseif style == 4 then
		-- Pogo Mogo: energetic vertical hop
		return 0, if f == 1 then -5 elseif f == 2 then -2 else 0
	end
	-- Style 1 (HabHop): classic rhythmic step-bob
	return if f == 1 then -1 elseif f == 3 then 1 else 0, if f % 2 == 1 then -2 else 0
end

function AvatarView.render(self: AvatarViewState, zoom: number, baseZIndex: number)
	local sx, sy = IsoCoord.gridToStage(self.renderX, self.renderY, self.renderZ)
	sx = sx + self._stageOffX
	sy = sy + self._stageOffY
	self._lastStageX = sx
	self._lastStageY = sy

	local frame = self._animator:getSnapshot()
	local danceOffX, danceOffY = computeDanceOffset(frame)
	local footX = sx + danceOffX
	-- Canonical V7 Human Class EX reg-Y offset (-10 std/sit, -8 lay): Human Class EX.ls:172
	local regYOff = if frame.posture == "lay" then Constants.AVATAR_LAY_REG_Y_OFFSET else Constants.AVATAR_STD_REG_Y_OFFSET
	local footY = sy + regYOff + danceOffY

	self._root.Position = UDim2.fromOffset(math.round(footX * zoom), math.round(footY * zoom))

	-- Authentic V7 Shockwave part z-ordering from AvatarAnimator.getV7LayerOrder (Human Class EX.ls:642-715)
	local upperAction: AvatarAnimator.UpperAction = "none"
	if self.carryItem ~= "" and frame.posture ~= "lay" then
		upperAction = if self._drinkTimer > 0 then "drk" else "crr"
	elseif frame.isWaving or (frame.posture == "dance" and (frame.danceStyle ~= 3 or (frame.danceFrame % 2) == 0)) then
		upperAction = "wav"
	end
	local order = AvatarAnimator.getV7LayerOrder(frame.bodyDir, frame.posture, upperAction)
	local zRank: { [string]: number } = { sd = 0 }
	for idx, key in order do
		zRank[key] = idx -- Strictly 1..15 (< ENTITY_STRIDE = 32, zero cross-entity Z-bleed & exact `ri` depth!)
	end

	local bodyDir = frame.bodyDir % 8
	local flipLay = (frame.posture == "lay") and (bodyDir == 0 or bodyDir == 4 or bodyDir == 5 or bodyDir == 6)
	local sitCardinal = (math.floor(bodyDir / 2) * 2) % 8
	local flipSitSd = (frame.posture == "sit") and (Constants.IS_MIRRORED_DIRECTION[sitCardinal] == true)

	for _, part in PART_KEYS do
		local img = self._layers[part]
		local spriteKey = resolveAvatarSpriteKey(self, part, frame)
		if spriteKey == nil then
			img.Visible = false
		else
			local tint = partTint(self, part)
			local rect = RealV7SpriteCache.getRect("avatars", spriteKey)
			if rect ~= nil then
				local extraY = if part == "ey" then frame.eyeYFix else 0
				local mirrorPart = flipLay or (part == "sd" and flipSitSd)
				if mirrorPart then
					RealV7SpriteCache.applyAtlasRect(img, "avatars", rect.x + rect.w, rect.y, -rect.w, rect.h, tint)
					local mirroredAx = rect.w - rect.ax
					img.Position = UDim2.fromOffset(
						math.round(-mirroredAx * zoom),
						math.round((-rect.ay + extraY) * zoom)
					)
				else
					RealV7SpriteCache.applySprite(img, "avatars", spriteKey, tint)
					img.Position = UDim2.fromOffset(
						math.round(-rect.ax * zoom),
						math.round((-rect.ay + extraY) * zoom)
					)
				end
				img.Size = UDim2.fromOffset(math.round(rect.w * zoom), math.round(rect.h * zoom))
				img.ZIndex = baseZIndex + (zRank[part] or 5)
				img.Visible = true
			else
				img.Visible = false
			end
		end
	end

	local headTopY = if frame.posture == "sit" then -74 else if frame.posture == "lay" then -44 else -92

	-- 2005 Human Class EX.ls sleeps via closed `eyb` eyes (no modern floating GothamBold Zzz text)
	self._zzzLabel.Visible = false

	-- Real 2005 Habbo directional orange selection arrow (`hh_room.cst` Select Arrow Class.ls:85-109):
	-- tdir = [0, 1, 2, 3, 2, 1, 0, 3][bodyDir + 1], flipH when bodyDir >= 4, sinusoidal bob, overlay locZ!
	if self.selected then
		local arrowDirMap = { 0, 1, 2, 3, 2, 1, 0, 3 }
		local arrowDir = arrowDirMap[bodyDir + 1] or 0
		local flipArrow = (bodyDir >= 4)
		local arrowKey = "puppet_hilite_" .. tostring(arrowDir)
		local arrowRect = RealV7SpriteCache.getRect("ui_chrome", arrowKey)
		local aw = if arrowRect ~= nil then arrowRect.w else 30
		local ah = if arrowRect ~= nil then arrowRect.h else 42
		if arrowRect ~= nil and flipArrow then
			RealV7SpriteCache.applyAtlasRect(
				self._selectArrow,
				"ui_chrome",
				arrowRect.x + arrowRect.w,
				arrowRect.y,
				-arrowRect.w,
				arrowRect.h
			)
		else
			RealV7SpriteCache.applySprite(self._selectArrow, "ui_chrome", arrowKey)
		end
		local animCntr = (math.floor(self._animTick * 2) * 4) % 32
		local arrowBob = math.round(-8 * math.sin(animCntr / 10)) * zoom
		self._selectArrow.Size = UDim2.fromOffset(math.round(aw * zoom), math.round(ah * zoom))
		self._selectArrow.Position = UDim2.fromOffset(
			math.round(-aw * 0.5 * zoom),
			math.round((headTopY - ah + 6) * zoom) + arrowBob
		)
		self._selectArrow.ZIndex = DepthSortEngine.overlayZIndex(10)
	end
end

function AvatarView.hitTestStage(self: AvatarViewState, stageX: number, stageY: number): boolean
	-- Posture-aware silhouette hitbox so laying/seated avatars match their exact visual bounds
	-- without blocking clicks on adjacent floor tiles or avatars behind them!
	if self.action == "lay" then
		return stageX >= (self._lastStageX - 32)
			and stageX <= (self._lastStageX + 32)
			and stageY >= (self._lastStageY - 48)
			and stageY <= (self._lastStageY + 8)
	elseif self.action == "sit" then
		return stageX >= (self._lastStageX - 16)
			and stageX <= (self._lastStageX + 16)
			and stageY >= (self._lastStageY - 74)
			and stageY <= (self._lastStageY + 4)
	end
	return stageX >= (self._lastStageX - 14)
		and stageX <= (self._lastStageX + 14)
		and stageY >= (self._lastStageY - 88)
		and stageY <= (self._lastStageY + 4)
end

function AvatarView.getShirtRgb(self: AvatarViewState): { number }
	return self._palette.shirtRgb
end

function AvatarView.getStageHeadPosition(self: AvatarViewState): (number, number)
	local headOffY = if self.action == "lay" then -48 elseif self.action == "sit" then -76 else -94
	return self._lastStageX, self._lastStageY + headOffY
end

function AvatarView.destroy(self: AvatarViewState)
	self._root:Destroy()
end

return AvatarView
