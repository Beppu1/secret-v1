--!strict
--[[
	VolterText.luau
	Game-wide 1:1 Authentic Habbo Hotel `Volter (Goldfish)` 9px Regular & Bold pixel bitmap text renderer.
	- Backed by a single 256x128 white-on-transparent `EditableImage` atlas (`volter_font`).
	- Attaches non-invasively to any Roblox `TextLabel` or `TextButton`: sets `TextTransparency = 1`
	  so native blurry fonts disappear while `.Text`, `.TextColor3`, `.Font`, alignment, wrapping,
	  truncation, and all automated tests continue working identically.
	- Pools `ImageLabel` glyph slices inside `_VolterGlyphs` (zero GC churn on live text updates).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")

local VolterFontMeta = require(Shared.Assets.VolterFontMeta)
local RealV7SpriteCache = require(script.Parent.RealV7SpriteCache)

local VolterText = {}

local LINE_HEIGHT = VolterFontMeta.LineHeight -- 9px authentic Volter (Goldfish)
local LINE_SPACING = 2 -- 11px total line pitch matching Sulake Shockwave

type TextGui = TextLabel | TextButton | TextBox

local function isBoldFont(guiObj: TextGui): boolean
	local override = guiObj:GetAttribute("VolterBold")
	if type(override) == "boolean" then
		return override
	end
	local f = guiObj.Font
	return f == Enum.Font.GothamBold or f == Enum.Font.SourceSansBold
end

local function getScale(guiObj: TextGui): number
	local attrScale = guiObj:GetAttribute("VolterScale")
	if type(attrScale) == "number" and attrScale >= 1 then
		return math.floor(attrScale)
	end
	return math.max(1, math.floor((guiObj.TextSize or 11) / LINE_HEIGHT))
end

local function splitUtf8Chars(str: string): { string }
	local out: { string } = {}
	local len = #str
	local i = 1
	while i <= len do
		local b = string.byte(str, i)
		local charLen = 1
		if b >= 240 then
			charLen = 4
		elseif b >= 224 then
			charLen = 3
		elseif b >= 192 then
			charLen = 2
		end
		table.insert(out, string.sub(str, i, math.min(len, i + charLen - 1)))
		i += charLen
	end
	return out
end

local function getGlyph(tbl: { [string]: VolterFontMeta.GlyphRect }, ch: string): VolterFontMeta.GlyphRect
	local g = tbl[ch]
	if g ~= nil then
		return g
	end
	return tbl["?"] or tbl[" "]
end

local function normalize(txt: string): string
	-- Normalize common UTF-8 punctuation to crisp Volter ASCII equivalents (never render stray '?')
	txt = string.gsub(txt, "\226\128\148", "-") -- em dash
	txt = string.gsub(txt, "\226\128\147", "-") -- en dash
	txt = string.gsub(txt, "\226\128\152", "'") -- left single quote
	txt = string.gsub(txt, "\226\128\153", "'") -- right single quote
	txt = string.gsub(txt, "\226\128\156", '"') -- left double quote
	txt = string.gsub(txt, "\226\128\157", '"') -- right double quote
	txt = string.gsub(txt, "\226\128\166", "...") -- ellipsis
	txt = string.gsub(txt, "\226\128\162", "-") -- bullet
	return txt
end

function VolterText.measureText(text: string, bold: boolean?, scale: number?): (number, number)
	local tbl = if bold then VolterFontMeta.Bold else VolterFontMeta.Regular
	local sc = math.max(1, math.floor(scale or 1))
	local maxW = 0
	local curW = 0
	local lines = 1
	local chars = splitUtf8Chars(normalize(text))
	for _, ch in chars do
		if ch == "\n" then
			if curW > maxW then
				maxW = curW
			end
			curW = 0
			lines += 1
		elseif ch ~= "\r" then
			local g = getGlyph(tbl, ch)
			curW += g.adv * sc
		end
	end
	if curW > maxW then
		maxW = curW
	end
	local totalH = (lines * LINE_HEIGHT + math.max(0, lines - 1) * LINE_SPACING) * sc
	return maxW, totalH
end

local function layoutLines(
	text: string,
	tbl: { [string]: VolterFontMeta.GlyphRect },
	scale: number,
	maxWidth: number,
	wrapped: boolean,
	truncate: boolean
): { { chars: { string }, width: number } }
	local result: { { chars: { string }, width: number } } = {}
	local rawLines = string.split(text, "\n")

	for _, rawLine in rawLines do
		local cleaned = string.gsub(rawLine, "\r", "")
		if not wrapped or maxWidth <= 0 then
			local chars = splitUtf8Chars(cleaned)
			local w = 0
			local kept: { string } = {}
			local ellG = getGlyph(tbl, ".")
			local ellW = ellG.adv * 3 * scale

			for idx, ch in chars do
				local g = getGlyph(tbl, ch)
				local cw = g.adv * scale
				if truncate and maxWidth > ellW and (w + cw) > maxWidth then
					-- Trim back to fit "..."
					while #kept > 0 and (w + ellW) > maxWidth do
						local popped = table.remove(kept) :: string
						w -= getGlyph(tbl, popped).adv * scale
					end
					table.insert(kept, ".")
					table.insert(kept, ".")
					table.insert(kept, ".")
					w += ellW
					break
				end
				table.insert(kept, ch)
				w += cw
			end
			table.insert(result, { chars = kept, width = w })
		else
			-- Word wrap cleanly at space boundaries
			local words = string.split(cleaned, " ")
			local curChars: { string } = {}
			local curW = 0
			local spaceG = getGlyph(tbl, " ")
			local spaceW = spaceG.adv * scale

			for wIdx, word in words do
				local wChars = splitUtf8Chars(word)
				local wordW = 0
				for _, ch in wChars do
					wordW += getGlyph(tbl, ch).adv * scale
				end

				local addSpace = (#curChars > 0)
				local needed = (if addSpace then spaceW else 0) + wordW
				if #curChars > 0 and (curW + needed) > maxWidth then
					table.insert(result, { chars = curChars, width = curW })
					curChars = {}
					curW = 0
					addSpace = false
				end

				if addSpace then
					table.insert(curChars, " ")
					curW += spaceW
				end
				for _, ch in wChars do
					local g = getGlyph(tbl, ch)
					local cw = g.adv * scale
					if #curChars > 0 and (curW + cw) > maxWidth then
						table.insert(result, { chars = curChars, width = curW })
						curChars = {}
						curW = 0
					end
					table.insert(curChars, ch)
					curW += cw
				end
			end
			table.insert(result, { chars = curChars, width = curW })
		end
	end

	return result
end

local function getPadding(guiObj: Instance): (number, number, number, number)
	local p = guiObj:FindFirstChild("UIPadding")
	if p == nil or not p:IsA("UIPadding") then
		return 0, 0, 0, 0
	end
	local pad = p :: UIPadding
	local pl = if pad.PaddingLeft ~= nil then pad.PaddingLeft.Offset else 0
	local pr = if pad.PaddingRight ~= nil then pad.PaddingRight.Offset else 0
	local pt = if pad.PaddingTop ~= nil then pad.PaddingTop.Offset else 0
	local pb = if pad.PaddingBottom ~= nil then pad.PaddingBottom.Offset else 0
	return pl, pr, pt, pb
end

local function getBoxSize(guiObj: TextGui): (number, number)
	local abs = guiObj.AbsoluteSize
	local bw = if abs ~= nil and abs.X > 0 then abs.X else guiObj.Size.X.Offset
	local bh = if abs ~= nil and abs.Y > 0 then abs.Y else guiObj.Size.Y.Offset
	return bw, bh
end

function VolterText.attach(guiObj: TextGui)
	if guiObj:GetAttribute("_VolterAttached") == true then
		return
	end
	if guiObj:GetAttribute("DisableVolter") == true then
		return
	end
	guiObj:SetAttribute("_VolterAttached", true)

	local container = Instance.new("Frame")
	container.Name = "_VolterGlyphs"
	container.Size = UDim2.fromScale(1, 1)
	container.Position = UDim2.fromOffset(0, 0)
	container.BackgroundTransparency = 1
	container.BorderSizePixel = 0
	container.ClipsDescendants = true
	container.Active = false
	container.ZIndex = guiObj.ZIndex or 1
	container.Parent = guiObj

	local pool: { ImageLabel } = {}

	local function syncZ()
		local zIdx = guiObj.ZIndex or 1
		container.ZIndex = zIdx
		for _, img in pool do
			img.ZIndex = zIdx
		end
	end

	local function render()
		local isBox = guiObj:IsA("TextBox")
		local txt = guiObj.Text
		local usePlaceholder = false
		if (txt == nil or txt == "") and isBox then
			local ph = (guiObj :: TextBox).PlaceholderText
			if ph ~= nil and ph ~= "" then
				txt = ph
				usePlaceholder = true
			end
		end
		if txt == nil or txt == "" then
			for _, img in pool do
				img.Visible = false
			end
			return
		end

		txt = normalize(txt)

		-- Hide native blurry Roblox text while preserving .Text for logic & tests
		if (guiObj.TextTransparency or 0) < 1 then
			guiObj.TextTransparency = 1
		end

		local bold = isBoldFont(guiObj)
		local tbl = if bold then VolterFontMeta.Bold else VolterFontMeta.Regular
		local scale = getScale(guiObj)
		local rawW, rawH = getBoxSize(guiObj)
		local padL, padR, padT, padB = getPadding(guiObj)
		-- UIPadding already offsets the child container. Only deduct its insets once.
		local boxW = math.max(0, math.floor(rawW - padL - padR))
		local boxH = math.max(0, math.floor(rawH - padT - padB))
		if boxH > 0 and guiObj:GetAttribute("VolterScale") == nil then
			scale = math.min(scale, math.max(1, math.floor(boxH / LINE_HEIGHT)))
		end
		local wrapped = guiObj.TextWrapped == true
		local truncate = (not isBox) and (guiObj.TextTruncate == Enum.TextTruncate.AtEnd)
		local tint = if usePlaceholder
			then ((guiObj :: TextBox).PlaceholderColor3 or Color3.fromRGB(130, 130, 130))
			else (guiObj.TextColor3 or Color3.fromRGB(0, 0, 0))
		local zIdx = guiObj.ZIndex or 1

		container.ZIndex = zIdx

		local lines = layoutLines(txt, tbl, scale, boxW, wrapped, truncate)
		local lineHeight = guiObj:GetAttribute("VolterLineHeight")
		local pitch = (if type(lineHeight) == "number" then math.max(LINE_HEIGHT, math.floor(lineHeight)) else LINE_HEIGHT + LINE_SPACING) * scale
		local totalH = LINE_HEIGHT * scale + math.max(0, #lines - 1) * pitch

		local startY = 0
		if guiObj.TextYAlignment == Enum.TextYAlignment.Center then
			startY = math.floor((boxH - totalH) * 0.5)
		elseif guiObj.TextYAlignment == Enum.TextYAlignment.Bottom then
			startY = math.floor(boxH - totalH)
		end
		if boxH <= 0 then
			startY = 0
		end

		local used = 0
		for lineIdx, line in lines do
			local lineY = startY + (lineIdx - 1) * pitch
			local startX = 0
			if isBox and not wrapped and boxW > 0 and line.width > boxW then
				-- Keep active typing tail visible when single-line TextBox input exceeds visible width
				startX = math.floor(boxW - line.width)
			elseif guiObj.TextXAlignment == Enum.TextXAlignment.Center and boxW > 0 then
				startX = math.floor((boxW - line.width) * 0.5)
			elseif guiObj.TextXAlignment == Enum.TextXAlignment.Right and boxW > 0 then
				startX = math.floor(boxW - line.width)
			end

			local curX = startX
			for _, ch in line.chars do
				local g = getGlyph(tbl, ch)
				if g.w > 0 and g.h > 0 then
					-- The export supplies regular and bold Volter. Shear three bitmap bands for italics.
					local bands = if guiObj:GetAttribute("VolterItalic") then 3 else 1
					for band = 1, bands do
						local top = math.floor((band - 1) * g.h / bands)
						local height = math.floor(band * g.h / bands) - top
						local slant = if bands == 1 then 0 else 2 - band
						used += 1
						local img = pool[used]
						if img == nil then
							img = Instance.new("ImageLabel")
							img.Name = "G" .. tostring(used)
							img.BackgroundTransparency = 1
							img.BorderSizePixel = 0
							img.ResampleMode = Enum.ResamplerMode.Pixelated
							img.Active = false
							img.Parent = container
							pool[used] = img
						end
						RealV7SpriteCache.applyAtlasRect(img, "volter_font", g.x, g.y + top, g.w, height, tint)
						img.Size = UDim2.fromOffset(g.w * scale, height * scale)
						img.Position = UDim2.fromOffset(curX + slant * scale, lineY + top * scale)
						img.ZIndex = zIdx
						img.Visible = true
					end
				end
				curX += g.adv * scale
			end
		end

		for i = used + 1, #pool do
			pool[i].Visible = false
		end
	end

	guiObj:GetPropertyChangedSignal("Text"):Connect(render)
	guiObj:GetPropertyChangedSignal("TextColor3"):Connect(render)
	guiObj:GetPropertyChangedSignal("Font"):Connect(render)
	guiObj:GetPropertyChangedSignal("TextSize"):Connect(render)
	guiObj:GetPropertyChangedSignal("Size"):Connect(render)
	guiObj:GetPropertyChangedSignal("AbsoluteSize"):Connect(render)
	guiObj:GetPropertyChangedSignal("ZIndex"):Connect(syncZ)
	guiObj:GetPropertyChangedSignal("TextXAlignment"):Connect(render)
	guiObj:GetPropertyChangedSignal("TextYAlignment"):Connect(render)
	guiObj:GetPropertyChangedSignal("TextWrapped"):Connect(render)
	guiObj:GetAttributeChangedSignal("VolterBold"):Connect(render)
	guiObj:GetAttributeChangedSignal("VolterLineHeight"):Connect(render)
	guiObj:GetAttributeChangedSignal("VolterItalic"):Connect(render)
	guiObj:GetPropertyChangedSignal("TextTruncate"):Connect(render)
	guiObj:GetAttributeChangedSignal("VolterScale"):Connect(render)
	if guiObj:IsA("TextBox") then
		guiObj:GetPropertyChangedSignal("PlaceholderText"):Connect(render)
	end
	if guiObj.ChildAdded ~= nil then
		guiObj.ChildAdded:Connect(function(ch: Instance)
			if ch:IsA("UIPadding") then
				render()
			end
		end)
	end

	render()
end

local function maybeAttach(inst: Instance)
	if inst:IsA("TextLabel") or inst:IsA("TextButton") or inst:IsA("TextBox") then
		if inst:GetAttribute("_VolterAttached") == true or inst:GetAttribute("DisableVolter") == true then
			return
		end
		if inst:IsA("TextBox") or inst.Text ~= "" then
			VolterText.attach(inst :: TextGui)
		else
			-- Lazy-attach if text is set later (zero overhead for pure icon buttons!)
			local conn: RBXScriptConnection? = nil
			conn = inst:GetPropertyChangedSignal("Text"):Connect(function()
				if inst.Text ~= "" then
					if conn ~= nil then
						conn:Disconnect()
						conn = nil
					end
					VolterText.attach(inst :: TextGui)
				end
			end)
		end
	end
end

function VolterText.enableGlobalHook(root: Instance)
	for _, desc in root:GetDescendants() do
		maybeAttach(desc)
	end
	root.DescendantAdded:Connect(function(desc: Instance)
		maybeAttach(desc)
	end)
end

return VolterText
