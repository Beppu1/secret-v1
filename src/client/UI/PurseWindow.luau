--!strict
--[[
	PurseWindow.luau
	100% Authentic 1:1 2005-2006 Habbo Hotel V7-V9 Leather Purse
	(exact pixel coordinates, palette & bitmaps from hh_purse.cst `purse.window` & reference `image-18.png`):
	- Exact 332x251 shaped brown leather coin pouch (`purse_a` 57 + `purse_b` 230 + `purse_c` 45)
	- Real gold clasp (`purse_top2`), dotted gold bar (`purse_top`), seamless #FFCA42 `"Habbo Purse"` title, gold [X] (`purse_close`)
	- Clean 2x bold black pixel credit numeral drawn directly on leather ("You Have  [N]  Habbo Credits" — NO black box!)
	- Rounded recessed leather pocket (263x115 at y=80) with authentic #CDB98C upper tan leather flap
	  hosting the centered bold underlined `Buy Credits` link above the diamond-quilted coin tray (`purse_grid1/2/3`)
	- Gleaming `purse_coins` anchored FLUSH LEFT (0, 0) when credits > 0, OR 3 buzzing flies (`purse_fly1/2`) when empty!
	- Authentic #885700 rounded amber strip: `0 Gaming Tickets` (left) & `0 Films For Camera` (right)
	- Authentic 2 classic white beveled buttons: `[ View Transactions ]` (left) & `[ Vouchers ]` (right)
]]

local WindowManager = require(script.Parent.WindowManager)
local ClassicTheme = require(script.Parent.ClassicTheme)
local RealV7SpriteCache = require(script.Parent.Parent.Render.RealV7SpriteCache)

export type PurseCallbacks = {
	onClaimDaily: () -> (),
	onRedeemVoucher: (code: string) -> (),
}

export type PurseWindowInstance = {
	toggle: (self: PurseWindowInstance) -> (),
	open: (self: PurseWindowInstance) -> (),
	close: (self: PurseWindowInstance) -> (),
	isOpen: (self: PurseWindowInstance) -> boolean,
	updatePurse: (self: PurseWindowInstance, packet: any) -> (),
	destroy: (self: PurseWindowInstance) -> (),
}

type PurseMode = "coins" | "vouchers" | "history" | "credits"

type PurseWindowState = {
	_win: WindowManager.WindowHandle,
	_callbacks: PurseCallbacks,
	_mode: PurseMode,
	_credits: number,
	_creditsLabel: TextLabel,
	_coinsArt: ImageLabel,
	_fliesGroup: Frame,
	_voucherPane: Frame,
	_historyPane: Frame,
	_creditsPane: Frame,
	_historyScroll: ScrollingFrame,
	_ticketsLbl: TextLabel,
	_filmLbl: TextLabel,
	_historyBtn: TextButton,
	_voucherBtn: TextButton,
	_dailyBtn: TextButton,
	_voucherBox: TextBox,
	_canClaimDaily: boolean,
}

local PurseWindow = {}
PurseWindow.__index = PurseWindow

