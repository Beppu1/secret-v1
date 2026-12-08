--!strict
--[[
	PublicRoomRenderer.luau
	Template-based 2D sprite renderer for 2005-era Habbo public rooms.
	Loads sprite pack modules, decodes RLE bitmaps via SpriteCodec, and places
	each element as an ImageLabel on the stage frame using the template's
	locH/locV/locZ coordinates for pixel-exact positioning and depth sorting.
]]

local AssetService = game:GetService("AssetService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Assets = Shared:WaitForChild("Assets")

local SpriteCodec = require(Shared.Assets.SpriteCodec)

type SpriteEntry = { w: number, h: number, regX: number, regY: number, data: string }
type ElementEntry = {
	member: string,
	locH: number,
	locV: number,
	locZ: number,
	ink: number,
	blend: number,
	id: string,
	active: number,
	width: number?,
	height: number?,
}
type RoomPack = {
	name: string,
	sprites: { [string]: SpriteEntry },
	elements: { ElementEntry },
	roomdata: { [string]: number },
	rect: { number }?,
}

export type PublicRoomRendererInstance = {
	load: (self: PublicRoomRendererInstance, stage: Frame, zoom: number) -> (),
	clear: (self: PublicRoomRendererInstance) -> (),
	getStageSize: (self: PublicRoomRendererInstance) -> (number, number),
	getAvatarOffset: (self: PublicRoomRendererInstance) -> (number, number),
}

type DecodedSprite = {
	content: Content,
	editableImage: EditableImage,
	width: number,
	height: number,
	regX: number,
	regY: number,
}

type RendererState = {
	_packs: { RoomPack },
	_sprites: { [string]: DecodedSprite },
	_imageLabels: { ImageLabel },
	_stageW: number,
	_stageH: number,
}

local MODEL_TO_PACKS: { [string]: { string } } = {
	public_terrace = { "PublicRoom_pool_a" },
	public_pool_b = { "PublicRoom_pool_b" },
	public_pool_tower = { "PublicRoom_pool_tower" },
	public_park_a = { "PublicRoom_park_a" },
	public_park_b = { "PublicRoom_park_b" },
	public_sun_terrace = { "PublicRoom_terrace" },
	public_cinema = { "PublicRoom_cinema" },
	public_theatredrome = { "PublicRoom_theater" },
}

local PublicRoomRenderer = {}
PublicRoomRenderer.__index = PublicRoomRenderer

local function decodeSprite(entry: SpriteEntry): DecodedSprite?
	local ok, decoded = pcall(SpriteCodec.decodeAtlas, entry.data)
	if not ok or decoded == nil then
		return nil
	end
	local sizeVec = Vector2.new(decoded.width, decoded.height)
	local editOk, editImg = pcall(function()
		return AssetService:CreateEditableImage({ Size = sizeVec })
	end)
	if not editOk or editImg == nil then
		return nil
	end
	local writeOk = pcall(function()
		editImg:WritePixelsBuffer(Vector2.zero, sizeVec, decoded.pixels)
	end)
	if not writeOk then
		editImg:Destroy()
		return nil
	end
	return {
		content = Content.fromObject(editImg),
		editableImage = editImg,
		width = decoded.width,
		height = decoded.height,
		regX = entry.regX,
		regY = entry.regY,
	}
end

function PublicRoomRenderer.new(modelId: string): PublicRoomRendererInstance?
	local packNames = MODEL_TO_PACKS[modelId]
	if packNames == nil then
		return nil
	end

	local packs: { RoomPack } = {}
	for _, packName in ipairs(packNames) do
		local moduleInstance = Assets:FindFirstChild(packName)
		if moduleInstance == nil then
			warn("[PublicRoomRenderer] Missing sprite pack: " .. packName)
			continue
		end
		local packOk, packData = pcall(require, moduleInstance)
		if not packOk then
			warn("[PublicRoomRenderer] Failed to load pack: " .. packName .. " — " .. tostring(packData))
			continue
		end
		table.insert(packs, packData :: RoomPack)
	end

	if #packs == 0 then
		return nil
	end

	local self: RendererState = {
		_packs = packs,
		_sprites = {},
		_imageLabels = {},
		_stageW = 0,
		_stageH = 0,
	}
	setmetatable(self :: any, PublicRoomRenderer)
	return (self :: any) :: PublicRoomRendererInstance
end

function PublicRoomRenderer.load(self: RendererState, stage: Frame, zoom: number)
	PublicRoomRenderer.clear(self)

	for _, pack in ipairs(self._packs) do
		for spriteName, spriteEntry in pack.sprites do
			if self._sprites[spriteName] == nil then
				local decoded = decodeSprite(spriteEntry)
				if decoded ~= nil then
					self._sprites[spriteName] = decoded
				end
			end
		end

		local rect = pack.rect
		local stageW = if rect then rect[3] - rect[1] else 760
		local stageH = if rect then rect[4] - rect[2] else 540
		local offsetX = if rect then -rect[1] else 0
		local offsetY = if rect then -rect[2] else 0

		if stageW > self._stageW then
			self._stageW = stageW
		end
		if stageH > self._stageH then
			self._stageH = stageH
		end

		for _, el in ipairs(pack.elements) do
			local sprite = self._sprites[el.member]
			if sprite == nil then
				continue
			end

			if el.active == 0 and el.ink ~= 7 then
				continue
			end
			if el.ink == 7 then
				continue
			end
			-- Ink 33 (AddPin): additive blending — white sprites render as
			-- opaque boxes without native additive blend.  Skip.
			-- Ink 9  (Not Copy): XOR blend — wrong colours without XOR.  Skip.
			-- Ink 32 (Darkest): min-blend — wrong appearance without it.  Skip.
			if el.ink == 33 or el.ink == 9 or el.ink == 32 then
				continue
			end
			-- Skip mask sprites: Director depth-clipping composites that render
			-- as opaque rectangles without real masking support.
			if string.find(string.lower(el.member), "mask", 1, true) then
				continue
			end

			local posX = (el.locH - sprite.regX + offsetX) * zoom
			local posY = (el.locV - sprite.regY + offsetY) * zoom

			local img = Instance.new("ImageLabel")
			img.Name = el.id ~= "" and el.id or el.member
			img.BorderSizePixel = 0
			img.ResampleMode = Enum.ResamplerMode.Pixelated
			img.ScaleType = Enum.ScaleType.Stretch
			img.ImageContent = sprite.content
			img.Size = UDim2.fromOffset(sprite.width * zoom, sprite.height * zoom)
			img.Position = UDim2.fromOffset(posX, posY)
			img.ZIndex = el.locZ + 1

			if el.ink == 0 then
				-- Copy ink: entire sprite rect is opaque, bg color fills transparent areas
				img.BackgroundTransparency = 0
				img.BackgroundColor3 = Color3.new(1, 1, 1)
			else
				img.BackgroundTransparency = 1
			end

			if el.blend < 100 then
				img.ImageTransparency = 1 - (el.blend / 100)
			end

			img.Parent = stage
			table.insert(self._imageLabels, img)
		end
	end
end

function PublicRoomRenderer.getStageSize(self: RendererState): (number, number)
	return self._stageW, self._stageH
end

function PublicRoomRenderer.getAvatarOffset(self: RendererState): (number, number)
	local pack = self._packs[1]
	if pack == nil then
		return 0, 0
	end
	local rd = pack.roomdata
	local rect = pack.rect
	local offsetX = (rd.offsetx or 0) + (if rect then -rect[1] else 0)
	local offsetY = (rd.offsety or 0) + (if rect then -rect[2] else 0)
	return offsetX, offsetY
end

function PublicRoomRenderer.clear(self: RendererState)
	for _, img in ipairs(self._imageLabels) do
		img:Destroy()
	end
	table.clear(self._imageLabels)

	for _, sprite in self._sprites do
		if sprite.editableImage ~= nil then
			sprite.editableImage:Destroy()
		end
	end
	table.clear(self._sprites)
	self._stageW = 0
	self._stageH = 0
end

return table.freeze(PublicRoomRenderer)
