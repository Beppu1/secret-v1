--!strict
--[[
	ChatBubbles.luau
	Authentic Habbo V7 Chat Balloon Manager (Balloon Manager.ls + Balloon Class.ls):
	- Up to 6 visible chat balloons scrolling smoothly upward across the top of the room
	- V7 Auto-scroll every 4000ms (pAutoScrollTime = 4000), row pitch 21px, smooth 3px/frame scroll step
	- Shirt-tinted bubble color (via ChatLogic.computeBalloonRGB)
	- Exact V7 mode styling: CHAT (plain), SHOUT (bold), WHISPER (italic)
	- Anchored horizontally to speaker's screen X coordinate, clamped cleanly inside viewport
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")

local Constants = require(Shared.Config.Constants)
local Timing = require(Shared.Social.BalloonTiming)
local ChatLogic = require(Shared.Social.ChatLogic)
local ClassicTheme = require(script.Parent.ClassicTheme)
local RealV7SpriteCache = require(script.Parent.Parent.Render.RealV7SpriteCache)
local VolterText = require(script.Parent.Parent.Render.VolterText)

export type BubbleEntry = {
	frame: Frame,
	currentY: number,
	targetY: number,
	anchorX: number,
	width: number,
	createdAt: number,
}

export type ChatBubblesInstance = {
	pushMessage: (
		self: ChatBubblesInstance,
		speakerName: string,
		messageText: string,
		mode: "CHAT" | "SHOUT" | "WHISPER",
		shirtRgb: { number },
		speakerScreenX: number,
		nowSec: number
	) -> (),
	update: (self: ChatBubblesInstance, nowSec: number, dt: number) -> (),
	clear: (self: ChatBubblesInstance) -> (),
	destroy: (self: ChatBubblesInstance) -> (),
}

type ChatBubblesState = {
	_container: Frame,
	_bubbles: { BubbleEntry },
	_lastAutoScrollAt: number,
	_pending: { (number) -> () },
	_ticks: number,
	_step: number,
}

local ChatBubbles = {}
ChatBubbles.__index = ChatBubbles

local ROW_PITCH = Constants.BALLOON_VERTICAL_SPACING
local MAX_VISIBLE = Constants.BALLOON_MAX_VISIBLE
local AUTO_SCROLL_SEC = Constants.BALLOON_AUTO_SCROLL_MS / 1000
local BASE_Y = 148 -- Classic top-zone start line where fresh balloons spawn before scrolling upward

function ChatBubbles.new(parent: Instance): ChatBubblesInstance
	local container = Instance.new("Frame")
	container.Name = "ChatBubbles"
	container.Size = UDim2.new(1, 0, 0, 190)
	container.Position = UDim2.fromOffset(0, 28)
	container.BackgroundTransparency = 1
	container.BorderSizePixel = 0
	container.ClipsDescendants = true
	container.ZIndex = 500000
	container.Parent = parent

	local self: ChatBubblesState = {
		_container = container,
		_bubbles = {},
		_lastAutoScrollAt = 0,
		_pending = {},
		_ticks = 0,
		_step = Timing.step(0),
	}
	setmetatable(self :: any, ChatBubbles)
	return (self :: any) :: ChatBubblesInstance
end

local function scrollAllUp(self: ChatBubblesState)
	local keep: { BubbleEntry } = {}
	for _, entry in self._bubbles do
		entry.targetY -= ROW_PITCH
		if entry.targetY < -ROW_PITCH then
			entry.frame:Destroy()
		else
			table.insert(keep, entry)
		end
	end
	self._bubbles = keep
end

local function display(
	self: ChatBubblesState,
	speakerName: string,
	messageText: string,
	mode: "CHAT" | "SHOUT" | "WHISPER",
	shirtRgb: { number },
	speakerScreenX: number,
	nowSec: number
)
	-- Push existing bubbles up one classic 21px row
	scrollAllUp(self)

	-- Cap visible bubbles at V7 limit (6)
	while #self._bubbles >= MAX_VISIBLE do
		local oldest = table.remove(self._bubbles, 1)
		if oldest ~= nil then
			oldest.frame:Destroy()
		end
	end

	local isWhisper = (mode == "WHISPER")
	local isShout = (mode == "SHOUT")
	local bgRgb = if isWhisper then { 236, 236, 242 } else ChatLogic.computeBalloonRGB(shirtRgb)

	-- Primary source (hh_room/Balloon Manager.ls:92-97):
	-- `tName & ":"` is ALWAYS bold (`struct.font.bold`), followed by mode-styled message text
	-- (`CHAT`: regular, `SHOUT`: bold, `WHISPER`: muted italic). No ShirtPip over balloon_left!
	local namePrefix = speakerName .. ": "
	local nameW = VolterText.measureText(namePrefix, true, 1)
	local bodyW = VolterText.measureText(messageText, isShout, 1)
	local marginH = 8
	local estWidth = math.min(nameW + bodyW + (marginH * 2) + 2, math.max(48, self._container.AbsoluteSize.X - 10))

	local vpW = math.max(self._container.AbsoluteSize.X, estWidth + 10)
	local clampedX = math.clamp(math.floor(speakerScreenX - estWidth * 0.5), 5, vpW - estWidth - 5)

	local frame = Instance.new("Frame")
	frame.Name = "Balloon"
	frame.Size = UDim2.fromOffset(estWidth, 19)
	frame.Position = UDim2.fromOffset(clampedX, BASE_Y)
	frame.BackgroundTransparency = 1
	frame.BorderSizePixel = 0
	frame.ZIndex = 500005
	frame.Parent = self._container

	local balloonTint = Color3.fromRGB(bgRgb[1], bgRgb[2], bgRgb[3])

	-- Real hh_room.cst balloon.left (6x19) + balloon.middle (1x19 stretched) + balloon_right (6x19) tinted with V7 shirt RGB!
	local leftCap = Instance.new("ImageLabel")
	leftCap.Name = "BalloonLeft"
	leftCap.Position = UDim2.fromOffset(0, 0)
	leftCap.Size = UDim2.fromOffset(6, 19)
	leftCap.ZIndex = 500005
	RealV7SpriteCache.applySprite(leftCap, "ui_chrome", "balloon_left", balloonTint)
	leftCap.Parent = frame

	local midBody = Instance.new("ImageLabel")
	midBody.Name = "BalloonMid"
	midBody.Position = UDim2.fromOffset(6, 0)
	midBody.Size = UDim2.fromOffset(math.max(4, estWidth - 12), 19)
	midBody.ZIndex = 500005
	RealV7SpriteCache.applySprite(midBody, "ui_chrome", "balloon_middle", balloonTint)
	midBody.Parent = frame

	local rightCap = Instance.new("ImageLabel")
	rightCap.Name = "BalloonRight"
	rightCap.Position = UDim2.fromOffset(estWidth - 6, 0)
	rightCap.Size = UDim2.fromOffset(6, 19)
	rightCap.ZIndex = 500005
	RealV7SpriteCache.applySprite(rightCap, "ui_chrome", "balloon_right", balloonTint)
	rightCap.Parent = frame

	local textColor = if isWhisper then Color3.fromRGB(96, 96, 112) else Color3.fromRGB(0, 0, 0)
	local clampedNameW = math.min(nameW + 1, math.max(24, estWidth - (marginH * 2)))

	local nameLabel = Instance.new("TextLabel")
	nameLabel.Name = "SpeakerName"
	nameLabel.BackgroundTransparency = 1
	nameLabel.Size = UDim2.fromOffset(clampedNameW, 19)
	nameLabel.Position = UDim2.fromOffset(marginH, 0)
	nameLabel.Font = ClassicTheme.FontBold
	nameLabel.TextSize = 12
	nameLabel.TextColor3 = textColor
	nameLabel.TextXAlignment = Enum.TextXAlignment.Left
	nameLabel.TextTruncate = Enum.TextTruncate.AtEnd
	nameLabel.Text = namePrefix
	nameLabel.ZIndex = 500007
	nameLabel.Parent = frame
	VolterText.attach(nameLabel)

	local bodyX = marginH + clampedNameW
	local bodyAvailW = math.max(8, estWidth - bodyX - marginH)
	local label = Instance.new("TextLabel")
	label.Name = "Text"
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromOffset(bodyAvailW, 19)
	label.Position = UDim2.fromOffset(bodyX, 0)
	label.Font = if isShout then ClassicTheme.FontBold else ClassicTheme.FontMain
	label.TextSize = 12
	label.TextColor3 = textColor
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.TextTruncate = Enum.TextTruncate.AtEnd
	label.Text = messageText
	label.ZIndex = 500007
	label:SetAttribute("VolterItalic", isWhisper)
	label.Parent = frame
	VolterText.attach(label)

	table.insert(self._bubbles, {
		frame = frame,
		currentY = BASE_Y,
		targetY = BASE_Y,
		anchorX = clampedX,
		width = estWidth,
		createdAt = nowSec,
	})
	self._lastAutoScrollAt = nowSec
end

local function moving(self: ChatBubblesState): boolean
	local first = self._bubbles[1]
	return first ~= nil and first.currentY > first.targetY
end

function ChatBubbles.pushMessage(self: ChatBubblesState, speakerName: string, messageText: string,
	mode: "CHAT" | "SHOUT" | "WHISPER", shirtRgb: {number}, speakerScreenX: number, nowSec: number)
	local function show(at: number)
		self._step = Timing.step(#self._pending)
		display(self, speakerName, messageText, mode, shirtRgb, speakerScreenX, at)
	end
	if moving(self) or #self._pending > 0 then
		-- Bound the backlog even if a connection delivers a long burst at once.
		if #self._pending >= 64 then table.remove(self._pending, 1) end
		table.insert(self._pending, show)
	else
		show(nowSec)
	end
end

function ChatBubbles.update(self: ChatBubblesState, nowSec: number, dt: number)
	if #self._bubbles == 0 and #self._pending == 0 then return end
	local ticks, remainder = Timing.advance(self._ticks, dt)
	self._ticks = remainder
	for _ = 1, ticks do
		if not moving(self) then
			local show = table.remove(self._pending, 1)
			if show then
				show(nowSec)
			elseif nowSec - self._lastAutoScrollAt >= AUTO_SCROLL_SEC then
				self._lastAutoScrollAt = nowSec
				self._step = Timing.step(0)
				scrollAllUp(self)
			else
				break
			end
		end
		for _, entry in self._bubbles do
			if entry.currentY > entry.targetY then
				entry.currentY = math.max(entry.targetY, entry.currentY - self._step)
				entry.frame.Position = UDim2.fromOffset(entry.anchorX, entry.currentY)
			end
		end
	end
end

function ChatBubbles.clear(self: ChatBubblesState)
	table.clear(self._pending)
	self._ticks = 0
	for _, entry in self._bubbles do
		entry.frame:Destroy()
	end
	table.clear(self._bubbles)
end

function ChatBubbles.destroy(self: ChatBubblesState)
	ChatBubbles.clear(self)
	self._container:Destroy()
end

return ChatBubbles
