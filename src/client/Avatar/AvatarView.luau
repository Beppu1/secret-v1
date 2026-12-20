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
local PublicRoomProjection = require(Shared.Isometric.PublicRoomProjection)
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
	-- Public rooms: the template's Room Geometry Class projection and the people atlas it selects
	-- (`avatars_small` for `sh`, `avatars` for `h`). nil in private rooms.
	_proj: PublicRoomProjection.Projection?,
	_atlas: string,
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
	render: (self: AvatarViewInstance, zoom: number, baseZIndex: number, shadowZIndex: number?) -> (),
	hitTestStage: (self: AvatarViewInstance, stageX: number, stageY: number) -> boolean,
	getShirtRgb: (self: AvatarViewInstance) -> { number },
	getStageHeadPosition: (self: AvatarViewInstance) -> (number, number),
	setPublicProjection: (self: AvatarViewInstance, proj: PublicRoomProjection.Projection?) -> (),
	getPublicLocZ: (self: AvatarViewInstance) -> number?,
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
	local colors = FigureCodec.resolveColors(figure, gender)
	local shirtRgb = colors.ch
	local palette = {
		hair = colorFromRgb(colors.hr),
		skin = colorFromRgb(colors.hd),
		shirt = colorFromRgb(shirtRgb),
		pants = colorFromRgb(colors.lg),
		shoes = colorFromRgb(colors.sh),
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
		_proj = nil,
		_atlas = "avatars",
	}

	setmetatable(self :: any, AvatarView)
	return (self :: any) :: AvatarViewInstance
end

function AvatarView.setPublicProjection(self: AvatarViewState, proj: PublicRoomProjection.Projection?)
	self._proj = proj
	self._atlas = if proj ~= nil and proj.peopleSize == "sh" then "avatars_small" else "avatars"
end

-- Human Class EX.render: pSprite.locZ = pScreenLoc[3] + tOffZ (screen locZ interpolates while walking).
function AvatarView.getPublicLocZ(self: AvatarViewState): number?
	local proj = self._proj
	if proj == nil then
		return nil
	end
	return PublicRoomProjection.avatarLocZ(proj, self.renderX, self.renderY, self.renderZ)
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
	-- Human Class EX: small figures (pXFactor < 33) always draw face model 001.
	if part == "fc" and self._atlas == "avatars_small" then
		return "001"
	end
	-- Every body part takes the model its set assigns (hd sets: ey/fc/bd/lh/rh, ch sets: ls/rs).
	local model = (self._models :: any)[part]
	return if type(model) == "string" then model else "001"
end

local function resolveAvatarSpriteKey(
	self: AvatarViewState,
	part: string,
	frame: AvatarAnimator.AnimatorFrameOutput
): string?
	local atlas = self._atlas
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
			local sitKey = string.format("sit_sd_001_%d_0", sdFlipDir)
			-- hh_people_small has no sh_sit_sd member, so small sitters have no shadow (castNum 0).
			if RealV7SpriteCache.getRect(atlas, sitKey) == nil then
				return nil
			end
			return sitKey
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
		if RealV7SpriteCache.getRect(atlas, riKey) ~= nil then
			return riKey
		end
		if atlas == "avatars_small" then
			local derived = "small_" .. riKey
			if RealV7SpriteCache.getRect(atlas, derived) then return derived end
			local carried = string.format("crr_ri_%s_%d_0", riModel, bodyDir)
			if RealV7SpriteCache.getRect(atlas, carried) then return carried end
			if RealV7SpriteCache.getRect(atlas, "small_" .. carried) then return "small_" .. carried end
		end
		local fbKey = string.format("%s_ri_006_%d_0", riAct, bodyDir)
		if RealV7SpriteCache.getRect(atlas, fbKey) ~= nil then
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
		if frame.isSpeaking and (part == "hd" or part == "fc") then
			local speaking = string.format("lsp_%s_%s_2_%d", part, model, frame.speakFrame % 2)
			if RealV7SpriteCache.getRect(atlas, speaking) then return speaking end
		end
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
	if RealV7SpriteCache.getRect(atlas, exact) ~= nil then
		return exact
	end
	local fb0 = string.format("%s_%s_%s_%d_0", act, part, model, dir)
	if RealV7SpriteCache.getRect(atlas, fb0) ~= nil then
		return fb0
	end
	local stdKey = string.format("std_%s_%s_%d_0", part, model, dir)
	if RealV7SpriteCache.getRect(atlas, stdKey) ~= nil then
		return stdKey
	end
	return nil
end

-- 1 for `h` figures, 0.5 for `sh` (public rooms with factorx 32).
local function figureScale(self: AvatarViewState): number
	local proj = self._proj
	if proj ~= nil then
		return proj.factorX / 64
	end
	return 1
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

-- Key direction of an atlas sprite (`act_part_model_dir_frame`).
local function keyDir(spriteKey: string): number?
	local d = string.match(spriteKey, "_(%d)_%d+$")
	return if d ~= nil then tonumber(d) else nil
end

