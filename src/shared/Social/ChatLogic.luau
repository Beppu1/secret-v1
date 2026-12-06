--!strict
--[[
	ChatLogic.luau
	Pure-Luau classic Habbo V7 chat semantics & helpers:
	- Balloon tinting from speaker's shirt (ch) color (verified from Balloon Manager.ls:
	  darkens by 10% if R+G+B >= 600 so white shirts render a readable light-grey bubble)
	- TextChatService metadata encoding/decoding for CHAT / SHOUT / WHISPER
	- Classic Habbo emoticon gesture detection (:), :(, >:(, :o) & colon commands (:sit, :wave, :dance)
	- V7 FloodBlocker (Flood Blocking Class.ls) & IgnoreList (Ignore List Class.ls)
]]

export type ChatMode = "CHAT" | "SHOUT" | "WHISPER"

export type ParsedChatMeta = {
	mode: ChatMode,
	whisperTargetUserId: number?,
	whisperTargetName: string?,
}

export type ParsedChatCommand = {
	isCommand: boolean,
	action: ("sit" | "stand" | "wave" | "dance" | "drink" | "drop" | "chooser" | "furni")?,
	param: number?,
}

local ChatLogic = {}

-- Verbatim 2005 Habbo Hotel UK external_texts.txt (`floodblocking`)
ChatLogic.FLOOD_WARNING_TEXT = "You are typing too fast - don't flood the room."

--[[
	Computes classic V7 chat balloon RGB (0..255) from the speaker's shirt color.
	Verified directly against hh_room/Cast External ParentScript 22 - Balloon Manager.ls:
	  if (R + G + B) >= 600 then multiply each channel by 0.90
]]
function ChatLogic.computeBalloonRGB(shirtRGB: { number }): { number }
	local r = shirtRGB[1] or 238
	local g = shirtRGB[2] or 238
	local b = shirtRGB[3] or 238
	if (r + g + b) >= 600 then
		r = math.floor(r * 0.9)
		g = math.floor(g * 0.9)
		b = math.floor(b * 0.9)
	end
	return { math.clamp(r, 0, 255), math.clamp(g, 0, 255), math.clamp(b, 0, 255) }
end

function ChatLogic.encodeMetadata(
	mode: ChatMode,
	whisperTargetUserId: number?,
	whisperTargetName: string?
): string
	if mode == "WHISPER" and whisperTargetUserId ~= nil then
		local safeName = string.gsub(whisperTargetName or "", "[:\r\n]", "")
		return string.format("WHISPER:%d:%s", math.floor(whisperTargetUserId), safeName)
	elseif mode == "SHOUT" then
		return "SHOUT"
	end
	return "CHAT"
end

function ChatLogic.decodeMetadata(rawMeta: string?): ParsedChatMeta
	if rawMeta == nil or rawMeta == "" or rawMeta == "CHAT" then
		return { mode = "CHAT", whisperTargetUserId = nil, whisperTargetName = nil }
	end
	if rawMeta == "SHOUT" then
		return { mode = "SHOUT", whisperTargetUserId = nil, whisperTargetName = nil }
	end
	local idStr, nameStr = string.match(rawMeta, "^WHISPER:(%-?%d+):(.*)$")
	if idStr ~= nil then
		local uid = tonumber(idStr)
		if uid ~= nil then
			return {
				mode = "WHISPER",
				whisperTargetUserId = uid,
				whisperTargetName = if nameStr ~= "" then nameStr else nil,
			}
		end
	end
	return { mode = "CHAT", whisperTargetUserId = nil, whisperTargetName = nil }
end

