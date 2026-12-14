--!strict
--[[
	RealV7SpriteCache.luau
	Runtime Roblox EditableImage Atlas Manager for 1:1 Authentic 2005-2007 Habbo Shockwave Art.

	Memory-Budget Engineered for Roblox Client & Studio Playtest:
	- Core atlases (ui_chrome, room_arch, avatars, volter_font, furni_small, hotel_view) hydrate
	  deterministically into compact EditableImages (~8.67 MB total RGBA).
	- ALL 188 official Habbo furniture items (spanning RealV7Pack_Furni, RealV7Pack_Furni2, and
	  RealV7Pack_Furni3) share ONE dynamic on-demand 1024x1024 EditableImage page (`furni_dynamic`,
	  4.00 MB). Source furni packs decode lazily into pure Luau CPU buffers (0 EditableImage budget)
	  and each needed sprite is blitted once via WritePixelsBuffer into the dynamic GPU atlas.
	- Catalogue page banners/teasers (`cat_pages`, 1.69 MB) hydrate lazily only when opened.
	- Five user-provided 108x73 public-room reference thumbnails hydrate lazily in their own 540x73 atlas;
	  they are Navigator cues only, not verified room art or geometry.
	- The reference atlas adds one small 540x73 EditableImage only when a prototype room is selected.
	  Existing automatic memory-pressure recovery remains in place.
	- Forces ResampleMode.Pixelated on every sprite for razor-sharp 1:1 classic pixel art.
]]