function AvatarView.render(self: AvatarViewState, zoom: number, baseZIndex: number, shadowZIndex: number?)
	local frame = self._animator:getSnapshot()
	local danceOffX, danceOffY = computeDanceOffset(frame)
	local proj = self._proj
	local atlas = self._atlas
	local footX: number
	local footY: number
	if proj ~= nil then
		-- Public rooms (Human Class EX): sprite loc = getScreenCoordinate(x, y, h) of the template's
		-- Room Geometry; parts land at the foot point avatarRoot() derives from the canvas regpoint,
		-- pLocFix (-1, 2) and the -10 part offset.
		local int = PublicRoomProjection.lingoInteger
		local locH, locV = PublicRoomProjection.screen(proj, self.renderX, self.renderY, self.renderZ)
		local rootX, rootY = PublicRoomProjection.avatarRoot(proj, int(locH), int(locV))
		self._lastStageX = rootX
		self._lastStageY = rootY
		footX = rootX + danceOffX
		footY = rootY + danceOffY
	else
		local sx, sy = IsoCoord.gridToStage(self.renderX, self.renderY, self.renderZ)
		self._lastStageX = sx
		self._lastStageY = sy
		footX = sx + danceOffX
		-- Canvas registration and body-part offsets are separate (hh_room variable.index).
		local regYOff = if frame.posture == "lay" then Constants.AVATAR_LAY_REG_Y_OFFSET else Constants.AVATAR_STD_REG_Y_OFFSET
		footY = sy - regYOff - 18 + danceOffY
	end
	-- Human Class EX flips the whole figure (and its shadow sprite) for dirs 4..6.
	local bodyFlipped = (frame.bodyDir % 8) >= 4 and (frame.bodyDir % 8) <= 6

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
			local rect = RealV7SpriteCache.getRect(atlas, spriteKey)
			if rect ~= nil and proj ~= nil and part == "sd" then
				-- The shadow is its own sprite at the figure's loc (+ pShadowFix = factorx when flipped),
				-- outside the canvas, so pLocFix does not move it. Relative to the foot point:
				-- unflipped left = -ax + 1, flipped left = ax - w + 1, top = -ay.
				local mirrorShadow = if frame.posture == "sit" then flipSitSd else bodyFlipped
				if mirrorShadow then
					RealV7SpriteCache.applySpriteMirrored(img, atlas, spriteKey, tint)
				else
					RealV7SpriteCache.applySprite(img, atlas, spriteKey, tint)
				end
				local left = if mirrorShadow then rect.ax - rect.w + 1 else -rect.ax + 1
				img.Position = UDim2.fromOffset(math.round((left - danceOffX) * zoom), math.round((-rect.ay - danceOffY) * zoom))
				img.Size = UDim2.fromOffset(math.round(rect.w * zoom), math.round(rect.h * zoom))
				img.ZIndex = shadowZIndex or baseZIndex
				img.Visible = true
			elseif rect ~= nil then
				local extraY = if part == "ey" then frame.eyeYFix else 0
				-- Large atlas mirrored keys (dirs 4..6) were anchored 2px right of Human Class EX's
				-- mirrored canvas (x1 - regX - 31 vs - 33); the small atlas is built exact.
				local flipFixX = 0
				if atlas == "avatars" then
					local d = keyDir(spriteKey)
					if d ~= nil and d >= 4 and d <= 6 then
						flipFixX = 2
					end
				end
				local mirrorPart = flipLay or (part == "sd" and flipSitSd)
				if mirrorPart then
					RealV7SpriteCache.applySpriteMirrored(img, atlas, spriteKey, tint)
					local mirroredAx = rect.w - rect.ax
					img.Position = UDim2.fromOffset(
						math.round(-mirroredAx * zoom),
						math.round((-rect.ay + extraY) * zoom)
					)
				else
					RealV7SpriteCache.applySprite(img, atlas, spriteKey, tint)
					img.Position = UDim2.fromOffset(
						math.round((-rect.ax + flipFixX) * zoom),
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

	-- Small figures (factorx 32) are half height; the head-top offsets below scale with them (approximate).
	local figScale = figureScale(self)
	local headTopY = (if frame.posture == "sit" then -74 else if frame.posture == "lay" then -44 else -92) * figScale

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
	local k = figureScale(self)
	local dx = stageX - self._lastStageX
	local dy = stageY - self._lastStageY
	if self.action == "lay" then
		return dx >= -32 * k and dx <= 32 * k and dy >= -48 * k and dy <= 8 * k
	elseif self.action == "sit" then
		return dx >= -16 * k and dx <= 16 * k and dy >= -74 * k and dy <= 4 * k
	end
	return dx >= -14 * k and dx <= 14 * k and dy >= -88 * k and dy <= 4 * k
end

function AvatarView.getShirtRgb(self: AvatarViewState): { number }
	return self._palette.shirtRgb
end

function AvatarView.getStageHeadPosition(self: AvatarViewState): (number, number)
	local headOffY = (if self.action == "lay" then -48 elseif self.action == "sit" then -76 else -94) * figureScale(self)
	return self._lastStageX, self._lastStageY + headOffY
end

function AvatarView.destroy(self: AvatarViewState)
	self._root:Destroy()
end

return AvatarView