--[[
	Detects classic 2005 Habbo facial emoticons and wave text triggers in chat messages
	(verified against Quackster/Kepler RoomEntity.java `getChatGesture()`).
	Returns (gesture, triggerWave).
]]
function ChatLogic.detectEmotes(text: string): ("none" | "sml" | "sad" | "agr" | "srp", boolean)
	local lower = string.lower(text)
	local wave = (lower == "o/" or string.find(lower, "^o/%s") ~= nil or string.find(lower, "%so/$") ~= nil)

	if string.find(text, ">:%(") ~= nil or string.find(text, ":-@") ~= nil or string.find(text, ":@") ~= nil then
		return "agr", wave
	elseif
		string.find(text, ":%-?%)") ~= nil
		or string.find(text, ":D") ~= nil
		or string.find(text, ":d") ~= nil
		or string.find(text, ":p") ~= nil
		or string.find(text, ";%-?%)") ~= nil
	then
		return "sml", wave
	elseif string.find(text, ":%-?%(") ~= nil or string.find(text, ":'%(") ~= nil or string.find(text, ":s") ~= nil then
		return "sad", wave
	elseif string.find(lower, ":o") ~= nil or string.find(lower, ":%-o") ~= nil then
		return "srp", wave
	end
	return "none", wave
end

