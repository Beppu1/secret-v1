--!strict
--[[
	ClassicTheme.luau
	Authentic 1:1 2005-2006 Habbo Hotel (V7-V9 Shockwave) UI palette & sprite widget factories.
	Directly backed by real hh_interface.cst bitmaps:
	- 9-slice content boxes (`content_tl`..`content_br`)
	- 3-slice rounded 3D white buttons (`btn_a_l`/`btn_a_m`/`btn_a_r` + pressed states)
	- 3-slice room/infostand action pills (`btn_e_l`/`btn_e_m` + real `act_*` icons)
	- 3-slice rounded white text fields (`field_l`/`field_m`/`field_r`)
	- 12x12 real checkboxes (`checkbox_on`/`checkbox_off`) & radios (`radio_on`/`radio_off`)
]]

local RealV7SpriteCache = require(script.Parent.Parent.Render.RealV7SpriteCache)
local VolterText = require(script.Parent.Parent.Render.VolterText)

local DialogBands = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared").Assets.V7Controls).bands
local ClassicTheme = {}

ClassicTheme.Colors = table.freeze({
	-- Authentic Sulake Shockwave Steel-Blue Window Chrome (habbo_full.window: #6794A7 / #EEEEEE)
	BorderDark = Color3.fromRGB(0, 0, 0),
	TitleBarBg = Color3.fromRGB(103, 148, 167),
	TitleBarInactive = Color3.fromRGB(132, 160, 174),
	TitleBarHighlight = Color3.fromRGB(148, 188, 204),
	TitleBarShadow = Color3.fromRGB(68, 104, 120),
	TitleText = Color3.fromRGB(238, 238, 238),

	-- Classic V7 light silver / white window body (`hh_interface.cst content.middle.middle` = #EFEFEF)
	WindowBg = Color3.fromRGB(239, 239, 239),
	PanelBg = Color3.fromRGB(228, 232, 236),
	PanelInset = Color3.fromRGB(255, 255, 255),
	ToolbarBg = Color3.fromRGB(72, 72, 72),
	ToolbarTopLine = Color3.fromRGB(116, 116, 116),

	-- Top Header Charcoal Bar (exact Habbo UK 2005-2007 top bar)
	HeaderBg = Color3.fromRGB(71, 71, 71),
	HeaderPillBg = Color3.fromRGB(51, 51, 51),

	-- Console Yellow PDA (#FFCC00 / #996600) & Purse Gold (#B6894C / #FFD365)
	ConsoleYellow = Color3.fromRGB(255, 204, 0),
	ConsoleYellowHi = Color3.fromRGB(255, 232, 118),
	ConsoleYellowDark = Color3.fromRGB(186, 140, 0),
	ConsoleTitleText = Color3.fromRGB(153, 102, 0),
	ConsoleLcdBg = Color3.fromRGB(66, 66, 66),
	ConsoleLcdText = Color3.fromRGB(238, 238, 238),

	PurseLeather = Color3.fromRGB(175, 131, 73),
	PurseGoldText = Color3.fromRGB(255, 211, 101),

	-- Classic Habbo accent colors
	GoldAccent = Color3.fromRGB(255, 203, 0),
	GoldDark = Color3.fromRGB(178, 118, 12),
	GreenOk = Color3.fromRGB(72, 168, 56),
	OrangeWarn = Color3.fromRGB(232, 146, 36),
	RedFull = Color3.fromRGB(204, 58, 52),
	BlueLink = Color3.fromRGB(42, 92, 146),

	-- Navigator pill rows (exact Habbo UK 2006-2007 alternating light grey/blue-grey pills)
	NavRowA = Color3.fromRGB(232, 236, 239),
	NavRowB = Color3.fromRGB(211, 220, 226),
	NavTabInactive = Color3.fromRGB(178, 199, 210),

	-- Text
	TextDark = Color3.fromRGB(0, 0, 0),
	TextMuted = Color3.fromRGB(88, 88, 88),
	TextLight = Color3.fromRGB(255, 255, 255),

	-- Classic V7 Bevelled Pixel Buttons (button.a / button.b)
	ButtonBg = Color3.fromRGB(236, 236, 236),
	ButtonHover = Color3.fromRGB(250, 250, 250),
	ButtonPrimary = Color3.fromRGB(82, 152, 68),
	ButtonTabActive = Color3.fromRGB(255, 255, 255),
	ButtonTabIdle = Color3.fromRGB(178, 199, 210),
})

ClassicTheme.FontMain = Enum.Font.Code
ClassicTheme.FontBold = Enum.Font.GothamBold

function ClassicTheme.addBevel(frame: GuiObject, inset: boolean?, baseZOffset: number?)
	local zAdd = baseZOffset or 1
	local topC = if inset then Color3.fromRGB(156, 156, 156) else Color3.fromRGB(255, 255, 255)
	local botC = if inset then Color3.fromRGB(255, 255, 255) else Color3.fromRGB(152, 152, 152)

	local top = Instance.new("Frame")
	top.Name = "BevelT"
	top.Size = UDim2.new(1, 0, 0, 1)
	top.Position = UDim2.fromOffset(0, 0)
	top.BackgroundColor3 = topC
	top.BorderSizePixel = 0
	top:SetAttribute("ZOffset", zAdd)
	top.Parent = frame

	local left = Instance.new("Frame")
	left.Name = "BevelL"
	left.Size = UDim2.new(0, 1, 1, 0)
	left.Position = UDim2.fromOffset(0, 0)
	left.BackgroundColor3 = topC
	left.BorderSizePixel = 0
	left:SetAttribute("ZOffset", zAdd)
	left.Parent = frame

	local bot = Instance.new("Frame")
	bot.Name = "BevelB"
	bot.Size = UDim2.new(1, 0, 0, 1)
	bot.Position = UDim2.new(0, 0, 1, -1)
	bot.BackgroundColor3 = botC
	bot.BorderSizePixel = 0
	bot:SetAttribute("ZOffset", zAdd)
	bot.Parent = frame

	local right = Instance.new("Frame")
	right.Name = "BevelR"
	right.Size = UDim2.new(0, 1, 1, 0)
	right.Position = UDim2.new(1, -1, 0, 0)
	right.BackgroundColor3 = botC
	right.BorderSizePixel = 0
	right:SetAttribute("ZOffset", zAdd)
	right.Parent = frame
end

function ClassicTheme.addDialogArt(body: Frame, key: string, width: number, height: number)
	local art = Instance.new("Frame")
	art.Name = key
	art.Position = UDim2.fromOffset(0, 0)
	art.BackgroundTransparency = 1
	art.Size = UDim2.fromOffset(width, height)
	art:SetAttribute("ZOffset", 4)
	art.Parent = body
	for _, band in DialogBands[key] do
		local strip = Instance.new("ImageLabel")
		strip.Name = band.sprite
		strip.BackgroundTransparency = 1
		strip.Size = UDim2.fromOffset(width, band.height)
		strip.Position = UDim2.fromOffset(0, band.y)
		RealV7SpriteCache.applySprite(strip, "controls", band.sprite)
		strip.Parent = art
	end
end

function ClassicTheme.createPanel(
	parent: Instance,
	name: string,
	size: UDim2,
	position: UDim2,
	bgColor: Color3?
): Frame
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.Size = size
	frame.Position = position
	frame.BackgroundColor3 = bgColor or ClassicTheme.Colors.PanelBg
	frame.BorderSizePixel = 1
	frame.BorderColor3 = ClassicTheme.Colors.BorderDark
	frame.Parent = parent
	return frame
end

-- Exact 1:1 hh_interface.cst 9-slice rounded content panel (`content_tl`..`content_br`)
function ClassicTheme.createContentBox(
	parent: Instance,
	name: string,
	size: UDim2,
	position: UDim2,
	fillColor: Color3?,
	zBase: number?
): Frame
	local z0 = zBase or 2
	local box = Instance.new("Frame")
	box.Name = name
	box.Size = size
	box.Position = position
	box.BackgroundTransparency = 1
	box.BorderSizePixel = 0
	box:SetAttribute("ZOffset", z0)
	box.Parent = parent

	local fill = Instance.new("Frame")
	fill.Name = "ContentFill"
	fill.Size = UDim2.new(1, -13, 1, -13)
	fill.Position = UDim2.fromOffset(6, 6)
	fill.BackgroundColor3 = fillColor or Color3.fromRGB(239, 239, 239)
	fill.BorderSizePixel = 0
	fill:SetAttribute("ZOffset", z0)
	fill.Parent = box

	local function slice(sName: string, key: string, sz: UDim2, pos: UDim2, stretch: boolean)
		local img = Instance.new("ImageLabel")
		img.Name = sName
		img.Size = sz
		img.Position = pos
		img.BackgroundTransparency = 1
		img:SetAttribute("ZOffset", z0 + 1)
		RealV7SpriteCache.applySprite(img, "ui_chrome", key)
		if stretch then
			img.ScaleType = Enum.ScaleType.Stretch
		end
		img.Parent = box
	end

	slice("TL", "content_tl", UDim2.fromOffset(6, 6), UDim2.fromOffset(0, 0), false)
	slice("TM", "content_tm", UDim2.new(1, -13, 0, 6), UDim2.fromOffset(6, 0), true)
	slice("TR", "content_tr", UDim2.fromOffset(6, 6), UDim2.new(1, -7, 0, 0), false)
	slice("ML", "content_ml", UDim2.new(0, 6, 1, -13), UDim2.fromOffset(0, 6), true)
	slice("MR", "content_mr", UDim2.new(0, 7, 1, -13), UDim2.new(1, -7, 0, 6), true)
	slice("BL", "content_bl", UDim2.fromOffset(6, 7), UDim2.new(0, 0, 1, -7), false)
	slice("BM", "content_bm", UDim2.new(1, -13, 0, 7), UDim2.new(0, 6, 1, -7), true)
	slice("BR", "content_br", UDim2.fromOffset(7, 7), UDim2.new(1, -7, 1, -7), false)

	return box
end

-- Exact 1:1 hh_interface.cst 3-slice rounded 3D classic Habbo button (`button.a.*`, height 23)
-- The cast can change cap widths on press. Keep the two ends at native
-- resolution and stretch only the single-column middle.
function ClassicTheme.skinButton(btn: TextButton, model: string, z: number, absolute: boolean?, tint: Color3?)
	btn.AutoButtonColor = false
	btn.BackgroundTransparency = 1
	btn.BorderSizePixel = 0
	local function piece(name: string): ImageLabel
		local image = Instance.new("ImageLabel")
		image.Name = name
		image.BackgroundTransparency = 1
		image.BorderSizePixel = 0
		if absolute then image.ZIndex = z else image:SetAttribute("ZOffset", z) end
		image.Parent = btn
		return image
	end
	local left, middle, right = piece("CapLeft"), piece("Fill"), piece("CapRight")
	local function draw(state: string)
		local key = model .. "_" .. state .. "_"
		local l = RealV7SpriteCache.applySprite(left, "controls", key .. "l", tint)
		local r = RealV7SpriteCache.applySprite(right, "controls", key .. "r", tint)
		local m = RealV7SpriteCache.applySprite(middle, "controls", key .. "m", tint)
		if not (l and r and m) then
			btn.BackgroundTransparency = 0
			return
		end
		btn.BackgroundTransparency = 1
		local y = math.floor((btn.Size.Y.Offset - m.h) / 2)
		left.Size = UDim2.fromOffset(l.w, l.h)
		left.Position = UDim2.fromOffset(0, y)
		middle.Size = UDim2.new(1, -l.w - r.w, 0, m.h)
		middle.Position = UDim2.fromOffset(l.w, y)
		right.Size = UDim2.fromOffset(r.w, r.h)
		right.Position = UDim2.new(1, -r.w, 0, y)
	end
	local function release() draw("up") end
	release()
	btn.MouseButton1Down:Connect(function() draw("down") end)
	btn.MouseButton1Up:Connect(release)
	btn.MouseLeave:Connect(release)
end

function ClassicTheme.scrollArrow(button: TextButton, direction: string, z: number): (boolean) -> ()
	local image = Instance.new("ImageLabel")
	image.Name = "Arrow"
	image.Size = UDim2.fromOffset(15, 14)
	image.BackgroundTransparency = 1
	image:SetAttribute("ZOffset", z)
	image.Parent = button
	local enabled = true
	local function draw(state: string)
		RealV7SpriteCache.applySprite(image, "controls", "scroll_" .. direction .. "_" .. state)
	end
	local function reset() draw(if enabled then "active" else "passive") end
	reset()
	button.MouseButton1Down:Connect(function()
		if enabled then draw("pressed") end
	end)
	button.MouseButton1Up:Connect(reset)
	button.MouseLeave:Connect(reset)
	return function(active: boolean)
		if enabled ~= active then
			enabled = active
			reset()
		end
	end
end

function ClassicTheme.createRealButton(
	parent: Instance,
	name: string,
	text: string,
	width: number,
	position: UDim2,
	zBase: number?,
	tint: Color3?,
	textColor: Color3?
): TextButton
	local zVal = if type(zBase) == "number" then zBase else 5
	local isAbsoluteZ = (zVal >= 1000)
	local imgTint = if typeof(tint) == "Color3" then tint else Color3.fromRGB(255, 255, 255)
	local txtColor = if typeof(textColor) == "Color3" then textColor else ClassicTheme.Colors.TextDark

	local function applyLayer(obj: GuiObject, delta: number)
		if isAbsoluteZ then
			obj.ZIndex = zVal + delta
		else
			obj:SetAttribute("ZOffset", zVal + delta)
		end
	end

	local btn = Instance.new("TextButton")
	btn.Name = name
	btn.Size = UDim2.fromOffset(width, 23)
	btn.Position = position
	btn.BackgroundTransparency = 1
	btn.BorderSizePixel = 0
	btn.Text = ""
	btn.AutoButtonColor = false
	applyLayer(btn, 0)
	btn.Parent = parent

	ClassicTheme.skinButton(btn, "a", zVal, isAbsoluteZ, imgTint)
	local lbl = Instance.new("TextLabel")
	lbl.Name = "Label"
	lbl.BackgroundTransparency = 1
	lbl.Size = UDim2.new(1, -8, 1, -2)
	lbl.Position = UDim2.fromOffset(4, 0)
	lbl.Font = ClassicTheme.FontBold
	lbl.Text = text
	lbl.TextSize = 11
	lbl.TextColor3 = txtColor
	lbl.TextXAlignment = Enum.TextXAlignment.Center
	lbl.TextTruncate = Enum.TextTruncate.AtEnd
	applyLayer(lbl, 1)
	lbl.Parent = btn

	return btn
end

-- Exact 1:1 hh_interface.cst InfoStand / Hand rounded pill button (`button.e.*`, height 17)
function ClassicTheme.createPillButton(
	parent: Instance,
	name: string,
	text: string,
	width: number,
	position: UDim2,
	iconKey: string?,
	zBase: number?
): TextButton
	local z0 = zBase or 106
	local btn = Instance.new("TextButton")
	btn.Name = name
	btn.Size = UDim2.fromOffset(width, 17)
	btn.Position = position
	btn.BackgroundTransparency = 1
	btn.BorderSizePixel = 0
	btn.Font = ClassicTheme.FontBold
	btn.Text = ""
	btn.AutoButtonColor = false
	btn.ZIndex = z0
	btn.Parent = parent

	ClassicTheme.skinButton(btn, "e", z0, true)
	local textLeft = 5
	if iconKey ~= nil and iconKey ~= "" then
		local ico = Instance.new("ImageLabel")
		ico.Name = "Icon"
		ico.BackgroundTransparency = 1
		ico.ZIndex = z0 + 2
		local rect = RealV7SpriteCache.applySprite(ico, "ui_chrome", iconKey)
		if rect ~= nil then
			ico.Size = UDim2.fromOffset(rect.w, rect.h)
			ico.Position = UDim2.fromOffset(5, math.floor((17 - rect.h) * 0.5))
			textLeft = 7 + rect.w
		end
		ico.Parent = btn
	end

	local lbl = Instance.new("TextLabel")
	lbl.Name = "Label"
	lbl.BackgroundTransparency = 1
	lbl.Size = UDim2.new(1, -(textLeft + 4), 1, -1)
	lbl.Position = UDim2.fromOffset(textLeft, 0)
	lbl.Font = ClassicTheme.FontBold
	lbl.Text = text
	lbl.TextSize = 10
	lbl.TextColor3 = Color3.fromRGB(0, 0, 0)
	lbl.TextXAlignment = if iconKey ~= nil then Enum.TextXAlignment.Left else Enum.TextXAlignment.Center
	lbl.TextTruncate = Enum.TextTruncate.AtEnd
	lbl.ZIndex = z0 + 2
	lbl.Parent = btn

	return btn
end

-- Exact 1:1 hh_interface.cst 3-slice rounded white input field (`field_l`/`field_m`/`field_r`, height 17)
function ClassicTheme.createRealInput(
	parent: Instance,
	name: string,
	placeholder: string,
	size: UDim2,
	position: UDim2
): (Frame, TextBox)
	local wrap = Instance.new("Frame")
	wrap.Name = name .. "_Wrap"
	wrap.Size = size
	wrap.Position = position
	wrap.BackgroundTransparency = 1
	wrap.BorderSizePixel = 0
	wrap.Parent = parent

	local fL = Instance.new("ImageLabel")
	fL.Size = UDim2.new(0, 6, 1, 0)
	fL.Position = UDim2.fromOffset(0, 0)
	fL.BackgroundTransparency = 1
	fL.ScaleType = Enum.ScaleType.Stretch
	RealV7SpriteCache.applySprite(fL, "ui_chrome", "field_l")
	fL.Parent = wrap

	local fM = Instance.new("ImageLabel")
	fM.Size = UDim2.new(1, -12, 1, 0)
	fM.Position = UDim2.fromOffset(6, 0)
	fM.BackgroundTransparency = 1
	fM.ScaleType = Enum.ScaleType.Stretch
	RealV7SpriteCache.applySprite(fM, "ui_chrome", "field_m")
	fM.Parent = wrap

	local fR = Instance.new("ImageLabel")
	fR.Size = UDim2.new(0, 6, 1, 0)
	fR.Position = UDim2.new(1, -6, 0, 0)
	fR.BackgroundTransparency = 1
	fR.ScaleType = Enum.ScaleType.Stretch
	RealV7SpriteCache.applySprite(fR, "ui_chrome", "field_r")
	fR.Parent = wrap

	local box = Instance.new("TextBox")
	box.Name = name
	box.Size = UDim2.new(1, -12, 1, -2)
	box.Position = UDim2.fromOffset(6, 1)
	box.BackgroundTransparency = 1
	box.BorderSizePixel = 0
	box.Font = ClassicTheme.FontMain
	box.Text = ""
	box.PlaceholderText = placeholder
	box.PlaceholderColor3 = ClassicTheme.Colors.TextMuted
	box.TextSize = 11
	box.TextColor3 = ClassicTheme.Colors.TextDark
	box.TextXAlignment = Enum.TextXAlignment.Left
	box.ClearTextOnFocus = false
	box:SetAttribute("ZOffset", 4)
	box.Parent = wrap

	return wrap, box
end

function ClassicTheme.createButton(
	parent: Instance,
	name: string,
	text: string,
	size: UDim2,
	position: UDim2,
	bgColor: Color3?,
	textColor: Color3?
): TextButton
	local btn = Instance.new("TextButton")
	btn.Name = name
	btn.Size = size
	btn.Position = position
	btn.BackgroundColor3 = bgColor or ClassicTheme.Colors.ButtonBg
	btn.BorderSizePixel = 1
	btn.BorderColor3 = ClassicTheme.Colors.BorderDark
	btn.Font = ClassicTheme.FontBold
	btn.Text = text
	btn.TextSize = 11
	btn.TextColor3 = textColor or ClassicTheme.Colors.TextDark
	btn.AutoButtonColor = true
	btn.Parent = parent
	VolterText.attach(btn)

	-- Leave icon-only inventory cells and large access selectors on their own backgrounds.
	if text ~= "" and size.Y.Scale == 0 and size.Y.Offset >= 18 and size.Y.Offset <= 26 then
		local model = if size.Y.Offset >= 23 and name ~= "CancelBtn" then "a" else "b"
		ClassicTheme.skinButton(btn, model, 4)
		local function updateSkin()
			local layer = (btn:GetAttribute("ZOffset") or 5) - 1
			for _, child in btn:GetChildren() do
				if child:IsA("ImageLabel") and (child.Name == "CapLeft" or child.Name == "Fill" or child.Name == "CapRight") then
					child:SetAttribute("ZOffset", layer)
					child.ImageColor3 = if btn.BackgroundColor3 == ClassicTheme.Colors.ButtonBg
						then Color3.fromRGB(255, 255, 255) else btn.BackgroundColor3
				end
			end
		end
		btn.MouseButton1Down:Connect(updateSkin)
		btn.MouseButton1Up:Connect(updateSkin)
		btn.MouseLeave:Connect(updateSkin)
		btn:GetAttributeChangedSignal("ZOffset"):Connect(updateSkin)
		btn:GetPropertyChangedSignal("BackgroundColor3"):Connect(updateSkin)
		updateSkin()
		return btn
	end

	-- Crisp 1px white top highlight + 2px bottom bevel shadow (classic Habbo button.a look)
	local hi = Instance.new("Frame")
	hi.Name = "BtnHi"
	hi.Size = UDim2.new(1, 0, 0, 1)
	hi.Position = UDim2.fromOffset(0, 0)
	hi.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	hi.BackgroundTransparency = 0.28
	hi.BorderSizePixel = 0
	hi.Parent = btn

	local sh = Instance.new("Frame")
	sh.Name = "BtnSh"
	sh.Size = UDim2.new(1, 0, 0, 2)
	sh.Position = UDim2.new(0, 0, 1, -2)
	sh.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
	sh.BackgroundTransparency = 0.78
	sh.BorderSizePixel = 0
	sh.Parent = btn

	return btn
end

function ClassicTheme.createLabel(
	parent: Instance,
	name: string,
	text: string,
	size: UDim2,
	position: UDim2,
	textSize: number?,
	bold: boolean?,
	color: Color3?,
	xAlign: Enum.TextXAlignment?
): TextLabel
	local lbl = Instance.new("TextLabel")
	lbl.Name = name
	lbl.BackgroundTransparency = 1
	lbl.Size = size
	lbl.Position = position
	lbl.Font = if bold then ClassicTheme.FontBold else ClassicTheme.FontMain
	lbl.Text = text
	lbl.TextSize = textSize or 11
	lbl.TextColor3 = color or ClassicTheme.Colors.TextDark
	lbl.TextXAlignment = xAlign or Enum.TextXAlignment.Left
	lbl.TextTruncate = Enum.TextTruncate.AtEnd
	lbl.Parent = parent
	VolterText.attach(lbl)
	return lbl
end

function ClassicTheme.createTextBox(
	parent: Instance,
	name: string,
	placeholder: string,
	size: UDim2,
	position: UDim2
): TextBox
	local box = Instance.new("TextBox")
	box.Name = name
	box.Size = size
	box.Position = position
	box.BackgroundColor3 = ClassicTheme.Colors.PanelInset
	box.BorderSizePixel = 1
	box.BorderColor3 = ClassicTheme.Colors.BorderDark
	box.Font = ClassicTheme.FontMain
	box.Text = ""
	box.PlaceholderText = placeholder
	box.PlaceholderColor3 = ClassicTheme.Colors.TextMuted
	box.TextSize = 11
	box.TextColor3 = ClassicTheme.Colors.TextDark
	box.TextXAlignment = Enum.TextXAlignment.Left
	box.ClearTextOnFocus = false
	box.Parent = parent

	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 5)
	pad.PaddingRight = UDim.new(0, 5)
	pad.Parent = box
	return box
end

function ClassicTheme.getOccupancyColor(occupantCount: number, maxUsers: number): Color3
	if occupantCount <= 0 then
		return Color3.fromRGB(168, 174, 178)
	end
	local ratio = occupantCount / math.max(1, maxUsers)
	if ratio >= 0.95 then
		return ClassicTheme.Colors.RedFull
	elseif ratio >= 0.70 then
		return ClassicTheme.Colors.OrangeWarn
	elseif ratio >= 0.45 then
		return Color3.fromRGB(224, 186, 44)
	end
	return ClassicTheme.Colors.GreenOk
end

return table.freeze(ClassicTheme)