-- Authentic crisp white beveled Habbo purse button matching image-18.png (#E8E8E8, 1px black border, +1px drop shadow)
local function createPurseButton(
	parent: Instance,
	name: string,
	text: string,
	w: number,
	x: number,
	y: number,
	zOff: number
): TextButton
	local h = 18
	local sh = Instance.new("Frame")
	sh.Name = name .. "_Sh"
	sh.Size = UDim2.fromOffset(w, h)
	sh.Position = UDim2.fromOffset(x + 1, y + 1)
	sh.BackgroundColor3 = Color3.fromRGB(72, 72, 72)
	sh.BorderSizePixel = 0
	sh:SetAttribute("ZOffset", zOff)
	sh.Parent = parent

	local btn = Instance.new("TextButton")
	btn.Name = name
	btn.Text = ""
	btn.AutoButtonColor = false
	btn.Size = UDim2.fromOffset(w, h)
	btn.Position = UDim2.fromOffset(x, y)
	btn.BackgroundColor3 = Color3.fromRGB(232, 232, 232)
	btn.BorderSizePixel = 0
	btn:SetAttribute("ZOffset", zOff + 1)
	btn.Parent = parent

	local hi = Instance.new("Frame")
	hi.Size = UDim2.new(1, -4, 0, 1)
	hi.Position = UDim2.fromOffset(2, 1)
	hi.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	hi.BorderSizePixel = 0
	hi:SetAttribute("ZOffset", zOff + 2)
	hi.Parent = btn

	local lo = Instance.new("Frame")
	lo.Size = UDim2.new(1, -4, 0, 1)
	lo.Position = UDim2.new(0, 2, 1, -2)
	lo.BackgroundColor3 = Color3.fromRGB(184, 184, 184)
	lo.BorderSizePixel = 0
	lo:SetAttribute("ZOffset", zOff + 2)
	lo.Parent = btn

	local borderOverlay = Instance.new("Frame")
	borderOverlay.Name = "BorderOverlay"
	borderOverlay.Size = UDim2.fromScale(1, 1)
	borderOverlay.BackgroundTransparency = 1
	borderOverlay.BorderSizePixel = 0
	borderOverlay:SetAttribute("ZOffset", zOff + 3)
	local bs = Instance.new("UIStroke")
	bs.Color = Color3.fromRGB(0, 0, 0)
	bs.Thickness = 1
	bs.Parent = borderOverlay
	borderOverlay.Parent = btn

	local lbl = ClassicTheme.createLabel(
		btn,
		"Label",
		text,
		UDim2.fromScale(1, 1),
		UDim2.fromOffset(0, 0),
		11,
		true,
		Color3.fromRGB(0, 0, 0),
		Enum.TextXAlignment.Center
	)
	lbl:SetAttribute("ZOffset", zOff + 4)

	btn.MouseButton1Down:Connect(function()
		btn.BackgroundColor3 = Color3.fromRGB(204, 204, 204)
	end)
	local function restore()
		btn.BackgroundColor3 = Color3.fromRGB(232, 232, 232)
	end
	btn.MouseButton1Up:Connect(restore)
	btn.MouseLeave:Connect(restore)

	return btn
end

local function refreshMode(self: PurseWindowState)
	local showCoins = (self._mode == "coins")
	self._coinsArt.Visible = showCoins and (self._credits > 0)
	self._fliesGroup.Visible = showCoins and (self._credits <= 0)
	self._voucherPane.Visible = (self._mode == "vouchers")
	self._historyPane.Visible = (self._mode == "history")
	self._creditsPane.Visible = (self._mode == "credits")

	self._historyBtn.BackgroundColor3 = if self._mode == "history"
		then Color3.fromRGB(255, 224, 130)
		else Color3.fromRGB(232, 232, 232)
	self._voucherBtn.BackgroundColor3 = if self._mode == "vouchers"
		then Color3.fromRGB(255, 224, 130)
		else Color3.fromRGB(232, 232, 232)
end

function PurseWindow.new(wm: WindowManager.WindowManagerInstance, callbacks: PurseCallbacks): PurseWindowInstance
	-- Exact 1:1 `image-18.png` dimensions: 332 x 251
	local win = wm:createCustomWindow("purse", 332, 251, 96, 78)
	local body = win.body

	-- =========================================================================
	-- SHAPED LEATHER PURSE BODY (`purse_a` 57 + `purse_b` 230 + `purse_c` 45 = 332x210 at y=41)
	-- =========================================================================
	local pouchL = Instance.new("ImageLabel")
	pouchL.Name = "PurseLeft"
	pouchL.Size = UDim2.fromOffset(57, 210)
	pouchL.Position = UDim2.fromOffset(0, 41)
	pouchL.BackgroundTransparency = 1
	pouchL:SetAttribute("ZOffset", 2)
	RealV7SpriteCache.applySprite(pouchL, "ui_chrome", "purse_a")
	pouchL.Parent = body

	local pouchM = Instance.new("ImageLabel")
	pouchM.Name = "PurseMid"
	pouchM.Size = UDim2.fromOffset(230, 210)
	pouchM.Position = UDim2.fromOffset(57, 41)
	pouchM.BackgroundTransparency = 1
	pouchM.ScaleType = Enum.ScaleType.Stretch
	pouchM:SetAttribute("ZOffset", 2)
	RealV7SpriteCache.applySprite(pouchM, "ui_chrome", "purse_b")
	pouchM.Parent = body

	local pouchR = Instance.new("ImageLabel")
	pouchR.Name = "PurseRight"
	pouchR.Size = UDim2.fromOffset(45, 210)
	pouchR.Position = UDim2.fromOffset(287, 41)
	pouchR.BackgroundTransparency = 1
	pouchR:SetAttribute("ZOffset", 2)
	RealV7SpriteCache.applySprite(pouchR, "ui_chrome", "purse_c")
	pouchR.Parent = body

	-- =========================================================================
	-- GOLD CLASP & DOTTED GOLD TITLE BAR (`purse_top2` + `purse_top`)
	-- =========================================================================
	local clasp = Instance.new("ImageLabel")
	clasp.Name = "PurseClasp"
	clasp.Size = UDim2.fromOffset(26, 19)
	clasp.Position = UDim2.fromOffset(153, 0)
	clasp.BackgroundTransparency = 1
	clasp:SetAttribute("ZOffset", 4)
	RealV7SpriteCache.applySprite(clasp, "ui_chrome", "purse_top2")
	clasp.Parent = body

	local dragBar = Instance.new("Frame")
	dragBar.Name = "PurseDragBar"
	dragBar.Size = UDim2.fromOffset(260, 22)
	dragBar.Position = UDim2.fromOffset(36, 19)
	dragBar.BackgroundTransparency = 1
	dragBar.Active = true
	dragBar:SetAttribute("ZOffset", 5)
	dragBar.Parent = body
	win:attachDragHandle(dragBar)

	local topBarImg = Instance.new("ImageLabel")
	topBarImg.Name = "PurseTopArt"
	topBarImg.Size = UDim2.fromOffset(260, 22)
	topBarImg.Position = UDim2.fromOffset(0, 0)
	topBarImg.BackgroundTransparency = 1
	topBarImg:SetAttribute("ZOffset", 5)
	RealV7SpriteCache.applySprite(topBarImg, "ui_chrome", "purse_top")
	topBarImg.Parent = dragBar

	-- Seamless #FFCA42 title mask matching `purse_top` exact gold so dots break cleanly around text!
	local titlePill = Instance.new("Frame")
	titlePill.Name = "TitlePill"
	titlePill.Size = UDim2.fromOffset(88, 15)
	titlePill.Position = UDim2.fromOffset(86, 4)
	titlePill.BackgroundColor3 = Color3.fromRGB(255, 202, 66)
	titlePill.BorderSizePixel = 0
	titlePill:SetAttribute("ZOffset", 6)
	titlePill.Parent = dragBar

	local titleLbl = ClassicTheme.createLabel(
		titlePill,
		"PurseTitle",
		"Habbo Purse",
		UDim2.fromScale(1, 1),
		UDim2.fromOffset(0, 0),
		11,
		true,
		Color3.fromRGB(107, 66, 6),
		Enum.TextXAlignment.Center
	)
	titleLbl:SetAttribute("ZOffset", 7)

	-- Real 11x11 gold [X] close button (`purse_close`)
	local closeBtn = Instance.new("TextButton")
	closeBtn.Name = "CloseBtn"
	closeBtn.Text = ""
	closeBtn.Size = UDim2.fromOffset(15, 15)
	closeBtn.Position = UDim2.fromOffset(273, 23)
	closeBtn.BackgroundTransparency = 1
	closeBtn.BorderSizePixel = 0
	closeBtn:SetAttribute("ZOffset", 8)
	closeBtn.Parent = body

	local closeImg = Instance.new("ImageLabel")
	closeImg.Name = "CloseSprite"
	closeImg.Size = UDim2.fromOffset(11, 11)
	closeImg.Position = UDim2.fromOffset(2, 2)
	closeImg.BackgroundTransparency = 1
	closeImg:SetAttribute("ZOffset", 9)
	RealV7SpriteCache.applySprite(closeImg, "ui_chrome", "purse_close")
	closeImg.Parent = closeBtn

	closeBtn.MouseButton1Click:Connect(function()
		win:hide()
	end)

	-- =========================================================================
	-- "You Have   [N]   Habbo Credits" HEADER ROW (NO black box! 2x Volter Bold black directly on leather!)
	-- =========================================================================
	local youHaveLbl = ClassicTheme.createLabel(
		body,
		"YouHave",
		"You Have",
		UDim2.fromOffset(90, 16),
		UDim2.fromOffset(38, 57),
		11,
		true,
		Color3.fromRGB(0, 0, 0),
		Enum.TextXAlignment.Right
	)
	youHaveLbl:SetAttribute("ZOffset", 5)

	local creditsLabel = ClassicTheme.createLabel(
		body,
		"CreditsVal",
		"200",
		UDim2.fromOffset(66, 22),
		UDim2.fromOffset(129, 53),
		18,
		true,
		Color3.fromRGB(0, 0, 0),
		Enum.TextXAlignment.Center
	)
	creditsLabel:SetAttribute("VolterScale", 2)
	creditsLabel:SetAttribute("ZOffset", 6)

	local coinsLbl = ClassicTheme.createLabel(
		body,
		"HabboCredits",
		"Habbo Credits",
		UDim2.fromOffset(108, 16),
		UDim2.fromOffset(195, 57),
		11,
		true,
		Color3.fromRGB(0, 0, 0),
		Enum.TextXAlignment.Left
	)
	coinsLbl:SetAttribute("ZOffset", 5)

	-- =========================================================================
	-- RECESSED LEATHER POCKET (x=36, y=80, 263x115):
	-- Upper #CDB98C tan leather flap with underlined "Buy Credits" + Diamond-quilted tray!
	-- =========================================================================
	local pocket = Instance.new("Frame")
	pocket.Name = "PursePocket"
	pocket.Size = UDim2.fromOffset(263, 115)
	pocket.Position = UDim2.fromOffset(36, 80)
	pocket.BackgroundColor3 = Color3.fromRGB(110, 99, 76)
	pocket.BorderSizePixel = 0
	pocket.ClipsDescendants = true
	pocket:SetAttribute("ZOffset", 4)
	pocket.Parent = body

	-- Authentic upper #CDB98C tan inner leather flap (`y=0..18`) with centered underlined "Buy Credits"!
	local upperFlap = Instance.new("Frame")
	upperFlap.Name = "UpperFlap"
	upperFlap.Size = UDim2.fromOffset(263, 18)
	upperFlap.Position = UDim2.fromOffset(0, 0)
	upperFlap.BackgroundColor3 = Color3.fromRGB(205, 185, 140)
	upperFlap.BorderSizePixel = 0
	upperFlap:SetAttribute("ZOffset", 5)
	upperFlap.Parent = pocket

	local buyCreditsBtn = Instance.new("TextButton")
	buyCreditsBtn.Name = "BuyCreditsBtn"
	buyCreditsBtn.Text = ""
	buyCreditsBtn.AutoButtonColor = false
	buyCreditsBtn.Size = UDim2.fromOffset(92, 18)
	buyCreditsBtn.Position = UDim2.fromOffset(85, 0)
	buyCreditsBtn.BackgroundTransparency = 1
	buyCreditsBtn.BorderSizePixel = 0
	buyCreditsBtn:SetAttribute("ZOffset", 6)
	buyCreditsBtn.Parent = upperFlap

	local buyCreditsLbl = ClassicTheme.createLabel(
		buyCreditsBtn,
		"Label",
		"Buy Credits",
		UDim2.fromScale(1, 1),
		UDim2.fromOffset(0, 0),
		11,
		true,
		Color3.fromRGB(0, 0, 0),
		Enum.TextXAlignment.Center
	)
	buyCreditsLbl:SetAttribute("ZOffset", 7)

	local buyUnderline = Instance.new("Frame")
	buyUnderline.Name = "Underline"
	buyUnderline.Size = UDim2.fromOffset(64, 1)
	buyUnderline.Position = UDim2.fromOffset(14, 15)
	buyUnderline.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
	buyUnderline.BorderSizePixel = 0
	buyUnderline:SetAttribute("ZOffset", 7)
	buyUnderline.Parent = buyCreditsBtn

	local flapLip = Instance.new("Frame")
	flapLip.Name = "FlapLip"
	flapLip.Size = UDim2.fromOffset(263, 1)
	flapLip.Position = UDim2.fromOffset(0, 18)
	flapLip.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
	flapLip.BorderSizePixel = 0
	flapLip:SetAttribute("ZOffset", 6)
	flapLip.Parent = pocket

	local tray = Instance.new("Frame")
	tray.Name = "CoinTray"
	tray.Size = UDim2.fromOffset(263, 97)
	tray.Position = UDim2.fromOffset(0, 18)
	tray.BackgroundColor3 = Color3.fromRGB(110, 99, 76)
	tray.BorderSizePixel = 0
	tray.ClipsDescendants = true
	tray:SetAttribute("ZOffset", 4)
	tray.Parent = pocket

	local gridL = Instance.new("ImageLabel")
	gridL.Size = UDim2.fromOffset(14, 97)
	gridL.Position = UDim2.fromOffset(0, 0)
	gridL.BackgroundTransparency = 1
	gridL:SetAttribute("ZOffset", 4)
	RealV7SpriteCache.applySprite(gridL, "ui_chrome", "purse_grid1")
	gridL.Parent = tray

	for i = 0, 7 do
		local gridM = Instance.new("ImageLabel")
		gridM.Size = UDim2.fromOffset(28, 97)
		gridM.Position = UDim2.fromOffset(14 + i * 28, 0)
		gridM.BackgroundTransparency = 1
		gridM:SetAttribute("ZOffset", 4)
		RealV7SpriteCache.applySprite(gridM, "ui_chrome", "purse_grid2")
		gridM.Parent = tray
	end

	local gridR = Instance.new("ImageLabel")
	gridR.Size = UDim2.fromOffset(25, 97)
	gridR.Position = UDim2.fromOffset(238, 0)
	gridR.BackgroundTransparency = 1
	gridR:SetAttribute("ZOffset", 4)
	RealV7SpriteCache.applySprite(gridR, "ui_chrome", "purse_grid3")
	gridR.Parent = tray

	-- Crisp 1px black rounded outer outline over the pocket (`ZOffset = 8`)
	local pocketBorder = Instance.new("Frame")
	pocketBorder.Name = "PocketBorder"
	pocketBorder.Size = UDim2.fromOffset(263, 115)
	pocketBorder.Position = UDim2.fromOffset(36, 80)
	pocketBorder.BackgroundTransparency = 1
	pocketBorder.BorderSizePixel = 0
	pocketBorder:SetAttribute("ZOffset", 8)
	local pbStroke = Instance.new("UIStroke")
	pbStroke.Color = Color3.fromRGB(0, 0, 0)
	pbStroke.Thickness = 1
	pbStroke.Parent = pocketBorder
	pocketBorder.Parent = body

	-- Gleaming Gold Coins pile FLUSH LEFT (0, 0) when credits > 0 (`purse_coins`, 166x96)!
	local coinsArt = Instance.new("ImageLabel")
	coinsArt.Name = "CoinsPile"
	coinsArt.Size = UDim2.fromOffset(166, 96)
	coinsArt.Position = UDim2.fromOffset(0, 0)
	coinsArt.BackgroundTransparency = 1
	coinsArt:SetAttribute("ZOffset", 5)
	RealV7SpriteCache.applySprite(coinsArt, "ui_chrome", "purse_coins")
	coinsArt.Parent = tray

	-- 3 Buzzing Flies when credits == 0 (exact `image-18.png` coordinates!)
	local fliesGroup = Instance.new("Frame")
	fliesGroup.Name = "EmptyFlies"
	fliesGroup.Size = UDim2.fromScale(1, 1)
	fliesGroup.BackgroundTransparency = 1
	fliesGroup.Visible = false
	fliesGroup:SetAttribute("ZOffset", 5)
	fliesGroup.Parent = tray

	for idx, pos in { { 16, 48, "purse_fly1" }, { 92, 18, "purse_fly2" }, { 216, 26, "purse_fly1" } } do
		local fly = Instance.new("ImageLabel")
		fly.Name = "Fly" .. tostring(idx)
		fly.Size = UDim2.fromOffset(if pos[3] == "purse_fly2" then 20 else 15, 11)
		fly.Position = UDim2.fromOffset(pos[1] :: number, pos[2] :: number)
		fly.BackgroundTransparency = 1
		fly:SetAttribute("ZOffset", 6)
		RealV7SpriteCache.applySprite(fly, "ui_chrome", pos[3] :: string)
		fly.Parent = fliesGroup
	end

	-- Inline Voucher Pane (`Vouchers` button view)
	local voucherPane = Instance.new("Frame")
	voucherPane.Name = "VoucherPane"
	voucherPane.Size = UDim2.fromOffset(263, 97)
	voucherPane.Position = UDim2.fromOffset(0, 18)
	voucherPane.BackgroundColor3 = Color3.fromRGB(238, 232, 214)
	voucherPane.BorderSizePixel = 0
	voucherPane.Visible = false
	voucherPane:SetAttribute("ZOffset", 7)
	voucherPane.Parent = pocket

	local vHdr = ClassicTheme.createLabel(
		voucherPane,
		"VoucherHdr",
		"Redeem Habbo Voucher Code:",
		UDim2.new(1, -16, 0, 14),
		UDim2.fromOffset(8, 8),
		11,
		true,
		Color3.fromRGB(24, 16, 6)
	)
	vHdr:SetAttribute("ZOffset", 8)

	local vHint = ClassicTheme.createLabel(
		voucherPane,
		"VoucherHint",
		"Codes: HABLOX2005, FRANKGIFT, PLASTOFAN",
		UDim2.new(1, -16, 0, 14),
		UDim2.fromOffset(8, 24),
		9,
		false,
		Color3.fromRGB(96, 76, 42)
	)
	vHint:SetAttribute("ZOffset", 8)

	local voucherBox = ClassicTheme.createTextBox(
		voucherPane,
		"VoucherInput",
		"Enter voucher code...",
		UDim2.new(1, -94, 0, 22),
		UDim2.fromOffset(8, 46)
	)
	voucherBox:SetAttribute("ZOffset", 8)

	local redeemBtn = createPurseButton(voucherPane, "RedeemBtn", "Redeem", 72, 183, 48, 8)

	-- Inline Transaction History Pane (`View Transactions` button view)
	local historyPane = Instance.new("Frame")
	historyPane.Name = "HistoryWrap"
	historyPane.Size = UDim2.fromOffset(263, 97)
	historyPane.Position = UDim2.fromOffset(0, 18)
	historyPane.BackgroundColor3 = Color3.fromRGB(242, 236, 218)
	historyPane.BorderSizePixel = 0
	historyPane.Visible = false
	historyPane:SetAttribute("ZOffset", 7)
	historyPane.Parent = pocket

	local hHdr = ClassicTheme.createLabel(
		historyPane,
		"HistoryHdr",
		"Recent Purse Transactions:",
		UDim2.new(1, -16, 0, 14),
		UDim2.fromOffset(8, 4),
		10,
		true,
		Color3.fromRGB(24, 16, 6)
	)
	hHdr:SetAttribute("ZOffset", 8)

	local historyScroll = Instance.new("ScrollingFrame")
	historyScroll.Name = "HistoryPane"
	historyScroll.Size = UDim2.fromOffset(247, 72)
	historyScroll.Position = UDim2.fromOffset(8, 20)
	historyScroll.BackgroundColor3 = Color3.fromRGB(250, 247, 238)
	historyScroll.BorderColor3 = Color3.fromRGB(160, 140, 100)
	historyScroll.BorderSizePixel = 1
	historyScroll.ScrollBarThickness = 6
	historyScroll.CanvasSize = UDim2.fromOffset(0, 0)
	historyScroll:SetAttribute("ZOffset", 8)
	historyScroll.Parent = historyPane

	-- Inline Buy Credits / Daily Bonus Pane (`Buy Credits` link view)
	local creditsPane = Instance.new("Frame")
	creditsPane.Name = "CreditsPane"
	creditsPane.Size = UDim2.fromOffset(263, 97)
	creditsPane.Position = UDim2.fromOffset(0, 18)
	creditsPane.BackgroundColor3 = Color3.fromRGB(242, 236, 218)
	creditsPane.BorderSizePixel = 0
	creditsPane.Visible = false
	creditsPane:SetAttribute("ZOffset", 7)
	creditsPane.Parent = pocket

	local cHdr = ClassicTheme.createLabel(
		creditsPane,
		"CreditsHdr",
		"Claim Daily Habbo Credits Bonus:",
		UDim2.new(1, -16, 0, 16),
		UDim2.fromOffset(8, 12),
		11,
		true,
		Color3.fromRGB(24, 16, 6)
	)
	cHdr:SetAttribute("ZOffset", 8)

	local cSub = ClassicTheme.createLabel(
		creditsPane,
		"CreditsSub",
		"Collect +50 free credits every day!",
		UDim2.new(1, -16, 0, 14),
		UDim2.fromOffset(8, 30),
		10,
		false,
		Color3.fromRGB(96, 76, 42)
	)
	cSub:SetAttribute("ZOffset", 8)

	local dailyBtn = createPurseButton(creditsPane, "ClaimDaily", "Daily +50c", 96, 83, 56, 8)

	-- =========================================================================
	-- ROUNDED AMBER INFO STRIP (x=36, y=199, 263x17, #885700):
	-- "0 Gaming Tickets" (left)  &  "0 Films For Camera" (right) — 1:1 image-18.png!
	-- =========================================================================
	local infoStrip = Instance.new("Frame")
	infoStrip.Name = "InfoStrip"
	infoStrip.Size = UDim2.fromOffset(263, 17)
	infoStrip.Position = UDim2.fromOffset(36, 199)
	infoStrip.BackgroundColor3 = Color3.fromRGB(136, 87, 0)
	infoStrip.BorderSizePixel = 0
	infoStrip:SetAttribute("ZOffset", 5)
	infoStrip.Parent = body

	local ticketsLbl = ClassicTheme.createLabel(
		infoStrip,
		"TicketsInfo",
		"0 Gaming Tickets",
		UDim2.fromOffset(122, 17),
		UDim2.fromOffset(8, 0),
		10,
		false,
		Color3.fromRGB(255, 242, 186),
		Enum.TextXAlignment.Left
	)
	ticketsLbl:SetAttribute("ZOffset", 6)

	local filmLbl = ClassicTheme.createLabel(
		infoStrip,
		"FilmInfo",
		"0 Films For Camera",
		UDim2.fromOffset(126, 17),
		UDim2.fromOffset(129, 0),
		10,
		false,
		Color3.fromRGB(255, 242, 186),
		Enum.TextXAlignment.Right
	)
	filmLbl:SetAttribute("ZOffset", 6)

	-- =========================================================================
	-- EXACT 2 CLASSIC WHITE PURSE BUTTONS (y=220: [ View Transactions ] & [ Vouchers ])
	-- =========================================================================
	local historyBtn = createPurseButton(body, "HistoryTabBtn", "View Transactions", 128, 37, 220, 5)
	local voucherBtn = createPurseButton(body, "VoucherTabBtn", "Vouchers", 75, 223, 220, 5)

	local self: PurseWindowState = {
		_win = win,
		_callbacks = callbacks,
		_mode = "coins",
		_credits = 200,
		_creditsLabel = creditsLabel,
		_coinsArt = coinsArt,
		_fliesGroup = fliesGroup,
		_voucherPane = voucherPane,
		_historyPane = historyPane,
		_creditsPane = creditsPane,
		_historyScroll = historyScroll,
		_ticketsLbl = ticketsLbl,
		_filmLbl = filmLbl,
		_historyBtn = historyBtn,
		_voucherBtn = voucherBtn,
		_dailyBtn = dailyBtn,
		_voucherBox = voucherBox,
		_canClaimDaily = true,
	}
	setmetatable(self :: any, PurseWindow)

	historyBtn.MouseButton1Click:Connect(function()
		self._mode = if self._mode == "history" then "coins" else "history"
		refreshMode(self)
	end)

	voucherBtn.MouseButton1Click:Connect(function()
		self._mode = if self._mode == "vouchers" then "coins" else "vouchers"
		refreshMode(self)
	end)

	buyCreditsBtn.MouseButton1Click:Connect(function()
		self._mode = if self._mode == "credits" then "coins" else "credits"
		refreshMode(self)
	end)

	dailyBtn.MouseButton1Click:Connect(function()
		if self._canClaimDaily then
			self._callbacks.onClaimDaily()
		end
	end)

	redeemBtn.MouseButton1Click:Connect(function()
		local code = self._voucherBox.Text
		if code ~= "" then
			self._callbacks.onRedeemVoucher(code)
			self._voucherBox.Text = ""
			self._mode = "coins"
			refreshMode(self)
		end
	end)

	refreshMode(self)
	return (self :: any) :: PurseWindowInstance
end

function PurseWindow.updatePurse(self: PurseWindowState, packet: any)
	if type(packet) ~= "table" then
		return
	end
	local credits = tonumber(packet.credits) or 0
	self._credits = credits
	self._creditsLabel.Text = tostring(credits)

	local canClaim = (packet.canClaimDaily == true)
	self._canClaimDaily = canClaim
	local dailyLbl = self._dailyBtn:FindFirstChild("Label")
	local claimTxt = if canClaim then "Daily +50c" else "Claimed"
	if dailyLbl ~= nil and dailyLbl:IsA("TextLabel") then
		dailyLbl.Text = claimTxt
	else
		self._dailyBtn.Text = claimTxt
	end

	local tickets = tonumber(packet.gameTickets) or 0
	local film = tonumber(packet.cameraFilm) or 0
	self._ticketsLbl.Text = string.format("%d Gaming Tickets", tickets)
	self._filmLbl.Text = string.format("%d Films For Camera", film)

	-- Rebuild transaction ledger inside HistoryPane
	for _, ch in self._historyScroll:GetChildren() do
		ch:Destroy()
	end
	local txs = if type(packet.transactions) == "table" then packet.transactions else {}
	local y = 2
	if #txs == 0 then
		local emptyLbl = ClassicTheme.createLabel(
			self._historyScroll,
			"Empty",
			"No transactions yet.",
			UDim2.new(1, -8, 0, 16),
			UDim2.fromOffset(4, 6),
			9,
			false,
			ClassicTheme.Colors.TextMuted,
			Enum.TextXAlignment.Center
		)
		emptyLbl:SetAttribute("ZOffset", 9)
		y = 24
	else
		for idx, tx in txs do
			local row = Instance.new("Frame")
			row.Name = "Tx_" .. tostring(idx)
			row.Size = UDim2.new(1, -8, 0, 16)
			row.Position = UDim2.fromOffset(2, y)
			row.BackgroundColor3 = if idx % 2 == 1
				then Color3.fromRGB(252, 249, 240)
				else Color3.fromRGB(240, 234, 218)
			row.BorderSizePixel = 0
			row:SetAttribute("ZOffset", 9)
			row.Parent = self._historyScroll

			local delta = tonumber(tx.delta) or 0
			local sign = if delta >= 0 then "+" else ""
			local col = if delta >= 0 then Color3.fromRGB(26, 128, 42) else Color3.fromRGB(168, 34, 34)

			local reasonLbl = ClassicTheme.createLabel(
				row,
				"Reason",
				tostring(tx.reason or "Credits"),
				UDim2.new(1, -52, 1, 0),
				UDim2.fromOffset(4, 0),
				9,
				false,
				Color3.fromRGB(24, 16, 6)
			)
			reasonLbl:SetAttribute("ZOffset", 10)

			local amtLbl = ClassicTheme.createLabel(
				row,
				"Amt",
				string.format("%s%dc", sign, delta),
				UDim2.fromOffset(44, 16),
				UDim2.new(1, -46, 0, 0),
				9,
				true,
				col,
				Enum.TextXAlignment.Right
			)
			amtLbl:SetAttribute("ZOffset", 10)
			y += 17
		end
	end
	self._historyScroll.CanvasSize = UDim2.fromOffset(0, math.max(y + 4, 72))
	refreshMode(self)
end

function PurseWindow.toggle(self: PurseWindowState)
	self._win:toggle()
end

function PurseWindow.open(self: PurseWindowState)
	self._win:show()
end

function PurseWindow.close(self: PurseWindowState)
	self._win:hide()
end

function PurseWindow.isOpen(self: PurseWindowState): boolean
	return self._win:isVisible()
end

function PurseWindow.destroy(self: PurseWindowState)
	self._win.root:Destroy()
end

return PurseWindow