--[[
	Computes mouth-movement speaking duration in milliseconds matching Quackster/Kepler RoomEntity.java:
	- 1 word: clamp(floor(#text / 10), 1, 5) seconds
	- <=5 words: clamp(floor(words / 2), 1, 5) seconds
	- >5 words: 5 seconds
]]
function ChatLogic.computeSpeakDurationMs(text: string): number
	local words = 0
	for _ in string.gmatch(text, "%S+") do
		words += 1
	end
	local sec = 1
	if words <= 1 then
		sec = math.clamp(math.floor(#text / 10), 1, 5)
	elseif words <= 5 then
		sec = math.clamp(math.floor(words / 2), 1, 5)
	else
		sec = 5
	end
	return sec * 1000
end

--[[
	Parses classic Habbo avatar action commands (:sit, :stand, :wave, :dance [1..4]).
]]
function ChatLogic.parseCommand(text: string): ParsedChatCommand
	local trimmed = string.match(text, "^%s*(.-)%s*$") or ""
	local lower = string.lower(trimmed)
	if lower == ":sit" then
		return { isCommand = true, action = "sit", param = nil }
	elseif lower == ":stand" then
		return { isCommand = true, action = "stand", param = nil }
	elseif lower == ":idle" then
		return { isCommand = true, action = "idle", param = nil }
	elseif lower == ":wave" then
		return { isCommand = true, action = "wave", param = nil }
	elseif lower == ":drink" or lower == ":sip" then
		return { isCommand = true, action = "drink", param = nil }
	elseif lower == ":drop" then
		return { isCommand = true, action = "drop", param = nil }
	elseif lower == ":chooser" then
		return { isCommand = true, action = "chooser", param = nil }
	elseif lower == ":furni" then
		return { isCommand = true, action = "furni", param = nil }
	elseif lower == ":dance" then
		return { isCommand = true, action = "dance", param = 1 }
	end
	local danceArg = string.match(lower, "^:dance%s+(%d+)$")
	if danceArg ~= nil then
		local style = tonumber(danceArg)
		if style ~= nil and style >= 1 and style <= 4 then
			return { isCommand = true, action = "dance", param = style }
		end
	end
	return { isCommand = false, action = nil, param = nil }
end

--[[
	Classic 2005 Habbo public-room speech distance garbling (Quackster/Kepler CHAT_MESSAGE.java):
	- dist <= 6: full clear text
	- 7 <= dist < 9: muffled text with deterministic `.` character garbling
	- dist >= 9: out of earshot ("...")
]]
function ChatLogic.applyPublicRoomDistance(text: string, tileDist: number, seed: number?): string
	if tileDist <= 6 then
		return text
	end
	if tileDist >= 9 then
		return "..."
	end
	local out = table.create(#text)
	local s = math.floor(seed or 17)
	local threshold = if tileDist >= 8 then 60 else 38
	for i = 1, #text do
		local ch = string.sub(text, i, i)
		if ch == " " then
			out[i] = " "
		else
			s = (s * 1103515245 + 12345 + i) % 2147483647
			if (s % 100) < threshold then
				out[i] = "."
			else
				out[i] = ch
			end
		end
	end
	return table.concat(out)
end

-- V7 Flood Blocker (tracks sliding message window & enforces temporary mute on spam)
export type FloodBlockerInstance = {
	checkAndRecord: (self: FloodBlockerInstance, userId: number, nowSec: number) -> (boolean, number),
	clearUser: (self: FloodBlockerInstance, userId: number) -> (),
}

type FloodUserState = {
	timestamps: { number },
	mutedUntil: number,
}

type FloodBlockerState = {
	_maxMessages: number,
	_windowSec: number,
	_muteSec: number,
	_users: { [number]: FloodUserState },
}

local FloodBlocker = {}
FloodBlocker.__index = FloodBlocker

function ChatLogic.newFloodBlocker(maxMessages: number?, windowSec: number?, muteSec: number?): FloodBlockerInstance
	local self: FloodBlockerState = {
		_maxMessages = maxMessages or 5,
		_windowSec = windowSec or 4.0,
		_muteSec = muteSec or 30.0, -- Classic 2005 Habbo 30-second flood mute
		_users = {},
	}
	setmetatable(self :: any, FloodBlocker)
	return (self :: any) :: FloodBlockerInstance
end

function FloodBlocker.checkAndRecord(self: FloodBlockerState, userId: number, nowSec: number): (boolean, number)
	local state = self._users[userId]
	if state == nil then
		state = { timestamps = {}, mutedUntil = 0 }
		self._users[userId] = state
	end

	if nowSec < state.mutedUntil then
		return false, math.ceil(state.mutedUntil - nowSec)
	end

	-- Prune timestamps outside sliding window
	local cutoff = nowSec - self._windowSec
	local kept: { number } = {}
	for _, ts in state.timestamps do
		if ts >= cutoff then
			table.insert(kept, ts)
		end
	end
	state.timestamps = kept

	if #state.timestamps >= self._maxMessages then
		state.mutedUntil = nowSec + self._muteSec
		return false, math.ceil(self._muteSec)
	end

	table.insert(state.timestamps, nowSec)
	return true, 0
end

function FloodBlocker.clearUser(self: FloodBlockerState, userId: number)
	self._users[userId] = nil
end

-- V7 Client Ignore List (hh_room/Cast External ParentScript 98 - Ignore List Class.ls)
export type IgnoreListInstance = {
	isIgnored: (self: IgnoreListInstance, userId: number) -> boolean,
	setIgnored: (self: IgnoreListInstance, userId: number, ignored: boolean) -> (),
	toggleIgnored: (self: IgnoreListInstance, userId: number) -> boolean,
	getAll: (self: IgnoreListInstance) -> { number },
	clear: (self: IgnoreListInstance) -> (),
}

type IgnoreListState = {
	_set: { [number]: boolean },
}

local IgnoreList = {}
IgnoreList.__index = IgnoreList

function ChatLogic.newIgnoreList(): IgnoreListInstance
	local self: IgnoreListState = {
		_set = {},
	}
	setmetatable(self :: any, IgnoreList)
	return (self :: any) :: IgnoreListInstance
end

function IgnoreList.isIgnored(self: IgnoreListState, userId: number): boolean
	return self._set[userId] == true
end

function IgnoreList.setIgnored(self: IgnoreListState, userId: number, ignored: boolean)
	if ignored then
		self._set[userId] = true
	else
		self._set[userId] = nil
	end
end

function IgnoreList.toggleIgnored(self: IgnoreListState, userId: number): boolean
	local nextVal = not (self._set[userId] == true)
	IgnoreList.setIgnored(self, userId, nextVal)
	return nextVal
end

function IgnoreList.getAll(self: IgnoreListState): { number }
	local out: { number } = {}
	for uid in self._set do
		table.insert(out, uid)
	end
	table.sort(out)
	return out
end

function IgnoreList.clear(self: IgnoreListState)
	table.clear(self._set)
end

return table.freeze(ChatLogic)