local AssetService = game:GetService("AssetService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local AssetManifest = require(Shared.Config.AssetManifest)
local SpriteCodec = require(Shared.Assets.SpriteCodec)
local RealV7AtlasMeta = require(Shared.Assets.RealV7AtlasMeta)
local PackHotelView = require(Shared.Assets.RealV7Pack_HotelView)
local PackRoomArch = require(Shared.Assets.RealV7Pack_RoomArch)
local PackUIChrome = require(Shared.Assets.RealV7Pack_UIChrome)
local PackFurni = require(Shared.Assets.RealV7Pack_Furni)
local PackFurni2 = require(Shared.Assets.RealV7Pack_Furni2)
local PackFurni3 = require(Shared.Assets.RealV7Pack_Furni3)
local PackFurniSmall = require(Shared.Assets.RealV7Pack_FurniSmall)
local PackCatPages = require(Shared.Assets.RealV7Pack_CatPages)
local PackRoomOMatic = require(Shared.Assets.RealV7Pack_RoomOMatic)
local PackAvatars = require(Shared.Assets.RealV7Pack_Avatars)
local PackAvatars2 = require(Shared.Assets.RealV7Pack_Avatars2)
local PackAvatarsSmall = require(Shared.Assets.RealV7Pack_AvatarsSmall)
local PackVolterFont = require(Shared.Assets.RealV7Pack_VolterFont)
local PackFigureCreator = require(Shared.Assets.FigureCreatorPack)
local PackPublicRoomPreviews = require(Shared.Assets.PublicRoomPreviewPack)
local PublicRoomPreviewMeta = require(Shared.Assets.PublicRoomPreviewMeta)

type AtlasPack = {
	read name: string,
	read width: number,
	read height: number,
	read dataB64: string,
}

local PACK_DATA: { [string]: AtlasPack } = {
	hotel_view = PackHotelView,
	room_arch = PackRoomArch,
	ui_chrome = PackUIChrome,
	furni = PackFurni,
	furni_2 = PackFurni2,
	furni_3 = PackFurni3,
	furni_small = PackFurniSmall,
	cat_pages = PackCatPages,
	room_o_matic = PackRoomOMatic,
	avatars = PackAvatars,
	avatars_2 = PackAvatars2,
	avatars_small = PackAvatarsSmall,
	volter_font = PackVolterFont,
	figure_creator = PackFigureCreator,
	public_room_previews = PackPublicRoomPreviews,
}

-- Deterministic preload order: smallest/critical always-resident UI, world, avatars & ALL 188 small Hand icons first!
-- `cat_pages` and `room_o_matic` are lazy-loaded only when opened; `furni`/`furni_2`/`furni_3` use the unified dynamic page.
local CORE_PRELOAD_ORDER: { string } = {
	"ui_chrome",
	"room_arch",
	"volter_font",
	"furni_small",
	"avatars",
	"hotel_view",
}

-- Evictable non-critical atlases that can be temporarily freed and re-hydrated on demand if a low-RAM device nears cap.
local EVICTABLE_ORDER: { string } = {
	"room_o_matic",
	"cat_pages",
	"hotel_view",
}

local FALLTHROUGH_ATLASES: { [string]: { string } } = {
	avatars = { "avatars", "avatars_2" },
	furni = { "furni", "furni_2", "furni_3" },
	ui_chrome = { "ui_chrome", "cat_pages" },
}

-- Packs that never get an EditableImage of their own: their sprites are decoded on the CPU and
-- blitted into the shared dynamic page on first use. avatars_2 holds the second page of v7 figure
-- sprites (tools/build_v7_avatar_pack.py), so the full v7 wardrobe costs no extra atlas image.
local DYNAMIC_PACK_SET: { [string]: boolean } = {
	furni = true,
	furni_2 = true,
	furni_3 = true,
	avatars_2 = true,
}

type CachedAtlas = {
	content: Content?,
	assetId: string?,
	editableImage: EditableImage?,
	width: number,
	height: number,
}

type CpuAtlas = {
	width: number,
	height: number,
	pixels: buffer,
}

type DynamicPage = {
	editableImage: EditableImage,
	content: Content,
	width: number,
	height: number,
	cx: number,
	cy: number,
	rowH: number,
}

type DynamicSlot = {
	page: DynamicPage,
	x: number,
	y: number,
	w: number,
	h: number,
	ax: number,
	ay: number,
}

local RealV7SpriteCache = {}
local _cache: { [string]: CachedAtlas } = {}
local _cpuCache: { [string]: CpuAtlas } = {}
local _dynPages: { DynamicPage } = {}
local _dynSlots: { [string]: DynamicSlot } = {}

local function releaseAtlas(atlasName: string): boolean
	local entry = _cache[atlasName]
	if entry == nil then
		return false
	end
	if entry.editableImage ~= nil then
		pcall(function()
			(entry.editableImage :: any):Destroy()
		end)
	end
	_cache[atlasName] = nil
	return true
end

local function createEditableImageWithRecovery(sizeVec: Vector2, excludeName: string?): EditableImage?
	local ok, img = pcall(function()
		return AssetService:CreateEditableImage({ Size = sizeVec })
	end)
	if ok and img ~= nil then
		return img
	end

	-- Memory pressure recovery: evict non-essential off-screen atlases one by one and retry!
	for _, evictName in ipairs(EVICTABLE_ORDER) do
		if evictName ~= excludeName and releaseAtlas(evictName) then
			local ok2, img2 = pcall(function()
				return AssetService:CreateEditableImage({ Size = sizeVec })
			end)
			if ok2 and img2 ~= nil then
				return img2
			end
		end
	end
	return nil
end

local function getCpuAtlas(atlasName: string): CpuAtlas?
	local existing = _cpuCache[atlasName]
	if existing ~= nil then
		return existing
	end
	local pack = PACK_DATA[atlasName]
	if pack == nil then
		return nil
	end
	local ok, decoded = pcall(function()
		return SpriteCodec.decodeAtlas(pack.dataB64)
	end)
	if not ok or decoded == nil then
		warn("[RealV7SpriteCache] Failed to CPU-decode furni pack '" .. atlasName .. "': " .. tostring(decoded))
		return nil
	end
	local entry: CpuAtlas = {
		width = decoded.width,
		height = decoded.height,
		pixels = decoded.pixels,
	}
	_cpuCache[atlasName] = entry
	return entry
end

local function createDynamicPage(pageSize: number): DynamicPage?
	local sizeVec = Vector2.new(pageSize, pageSize)
	local editableImg = createEditableImageWithRecovery(sizeVec, nil)
	if editableImg == nil then
		warn("[RealV7SpriteCache] Failed to allocate dynamic furni EditableImage (" .. tostring(pageSize) .. "x" .. tostring(pageSize) .. ")")
		return nil
	end
	local page: DynamicPage = {
		editableImage = editableImg,
		content = Content.fromObject(editableImg),
		width = pageSize,
		height = pageSize,
		cx = 1,
		cy = 1,
		rowH = 0,
	}
	table.insert(_dynPages, page)
	return page
end

local function ensureDynamicFurniSlot(srcAtlasName: string, spriteKey: string, srcRect: RealV7AtlasMeta.SpriteRect): DynamicSlot?
	local slotKey = srcAtlasName .. "/" .. spriteKey
	local existing = _dynSlots[slotKey]
	if existing ~= nil then
		return existing
	end

	local cpu = getCpuAtlas(srcAtlasName)
	if cpu == nil then
		return nil
	end

	local w = srcRect.w
	local h = srcRect.h
	if w <= 0 or h <= 0 or srcRect.x < 0 or srcRect.y < 0 or (srcRect.x + w) > cpu.width or (srcRect.y + h) > cpu.height then
		return nil
	end

	-- Find space in the current dynamic page (1px padding around every sprite to prevent UV bleed!)
	local pad = 1
	local targetPage: DynamicPage? = nil
	for _, page in ipairs(_dynPages) do
		local tryX = page.cx
		local tryY = page.cy
		if tryX + w + pad > page.width then
			tryX = pad
			tryY = page.cy + page.rowH + pad
		end
		if tryX + w + pad <= page.width and tryY + h + pad <= page.height then
			targetPage = page
			break
		end
	end

	if targetPage == nil then
		-- Primary dynamic page is 1024x1024 (4.00 MB); any rare overflow page is a compact 512x512 (1.00 MB)
		local nextSize = if #_dynPages == 0 then 1024 else 512
		targetPage = createDynamicPage(nextSize)
		if targetPage == nil then
			return nil
		end
	end

	local page = targetPage :: DynamicPage
	if page.cx + w + pad > page.width then
		page.cx = pad
		page.cy += page.rowH + pad
		page.rowH = 0
	end
	local dx = page.cx
	local dy = page.cy
	page.cx += w + pad
	if h > page.rowH then
		page.rowH = h
	end

	-- Extract w x h RGBA sub-buffer via fast row-wise buffer.copy and blit once to GPU EditableImage
	local rowBytes = w * 4
	local srcStride = cpu.width * 4
	local subBuf = buffer.create(rowBytes * h)
	local srcPixels = cpu.pixels
	local srcBaseX = srcRect.x * 4
	for row = 0, h - 1 do
		local srcOff = (srcRect.y + row) * srcStride + srcBaseX
		buffer.copy(subBuf, row * rowBytes, srcPixels, srcOff, rowBytes)
	end

	local ok, err = pcall(function()
		page.editableImage:WritePixelsBuffer(Vector2.new(dx, dy), Vector2.new(w, h), subBuf)
	end)
	if not ok then
		warn("[RealV7SpriteCache] Dynamic furni WritePixelsBuffer failed for '" .. spriteKey .. "': " .. tostring(err))
		return nil
	end

	local slot: DynamicSlot = {
		page = page,
		x = dx,
		y = dy,
		w = w,
		h = h,
		ax = srcRect.ax,
		ay = srcRect.ay,
	}
	_dynSlots[slotKey] = slot
	return slot
end

local function loadAtlas(atlasName: string): CachedAtlas?
	local existing = _cache[atlasName]
	if existing ~= nil then
		return existing
	end

	-- 1. Optional CDN rbxassetid:// override from AssetManifest.Atlases
	local overrideId = AssetManifest.Atlases[atlasName]
	if AssetManifest.hasAsset(overrideId) then
		local entry: CachedAtlas = {
			content = nil,
			assetId = overrideId,
			editableImage = nil,
			width = 0,
			height = 0,
		}
		_cache[atlasName] = entry
		return entry
	end

	-- 2. Decode embedded 1:1 Shockwave RLE atlas into a Roblox EditableImage
	local pack = PACK_DATA[atlasName]
	if pack == nil then
		return nil
	end

	local ok, result = pcall(function()
		local decoded = SpriteCodec.decodeAtlas(pack.dataB64)
		local sizeVec = Vector2.new(decoded.width, decoded.height)
		local editableImg = createEditableImageWithRecovery(sizeVec, atlasName)
		if editableImg == nil then
			error("AssetService:CreateEditableImage returned nil (check EditableImage memory budget or Game Settings -> Security -> Allow Mesh/Image APIs)")
		end
		editableImg:WritePixelsBuffer(Vector2.zero, sizeVec, decoded.pixels)
		local content = Content.fromObject(editableImg)
		return {
			content = content,
			assetId = nil,
			editableImage = editableImg,
			width = decoded.width,
			height = decoded.height,
		} :: CachedAtlas
	end)

	if ok and result ~= nil then
		_cache[atlasName] = result :: CachedAtlas
		return result :: CachedAtlas
	else
		warn("[RealV7SpriteCache] Failed to hydrate atlas '" .. atlasName .. "': " .. tostring(result))
		return nil
	end
end

function RealV7SpriteCache.preloadAll(): number
	local loaded = 0
	for _, name in ipairs(CORE_PRELOAD_ORDER) do
		if loadAtlas(name) ~= nil then
			loaded += 1
		end
	end
	-- Pre-allocate the single unified 1024x1024 dynamic furni EditableImage (serves ALL 188 official furni!)
	if #_dynPages == 0 then
		if createDynamicPage(1024) ~= nil then
			loaded += 1
		end
	else
		loaded += 1
	end
	return loaded
end

local function resolveSprite(atlasName: string, spriteKey: string): (string, RealV7AtlasMeta.SpriteRect?)
	if atlasName == PublicRoomPreviewMeta.atlasName then
		return atlasName, PublicRoomPreviewMeta.getSpriteRect(spriteKey)
	end

	local chain = FALLTHROUGH_ATLASES[atlasName]
	if chain ~= nil then
		for _, candidate in ipairs(chain) do
			-- IMPORTANT: Index Atlases[candidate] directly (NOT RealV7AtlasMeta.getRect, which itself
			-- has a fallthrough chain and would misattribute furni_2/furni_3/cat_pages rects to furni/ui_chrome!)
			local atlasTable = RealV7AtlasMeta.Atlases[candidate]
			local rect = if atlasTable ~= nil then atlasTable[spriteKey] else nil
			if rect ~= nil then
				return candidate, rect
			end
		end
		return atlasName, nil
	end
	local directTable = RealV7AtlasMeta.Atlases[atlasName]
	return atlasName, if directTable ~= nil then directTable[spriteKey] else nil
end

function RealV7SpriteCache.getRect(atlasName: string, spriteKey: string): RealV7AtlasMeta.SpriteRect?
	local _, rect = resolveSprite(atlasName, spriteKey)
	return rect
end

local function applySpriteImpl(
	imgLabel: ImageLabel,
	atlasName: string,
	spriteKey: string,
	tint: Color3?,
	mirrored: boolean
): RealV7AtlasMeta.SpriteRect?
	local resolvedAtlas, rect = resolveSprite(atlasName, spriteKey)
	if rect == nil then
		return nil
	end

	local content: Content? = nil
	local assetId: string? = nil
	local x, y = rect.x, rect.y
	-- Route furni and second-page avatar sprites through the unified dynamic EditableImage!
	if DYNAMIC_PACK_SET[resolvedAtlas] and not AssetManifest.hasAsset(AssetManifest.Atlases[resolvedAtlas]) then
		local slot = ensureDynamicFurniSlot(resolvedAtlas, spriteKey, rect)
		if slot == nil then
			return nil
		end
		content = slot.page.content
		x, y = slot.x, slot.y
	else
		local atlas = loadAtlas(resolvedAtlas)
		if atlas == nil then
			return nil
		end
		content = atlas.content
		assetId = atlas.assetId
	end

	imgLabel.BackgroundTransparency = 1
	imgLabel.BorderSizePixel = 0
	imgLabel.ResampleMode = Enum.ResamplerMode.Pixelated
	imgLabel.ScaleType = Enum.ScaleType.Stretch
	if content ~= nil then
		imgLabel.ImageContent = content
	elseif assetId ~= nil then
		imgLabel.Image = assetId
	end
	-- A negative rect width draws the sprite mirrored horizontally.
	if mirrored then
		imgLabel.ImageRectOffset = Vector2.new(x + rect.w, y)
		imgLabel.ImageRectSize = Vector2.new(-rect.w, rect.h)
	else
		imgLabel.ImageRectOffset = Vector2.new(x, y)
		imgLabel.ImageRectSize = Vector2.new(rect.w, rect.h)
	end
	imgLabel.ImageColor3 = tint or Color3.fromRGB(255, 255, 255)
	return rect
end

function RealV7SpriteCache.applySprite(
	imgLabel: ImageLabel,
	atlasName: string,
	spriteKey: string,
	tint: Color3?
): RealV7AtlasMeta.SpriteRect?
	return applySpriteImpl(imgLabel, atlasName, spriteKey, tint, false)
end

-- Same as applySprite, drawn mirrored left-right (the returned rect is the unmirrored one).
function RealV7SpriteCache.applySpriteMirrored(
	imgLabel: ImageLabel,
	atlasName: string,
	spriteKey: string,
	tint: Color3?
): RealV7AtlasMeta.SpriteRect?
	return applySpriteImpl(imgLabel, atlasName, spriteKey, tint, true)
end

function RealV7SpriteCache.applyAtlasRect(
	imgLabel: ImageLabel,
	atlasName: string,
	rx: number,
	ry: number,
	rw: number,
	rh: number,
	tint: Color3?
): boolean
	local atlas = loadAtlas(atlasName)
	if atlas == nil then
		return false
	end
	imgLabel.BackgroundTransparency = 1
	imgLabel.BorderSizePixel = 0
	imgLabel.ResampleMode = Enum.ResamplerMode.Pixelated
	imgLabel.ScaleType = Enum.ScaleType.Stretch
	if atlas.content ~= nil then
		imgLabel.ImageContent = atlas.content
	elseif atlas.assetId ~= nil then
		imgLabel.Image = atlas.assetId
	end
	imgLabel.ImageRectOffset = Vector2.new(rx, ry)
	imgLabel.ImageRectSize = Vector2.new(rw, rh)
	imgLabel.ImageColor3 = tint or Color3.fromRGB(255, 255, 255)
	return true
end

function RealV7SpriteCache.createSpriteLabel(
	parent: Instance,
	name: string,
	atlasName: string,
	spriteKey: string,
	tint: Color3?
): (ImageLabel, RealV7AtlasMeta.SpriteRect?)
	local img = Instance.new("ImageLabel")
	img.Name = name
	img.BackgroundTransparency = 1
	img.BorderSizePixel = 0
	img.ResampleMode = Enum.ResamplerMode.Pixelated
	local rect = RealV7SpriteCache.applySprite(img, atlasName, spriteKey, tint)
	if rect ~= nil then
		img.Size = UDim2.fromOffset(rect.w, rect.h)
	end
	img.Parent = parent
	return img, rect
end

return RealV7SpriteCache
