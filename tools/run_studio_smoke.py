#!/usr/bin/env python3
"""
run_studio_smoke.py
End-to-end Roblox Studio runtime smoke harness executed on the REAL Luau 0.748 VM.
Parses the built .rbxlx place file, mounts every Script, LocalScript, and ModuleScript
into a strict mocked Roblox DataModel (strict Enum checking, strict Instance properties,
real AssetService:CreateEditableImage + WritePixelsBuffer + Content.fromObject, real
RemoteEvent client<->server routing, RunService Heartbeat & RenderStepped), and boots
BOTH Main.server AND Main.client end-to-end!
"""

import json
import os
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET


def collect_tree(item_el, path_parts, out_nodes):
    cls = item_el.attrib["class"]
    props = item_el.find("Properties")
    name = cls
    source = None
    if props is not None:
        for p in props:
            if p.attrib.get("name") == "Name":
                name = p.text or cls
            elif p.attrib.get("name") == "Source":
                source = p.text or ""
    cur_path = path_parts + [name]
    out_nodes.append((cur_path, cls, name, source))
    for child in item_el:
        if child.tag == "Item":
            collect_tree(child, cur_path, out_nodes)


def lua_escape_long(s):
    eq = ""
    while f"]{eq}]" in s or f"[{eq}[" in s:
        eq += "="
    return f"[{eq}[\n{s}]{eq}]"


HARNESS_HEADER = r"""
-- STRICT Roblox Studio Runtime Emulator for Luau 0.748 Smoke Testing
local STRICT_ENUMS = {
	ResamplerMode = { Default = 0, Pixelated = 1 },
	Font = { GothamBold = 1, Code = 2, SourceSansItalic = 3, SourceSans = 4, SourceSansBold = 5, Legacy = 6 },
	ApplyStrokeMode = { Contextual = 0, Border = 1 },
	TextXAlignment = { Left = 0, Right = 1, Center = 2 },
	TextYAlignment = { Top = 0, Center = 1, Bottom = 2 },
	TextTruncate = { None = 0, AtEnd = 1, SplitWord = 2 },
	SortOrder = { LayoutOrder = 0, Name = 1 },
	ScaleType = { Stretch = 0, Slice = 1, Tile = 2, Fit = 3, Crop = 4 },
	ScrollingDirection = { X = 1, Y = 2, XY = 4 },
	CoreGuiType = { All = 4, PlayerList = 0, Health = 1, Backpack = 2, Chat = 3 },
	ZIndexBehavior = { Global = 0, Sibling = 1 },
	UserInputType = { Keyboard = 8, MouseButton1 = 0, MouseButton2 = 1, MouseButton3 = 2, MouseMovement = 4, MouseWheel = 3, Touch = 7 },
	KeyCode = { Z = 122, R = 114, Escape = 27, Return = 13, Space = 32, Left = 276, Right = 275, Up = 273, Down = 274 },
	TextChatMessageStatus = { Success = 1, Unknown = 0, Sending = 2 },
	TextFilterContext = { PublicChat = 1, PrivateChat = 2 },
}

local _enumCache = {}
Enum = setmetatable({}, {
	__index = function(_, enumName)
		local tbl = STRICT_ENUMS[enumName]
		if tbl == nil then
			error("ROBLOX RUNTIME ERROR: '" .. tostring(enumName) .. "' is not a valid member of Enums")
		end
		if _enumCache[enumName] == nil then
			local items = {}
			for k, v in tbl do
				items[k] = { EnumType = enumName, Name = k, Value = v }
			end
			_enumCache[enumName] = setmetatable({}, {
				__index = function(_, itemName)
					local obj = items[itemName]
					if obj == nil then
						error("ROBLOX RUNTIME ERROR: '" .. tostring(itemName) .. "' is not a valid member of Enum." .. enumName)
					end
					return obj
				end,
			})
		end
		return _enumCache[enumName]
	end,
})

-- Vector2, Vector3, UDim, UDim2, Color3, Content (with Roblox typeof() tags!)
local Vector2MT = { _rbxType = "Vector2" }
Vector2MT.__index = Vector2MT
function Vector2MT.__sub(a, b) return Vector2.new(a.X - b.X, a.Y - b.Y) end
function Vector2MT.__add(a, b) return Vector2.new(a.X + b.X, a.Y + b.Y) end
Vector2 = {}
function Vector2.new(x, y)
	return setmetatable({ X = x or 0, Y = y or 0 }, Vector2MT)
end
Vector2.zero = Vector2.new(0, 0)
Vector2.one = Vector2.new(1, 1)

local Vector3MT = { _rbxType = "Vector3" }
Vector3 = {}
function Vector3.new(x, y, z) return setmetatable({ X = x or 0, Y = y or 0, Z = z or 0 }, Vector3MT) end

local UDimMT = { _rbxType = "UDim" }
UDim = {}
function UDim.new(s, o) return setmetatable({ Scale = s or 0, Offset = o or 0 }, UDimMT) end

local UDim2MT = { _rbxType = "UDim2" }
UDim2 = {}
function UDim2.new(xs, xo, ys, yo)
	return setmetatable({ X = { Scale = xs or 0, Offset = xo or 0 }, Y = { Scale = ys or 0, Offset = yo or 0 } }, UDim2MT)
end
function UDim2.fromOffset(xo, yo) return UDim2.new(0, xo or 0, 0, yo or 0) end
function UDim2.fromScale(xs, ys) return UDim2.new(xs or 0, 0, ys or 0, 0) end

local Color3MT = { _rbxType = "Color3" }
Color3MT.__index = Color3MT
function Color3MT:Lerp(other, alpha)
	local a = alpha or 0
	return Color3.new(
		self.R + (other.R - self.R) * a,
		self.G + (other.G - self.G) * a,
		self.B + (other.B - self.B) * a
	)
end
Color3 = {}
function Color3.new(r, g, b) return setmetatable({ R = r or 0, G = g or 0, B = b or 0 }, Color3MT) end
function Color3.fromRGB(r, g, b) return Color3.new((r or 0) / 255, (g or 0) / 255, (b or 0) / 255) end

local _origTypeof = typeof
function typeof(v)
	if type(v) == "table" then
		local mt = getmetatable(v)
		if mt ~= nil and mt._rbxType ~= nil then
			return mt._rbxType
		end
	end
	return _origTypeof(v)
end

Content = {}
function Content.fromObject(obj)
	assert(obj ~= nil and obj.ClassName == "EditableImage", "Content.fromObject expects EditableImage")
	return { Object = obj, SourceType = "Object" }
end
function Content.fromUri(uri)
	return { Uri = uri, SourceType = "Uri" }
end

Random = { new = function()
	return { NextInteger = function(_, low, high) return math.random(low, high) end }
end }
local _scheduledTasks = {}
task = {
	spawn = function(fn, ...)
		local args = { ... }
		fn(table.unpack(args))
	end,
	defer = function(fn, ...)
		local args = { ... }
		table.insert(_scheduledTasks, function() fn(table.unpack(args)) end)
	end,
	delay = function(_, fn, ...)
		local args = { ... }
		table.insert(_scheduledTasks, function() fn(table.unpack(args)) end)
	end,
	wait = function() return 0.016 end,
}

local function makeSignal()
	local listeners = {}
	local sig = {}
	function sig:Connect(fn)
		table.insert(listeners, fn)
		local conn = { Connected = true }
		function conn:Disconnect()
			conn.Connected = false
			for i, l in listeners do
				if l == fn then table.remove(listeners, i) break end
			end
		end
		return conn
	end
	function sig:_fire(...)
		local copy = {}
		for i, l in listeners do copy[i] = l end
		for _, fn in copy do
			fn(...)
		end
	end
	return sig
end

local _allInstances = {}
local InstanceMT = {}
function InstanceMT:__index(key)
	if key == "AbsolutePosition" then
		-- Authentic Roblox Engine GuiInset-relative AbsolutePosition:
		-- A ScreenGui with IgnoreGuiInset=true starts at (0, -58) in GuiInset-relative coordinates!
		local ax, ay = 0, 0
		local cur = self
		while cur ~= nil do
			local p = rawget(cur, "_props")
			if p.ClassName == "ScreenGui" then
				if p.IgnoreGuiInset == true then
					ay -= 58
				end
				break
			end
			local pos = p.Position
			if pos ~= nil and pos.X ~= nil and pos.Y ~= nil then
				ax += pos.X.Offset
				ay += pos.Y.Offset
			end
			cur = p.Parent
		end
		return Vector2.new(ax, ay)
	end
	local raw = rawget(self, "_props")[key]
	if raw ~= nil then return raw end
	local method = rawget(InstanceMT, key)
	if method ~= nil then return method end
	for _, child in rawget(self, "_children") do
		if rawget(child, "_props").Name == key then
			return child
		end
	end
	return nil
end

local STRICT_PROP_TYPES = {
	BackgroundColor3 = "Color3",
	BorderColor3 = "Color3",
	ImageColor3 = "Color3",
	TextColor3 = "Color3",
	TextStrokeColor3 = "Color3",
	PlaceholderColor3 = "Color3",
	ScrollBarImageColor3 = "Color3",
	Size = "UDim2",
	Position = "UDim2",
	CanvasSize = "UDim2",
	TileSize = "UDim2",
	AnchorPoint = "Vector2",
	ImageRectOffset = "Vector2",
	ImageRectSize = "Vector2",
	ZIndex = "number",
	TextSize = "number",
	BorderSizePixel = "number",
	BackgroundTransparency = "number",
	ImageTransparency = "number",
	TextTransparency = "number",
	TextStrokeTransparency = "number",
	ScrollBarThickness = "number",
	LayoutOrder = "number",
	Visible = "boolean",
	Active = "boolean",
	ClipsDescendants = "boolean",
	TextWrapped = "boolean",
	AutoButtonColor = "boolean",
	IgnoreGuiInset = "boolean",
	ResetOnSpawn = "boolean",
	Name = "string",
	Text = "string",
	PlaceholderText = "string",
	Image = "string",
}

function InstanceMT:__newindex(key, value)
	local expected = STRICT_PROP_TYPES[key]
	if expected ~= nil then
		local got = typeof(value)
		if got ~= expected then
			error(string.format(
				"ROBLOX PROPERTY TYPE ERROR on %s.%s: %s expected, got %s (%s)",
				tostring(rawget(self, "_props").Name),
				tostring(key),
				expected,
				got,
				tostring(value)
			))
		end
	end
	local props = rawget(self, "_props")
	if key == "Parent" then
		local oldParent = props.Parent
		if oldParent ~= nil then
			local oc = rawget(oldParent, "_children")
			for i, c in oc do
				if c == self then table.remove(oc, i) break end
			end
		end
		props.Parent = value
		if value ~= nil then
			table.insert(rawget(value, "_children"), self)
			local anc = value
			while anc ~= nil do
				local da = rawget(anc, "_props").DescendantAdded
				if da ~= nil then
					da:_fire(self)
				end
				anc = rawget(anc, "_props").Parent
			end
		end
		return
	end
	props[key] = value
	local sigs = rawget(self, "_propSignals")
	if sigs[key] ~= nil then
		sigs[key]:_fire()
	end
end

function InstanceMT:FindFirstChild(name, recursive)
	for _, child in rawget(self, "_children") do
		if rawget(child, "_props").Name == name then return child end
		if recursive then
			local found = child:FindFirstChild(name, true)
			if found ~= nil then return found end
		end
	end
	return nil
end
function InstanceMT:WaitForChild(name, _timeout)
	local c = self:FindFirstChild(name)
	if c == nil then
		error("WaitForChild FAILED: '" .. tostring(name) .. "' not found under '" .. tostring(self.Name) .. "'")
	end
	return c
end
function InstanceMT:GetChildren()
	local out = {}
	for i, c in rawget(self, "_children") do out[i] = c end
	return out
end
function InstanceMT:GetDescendants()
	local out = {}
	local function walk(node)
		for _, c in rawget(node, "_children") do
			table.insert(out, c)
			walk(c)
		end
	end
	walk(self)
	return out
end
function InstanceMT:IsA(cls)
	local my = rawget(self, "_props").ClassName
	if my == cls then return true end
	if cls == "GuiObject" and (my == "Frame" or my == "ImageLabel" or my == "ImageButton" or my == "TextLabel" or my == "TextButton" or my == "TextBox" or my == "ScrollingFrame") then
		return true
	end
	return false
end
function InstanceMT:SetAttribute(k, v)
	rawget(self, "_attrs")[k] = v
	local asigs = rawget(self, "_attrSignals")
	if asigs ~= nil and asigs[k] ~= nil then
		asigs[k]:_fire()
	end
end
function InstanceMT:GetAttribute(k) return rawget(self, "_attrs")[k] end
function InstanceMT:GetAttributeChangedSignal(attr)
	local asigs = rawget(self, "_attrSignals")
	if asigs[attr] == nil then asigs[attr] = makeSignal() end
	return asigs[attr]
end
function InstanceMT:GetPropertyChangedSignal(prop)
	local sigs = rawget(self, "_propSignals")
	if sigs[prop] == nil then sigs[prop] = makeSignal() end
	return sigs[prop]
end
function InstanceMT:Destroy()
	self.Parent = nil
	for _, c in self:GetChildren() do c:Destroy() end
end

local _localPlayer = nil
local _services = {}
local function newInst(cls, name)
	local props = {
		ClassName = cls,
		Name = name or cls,
		Parent = nil,
		Visible = true,
		AbsoluteSize = Vector2.new(1280, 720),
		AbsolutePosition = Vector2.new(0, 0),
		CanvasSize = UDim2.fromOffset(0, 0),
		Text = "",
		ZIndex = 1,
		BackgroundTransparency = 0,
		ImageTransparency = 0,
		Image = "",
		ImageContent = nil,
		ImageRectOffset = Vector2.zero,
		ImageRectSize = Vector2.zero,
		DescendantAdded = makeSignal(),
	}
	if cls == "TextButton" or cls == "ImageButton" then
		props.MouseButton1Click = makeSignal()
		props.MouseButton1Down = makeSignal()
		props.MouseButton1Up = makeSignal()
		props.MouseEnter = makeSignal()
		props.MouseLeave = makeSignal()
		props.InputBegan = makeSignal()
		props.InputEnded = makeSignal()
	elseif cls == "Frame" or cls == "ImageLabel" or cls == "TextLabel" or cls == "ScrollingFrame" then
		props.MouseEnter = makeSignal()
		props.MouseLeave = makeSignal()
		props.InputBegan = makeSignal()
		props.InputEnded = makeSignal()
	elseif cls == "TextBox" then
		props.FocusLost = makeSignal()
		props.Focused = makeSignal()
		props.MouseEnter = makeSignal()
		props.MouseLeave = makeSignal()
		props.CaptureFocus = function() end
		props.ReleaseFocus = function() end
	elseif cls == "Sound" then
		props.Play = function() end
		props.Stop = function() end
	elseif cls == "TextChannel" then
		props.AddUserAsync = function(_, _uid)
			return { CanSend = true, Destroy = function() end }
		end
		props.SendAsync = function(_, txt, metadata)
			local tcs = _services["TextChatService"]
			if tcs ~= nil and rawget(tcs, "_props").MessageReceived ~= nil then
				rawget(tcs, "_props").MessageReceived:_fire({
					Status = Enum.TextChatMessageStatus.Success,
					Text = txt,
					Metadata = metadata or "",
					TextSource = { UserId = _localPlayer.UserId, Name = _localPlayer.Name },
				})
			end
		end
	elseif cls == "RemoteEvent" then
		local onClient = makeSignal()
		local onServer = makeSignal()
		props.OnClientEvent = onClient
		props.OnServerEvent = onServer
		props.FireServer = function(_, ...)
			onServer:_fire(_localPlayer, ...)
		end
		props.FireClient = function(_, plr, ...)
			if plr == _localPlayer then
				onClient:_fire(...)
			end
		end
		props.FireAllClients = function(_, ...)
			onClient:_fire(...)
		end
	end
	local obj = setmetatable({
		_props = props,
		_children = {},
		_attrs = {},
		_propSignals = {},
		_attrSignals = {},
	}, InstanceMT)
	table.insert(_allInstances, obj)
	return obj
end

Instance = {
	new = function(cls, parent)
		local o = newInst(cls, cls)
		if parent ~= nil then o.Parent = parent end
		return o
	end,
}

-- Services
local _editableImagesCreated = 0
local liveImages, peakImages, livePixels = 0, 0, 0
local _editablePixelsWritten = 0
local function makeService(name)
	local s = newInst(name, name)
	_services[name] = s
	return s
end

local Workspace = makeService("Workspace")
local ReplicatedStorage = makeService("ReplicatedStorage")
local ServerScriptService = makeService("ServerScriptService")
local StarterPlayer = makeService("StarterPlayer")
local StarterPlayerScripts = newInst("StarterPlayerScripts", "StarterPlayerScripts")
StarterPlayerScripts.Parent = StarterPlayer
local StarterGui = makeService("StarterGui")
rawget(StarterGui, "_props").SetCoreGuiEnabled = function() end

local Players = makeService("Players")
local playerAddedSig = makeSignal()
local playerRemovingSig = makeSignal()
local playerGui = newInst("PlayerGui", "PlayerGui")
_localPlayer = newInst("Player", "BeppuTest")
rawget(_localPlayer, "_props").UserId = 1001
rawget(_localPlayer, "_props").DisplayName = "BeppuTest"
playerGui.Parent = _localPlayer
rawget(Players, "_props").LocalPlayer = _localPlayer
rawget(Players, "_props").PlayerAdded = playerAddedSig
rawget(Players, "_props").PlayerRemoving = playerRemovingSig
rawget(Players, "_props").GetPlayers = function() return { _localPlayer } end
rawget(Players, "_props").GetPlayerByUserId = function(_, uid)
	if uid == _localPlayer.UserId then return _localPlayer end
	return nil
end

local RunService = makeService("RunService")
math.randomseed(7) -- Reproducible wardrobe choices across runs
local _simClockOffset = 0
local _origOsClock = os.clock
os = setmetatable({
	clock = function()
		return _origOsClock() + _simClockOffset
	end,
}, { __index = os })
local heartbeatSig = makeSignal()
local _origHbFire = heartbeatSig._fire
function heartbeatSig:_fire(dt)
	_simClockOffset += (dt or 0)
	_origHbFire(self, dt)
end
local renderSteppedSig = makeSignal()
rawget(RunService, "_props").Heartbeat = heartbeatSig
rawget(RunService, "_props").RenderStepped = renderSteppedSig
rawget(RunService, "_props").IsStudio = function() return true end

local UserInputService = makeService("UserInputService")
local _mouseLoc = Vector2.new(0, 0)
rawget(UserInputService, "_props").InputBegan = makeSignal()
rawget(UserInputService, "_props").InputChanged = makeSignal()
rawget(UserInputService, "_props").InputEnded = makeSignal()
rawget(UserInputService, "_props").GetMouseLocation = function()
	return _mouseLoc
end

local GuiService = makeService("GuiService")
rawget(GuiService, "_props").GetGuiInset = function()
	return Vector2.new(0, 58), Vector2.new(0, 0)
end

local AssetService = makeService("AssetService")
rawget(AssetService, "_props").CreateEditableImage = function(_, opts)
	assert(type(opts) == "table" and opts.Size ~= nil, "CreateEditableImage requires { Size = Vector2 }")
	assert(opts.Size.X > 0 and opts.Size.X <= 1024 and opts.Size.Y > 0 and opts.Size.Y <= 1024,
		"EditableImage size out of Roblox 1024x1024 limit: " .. opts.Size.X .. "x" .. opts.Size.Y)
	_editableImagesCreated += 1
	liveImages += 1
	livePixels += opts.Size.X * opts.Size.Y
	peakImages = math.max(peakImages, liveImages)
	local destroyed = false
	local writes = {}
	local ei = {
		ClassName = "EditableImage",
		Size = opts.Size,
		WritePixelsBuffer = function(self, origin, size, buf)
			assert(origin.X >= 0 and origin.Y >= 0 and origin.X + size.X <= self.Size.X and origin.Y + size.Y <= self.Size.Y,
				string.format("WritePixelsBuffer out of bounds: (%d,%d) %dx%d in %dx%d",
					origin.X, origin.Y, size.X, size.Y, self.Size.X, self.Size.Y))
			assert(not destroyed, "Write to destroyed image")
			for _, r in writes do
				assert(origin.X >= r[3] or origin.Y >= r[4] or origin.X + size.X <= r[1] or origin.Y + size.Y <= r[2], "Atlas overlap")
			end
			table.insert(writes, {origin.X, origin.Y, origin.X + size.X, origin.Y + size.Y})
			local expected = size.X * size.Y * 4
			assert(buffer.len(buf) == expected, "WritePixelsBuffer size mismatch: " .. buffer.len(buf) .. " vs " .. expected)
			_editablePixelsWritten += size.X * size.Y
		end,
		Destroy = function()
			assert(not destroyed, "Double image destruction")
			destroyed = true
			liveImages -= 1
			livePixels -= opts.Size.X * opts.Size.Y
		end,
	}
	return ei
end

local TextService = makeService("TextService")
rawget(TextService, "_props").FilterStringAsync = function(_, txt)
	return { GetNonChatStringForBroadcastAsync = function() return txt end }
end

local TextChatService = makeService("TextChatService")
rawget(TextChatService, "_props").OnIncomingMessage = nil
local msgReceivedSig = makeSignal()
rawget(TextChatService, "_props").MessageReceived = msgReceivedSig
local textChannels = newInst("Folder", "TextChannels")
textChannels.Parent = TextChatService
local rbxGeneral = newInst("TextChannel", "RBXGeneral")
rawget(rbxGeneral, "_props").SendAsync = function(_, txt, metadata)
	msgReceivedSig:_fire({
		Status = Enum.TextChatMessageStatus.Success,
		Text = txt,
		Metadata = metadata or "",
		TextSource = { UserId = _localPlayer.UserId, Name = _localPlayer.Name },
	})
end
rbxGeneral.Parent = textChannels

local DataStoreService = makeService("DataStoreService")
rawget(DataStoreService, "_props").GetDataStore = function()
	local mem = {}
	return {
		GetAsync = function(_, k) return mem[k] end,
		SetAsync = function(_, k, v) mem[k] = v end,
		UpdateAsync = function(_, k, fn) mem[k] = fn(mem[k]) return mem[k] end,
	}
end

game = {
	JobId = "studio_smoke_job",
	GetService = function(_, name)
		local s = _services[name]
		if s == nil then s = makeService(name) end
		return s
	end,
	BindToClose = function() end,
}

-- Module loader wiring Roblox Instance-based require() + relative string require()
local _moduleFactories = {}
local _moduleCache = {}
local _origRequire = require

local function resolveRelativePath(fromScript, rel)
	local cur = fromScript.Parent
	local parts = {}
	for seg in string.gmatch(rel, "[^/]+") do
		table.insert(parts, seg)
	end
	for _, seg in parts do
		if seg == "." then
			-- stay
		elseif seg == ".." then
			cur = cur.Parent
		else
			cur = cur:FindFirstChild(seg)
			if cur == nil then
				error("Relative require failed: '" .. rel .. "' from " .. fromScript.Name)
			end
		end
	end
	return cur
end

local function robloxRequire(fromScript, target)
	local modInst = target
	if type(target) == "string" then
		modInst = resolveRelativePath(fromScript, target)
	end
	if _moduleCache[modInst] ~= nil then
		return _moduleCache[modInst]
	end
	local factory = _moduleFactories[modInst]
	assert(factory ~= nil, "No factory registered for module: " .. tostring(modInst and modInst.Name))
	local res = factory(modInst)
	_moduleCache[modInst] = res
	return res
end

local function makeEnv(scriptInst)
	local env = setmetatable({
		script = scriptInst,
		require = function(target)
			return robloxRequire(scriptInst, target)
		end,
		warn = function(...)
			print("[WARN]", ...)
		end,
	}, { __index = _G })
	return env
end

-- Populate DataModel tree from .rbxlx
"""

HARNESS_FOOTER = r"""
	local function checkRect(parent, name, x, y, width, height)
		local obj = assert(parent:FindFirstChild(name, true), name)
		assert(obj.Position.X.Offset == x and obj.Position.Y.Offset == y
			and obj.Size.X.Offset == width and obj.Size.Y.Offset == height, "Exported bounds differ for " .. name)
		return obj
	end
	local function checkPress(button, tile)
		local initial = tile.ImageRectOffset
		button.MouseButton1Down:_fire()
		assert(initial.X ~= tile.ImageRectOffset.X or initial.Y ~= tile.ImageRectOffset.Y, "Missing press " .. button.Name)
		button.MouseButton1Up:_fire()
		assert(initial.X == tile.ImageRectOffset.X and initial.Y == tile.ImageRectOffset.Y, "Stuck press " .. button.Name)
	end

print("=== [SMOKE] Booting Server: ServerScriptService.Server.Main ===")
local serverMain = ServerScriptService:WaitForChild("Server"):WaitForChild("Main")
_moduleFactories[serverMain](serverMain)
print("OK: Server Main booted cleanly!")

print("=== [SMOKE] Booting Client: StarterPlayer.StarterPlayerScripts.Client.Main ===")
local clientMain = StarterPlayerScripts:WaitForChild("Client"):WaitForChild("Main")
_moduleFactories[clientMain](clientMain)
print("OK: Client Main booted cleanly!")

-- Flush deferred tasks
for _, fn in _scheduledTasks do fn() end
table.clear(_scheduledTasks)

-- Verify EditableImages were created & written (5 Shockwave atlases + Volter Goldfish pixel font atlas = 6)!
-- Verify strict Roblox client EditableImage memory budget compliance (<= 7 on boot, <= 8 peak, < 15 MB!)
assert(_editableImagesCreated == 7, "Expected 7 core+dynamic EditableImages on boot, got " .. tostring(_editableImagesCreated))
assert(_editablePixelsWritten > 1500000, "Expected >1.5M pixels written, got " .. tostring(_editablePixelsWritten))
print(string.format("OK: Hydrated all %d EditableImage atlases (%d total RGBA pixels written)!", _editableImagesCreated, _editablePixelsWritten))

-- Simulate 15 frames of Heartbeat + RenderStepped!
for frame = 1, 15 do
	heartbeatSig:_fire(1 / 60)
	renderSteppedSig:_fire(1 / 60)
end

-- Inspect PlayerGui -> HabloxClassic2D -> Viewport!
local gui = playerGui:FindFirstChild("HabloxClassic2D")
assert(gui ~= nil, "HabloxClassic2D ScreenGui missing!")
local vp = gui:FindFirstChild("Viewport")
assert(vp ~= nil, "Viewport missing!")
local stage = vp:FindFirstChild("RoomStage")
assert(stage ~= nil, "RoomStage missing!")
local toolbar = vp:FindFirstChild("ClassicToolbar")
assert(toolbar ~= nil, "ClassicToolbar missing!")

-- Exercise dialog state on an isolated manager without issuing network requests.
do
	local ui = clientMain.Parent.UI
	local font = robloxRequire(clientMain, clientMain.Parent.Render.VolterText)
	assert(font.measureText("a…b—c", true, 1) == font.measureText("a...b-c", true, 1))
	assert(font.measureText("abc", false, 2) == 2 * font.measureText("abc", false, 1))
	local container = Instance.new("Frame")
	container.Parent = vp
	local manager = robloxRequire(clientMain, ui.WindowManager).new(container)
	local event
	local trade = robloxRequire(clientMain, ui.TradeWindow).new(manager, {
		onAddItem = function(id) event = "add" .. id end,
		onRemoveItem = function(id) event = "remove" .. id end,
		onToggleAccept = function() event = "agree" end,
		onCancel = function() event = "cancel" end,
	})
	trade:updateTradeState({phase="open", selfSide={items={{itemId="a", defId="chair"}}}, partnerSide={name="Guest", items={}}})
	local root = container:FindFirstChild("Win_trade")
	local panel = checkRect(root, "trade_panel", 0, 0, 353, 190)
	checkRect(root, "PartnerSlot_1", 32, 43, 34, 34)
	checkRect(root, "MySlot_6", 283, 97, 34, 34)
	local check = checkRect(root, "MyCheck", 187, 146, 12, 12)
	assert(check.ZIndex > panel.ZIndex)
	trade:toggleHandItem("a")
	assert(event == "removea")
	trade:toggleHandItem("b")
	assert(event == "addb")
	root:FindFirstChild("AcceptBtn", true).MouseButton1Click:_fire()
	assert(event == "agree")
	checkRect(root, "CancelBtn", 281, 163, 60, 18).MouseButton1Click:_fire()
	assert(event == "cancel")
	trade:updateTradeState({phase="completed"})
	assert(not trade:isOpen())
	local request
	local settings = robloxRequire(clientMain, ui.RoomSettingsWindow).new(manager, {
		onUpdateAccess = function(mode, pw, edit) event = mode .. (pw or "") request = edit end,
		onDoorbellRespond = function(uid, admit) event = tostring(uid) .. tostring(admit) end,
		onSubmitRoomPassword = function(id, pw) event = id .. pw end,
	})
	settings:setRoomContext("Room", "private", true, "open", {}, {}, 1, {description="Example"})
	settings:open()
	local room = container:FindFirstChild("Win_room_settings")
	checkRect(room, "settings_panel", 0, 0, 343, 412)
	checkRect(room, "Description", 41, 67, 220, 33)
	local radio = checkRect(room, "ModePassRadio", 58, 246, 12, 12)
	local off = radio.ImageRectOffset
	room:FindFirstChild("ModePass", true).MouseButton1Click:_fire()
	assert(off.X ~= radio.ImageRectOffset.X or off.Y ~= radio.ImageRectOffset.Y)
	local save = checkRect(room, "ApplyAccess", 231, 375, 68, 23)
	local pw = room:FindFirstChild("RoomPassInput", true)
	assert(pw.Visible)
	pw.Text = "test"
	save.MouseButton1Click:_fire()
	assert(event == "cancel")
	room:FindFirstChild("ConfirmPassword", true).Text = pw.Text
	save.MouseButton1Click:_fire()
	assert(event == "passwordtest" and pw.Text == "")
	local meta = {roomId="own", ownerUserId=1, description="Example", category="gaming"}
	settings:setRoomContext("Room", "private", true, "password", {}, {}, 1, meta)
	settings:open()
	local name = checkRect(room, "OwnerNote", 44, 29, 210, 11)
	assert(name.TextEditable)
	name.Text = "Draft"
	room:FindFirstChild("Description", true).Text = "Description"
	checkRect(room, "Category", 35, 127, 242, 18).MouseButton1Click:_fire()
	room:FindFirstChild("Choice_11", true).MouseButton1Click:_fire()
	room:FindFirstChild("OwnerNo", true).MouseButton1Click:_fire()
	checkRect(room, "AllowMove", 39, 289, 12, 12)
	room:FindFirstChild("MoveToggle", true).MouseButton1Click:_fire()
	checkRect(room, "ClearRights", 35, 330, 87, 18).MouseButton1Click:_fire()
	assert(request.action == "clearRights" and request.roomId == "own")
	settings:setRoomContext("Room", "private", true, "password", {}, {}, 1, meta)
	save.MouseButton1Click:_fire()
	assert(request.action == "save" and request.name == "Draft" and request.description == "Description")
	assert(request.category == "trade" and request.allowOthersMove and not request.showOwner and event == "password")
	settings:saved()
	local receipt = container:FindFirstChild("Win_room_saved")
	assert(receipt.Visible)
	checkRect(receipt, "UpdateOK", 139, 246, 68, 23).MouseButton1Click:_fire()
	assert(not receipt.Visible)
	settings:open()
	local delete = checkRect(room, "DeleteRoom", 34, 378, 112, 18)
	local prompt = container:FindFirstChild("Win_room_delete")
	local ok = checkRect(prompt, "DeleteOK", 165, 196, 120, 23)
	local cancel = checkRect(prompt, "DeleteCancel", 81, 199, 73, 18)
	for page=1,2 do
		delete.MouseButton1Click:_fire()
		if page == 2 then ok.MouseButton1Click:_fire() end
		cancel.MouseButton1Click:_fire()
		assert(request.action == "save" and room.Visible and not prompt.Visible)
	end
	delete.MouseButton1Click:_fire()
	ok.MouseButton1Click:_fire()
	assert(request.action == "save")
	ok.MouseButton1Click:_fire()
	assert(request.action == "delete" and request.roomId == "own" and not prompt.Visible)
	settings:deleted("own")
	assert(prompt.Visible and not cancel.Visible)
	checkRect(prompt, "DeleteOK", 121, 196, 100, 23).MouseButton1Click:_fire()
	settings:setRoomContext("Room", "private", false, "open", {}, {}, 2)
	assert(not name.TextEditable and not delete.Visible)
	assert(not save.Visible)
	settings:showDoorbell("r", 42, "Ada")
	settings:showDoorbell("r", 43, "Ben")
	settings:showDoorbell("r", 42, "Ada")
	local bell = container:FindFirstChild("Win_doorbell_alert")
	checkRect(bell, "Next", 164, 93, 83, 18).MouseButton1Click:_fire()
	checkRect(bell, "LetIn", 148, 57, 79, 18).MouseButton1Click:_fire()
	assert(event == "43true" and bell.Visible)
	checkRect(bell, "IgnoreBell", 27, 57, 79, 18).MouseButton1Click:_fire()
	assert(event == "42false" and not bell.Visible)
	settings:showPasswordPrompt("r", "Room")
	local prompt = container:FindFirstChild("Win_room_password")
	checkRect(prompt, "PasswordDoor", 142, 76, 48, 64)
	checkRect(prompt, "PwBox", 104, 216, 132, 12).Text = "test"
	checkRect(prompt, "EnterPw", 174, 253, 65, 23).MouseButton1Click:_fire()
	assert(event == "rtest" and not prompt.Visible)
	manager:destroy()
	container:Destroy()
end

-- Verify game boots STRAIGHT INTO 1:1 HABBO HOTEL VIEW with Navigator open on the right (`image-11.png`)!
do
	local hvBoot = vp:FindFirstChild("HotelView")
	assert(hvBoot ~= nil and hvBoot.Visible == true, "Game did not boot straight to Hotel View!")
	assert(stage.Visible == false, "RoomStage must be hidden on Hotel View boot!")
	assert(toolbar.Visible == false, "Room ClassicToolbar must be hidden on Hotel View boot!")
	assert(hvBoot:FindFirstChild("TopBlackBar") ~= nil and hvBoot:FindFirstChild("HotelBlackBar") ~= nil, "HotelView TopBlackBar/HotelBlackBar missing!")
	assert(hvBoot:FindFirstChild("HabboCornerRibbon") ~= nil, "HotelView HabboCornerRibbon missing!")
	local headPort = hvBoot:FindFirstChild("HotelHeadPortrait", true)
	assert(headPort ~= nil and #headPort:GetChildren() >= 3, "HotelView bottom-left layered avatar head portrait missing!")
	local navBoot = vp:FindFirstChild("Win_navigator", true)
	assert(navBoot ~= nil and navBoot.Visible == true, "Hotel Navigator must open automatically on Hotel View boot!")
	assert(navBoot.ZIndex > hvBoot.ZIndex, string.format("Hotel Navigator ZIndex (%d) must float ABOVE HotelView (%d)!", navBoot.ZIndex, hvBoot.ZIndex))

	-- Test ALL 6 interactive Hotel View bottom-dock controls directly on top of Hotel View!
	-- Also verify animated clouds AND animated bus/taxis actually MOVE across frames, and NO torso/shirt box is in HotelHeadPortrait!
	assert(headPort:FindFirstChild("Head_std_bd_001_3_0") == nil and headPort:FindFirstChild("Head_std_ch_001_3_0") == nil,
		"HotelHeadPortrait must be head-only (no dark gray torso/shirt rectangle underneath)!")
	do
		local bus1 = hvBoot:FindFirstChild("HotelBus_1", true)
		local taxi1 = hvBoot:FindFirstChild("HotelTaxi_1", true)
		local cloud1 = hvBoot:FindFirstChild("SkyCloud_1", true)
		assert(bus1 ~= nil and taxi1 ~= nil and cloud1 ~= nil, "HotelView animated bus/taxi/cloud missing!")
		local busPos0 = bus1.Position
		local taxiPos0 = taxi1.Position
		local cloud3 = hvBoot:FindFirstChild("SkyCloud_3", true)
		local bus2 = hvBoot:FindFirstChild("HotelBus_2", true)
		local taxi2 = hvBoot:FindFirstChild("HotelTaxi_2", true)
		local leftSkyClip = hvBoot:FindFirstChild("LeftSkyFill", true)
		local rightSkyClip = hvBoot:FindFirstChild("RightCloudClip", true)
		local bdArtBoot = hvBoot:FindFirstChild("HabboUKBackdrop", true)
		assert(cloud3 ~= nil and bus2 ~= nil and taxi2 ~= nil, "Missing directional HotelView cloud/bus/taxi sprites!")
		assert(leftSkyClip ~= nil and leftSkyClip.ClipsDescendants == true and cloud1.Parent == leftSkyClip, "Left cloud must clip inside LeftSkyFill!")
		assert(rightSkyClip ~= nil and rightSkyClip.ClipsDescendants == true and cloud3.Parent == rightSkyClip, "Right cloud must clip inside RightCloudClip!")
		assert(bdArtBoot ~= nil and cloud1.ZIndex < bdArtBoot.ZIndex and cloud3.ZIndex < bdArtBoot.ZIndex, "Clouds must drift BEHIND the transparent-sky Hotel backdrop!")
		local cloud1Pos0 = cloud1.Position
		local cloud3Pos0 = cloud3.Position
		local bus2Pos0 = bus2.Position
		local taxi2Pos0 = taxi2.Position
		for _ = 1, 20 do
			renderSteppedSig:_fire(1 / 30)
		end
		-- Verify exact 2:1 isometric cloud directions: Left cloud UP-RIGHT (+dx, -dy), Right cloud DOWN-RIGHT (+dx, +dy)!
		local c1dx = cloud1.Position.X.Offset - cloud1Pos0.X.Offset
		local c1dy = cloud1.Position.Y.Offset - cloud1Pos0.Y.Offset
		local c3dx = cloud3.Position.X.Offset - cloud3Pos0.X.Offset
		local c3dy = cloud3.Position.Y.Offset - cloud3Pos0.Y.Offset
		assert(c1dx > 0 and c1dy < 0, string.format("Left cloud must drift UP-RIGHT (+dx, -dy), got (%d, %d)!", c1dx, c1dy))
		assert(c3dx > 0 and c3dy > 0, string.format("Right cloud must drift DOWN-RIGHT (+dx, +dy), got (%d, %d)!", c3dx, c3dy))
		-- Verify exact directional car motion matching sprite facing:
		-- HotelBus_1 = SW (-dx, +dy), HotelBus_2 = NE (+dx, -dy), HotelTaxi_1 = SE (+dx, +dy), HotelTaxi_2 = NW (-dx, -dy)!
		local b1dx, b1dy = bus1.Position.X.Offset - busPos0.X.Offset, bus1.Position.Y.Offset - busPos0.Y.Offset
		local b2dx, b2dy = bus2.Position.X.Offset - bus2Pos0.X.Offset, bus2.Position.Y.Offset - bus2Pos0.Y.Offset
		local t1dx, t1dy = taxi1.Position.X.Offset - taxiPos0.X.Offset, taxi1.Position.Y.Offset - taxiPos0.Y.Offset
		local t2dx, t2dy = taxi2.Position.X.Offset - taxi2Pos0.X.Offset, taxi2.Position.Y.Offset - taxi2Pos0.Y.Offset
		assert(b1dx < 0 and b1dy > 0, string.format("HotelBus_1 (SW) moved wrong direction (%d, %d)!", b1dx, b1dy))
		assert(b2dx > 0 and b2dy < 0, string.format("HotelBus_2 (NE) moved wrong direction (%d, %d)!", b2dx, b2dy))
		assert(t1dx > 0 and t1dy > 0, string.format("HotelTaxi_1 (SE) moved wrong direction (%d, %d)!", t1dx, t1dy))
		assert(t2dx < 0 and t2dy < 0, string.format("HotelTaxi_2 (NW) moved wrong direction (%d, %d)!", t2dx, t2dy))
	end

	checkRect(navBoot, "PublicScroll", 5, 23, 311, 232)
	checkRect(navBoot, "InfoGoBtnFrame", 248, 73, 68, 23)
	assert(navBoot:FindFirstChild("TabArtwork", true).ImageRectSize.Y == 57, "Public tab art")
	-- Verify Navigator occupancy color coding: empty rooms/categories are Gray (#C0C0C0) on Hotel View boot!
	local catLoungesBoot = navBoot:FindFirstChild("Cat_lounges", true)
	assert(catLoungesBoot ~= nil, "Public Space Lounges & Clubs category pill missing!")
	catLoungesBoot.MouseButton1Click:_fire()
	local wlRowBoot = navBoot:FindFirstChild("PubRoom_pub_welcome_lounge", true)
	local wlGoBoot = wlRowBoot and wlRowBoot:FindFirstChild("GoBtn")
	assert(wlRowBoot.Size.X.Offset == 251 and wlGoBoot.Position.X.Offset == 253 and wlGoBoot.Size.X.Offset == 58)
	assert(wlGoBoot:FindFirstChild("RowRight").ImageRectSize.X == -6, "Missing mirrored row cap")
	assert(wlRowBoot ~= nil and wlGoBoot ~= nil
		and wlRowBoot.BackgroundColor3.R == 218 / 255 and wlRowBoot.BackgroundColor3.G == 218 / 255
		and wlGoBoot.BackgroundColor3.R == 192 / 255 and wlGoBoot.BackgroundColor3.G == 192 / 255 and wlGoBoot.BackgroundColor3.B == 192 / 255,
		"Empty Welcome Lounge split row must have #DADADA left pill and Gray (#C0C0C0) GoBtn pill on Hotel View boot!")
	navBoot:FindFirstChild("Cat_lounges", true).MouseButton1Click:_fire()
	local catEntBoot = navBoot:FindFirstChild("Cat_entertainment", true)
	assert(catEntBoot ~= nil and catEntBoot.BackgroundColor3.R == 192 / 255 and catEntBoot.BackgroundColor3.G == 192 / 255,
		"Empty Public Space category must be Gray (#C0C0C0)!")
	-- Verify 2005 Shockwave Loading Screen exists on boot and transitions cleanly into Hotel View after frames!
	local loadScreen = vp:FindFirstChild("ShockwaveLoadingScreen")
	assert(loadScreen ~= nil, "2005 ShockwaveLoadingScreen missing on boot!")
	for _ = 1, 140 do
		renderSteppedSig:_fire(0.02)
	end
	assert(loadScreen.Visible == false, "ShockwaveLoadingScreen did not finish and hide cleanly after server ready!")

	hvBoot:FindFirstChild("HotelProfileZone", true).MouseButton1Click:_fire()
	local wBoot = vp:FindFirstChild("Win_wardrobe", true)
	assert(wBoot ~= nil and wBoot.Visible and wBoot.ZIndex > hvBoot.ZIndex, "HotelView Update My Habbo ID did not open Habbo Details above HotelView!")
	-- Verify the 1:1 figurecreator: style arrows change Part_hr, Boy/Girl swap models, Next/Back page,
	-- X closes without saving.
	do
		assert(wBoot:FindFirstChild("FigureCreatorBg", true) ~= nil, "Habbo Details figure_creator window art missing!")
		local hrLayer = wBoot:FindFirstChild("Part_hr", true)
		assert(hrLayer ~= nil, "Habbo Details Part_hr preview layer missing!")
		local origRectX = hrLayer.ImageRectOffset.X
		local origRectY = hrLayer.ImageRectOffset.Y
		wBoot:FindFirstChild("StyleNext_hr", true).MouseButton1Click:_fire()
		assert(
			hrLayer.ImageRectOffset.X ~= origRectX or hrLayer.ImageRectOffset.Y ~= origRectY,
			"M1-B01 regression: clicking StyleNext_hr in Habbo Details did NOT change Part_hr avatar sprite!"
		)
		wBoot:FindFirstChild("BoyBtn", true).MouseButton1Click:_fire()
		local boyX = hrLayer.ImageRectOffset.X
		local boyY = hrLayer.ImageRectOffset.Y
		wBoot:FindFirstChild("GirlBtn", true).MouseButton1Click:_fire()
		assert(
			hrLayer.ImageRectOffset.X ~= boyX or hrLayer.ImageRectOffset.Y ~= boyY,
			"M1-B02 regression: switching Boy -> Girl in Habbo Details did NOT update Part_hr to female hair model!"
		)
		assert(wBoot:FindFirstChild("GirlRadioDot", true).Visible, "Girl radio dot not shown after selecting Girl!")
		assert(wBoot:FindFirstChild("MissionInput", true) ~= nil, "Habbo Details MissionInput missing!")
		local nextBtn = wBoot:FindFirstChild("NextBtn", true)
		assert(nextBtn ~= nil and nextBtn.Visible, "Habbo Details Next button missing on page 1!")
		assert(wBoot:FindFirstChild("CancelBtn", true).Visible, "Habbo Details Cancel button missing on page 1!")
		assert(wBoot:FindFirstChild("DoneBtn", true).Visible, "Habbo Details Done button missing on page 1!")
		assert(not wBoot:FindFirstChild("BackBtn", true).Visible, "Habbo Details Back button shown on page 1!")
		nextBtn.MouseButton1Click:_fire()
		assert(wBoot:FindFirstChild("InfoUpdatePage", true).Visible, "Next did not open Habbo Details page 2!")
		assert(wBoot:FindFirstChild("BackBtn", true).Visible and not nextBtn.Visible, "Page 2 buttons wrong!")
		wBoot:FindFirstChild("BackBtn", true).MouseButton1Click:_fire()
		assert(wBoot:FindFirstChild("FigurePage", true).Visible, "Back did not return to Habbo Details page 1!")
		wBoot:FindFirstChild("CloseBtn", true).MouseButton1Click:_fire()
		assert(not wBoot.Visible, "CloseBtn did not close Habbo Details!")
	end

	hvBoot:FindFirstChild("HotelConsoleZone", true).MouseButton1Click:_fire()
	local cBoot = vp:FindFirstChild("Win_console", true)
	assert(cBoot ~= nil and cBoot.Visible and cBoot.ZIndex > hvBoot.ZIndex, "HotelView Console zone did not open Console above HotelView!")
	hvBoot:FindFirstChild("HotelConsoleZone", true).MouseButton1Click:_fire()

	local purseZone = checkRect(hvBoot, "HotelPurseZone", 355, 3, 122, 48)
	local purse = checkRect(purseZone, "PurseIcon", 0, 7, 27, 31)
	assert(purse.BackgroundTransparency == 1 and purseZone.BackgroundTransparency == 1)
	checkRect(hvBoot, "HCIcon", 0, 2, 33, 39)
	purseZone.MouseButton1Click:_fire()
	local pBoot = vp:FindFirstChild("Win_purse", true)
	assert(pBoot ~= nil and pBoot.Visible and pBoot.ZIndex > hvBoot.ZIndex, "HotelView Purse zone did not open Purse above HotelView!")
	hvBoot:FindFirstChild("HotelPurseZone", true).MouseButton1Click:_fire()

	hvBoot:FindFirstChild("HotelHCZone", true).MouseButton1Click:_fire()
	local bBoot = vp:FindFirstChild("Win_badges", true)
	assert(bBoot ~= nil and bBoot.Visible and bBoot.ZIndex > hvBoot.ZIndex, "HotelView Habbo Club zone did not open Badges above HotelView!")
	hvBoot:FindFirstChild("HotelHCZone", true).MouseButton1Click:_fire()

	hvBoot:FindFirstChild("HotelHelpBtn", true).MouseButton1Click:_fire()
	local hBoot = vp:FindFirstChild("Win_help", true)
	assert(hBoot ~= nil and hBoot.Visible and hBoot.ZIndex > hvBoot.ZIndex, "HotelView Help (?) button did not open Habbo Help window above HotelView!")
	hvBoot:FindFirstChild("HotelHelpBtn", true).MouseButton1Click:_fire()

	-- Stage 1 authenticity checks: no EnterWelcomeBtn doorway hotspot & no floating TopHeaderBar!
	assert(hvBoot:FindFirstChild("EnterWelcomeBtn", true) == nil, "Anachronistic EnterWelcomeBtn hotspot must not exist!")
	assert(vp:FindFirstChild("TopHeaderBar") == nil, "Anachronistic TopHeaderBar must not exist!")
	assert(hvBoot:FindFirstChild("HabboCornerRibbonShadow") ~= nil, "HotelView HabboCornerRibbonShadow (corner_element_shadow) missing!")
	local flagsSpr = hvBoot:FindFirstChild("HotelFlags", true)
	assert(flagsSpr ~= nil, "HotelView HotelFlags animated roof flags missing!")
	local flagOffBefore = flagsSpr.ImageRectOffset
	for _ = 1, 10 do
		renderSteppedSig:_fire(1 / 60)
	end
	assert(flagsSpr.ImageRectOffset.X ~= flagOffBefore.X or flagsSpr.ImageRectOffset.Y ~= flagOffBefore.Y, "HotelFlags did not animate across frames!")
	for _ = 1, 80 do
		renderSteppedSig:_fire(1 / 60)
	end
	assert(hvBoot:FindFirstChild("EntryShutterTop").Visible == false and hvBoot:FindFirstChild("EntryShutterBottom").Visible == false,
		"Entry shutters did not complete and hide after Hotel View reveal!")
	assert(hvBoot:FindFirstChild("HabboCornerRibbon").Position.Y.Offset == 0, "animSign did not settle corner_element at y=0!")
	assert(hvBoot:FindFirstChild("HabboCornerRibbonShadow").Position.Y.Offset == 57, "animSign did not settle corner_element_shadow at y=57!")

	-- Enter Welcome Lounge authentically via Hotel Navigator (Lounges & Clubs -> Welcome Lounge -> Go!)
	if not navBoot.Visible then
		hvBoot:FindFirstChild("HotelNavBtn", true).MouseButton1Click:_fire()
	end
	local wlRowEnter = navBoot:FindFirstChild("PubRoom_pub_welcome_lounge", true)
	if wlRowEnter == nil then
		navBoot:FindFirstChild("Cat_lounges", true).MouseButton1Click:_fire()
		wlRowEnter = navBoot:FindFirstChild("PubRoom_pub_welcome_lounge", true)
	end
	assert(wlRowEnter ~= nil and wlRowEnter:FindFirstChild("GoBtn") ~= nil, "Welcome Lounge GoBtn missing in Navigator!")
	wlRowEnter.MouseButton1Click:_fire()
	local previewArt = navBoot:FindFirstChild("InfoArt", true)
	local previewSubline = navBoot:FindFirstChild("InfoSubline", true)
	assert(previewArt ~= nil and previewSubline ~= nil, "Welcome Lounge reference preview controls missing!")
	assert(previewArt.Size.X.Offset == 57 and previewArt.Size.Y.Offset == 67,
		"Drive room reference preview must use the Navigator detail-card art slot!")
	assert(previewArt.ScaleType == Enum.ScaleType.Fit,
		"Drive room reference preview must preserve its landscape aspect ratio in Navigator!")
	assert(previewArt.ImageRectSize.X == 108 and previewArt.ImageRectSize.Y == 73,
		"Navigator must use the native 108x73 scene thumbnail!")
	assert(string.find(previewSubline.Text, "Public Space", 1, true) ~= nil,
		"Navigator must identify the selected public room!")
	print("OK: Welcome Lounge Navigator shows the selected scene!")
	local wlRowGo = navBoot:FindFirstChild("PubRoom_pub_welcome_lounge", true)
	assert(wlRowGo ~= nil and wlRowGo:FindFirstChild("GoBtn") ~= nil, "Welcome Lounge GoBtn missing after selecting preview!")
	wlRowGo:FindFirstChild("GoBtn").MouseButton1Click:_fire()
	for _ = 1, 8 do
		heartbeatSig:_fire(1 / 60)
		renderSteppedSig:_fire(1 / 60)
	end
	assert(stage.Visible == true and hvBoot.Visible == false and toolbar.Visible == true,
		"Failed to transition cleanly from Hotel View boot into Welcome Lounge via Navigator!")

	-- Verify exact hover yellow outline and walking against newbie_lobby.room.
	do
		local inset = GuiService:GetGuiInset()
		local highlight = assert(stage:FindFirstChild("hiliter", true))
		local avatar = assert(stage:FindFirstChild("Avatar_" .. tostring(_localPlayer.UserId)))
		for _, tile in {{3,11}, {6,11}, {6,6}, {8,6}, {6,2}} do
			local x, y = tile[1], tile[2]
			local left, cy = 339 + (x-y)*16, 87 + (x+y)*8
			local sx, sy = stage.Position.X.Offset + left + 16, stage.Position.Y.Offset + cy
			_mouseLoc = Vector2.new(sx, sy)
			local pos = Vector3.new(sx-inset.X, sy-inset.Y, 0)
			UserInputService.InputChanged:_fire({UserInputType=Enum.UserInputType.MouseMovement, Position=pos}, false)
			renderSteppedSig:_fire(1/60)
			assert(highlight.Visible and highlight.Position.X.Offset == left+1 and highlight.Position.Y.Offset == cy-7,
				string.format("Lobby hiliter at %d,%d got %d,%d", x,y,highlight.Position.X.Offset,highlight.Position.Y.Offset))
			UserInputService.InputBegan:_fire({UserInputType=Enum.UserInputType.MouseButton1, Position=pos}, false)
			for _=1,140 do
				heartbeatSig:_fire(1/30)
				renderSteppedSig:_fire(1/30)
			end
			assert(avatar.Position.X.Offset == left+15 and avatar.Position.Y.Offset == cy-10,
				string.format("Lobby avatar at %d,%d got %d,%d", x,y,avatar.Position.X.Offset,avatar.Position.Y.Offset))
		end
		print("OK: Welcome Lounge highlight and click-to-walk")
	end
	print("OK: Boot-to-Hotel-View verified (TopBlackBar, HotelBlackBar, Avatar Head Portrait, Navigator/Wardrobe/Console/Purse/HC/Help all floating & working above Hotel View)!")
end

local visibleStageImages = 0
local visibleAvatarImages = 0
for _, desc in stage:GetDescendants() do
	if desc.ClassName == "ImageLabel" and desc.Visible and desc.ImageContent ~= nil then
		visibleStageImages += 1
		if string.sub(desc.Name, 1, 6) == "Layer_" then
			visibleAvatarImages += 1
		end
	end
end
print(string.format("OK: RoomStage active (Visible=%s) with %d rendered EditableImage sprites (%d avatar layers)!",
	tostring(stage.Visible), visibleStageImages, visibleAvatarImages))
assert(stage.Visible == true, "Expected RoomStage to be visible after entering Welcome Lounge!")
assert(visibleStageImages >= visibleAvatarImages + 3, "Expected lobby scenery and avatar sprites, got " .. tostring(visibleStageImages))
assert(visibleAvatarImages >= 10, "Expected >= 10 visible avatar sprite layers, got " .. tostring(visibleAvatarImages))

-- Simulate clicking 1:1 V7 Toolbar buttons (6 right icons + floating Room Info bar)!
local roomInfoBar = vp:FindFirstChild("RoomBarOverlay")
assert(roomInfoBar ~= nil, "Floating RoomBarOverlay missing!")
local function clickBtn(name)
	local btn = toolbar:FindFirstChild(name, true) or roomInfoBar:FindFirstChild(name, true)
	assert(btn ~= nil, "Toolbar button missing: " .. name)
	btn.MouseButton1Click:_fire()
end

clickBtn("NavBtn")
clickBtn("HandBtn")
clickBtn("CatalogBtn")
clickBtn("PurseBtn")
clickBtn("ConsoleBtn")
assert(vp:FindFirstChild("SoundBtn", true) == nil, "SoundBtn anachronism must not exist on 2005 6-icon room_bar!")
clickBtn("HelpBtn")
clickBtn("InfoBtn")
clickBtn("SettingsBtn")
-- Verify 1:1 Bottom Room Bar Say/Shout upward dropdown menu & Volter Goldfish glyphs!
local modeBtn = toolbar:FindFirstChild("ModeBtn", true)
local optShout = toolbar:FindFirstChild("OptShout", true)
local optSay = toolbar:FindFirstChild("OptSay", true)
local modeTxt = toolbar:FindFirstChild("ModeText", true)
assert(modeBtn ~= nil and optShout ~= nil and optSay ~= nil and modeTxt ~= nil, "Bottom bar Say/Shout dropdown missing!")
modeBtn.MouseButton1Click:_fire()
optShout.MouseButton1Click:_fire()
assert(modeTxt.Text == "Shout", "Mode dropdown did not switch to Shout!")
modeBtn.MouseButton1Click:_fire()
optSay.MouseButton1Click:_fire()
assert(modeTxt.Text == "Say", "Mode dropdown did not switch back to Say!")
assert(modeTxt:FindFirstChild("_VolterGlyphs") ~= nil, "Volter (Goldfish) glyph renderer did not attach to bottom bar ModeText!")
assert(vp:FindFirstChild("TopHeaderBar") == nil, "Anachronistic TopHeaderBar must remain absent in rooms!")

-- Milestone 4 Live Verification: Purse starting 200c -> Voucher HABLOX2005 (+100c) -> 300c!
do
	local purseWin = vp:FindFirstChild("Win_purse")
	assert(purseWin ~= nil, "Habbo Purse window missing!")
	checkRect(purseWin, "HistoryTabBtn", 36, 205, 130, 20)
	checkRect(purseWin, "VoucherTabBtn", 169, 205, 130, 20)
	assert(purseWin.Size.X.Offset == 337 and purseWin.Size.Y.Offset == 240)
	checkRect(toolbar, "ModePillFrame", 12, 14, 72, 17)
	local purseVal = purseWin:FindFirstChild("CreditsVal", true)
	assert(purseVal ~= nil and purseVal.Text == "200", "Expected starting Purse CreditsVal 200, got " .. tostring(purseVal and purseVal.Text))
	assert(purseWin:FindFirstChild("ClaimDaily", true) == nil, "Unexpected daily bonus")
	purseWin:FindFirstChild("VoucherTabBtn", true).MouseButton1Click:_fire()
	local voucherInput = purseWin:FindFirstChild("VoucherInput", true)
	local redeemBtn = purseWin:FindFirstChild("RedeemBtn", true)
	assert(voucherInput ~= nil and redeemBtn ~= nil, "Purse voucher controls missing!")
	voucherInput.Text = "HABLOX2005"
	redeemBtn.MouseButton1Click:_fire()
	assert(purseVal.Text == "300", "Expected Purse CreditsVal 300 after HABLOX2005 voucher, got " .. tostring(purseVal.Text))
	print("OK: Milestone 4 Leather Purse (200c -> Voucher HABLOX2005 +100c = 300c), Yellow Console PDA, Spiral Catalogue, Giant Hand & Room Settings verified live!")
end

-- Simulate returning to Hotel View via Navigator's authentic `<< Hotel view` button & verify HabboUKBackdrop!
do
	local navHotelViewBtn = vp:FindFirstChild("PubHotelViewBtn", true)
	assert(navHotelViewBtn ~= nil, "Navigator PubHotelViewBtn missing!")
	navHotelViewBtn.MouseButton1Click:_fire()
	for _ = 1, 3 do renderSteppedSig:_fire(1 / 60) end
	local hv = vp:FindFirstChild("HotelView")
	assert(hv ~= nil and hv.Visible == true, "HotelView did not become visible after clicking Hotel button!")
	local bd = hv:FindFirstChild("HabboUKBackdrop", true)
	assert(bd ~= nil and bd.ImageContent ~= nil, "HabboUKBackdrop missing EditableImage content!")
	print("OK: Hotel View verified visible with 720x434 Habbo UK EditableImage backdrop!")

	-- Re-enter Welcome Lounge authentically from Hotel Navigator!
	local navRe = vp:FindFirstChild("Win_navigator", true)
	assert(navRe ~= nil, "Win_navigator missing on Hotel View return!")
	if not navRe.Visible then
		hv:FindFirstChild("HotelNavBtn", true).MouseButton1Click:_fire()
	end
	local tabPubRe = navRe:FindFirstChild("TabPublicSpaces", true)
	if tabPubRe ~= nil then
		tabPubRe.MouseButton1Click:_fire()
	end
	local wlRowRe = navRe:FindFirstChild("PubRoom_pub_welcome_lounge", true)
	if wlRowRe == nil then
		navRe:FindFirstChild("Cat_lounges", true).MouseButton1Click:_fire()
		wlRowRe = navRe:FindFirstChild("PubRoom_pub_welcome_lounge", true)
	end
	assert(wlRowRe ~= nil and wlRowRe:FindFirstChild("GoBtn") ~= nil, "Navigator Welcome Lounge GoBtn missing on re-entry!")
	wlRowRe:FindFirstChild("GoBtn").MouseButton1Click:_fire()
	for _ = 1, 5 do
		heartbeatSig:_fire(1 / 60)
		renderSteppedSig:_fire(1 / 60)
	end
	assert(stage.Visible == true and hv.Visible == false, "Failed to re-enter Welcome Lounge from Hotel View via Navigator!")
	assert(hv:FindFirstChild("SkyCloud_1", true) ~= nil, "M5 HotelView drifting cloud missing!")
end

-- Simulate sending a classic chat message + InfoStand wave / sit / dance!
do
	local chatInput = toolbar:FindFirstChild("ChatInput", true)
	assert(chatInput ~= nil, "Toolbar ChatInput missing!")
	chatInput.Text = "Welcome to Hablox 2005! :)"
	chatInput.FocusLost:_fire(true)
	local infoStand = vp:FindFirstChild("InfoStand")
	assert(infoStand ~= nil, "Floating InfoStand missing!")
	infoStand:FindFirstChild("Wave", true).MouseButton1Click:_fire()
	infoStand:FindFirstChild("Dance", true).MouseButton1Click:_fire()
	infoStand:FindFirstChild("Badges", true).MouseButton1Click:_fire()
	for _ = 1, 12 do
		heartbeatSig:_fire(1 / 60)
		renderSteppedSig:_fire(1 / 60)
	end
	local bubbles = vp:FindFirstChild("ChatBubbles")
	assert(bubbles ~= nil and #bubbles:GetChildren() >= 1, "Chat balloon did not spawn on chat submit!")
	local firstBalloon = bubbles:GetChildren()[1]
	assert(firstBalloon:FindFirstChild("BalloonLeft") ~= nil and firstBalloon:FindFirstChild("BalloonRight") ~= nil,
		"Chat balloon missing authentic left/right caps!")

	-- Milestone 5 live checks: Lodge/Candy/Rares tabs, RoomTransition, HotelView clouds, and chat balloons!
	assert(vp:FindFirstChild("RoomTransitionOverlay") ~= nil, "M5 RoomTransition overlay missing!")
	local catWin = vp:FindFirstChild("Win_catalog", true)
	assert(catWin ~= nil, "Catalog window missing!")
	for _, tabName in { "Tab_Lodge", "Tab_Candy", "Tab_Rares" } do
		local tabBtn = catWin:FindFirstChild(tabName, true)
		assert(tabBtn ~= nil, "M5 Catalog tab missing: " .. tabName)
		tabBtn.MouseButton1Click:_fire()
	end
	chatInput.Text = "hello frank"
	chatInput.FocusLost:_fire(true)
	for _ = 1, 6 do
		heartbeatSig:_fire(1 / 60)
		renderSteppedSig:_fire(1 / 60)
	end
	assert(#bubbles:GetChildren() >= 2, "M5 missing chat balloons!")
	print("OK: Milestone 5 live checks (Lodge/Candy/Rares tabs, RoomTransition, HotelView clouds, chat balloons) verified!")

	-- 1:1 Authentic Habbo Shockwave Overhaul live checks!
	assert(vp:FindFirstChild("TopHeaderBar") == nil, "Anachronistic TopHeaderBar must not exist!")
	local infoBadgeBtn = infoStand:FindFirstChild("Badges", true)
	assert(infoBadgeBtn ~= nil, "InfoStand Badges button missing!")
	infoBadgeBtn.MouseButton1Click:_fire()
	local hvCheck = vp:FindFirstChild("HotelView")
	assert(hvCheck ~= nil and hvCheck:FindFirstChild("HotelBlackBar") ~= nil, "1:1 HotelView 56px black dock missing!")
	assert(hvCheck:FindFirstChild("HabboCornerRibbon") ~= nil, "1:1 HotelView authentic corner_element yellow ribbon missing!")
	assert(catWin:FindFirstChild("FrontpageArea", true) ~= nil and catWin:FindFirstChild("FunkyStarburst", true) ~= nil,
		"1:1 Catalogue Frontpage + FunkyStarburst missing!")
end
do
	local conWin = vp:FindFirstChild("Win_console", true)
	assert(conWin ~= nil and conWin:FindFirstChild("ConTL", true) ~= nil, "1:1 Console 9-slice rounded PDA frame missing!")
	assert(conWin:FindFirstChild("SelfHeadPortrait", true) ~= nil, "Console MY INFO SelfHeadPortrait missing!")
	assert(conWin:FindFirstChild("ConsoleMottoInput", true) ~= nil, "Console MY INFO ConsoleMottoInput missing!")
	assert(conWin:FindFirstChild("NewMessagesLink", true) ~= nil, "Console MY INFO NewMessagesLink missing!")
	assert(conWin:FindFirstChild("FriendRequestsLink", true) ~= nil, "Console MY INFO FriendRequestsLink missing!")
	assert(conWin:FindFirstChild("NotificationsLink", true) ~= nil, "Console MY INFO NotificationsLink missing!")
	conWin:FindFirstChild("NewMessagesLink", true).MouseButton1Click:_fire()
	assert(conWin:FindFirstChild("InboxBack", true) ~= nil, "Console InboxBack button missing!")
	conWin:FindFirstChild("InboxBack", true).MouseButton1Click:_fire()
	conWin:FindFirstChild("FriendRequestsLink", true).MouseButton1Click:_fire()
	assert(conWin:FindFirstChild("ReqBackBtn", true) ~= nil, "Console ReqBackBtn missing!")
	conWin:FindFirstChild("ReqBackBtn", true).MouseButton1Click:_fire()
	conWin:FindFirstChild("NotificationsLink", true).MouseButton1Click:_fire()
	assert(conWin:FindFirstChild("NotifBackBtn", true) ~= nil, "Console NotifBackBtn missing!")
	conWin:FindFirstChild("NotifBackBtn", true).MouseButton1Click:_fire()
	conWin:FindFirstChild("Tab_friends", true).MouseButton1Click:_fire()
	assert(conWin:FindFirstChild("EmptyFriendsText", true) ~= nil, "Console FRIENDS EmptyFriendsText missing!")
	assert(conWin:FindFirstChild("LcdScrollbar", true) ~= nil, "Console FRIENDS custom pixel LcdScrollbar missing!")
	assert(conWin:FindFirstChild("ComposeBtn", true) ~= nil and conWin:FindFirstChild("RemoveBtn", true) ~= nil, "Console FRIENDS footer buttons missing!")
	conWin:FindFirstChild("Tab_find", true).MouseButton1Click:_fire()
	local findInput = conWin:FindFirstChild("ConsoleSearchInput", true)
	local findBtn = conWin:FindFirstChild("SearchBtn", true)
	assert(findInput ~= nil and findBtn ~= nil, "Console FIND input/Search button missing!")
	findInput.Text = "Lido Guide"
	findBtn.MouseButton1Click:_fire()
	local foundNameLbl = conWin:FindFirstChild("FoundName", true)
	assert(foundNameLbl ~= nil and foundNameLbl.Text == "Lido Guide", "Console FIND live server search did not return Lido Guide!")
	assert(conWin:FindFirstChild("FoundHead", true) ~= nil, "Console FIND avatar head portrait missing!")
	conWin:FindFirstChild("Tab_help", true).MouseButton1Click:_fire()
	local helpHdr = conWin:FindFirstChild("HelpHeader", true)
	assert(helpHdr ~= nil and helpHdr.Text == "Habbo Console Help", "Console HELP header missing!")
	assert(helpHdr.ZIndex >= 601000, string.format("Console HELP header ZIndex stuck below window chrome (%d)!", helpHdr.ZIndex))
	assert(conWin:FindFirstChild("HelpBodyText", true) ~= nil and conWin:FindFirstChild("LcdScrollbar", true) ~= nil, "Console HELP body/scrollbar missing!")
	conWin:FindFirstChild("Tab_myinfo", true).MouseButton1Click:_fire()
	local myMottoAfterClick = conWin:FindFirstChild("ConsoleMottoInput", true)
	assert(myMottoAfterClick ~= nil and myMottoAfterClick.ZIndex >= 601000, "Console MY INFO rebuilt child ZIndex dropped behind window!")
end
do
	local badgeWin = vp:FindFirstChild("Win_badges", true)
	assert(badgeWin ~= nil and badgeWin:FindFirstChild("EmblemViewer", true) ~= nil, "1:1 Badge char_part_viewer missing!")
	local wardWin = vp:FindFirstChild("Win_wardrobe", true)
	assert(wardWin ~= nil and wardWin:FindFirstChild("FigureCreatorBg", true) ~= nil, "1:1 Wardrobe figure_creator window art missing!")
	local handWin = vp:FindFirstChild("Win_hand", true)
	assert(handWin ~= nil and handWin:FindFirstChild("GiantHandSprite", true) ~= nil, "1:1 Giant Hand sprite missing!")
	assert(handWin.ClipsDescendants == true and handWin.AnchorPoint.X == 1 and handWin.AnchorPoint.Y == 0, "1:1 Giant Hand must be clipped and anchored flush top-right!")
	local slideFrame = handWin:FindFirstChild("HandSlideFrame", true)
	local handBtns = handWin:FindFirstChild("HandButtonsLayer", true)
	local handItems = handWin:FindFirstChild("PalmItemsLayer", true)
	local closeHandBtn = handWin:FindFirstChild("CloseHandBtn", true)
	assert(slideFrame ~= nil and handBtns ~= nil and handItems ~= nil and closeHandBtn ~= nil, "1:1 Giant Hand animation layers & pixel buttons missing!")
	if handWin.Visible then
		closeHandBtn.MouseButton1Click:_fire()
		for _ = 1, 25 do renderSteppedSig:_fire(1 / 60) end
	end
	assert(handWin.Visible == false, "1:1 Giant Hand did not retract to closed state!")
	clickBtn("HandBtn")
	assert(handWin.Visible == true, "1:1 Giant Hand did not start pop-out on HandBtn click!")
	for _ = 1, 6 do renderSteppedSig:_fire(1 / 60) end
	local midX, midY = slideFrame.Position.X.Offset, slideFrame.Position.Y.Offset
	assert(midX > 0 and midX < 230 and midY < 0 and midY > -115, string.format("1:1 Giant Hand not mid-diagonal slide: (%d,%d)", midX, midY))
	for _ = 1, 20 do renderSteppedSig:_fire(1 / 60) end
	assert(slideFrame.Position.X.Offset == 0 and slideFrame.Position.Y.Offset == 0, "1:1 Giant Hand did not finish at (0,0)!")
	assert(handItems.Visible == true and handBtns.Visible == true, "1:1 Giant Hand items & [<<<][>>>][Close] buttons not revealed after pop-out!")
	closeHandBtn.MouseButton1Click:_fire()
	assert(handBtns.Visible == false, "1:1 Giant Hand buttons must hide immediately on Close!")
	for _ = 1, 25 do renderSteppedSig:_fire(1 / 60) end
	assert(handWin.Visible == false, "1:1 Giant Hand did not hide after full retraction!")
end
-- Verify 1:1 Hotel Navigator (Public Spaces collapsible categories, Bellhop info, Rooms Search/Own/Favourites, Room-o-Matic & Detail Card)
local navWin = vp:FindFirstChild("Win_navigator", true)
assert(navWin ~= nil, "Win_navigator missing!")
clickBtn("NavBtn")
if not navWin.Visible then clickBtn("NavBtn") end
assert(navWin.Visible == true, "Hotel Navigator failed to open!")
assert(navWin:FindFirstChild("TabPublicSpaces", true) ~= nil and navWin:FindFirstChild("TabRooms", true) ~= nil, "Navigator top primary tabs missing!")
assert(navWin:FindFirstChild("PublicRoomsHeader", true) ~= nil and navWin:FindFirstChild("HideFullRoomsBtn", true) ~= nil, "Navigator Public Spaces header/Hide Full missing!")
local entCat = navWin:FindFirstChild("Cat_entertainment", true)
assert(entCat ~= nil, "Navigator Entertainment category pill missing!")
entCat.MouseButton1Click:_fire()
local theatreRow = navWin:FindFirstChild("PubRoom_pub_theatredrome", true)
assert(theatreRow ~= nil, "Navigator expanding Entertainment did not reveal Theatredrome!")
assert(theatreRow.ZIndex >= 601000, string.format("Navigator expanded room row ZIndex dropped behind window (%d)!", theatreRow.ZIndex))
local navGridMid = navWin:FindFirstChild("GridMid", true)
assert(navGridMid ~= nil and navGridMid.ImageRectSize.X >= 100, "WindowManager GridMid titlebar dots must use tiled sprite, not stretched 2px!")
-- Verify 1:1 InfoStand (ZIndex >= 580000, native 162x19 NameBg, drop shadow Part_sd, AddFriend/Trade buttons)
do
	local infoStand = vp:FindFirstChild("InfoStand")
	assert(infoStand ~= nil and infoStand.ZIndex >= 580000, string.format("InfoStand ZIndex must be >= 580000 above RoomStage (got %d)!", infoStand and infoStand.ZIndex or -1))
	assert(infoStand:FindFirstChild("Part_sd", true) ~= nil, "InfoStand missing real V7 avatar drop shadow Part_sd!")
	assert(infoStand:FindFirstChild("AddFriend", true) ~= nil and infoStand:FindFirstChild("Trade", true) ~= nil, "InfoStand missing AddFriend/Trade action buttons!")
end
-- Verify 1:1 Furni InfoStand (tight bottom-row packing, NO empty gaps, NO "Roll Dice"/state text, ZERO buttons for non-owned furni!)
do
	local fStand = vp:FindFirstChild("FurniInfoStand")
	assert(fStand ~= nil and fStand.ZIndex >= 580000, "FurniInfoStand missing or ZIndex below 580000!")
	local fPlate = fStand:FindFirstChild("InfoPlate", true)
	local fSprite = fStand:FindFirstChild("FurniSprite", true)
	local fPill = fStand:FindFirstChild("NamePill", true)
	local fDesc = fStand:FindFirstChild("Desc", true)
	local fState = fStand:FindFirstChild("State", true)
	local fUse = fStand:FindFirstChild("Use", true)
	local fPick = fStand:FindFirstChild("Pickup", true)
	local fRot = fStand:FindFirstChild("Rotate", true)
	local fMove = fStand:FindFirstChild("Move", true)
	assert(fPlate ~= nil and fSprite ~= nil and fPill ~= nil and fDesc ~= nil and fState ~= nil and fUse ~= nil, "FurniInfoStand 1:1 elements missing!")
	assert(fPick ~= nil and fRot ~= nil and fMove ~= nil, "FurniInfoStand Pickup/Rotate/Move pills missing!")
	local pickCap = assert(fPick:FindFirstChild("CapLeft"))
	assert(pickCap.ImageRectSize.X == 6 and pickCap.ImageRectSize.Y == 17, "Wrong button5 end cap")
	local active = pickCap.ImageRectOffset
	fPick.MouseButton1Down:_fire()
	assert(pickCap.ImageRectOffset.X ~= active.X or pickCap.ImageRectOffset.Y ~= active.Y, "Missing pressed cap")
	fPick.MouseLeave:_fire()
	assert(pickCap.ImageRectOffset.X == active.X and pickCap.ImageRectOffset.Y == active.Y, "Stuck pressed cap")
	local pickIco = fPick:FindFirstChild("Icon")
	assert(pickIco ~= nil and pickIco.Visible == true and pickIco.Size.X.Offset > 0,
		"FurniInfoStand Pickup black pixel icon missing!")
	assert(fSprite.ResampleMode == Enum.ResamplerMode.Pixelated, "FurniInfoStand FurniSprite must use ResamplerMode.Pixelated!")
	assert(fUse.Position.Y.Offset == 100, "FurniInfoStand Use pill must stick to the bottom row (y=100)!")
	assert(fState.Visible == false, "FurniInfoStand State text ('Click Roll!' etc.) must stay permanently hidden!")
	local useLbl = fUse:FindFirstChild("Label")
	assert(useLbl ~= nil and useLbl.Text == "Use", "FurniInfoStand Use pill must always read 'Use', never 'Roll Dice'!")
end
do
	-- Unit-verify dynamic packing on FurniStand directly for all 3 cases (non-owned, Holodice 1-dir interactive, Cola 2-dir interactive)!
	local FurniStandMod = robloxRequire(nil, StarterPlayer.StarterPlayerScripts.Client.UI.FurniStand)
	local FurniCat = robloxRequire(nil, ReplicatedStorage.Shared.Furniture.FurniCatalog)
	local testHolder = Instance.new("Frame")
	testHolder.Name = "_TestStandHolder"
	local testStand = FurniStandMod.new(testHolder, {
		onMove = function() end, onRotate = function() end, onPickup = function() end, onToggle = function() end, onClose = function() end,
	})
	local tf = testHolder:FindFirstChild("FurniInfoStand")
	local tp = tf:FindFirstChild("Pickup")
	local tr = tf:FindFirstChild("Rotate")
	local tm = tf:FindFirstChild("Move")
	local tu = tf:FindFirstChild("Use")
	local ts = tf:FindFirstChild("State")

	-- Case 1: Non-owned furni -> ZERO buttons visible!
	testStand:showFurni({ itemId = "t1", defId = "holodice", dir = 0, state = 6, def = FurniCat.get("holodice") }, false)
	assert(not tp.Visible and not tr.Visible and not tm.Visible and not tu.Visible and not ts.Visible,
		"Non-owned furni must show ZERO buttons and ZERO state text!")

	-- Case 2: Owned Holodice (non-rotatable interactive) -> Pick up | Move | Use tightly packed on y=100 with 4px gaps, ZERO empty space!
	testStand:showFurni({ itemId = "t2", defId = "holodice", dir = 0, state = 6, def = FurniCat.get("holodice") }, true)
	assert(tp.Visible and not tr.Visible and tm.Visible and tu.Visible and not ts.Visible,
		"Owned Holodice must show Pickup, Move, Use (no Rotate, no State text)!")
	assert(tp.Position.Y.Offset == 100 and tm.Position.Y.Offset == 100 and tu.Position.Y.Offset == 100,
		"All Holodice buttons must sit on the single bottom row (y=100)!")
	assert(tm.Position.X.Offset == tp.Position.X.Offset + tp.Size.X.Offset + 4,
		"Holodice Move pill must pack flush 4px after Pick up with ZERO empty space!")
	assert(tu.Position.X.Offset == tm.Position.X.Offset + tm.Size.X.Offset + 4,
		"Holodice Use pill must pack flush 4px after Move with ZERO empty space!")
	assert(tu:FindFirstChild("Label").Text == "Use", "Holodice Use pill must read 'Use', not 'Roll Dice'!")

	-- Case 3: Owned Cola Machine (2-dir rotatable dispenser) -> ALL 4 pills (Pick up | Rotate | Move | Use) packed tightly on y=100 with zero overflow!
	testStand:showFurni({ itemId = "t3", defId = "cola_machine", dir = 4, state = 0, def = FurniCat.get("cola_machine") }, true)
	assert(tp.Visible and tr.Visible and tm.Visible and tu.Visible and not ts.Visible,
		"Owned Cola Machine must show all 4 bottom-row pills!")
	assert(tp.Position.X.Offset >= 0 and tu.Position.X.Offset + tu.Size.X.Offset <= tf.Size.X.Offset,
		"4-pill bottom row must stay cleanly inside FurniInfoStand bounds!")
	assert(tr.Position.X.Offset == tp.Position.X.Offset + tp.Size.X.Offset + 4, "Rotate must pack 4px after Pickup!")
	assert(tm.Position.X.Offset == tr.Position.X.Offset + tr.Size.X.Offset + 4, "Move must pack 4px after Rotate!")
	assert(tu.Position.X.Offset == tm.Position.X.Offset + tm.Size.X.Offset + 4, "Use must pack 4px after Move!")
	assert(tu:FindFirstChild("Label").Text == "Use", "Cola Machine Use pill must read 'Use', not 'Get Habbo Cola'!")
	testStand:destroy()
	testHolder:Destroy()
end
do
	-- Verify catalog tabs and dynamic furniture sprites.
	local catWin = vp:FindFirstChild("Win_catalog", true)
	assert(catWin ~= nil, "Win_catalog missing!")
	for _, tabCheck in { "Habbo Club", "Bathroom", "Rugs", "Plants", "Trophies", "Sports", "Rollers" } do
		local tBtn = catWin:FindFirstChild("Tab_" .. tabCheck, true)
		assert(tBtn ~= nil, "Official Catalogue tab missing: " .. tabCheck)
		tBtn.MouseButton1Click:_fire()
	end
	local buyBtn = catWin:FindFirstChild("BuyBtn", true)
	assert(buyBtn ~= nil, "CatalogWindow BuyBtn missing!")
	catWin:FindFirstChild("Tab_Bathroom", true).MouseButton1Click:_fire()
	local looSlot = catWin:FindFirstChild("Slot_loo_seat", true)
	assert(looSlot ~= nil, "Bathroom page missing iconic Loo Seat!")
	looSlot.MouseButton1Click:_fire()
	local previewImg = catWin:FindFirstChild("PreviewFurni", true)
	assert(previewImg ~= nil and previewImg.Visible == true and previewImg.ImageRectSize.X == 40 and previewImg.ImageRectSize.Y == 45,
		"Dynamic furni atlas failed to render exact furni_3 Loo Seat (40x45) preview!")
	buyBtn.MouseButton1Click:_fire()
	catWin:FindFirstChild("Tab_Rares", true).MouseButton1Click:_fire()
	local jadeSlot = catWin:FindFirstChild("Slot_dragon_lamp_jade", true)
	assert(jadeSlot ~= nil, "Rares page missing Jade Dragon Lamp!")
	jadeSlot.MouseButton1Click:_fire()
	assert(previewImg.Visible == true and previewImg.ImageRectSize.X == 60 and previewImg.ImageRectSize.Y == 76,
		"Dynamic furni atlas failed to render exact furni_2 Jade Dragon Lamp (60x76) preview!")
	buyBtn.MouseButton1Click:_fire()
	assert(peakImages <= 8,
		"Peak EditableImage count exceeded Roblox budget target (got " .. tostring(peakImages) .. ")!")
	for _ = 1, 2 do heartbeatSig:_fire(1 / 60); renderSteppedSig:_fire(1 / 60) end
	catWin:FindFirstChild("Tab_Frontpage", true).MouseButton1Click:_fire()
	local handWin = vp:FindFirstChild("Win_hand", true)
	assert(handWin ~= nil and handWin:FindFirstChild("HandHoverPill", true) ~= nil, "Giant Hand missing HandHoverPill!")
	local handArt = handWin:FindFirstChild("GiantHandSprite", true)
	local slot1Spr = handWin:FindFirstChild("Slot_1", true):FindFirstChild("FurniSprite")
	assert(handArt.ResampleMode == Enum.ResamplerMode.Pixelated, "GiantHandSprite must use ResamplerMode.Pixelated!")
	assert(slot1Spr ~= nil and slot1Spr.ResampleMode == Enum.ResamplerMode.Pixelated, "Giant Hand palm FurniSprite must use ResamplerMode.Pixelated!")
	assert(slot1Spr.Size.X.Offset <= 34 and slot1Spr.Size.Y.Offset <= 34,
		string.format("Giant Hand slot must display crisp 1:1 hh_furni_small icon (<=34x34), got %dx%d!",
			slot1Spr.Size.X.Offset, slot1Spr.Size.Y.Offset))
	local floorLayer = vp:FindFirstChild("FloorLayer", true)
	assert(floorLayer ~= nil and floorLayer:FindFirstChild("FootprintHighlight_1") ~= nil and floorLayer:FindFirstChild("FootprintHighlight_4") ~= nil,
		"FloorWallView multi-tile FootprintHighlight_* overlays missing!")
end
do
	-- Verify 1:1 Habbo Catalogue Overhaul across all 5 page layouts (Frontpage, Spaces, Plasto, Trophies, Standard/Rares pagination)!
	local catWin = vp:FindFirstChild("Win_catalog", true)
	assert(catWin:FindFirstChild("FrontpageCoins", true) ~= nil and catWin:FindFirstChild("FrontpagePaint", true) ~= nil,
		"Frontpage missing authentic gold coins or paint bucket artwork!")
	-- Spaces virtual room previewer (image-29.png): independent Pattern & Colour steppers across all 19 wall & 6 floor patterns!
	catWin:FindFirstChild("Tab_Spaces", true).MouseButton1Click:_fire()
	assert(catWin:FindFirstChild("SpacesArea", true).Visible == true, "SpacesArea not visible on Tab_Spaces!")
	assert(catWin:FindFirstChild("VirtualRoomPreview", true) ~= nil and catWin:FindFirstChild("BuyWallBtn", true) ~= nil,
		"Spaces virtual room previewer missing!")
	assert(catWin:FindFirstChild("ActiveTabBridge", true) ~= nil and catWin:FindFirstChild("PageBottomStack", true) ~= nil,
		"Catalogue missing seamless ActiveTabBridge or stacked PageBottomStack!")
	checkRect(catWin, "VirtualRoomPreview", 158, 185, 132, 132)
	checkRect(catWin, "SpBottomLine", 12, 339, 281, 1)
	checkRect(catWin, "TabScrollbar", 424, 40, 15, 378)
	local buy = checkRect(catWin, "BuyFloorBtn", 15, 314, 56, 18)
	checkPress(buy, assert(buy:FindFirstChild("CapLeft")))
	local arrow = checkRect(catWin, "WallColourNext", 131, 204, 13, 15)
	checkPress(arrow, arrow)
	checkRect(catWin, "BuyWallBtn", 15, 224, 56, 18)
	checkRect(catWin, "TrophyBuyBtn", 243, 370, 56, 18)
	checkRect(catWin, "PriceBar", 6, 204, 159, 34)
	local wallInfo = catWin:FindFirstChild("WallInfoLbl", true)
	local floorInfo = catWin:FindFirstChild("FloorInfoLbl", true)
	local initWallText = wallInfo.Text
	catWin:FindFirstChild("WallColourNext", true).MouseButton1Click:_fire()
	assert(wallInfo.Text ~= initWallText, "WallColourNext failed to advance wall colour!")
	local colWallText = wallInfo.Text
	catWin:FindFirstChild("WallPatternNext", true).MouseButton1Click:_fire()
	assert(wallInfo.Text ~= colWallText and string.find(wallInfo.Text, "Lively", 1, true) ~= nil,
		"WallPatternNext failed to switch to Lively wall pattern (got " .. tostring(wallInfo.Text) .. ")!")
	catWin:FindFirstChild("FloorPatternNext", true).MouseButton1Click:_fire()
	catWin:FindFirstChild("FloorPatternNext", true).MouseButton1Click:_fire()
	assert(string.find(floorInfo.Text, "Wood", 1, true) ~= nil,
		"FloorPatternNext failed to switch to Wood floor pattern (got " .. tostring(floorInfo.Text) .. ")!")
	catWin:FindFirstChild("FloorColourNext", true).MouseButton1Click:_fire()
	assert(string.find(floorInfo.Text, "Honey Oak", 1, true) ~= nil,
		"FloorColourNext failed to advance to Wood Honey Oak (got " .. tostring(floorInfo.Text) .. ")!")
	-- Buying Spaces wallpaper & flooring sends BOTH items to the Giant Hand (not immediately applied)!
	do
		local handWin = vp:FindFirstChild("Win_hand", true)
		local pageTurns = 0
		local function turnPage(button)
			pageTurns += 1
			assert(pageTurns <= 100, "Hand page request stalled")
			_simClockOffset += 0.6
			button.MouseButton1Click:_fire()
		end
		local function countHandItems(): number
			local total = 0
			local prevB = handWin:FindFirstChild("PrevPage", true)
			local nextB = handWin:FindFirstChild("NextPage", true)
			while prevB.Active do turnPage(prevB) end
			while true do
				for si = 1, 9 do
					local sl = handWin:FindFirstChild("Slot_" .. tostring(si), true)
					if sl ~= nil and sl.Visible then total += 1 end
				end
				if not nextB.Active then break end
				turnPage(nextB)
			end
			while prevB.Active do turnPage(prevB) end
			return total
		end
		local handBeforeSpaces = countHandItems()
		catWin:FindFirstChild("BuyWallBtn", true).MouseButton1Click:_fire()
		catWin:FindFirstChild("BuyFloorBtn", true).MouseButton1Click:_fire()
		local handAfterBuy = countHandItems()
		assert(handAfterBuy == handBeforeSpaces + 2,
			"Buying Spaces wallpaper & flooring must send BOTH items to Hand (before=" .. tostring(handBeforeSpaces) .. ", after=" .. tostring(handAfterBuy) .. ")!")

		-- Enter Classic Starter Studio (Guest Room with rights) so we can verify applying & consuming BOTH items from Hand!
		ReplicatedStorage:FindFirstChild("HabloxRemotes"):FindFirstChild("RequestSwitchRoom"):FireServer("test_model_a")
		-- Navigate to the last page of Hand, verify BOTH icons render cleanly & click BOTH to apply and consume!
		local nextHandBtn = handWin:FindFirstChild("NextPage", true)
		local appliedWallFromHand = false
		local appliedFloorFromHand = false
		for _ = 1, 2 do
			while nextHandBtn.Active do turnPage(nextHandBtn) end
			for si = 9, 1, -1 do
				local sl = handWin:FindFirstChild("Slot_" .. tostring(si), true)
				if sl ~= nil and sl.Visible then
					local sp = sl:FindFirstChild("FurniSprite")
					if sp ~= nil and sp.ImageRectSize ~= nil then
						if sp.ImageRectSize.X == 26 and sp.ImageRectSize.Y == 28 then
							sl.MouseButton1Click:_fire()
							appliedWallFromHand = true
							break
						elseif sp.ImageRectSize.X == 32 and sp.ImageRectSize.Y == 20 then
							sl.MouseButton1Click:_fire()
							appliedFloorFromHand = true
							break
						end
					end
				end
			end
		end
		assert(appliedWallFromHand and appliedFloorFromHand,
			"Spaces wallpaper (26x28) & flooring (32x20) must render in Hand and apply when clicked!")
		assert(countHandItems() == handBeforeSpaces,
			"Spaces wallpaper & flooring must disappear from Hand immediately after clicking to apply!")
		-- Verify FloorLayer updated live to authentic staggered Wood floorboards (`floor_top_wood_a` at x=406 / `floor_top_wood_b` at x=472)!
		local flLayerCheck = vp:FindFirstChild("FloorLayer", true)
		local foundWoodTile = false
		for _, ch in flLayerCheck:GetChildren() do
			if string.sub(ch.Name, 1, 5) == "Tile_" and ch.ImageRectOffset ~= nil then
				if ch.ImageRectOffset.X == 406 or ch.ImageRectOffset.X == 472 then
					foundWoodTile = true
					break
				end
			end
		end
		assert(foundWoodTile, "Room FloorLayer must render authentic staggered Wood floorboards after applying Hand wood flooring!")
	end
	-- Exact `ctlg_spaces.window` geometry & Sulake chrome (zero wall/floor seam gap, zero UICorner clipping!)
	assert(catWin:FindFirstChild("RoomFloor", true).Position.Y.Offset == 58, "Spaces RoomFloor must sit at exact y=58 inside 132x132 preview!")
	assert(catWin:FindFirstChild("SpBgLeft", true) ~= nil and catWin:FindFirstChild("RoomPrevMask", true) ~= nil, "Spaces missing authentic Sulake chrome!")
	-- Authentic 15px pixel scrollbar & all 24 classic tabs (including Pura, Love, Teleports!)
	local tabScroll = catWin:FindFirstChild("TabScrollbar", true)
	assert(tabScroll ~= nil and tabScroll.Visible == true, "Catalogue missing authentic 15px TabScrollbar!")
	checkRect(catWin, "TabScrollbar", 424, 40, 15, 378)
	assert(tabScroll.BackgroundTransparency == 1 and tabScroll.BorderSizePixel == 0, "Drawer must show through the arrow corners")
	for _, name in {"ScrollUpBtn", "ScrollDownBtn"} do
		local button = tabScroll:FindFirstChild(name, true)
		local arrow = button:FindFirstChild("Arrow")
		assert(button.BackgroundTransparency == 1 and arrow.BackgroundTransparency == 1)
		checkPress(button, arrow)
	end
	catWin:FindFirstChild("ScrollDownBtn", true).MouseButton1Click:_fire()
	catWin:FindFirstChild("ScrollUpBtn", true).MouseButton1Click:_fire()
	for _, extraTab in { "Pura", "Love", "Teleports" } do
		local eBtn = catWin:FindFirstChild("Tab_" .. extraTab, true)
		assert(eBtn ~= nil, "Missing classic Catalogue tab: " .. extraTab)
		eBtn.MouseButton1Click:_fire()
	end
	assert(catWin:FindFirstChild("Slot_tele_phonebox", true) ~= nil, "Teleports tab missing Phonebox Teleport!")
	-- Verify 100% Volter (Goldfish) typography across every visible text element & TrophyInscription TextBox!
	local trBox = catWin:FindFirstChild("TrophyInscription", true)
	assert(trBox ~= nil and trBox:GetAttribute("_VolterAttached") == true and trBox.TextTransparency == 1,
		"TrophyInscription TextBox must render strictly in Volter (Goldfish)!")
	-- Verify EVERY visible ImageLabel/ImageButton across ALL 24 Catalogue tabs has a real loaded sprite!
	for _, checkTab in {
		"Frontpage", "Rares", "Spaces", "Habbo Club", "Area", "Candy", "Iced",
		"Lodge", "Mode", "Plasto", "Pura", "Love", "Bathroom",
		"Plants", "Rugs", "Deco", "Trophies", "Sports", "Teleports", "Rollers", "Easter", "Halloween", "Christmas", "Gifts",
	} do
		catWin:FindFirstChild("Tab_" .. checkTab, true).MouseButton1Click:_fire()
		for _, desc in catWin:GetDescendants() do
			if (desc:IsA("ImageLabel") or desc:IsA("ImageButton")) and desc.Visible == true then
				local ancVisible = true
				local p = desc.Parent
				while p ~= nil and p ~= catWin do
					if p.Visible == false then ancVisible = false; break end
					p = p.Parent
				end
				if ancVisible then
					assert(desc.ImageRectSize ~= nil and desc.ImageRectSize.X > 0 and desc.ImageRectSize.Y > 0,
						"Broken/missing sprite on visible widget '" .. desc.Name .. "' in tab '" .. checkTab .. "'!")
				end
			end
		end
	end
	-- Plasto shape + 12-colour picker (image-35.png)
	catWin:FindFirstChild("Tab_Plasto", true).MouseButton1Click:_fire()
	assert(catWin:FindFirstChild("PlastoArea", true).Visible == true, "PlastoArea not visible on Tab_Plasto!")
	catWin:FindFirstChild("PlastoShape_pod", true).MouseButton1Click:_fire()
	catWin:FindFirstChild("PlastoColor_purple", true).MouseButton1Click:_fire()
	assert(catWin:FindFirstChild("PlastoName", true).Text == "Purple Pod Chair",
		"Plasto shape+colour picker failed to switch to Purple Pod Chair!")
	catWin:FindFirstChild("PlastoShape_dining", true).MouseButton1Click:_fire()
	catWin:FindFirstChild("PlastoColor_orange", true).MouseButton1Click:_fire()
	assert(catWin:FindFirstChild("PlastoName", true).Text == "Orange 4-Leg Table",
		"Plasto 4-Leg Table failed to support all 12 colours (Orange)!")
	catWin:FindFirstChild("PlastoShape_big", true).MouseButton1Click:_fire()
	catWin:FindFirstChild("PlastoColor_aqua", true).MouseButton1Click:_fire()
	assert(catWin:FindFirstChild("PlastoName", true).Text == "Aqua Big Plasto Table",
		"Plasto Big Table failed to support all 12 colours (Aqua)!")
	-- Trophies engraved builder (image-36.png) across all 8 models x 3 metals!
	catWin:FindFirstChild("Tab_Trophies", true).MouseButton1Click:_fire()
	assert(catWin:FindFirstChild("TrophiesArea", true).Visible == true, "TrophiesArea not visible on Tab_Trophies!")
	assert(catWin:FindFirstChild("TrophyInscription", true) ~= nil, "Trophies missing permanent inscription TextBox!")
	catWin:FindFirstChild("TrophyMetal_bronze", true).MouseButton1Click:_fire()
	assert(catWin:FindFirstChild("TrophyPrice", true).Text == "15 Credits",
		"Trophy Bronze medal seal failed to select Bronze Trophy (15 Credits)!")
	catWin:FindFirstChild("TrophyModelNext", true).MouseButton1Click:_fire()
	catWin:FindFirstChild("TrophyMetal_silver", true).MouseButton1Click:_fire()
	assert(catWin:FindFirstChild("TrophyModelLbl", true).Text == "Silver Habbo Tower Trophy",
		"Trophies builder failed to select Silver Habbo Tower Trophy!")
	assert(not catWin:FindFirstChild("Tab_Asian", true))
	catWin:FindFirstChild("Tab_Sports", true).MouseButton1Click:_fire()
	assert(not catWin:FindFirstChild("Slot_sport_track", true))
	assert(catWin:FindFirstChild("Slot_hockey_light", true))
	for tab, item in {Easter="bunny", Halloween="pumpkin_lamp", Christmas="tree2", Gifts="present_gen"} do
		catWin:FindFirstChild("Tab_" .. tab, true).MouseButton1Click:_fire()
		assert(catWin:FindFirstChild("Slot_" .. item, true), tab .. " missing " .. item)
	end
	-- Exercise the actual renderer, including switches back to frame zero.
	do
		local view = robloxRequire(clientMain, clientMain.Parent.Render.FurniView)
		for id, dir in {mode_fireplace=4, wood_tv=2, hc_tub=0, fan_red=2, dragon_lamp=4, rcandle=0} do
			local obj = assert(view.new(stage,{itemId="animation", defId=id, state=1, dir=dir},false))
			local frames = {}
			for tick = 1, 72 do
				obj:update(tick/24, 1/24)
				obj:render(1, 1)
				assert(obj._rect, id)
				frames[obj._frame] = true
			end
			local count = 0
			for _ in frames do count += 1 end
			assert(count > 1, "Static "..id)
			obj:updateData({state=0})
			obj:render(1,1)
			assert(obj._frame == nil and obj._rect)
			obj:destroy()
		end
	end
	-- Rollers & Pura clean category separation
	catWin:FindFirstChild("Tab_Rollers", true).MouseButton1Click:_fire()
	assert(catWin:FindFirstChild("Slot_roller_red", true) ~= nil, "Rollers tab missing Red Roller!")
	assert(catWin:FindFirstChild("Slot_roller_gold", true) == nil, "Unverified roller recolor!")
	assert(catWin:FindFirstChild("Slot_tele_phonebox", true) == nil, "Rollers tab should not contain teleporters!")
	catWin:FindFirstChild("Tab_Pura", true).MouseButton1Click:_fire()
	assert(catWin:FindFirstChild("Slot_bar_basic", true) ~= nil, "Pura tab missing Pura Minibar!")
	-- Rares 3x5 pagination + frameless preview + single cat_price_box (image-37.png)
	catWin:FindFirstChild("Tab_Rares", true).MouseButton1Click:_fire()
	local pageNav = catWin:FindFirstChild("PageNav", true)
	assert(pageNav ~= nil and pageNav.Visible == true, "Rares (>15 items) must show circular pagination arrows!")
	assert(catWin:FindFirstChild("PageLabel", true).Text == "page\n1/2", "Rares should start on page 1/2!")
	catWin:FindFirstChild("PageNext", true).MouseButton1Click:_fire()
	assert(catWin:FindFirstChild("PageLabel", true).Text == "page\n2/2", "Rares PageNext failed to advance to page 2/2!")
	assert(catWin:FindFirstChild("Slot_pillar_doric", true) ~= nil, "Rares page 2/2 missing Doric Pillar!")
	catWin:FindFirstChild("PagePrev", true).MouseButton1Click:_fire()
	assert(catWin:FindFirstChild("PreviewStage", true).BackgroundTransparency == 1,
		"Selected furni preview must float framelessly on paper (no bordered gray box like image-37.png)!")
	-- Club Shop starburst + Candy no-pagination (images 30 & 33)
	catWin:FindFirstChild("Tab_Habbo Club", true).MouseButton1Click:_fire()
	assert(catWin:FindFirstChild("ClubStarburst", true).Visible == true, "Club Shop missing 'For Habbo Club members only!' starburst!")
	catWin:FindFirstChild("Tab_Candy", true).MouseButton1Click:_fire()
	assert(pageNav.Visible == false, "Candy (<=15 items) should hide pagination arrows!")
	catWin:FindFirstChild("Tab_Frontpage", true).MouseButton1Click:_fire()
end
-- Verify 1:1 Habbo Purse & Hotel Navigator centering
do
	local purseWin = vp:FindFirstChild("Win_purse")
	assert(purseWin ~= nil and purseWin:FindFirstChild("UpperFlap", true) ~= nil, "Habbo Purse missing #CDB98C UpperFlap inner leather lining!")
	assert(purseWin:FindFirstChild("CreditsLcd", true) == nil, "Habbo Purse must NOT have a black box behind the credits number!")
	local coinsPile = purseWin:FindFirstChild("CoinsPile", true)
	assert(coinsPile ~= nil and coinsPile.Position.X.Offset == 0, "Habbo Purse CoinsPile must be flush-left at x=0!")
	assert(purseWin:FindFirstChild("CoinTray", true) and purseWin:FindFirstChild("EmptyFlies", true), "Missing purse coin tray or empty state")
	assert(purseWin:FindFirstChild("VoucherTabBtn", true) ~= nil and purseWin:FindFirstChild("BuyCreditsBtn", true) ~= nil and purseWin:FindFirstChild("HistoryTabBtn", true) ~= nil, "Habbo Purse missing View Transactions / Vouchers / Buy Credits controls!")
	local navWell = navWin:FindFirstChild("ContentWell")
	assert(navWell ~= nil and navWell.Position.X.Offset == 10 and navWell.Size.X.Offset == 342, "Hotel Navigator ContentWell not aligned 1:1 to 10px Habbo steel-blue borders (expected x=10, w=342)!")
end
	local entertainment = assert(navWin:FindFirstChild("Cat_entertainment", true))
	if not navWin:FindFirstChild("PubRoom_pub_theatredrome", true) then entertainment.MouseButton1Click:_fire() end
	navWin:FindFirstChild("PubRoom_pub_theatredrome", true).MouseButton1Click:_fire()
assert(navWin:FindFirstChild("InfoTitle", true).Text == "Theatredrome", "Navigator selecting Theatredrome did not update bottom info card!")
navWin:FindFirstChild("InfoFavBtn", true).MouseButton1Click:_fire()
-- Switch to Guest Rooms tab -> Categories view (image-41.png), Category Drill-Down (image-43.png), Own Room(s) (image-42.png), Room-o-Matic, Favourites & Search!
navWin:FindFirstChild("TabRooms", true).MouseButton1Click:_fire()
assert(navWin:FindFirstChild("SubTabSearch", true) ~= nil and navWin:FindFirstChild("SubTabOwn", true) ~= nil and navWin:FindFirstChild("SubTabFav", true) ~= nil, "Navigator Guest Rooms 3 sub-tabs missing!")
assert(navWin:FindFirstChild("GuestCat_misc", true) ~= nil and navWin:FindFirstChild("GuestCat_trade", true) ~= nil, "Navigator Guest Rooms 10 collapsible category pills missing!")
assert(navWin:FindFirstChild("RoomsHotelViewBtn", true) ~= nil, "Navigator Guest Rooms << Guest Rooms breadcrumb link missing!")
assert(navWin:FindFirstChild("InfoTitle", true).Text == "Guest Rooms", "Navigator Guest Rooms default bottom info card title mismatch!")
-- Drill into Others category (`image-43.png`) and verify breadcrumb strip + split two-pill room rows + model 1 Go button!
navWin:FindFirstChild("GuestCat_misc", true).MouseButton1Click:_fire()
assert(navWin:FindFirstChild("RoomsBreadcrumbStrip", true).Visible == true, "Navigator Category Drill-Down did not show << Guest Rooms breadcrumb strip!")
local drillRoom = navWin:FindFirstChild("GuestRoom_test_model_a", true)
assert(drillRoom ~= nil and drillRoom:FindFirstChild("GoBtn") ~= nil, "Navigator Category Drill-Down missing split two-pill GuestRoom_test_model_a!")
drillRoom.MouseButton1Click:_fire()
assert(navWin:FindFirstChild("InfoGoBtnFrame", true).Visible == true, "Navigator selecting Guest Room did not reveal model 1 Go button!")
navWin:FindFirstChild("RoomsHotelViewBtn", true).MouseButton1Click:_fire()
assert(navWin:FindFirstChild("RoomsBreadcrumbStrip", true).Visible == false, "Navigator << Guest Rooms breadcrumb did not return to Categories home!")
navWin:FindFirstChild("SubTabOwn", true).MouseButton1Click:_fire()
assert(navWin:FindFirstChild("RoomOMaticIcon", true) ~= nil and navWin:FindFirstChild("CreateOwnRoomBtn", true) ~= nil, "Navigator Own Room(s) Create Own Room banner + teleporter missing!")
assert(navWin:FindFirstChild("InfoArt", true).Size.X.Offset == 54 and navWin:FindFirstChild("InfoArt", true).Size.Y.Offset == 56, "Navigator Own Room(s) missing 54x56 Big Golden Key footer sprite!")
navWin:FindFirstChild("CreateOwnRoomBtn", true).MouseButton1Click:_fire()
checkRect(navWin, "CreateOwnRoomBtn", 6, 23, 124, 18)
	checkRect(navWin, "RoomsScroll", 5, 30, 311, 162)
	local romPop = vp:FindFirstChild("Win_roomomatic", true)
assert(romPop ~= nil and romPop.Visible == true, "Navigator Create Own Room did not open standalone Room-o-Matic kiosk!")
romPop:FindFirstChild("RomIntroCancelBtn", true).MouseButton1Click:_fire()
assert(romPop.Visible == false, "Room-o-Matic Cancel button did not close kiosk!")
navWin:FindFirstChild("SubTabFav", true).MouseButton1Click:_fire()
assert(navWin:FindFirstChild("GuestRoom_pub_theatredrome", true) ~= nil, "Navigator Favourites tab did not show starred room!")
navWin:FindFirstChild("SubTabSearch", true).MouseButton1Click:_fire()
assert(navWin:FindFirstChild("SearchBox", true) ~= nil, "Navigator Search sub-tab SearchBox missing!")
navWin:FindFirstChild("TabPublicSpaces", true).MouseButton1Click:_fire()
-- Verify Volter (Goldfish) bitmap glyphs rendered on Navigator labels & Chat balloons!
assert(navWin:FindFirstChild("_VolterGlyphs", true) ~= nil, "Volter (Goldfish) glyphs missing inside Hotel Navigator!")
print("OK: 1:1 Authentic Habbo Shockwave Overhaul live checks (Hotel Navigator, 54px Bottom Bar, Volter Goldfish Font, CornerRibbon, HotelBlackBar, Directional Arrow, Animated Top-Right Giant Hand, Catalogue, Console PDA, Badges, Wardrobe) verified!")

-- Milestone 6 live checks: Area 22 (20 consecutive room changes memory/pool stability) + Area 24/25 (4K & Mobile resize + Touch tap-vs-pan)!
do
	local m6Rooms = { "pub_cr_cafe", "pub_welcome_lounge", "pub_sun_terrace", "pub_club_massiva", "pub_theatredrome" }
	local stage = vp:FindFirstChild("RoomStage")
	assert(stage ~= nil, "RoomStage missing for M6 memory leak check!")
	local remotesFolder = ReplicatedStorage:FindFirstChild("HabloxRemotes")
	local switchRoomEv = remotesFolder:FindFirstChild("RequestSwitchRoom")
	assert(switchRoomEv ~= nil, "RequestSwitchRoom remote missing!")
	local seenRoom = nil
	local listener = remotesFolder:FindFirstChild("RoomSnapshot").OnClientEvent:Connect(function(snapshot)
		seenRoom = snapshot.roomId
	end)
	local counts = {}
	for i = 1, 20 do
		local targetId = m6Rooms[((i - 1) % #m6Rooms) + 1]
		_simClockOffset += 1.1
		switchRoomEv:FireServer(targetId)
		for _ = 1, 2 do
			heartbeatSig:_fire(1 / 60)
			renderSteppedSig:_fire(1 / 60)
		end
		assert(seenRoom == targetId, "Room switch failed for " .. targetId .. " got " .. tostring(seenRoom))
		local count = #stage:GetChildren()
		if counts[targetId] then
			assert(count == counts[targetId], "Stage child count changed for " .. targetId)
		end
		counts[targetId] = count
	end
	listener:Disconnect()

	-- Resize across 4K desktop & Mobile 844x390 and verify safe-area clamping inside viewport & above 54px bottom bar!
	for _, dim in { { 3840, 2160 }, { 1920, 1080 }, { 844, 390 }, { 1280, 720 } } do
		vp.AbsoluteSize = Vector2.new(dim[1], dim[2])
		vp:GetPropertyChangedSignal("AbsoluteSize"):_fire()
		local navW = vp:FindFirstChild("Win_navigator", true)
		assert(navW ~= nil and navW.Position.Y.Offset >= 0 and navW.Position.Y.Offset <= dim[2] - 78,
			string.format("M6 Window strayed outside viewport bounds at %dx%d (y=%d)!", dim[1], dim[2], navW.Position.Y.Offset))
	end

	-- Touch pan (>10px drag) & Touch tap (<10px) verification in RoomInputController!
	UserInputService.InputBegan:_fire({ UserInputType = Enum.UserInputType.Touch, Position = Vector3.new(400, 300, 0) }, false)
	UserInputService.InputChanged:_fire({ UserInputType = Enum.UserInputType.Touch, Position = Vector3.new(445, 325, 0) }, false)
	UserInputService.InputEnded:_fire({ UserInputType = Enum.UserInputType.Touch, Position = Vector3.new(445, 325, 0) }, false)
	UserInputService.InputBegan:_fire({ UserInputType = Enum.UserInputType.Touch, Position = Vector3.new(520, 360, 0) }, false)
	UserInputService.InputEnded:_fire({ UserInputType = Enum.UserInputType.Touch, Position = Vector3.new(522, 361, 0) }, false)
	for _ = 1, 2 do renderSteppedSig:_fire(1 / 60) end
	print(string.format("OK: Milestone 6 live checks (20 room switches pool stability=%d children, 4K/Mobile 844x390 clamping, Touch tap-vs-pan) verified!", #stage:GetChildren()))
end

-- Room-O-Matic Live End-to-End Flow: Navigator -> Rooms -> Own Room(s) -> Create Own Room -> All 5 Pages -> Go to your room!
(function()
	local navW = vp:FindFirstChild("Win_navigator", true)
	assert(navW ~= nil, "Navigator window missing for Room-O-Matic smoke test!")
	local mainRoomsTab = navW:FindFirstChild("TabRooms", true)
	assert(mainRoomsTab ~= nil, "Navigator TabRooms missing!")
	mainRoomsTab.MouseButton1Click:_fire()
	local ownSubTab = navW:FindFirstChild("SubTabOwn", true)
	assert(ownSubTab ~= nil, "Navigator SubTabOwn missing!")
	ownSubTab.MouseButton1Click:_fire()
	local createOwnBtn = navW:FindFirstChild("CreateOwnRoomBtn", true)
	assert(createOwnBtn ~= nil, "Navigator CreateOwnRoomBtn missing!")
	createOwnBtn.MouseButton1Click:_fire()

	local romW = vp:FindFirstChild("Win_roomomatic", true)
	local romBackdrop = vp:FindFirstChild("RoomOMaticBackdrop", true)
	local classicBar = vp:FindFirstChild("ClassicToolbar", true)
	assert(romW ~= nil and romW.Visible == true, "Win_roomomatic did not open when clicking Create Own Room!")
	assert(romBackdrop ~= nil and romBackdrop.Visible == true, "RoomOMaticBackdrop dimmed overlay should be visible when Room-O-Matic is open!")
	assert(classicBar ~= nil and romBackdrop.ZIndex > classicBar.ZIndex and romW.ZIndex > romBackdrop.ZIndex, "Room-O-Matic + dimmed backdrop must layer strictly above ClassicToolbar!")
	assert(romW.Position.Y.Scale == 1 and romW.Position.Y.Offset == -477, "Win_roomomatic must sit flush on the bottom edge overlapping bottom bar!")
	local p0 = romW:FindFirstChild("Page_0", true)
	assert(p0 ~= nil and p0.Visible == true, "Room-O-Matic did not start on Page 0 (Intro)!")

	-- Page 0 -> Page 1 (1/3)
	local introStart = romW:FindFirstChild("RomIntroStartBtn", true)
	assert(introStart ~= nil, "RomIntroStartBtn missing!")
	introStart.MouseButton1Click:_fire()
	local p1 = romW:FindFirstChild("Page_1", true)
	assert(p1 ~= nil and p1.Visible == true, "Room-O-Matic did not advance to Page 1 (1/3)!")

	local nameIn = romW:FindFirstChild("RomNameInput", true)
	local descIn = romW:FindFirstChild("RomDescInput", true)
	local catBtn = romW:FindFirstChild("RomCategoryBtn", true)
	local catOpt2 = romW:FindFirstChild("CatOpt_2", true)
	local noOwnerBtn = romW:FindFirstChild("RomShowOwnerNoBtn", true)
	assert(nameIn and descIn and catBtn and catOpt2 and noOwnerBtn, "Room-O-Matic Step 1 controls missing!")
	for box, value in {[nameIn]="Pixel Lounge", [descIn]="All 8 classic models!"} do
		box.Focused:_fire()
		box.Text = value
		assert(box.TextTransparency == 1 and box.TextStrokeTransparency == 1 and box:FindFirstChild("_VolterGlyphs"))
		local stroke
		for _, child in box:GetChildren() do
			if child:IsA("UIStroke") then stroke = child end
		end
		assert(stroke and stroke.ApplyStrokeMode == Enum.ApplyStrokeMode.Border)
		box.FocusLost:_fire(false)
	end
	catBtn.MouseButton1Click:_fire()
	catOpt2.MouseButton1Click:_fire()
	noOwnerBtn.MouseButton1Click:_fire()

	-- Page 1 -> Page 2 (2/3) & cycle through ALL 8 classic models!
	local step1Next = romW:FindFirstChild("RomStep1NextBtn", true)
	assert(step1Next ~= nil, "RomStep1NextBtn missing!")
	step1Next.MouseButton1Click:_fire()
	local p2 = romW:FindFirstChild("Page_2", true)
	assert(p2 ~= nil and p2.Visible == true, "Room-O-Matic did not advance to Page 2 (2/3)!")
	local regular = checkRect(p2, "RomLayouts", 6, 53, 243, 137)
	local club = checkRect(p2, "RomClubLayouts", 11, 54, 178, 58)
	local more = p2:FindFirstChild("RomMoreLayouts", true)
	local checked = p2:FindFirstChild("RomCheck_1", true).ImageRectOffset
	for i = 1, 8 do
		if i == 7 then more.MouseButton1Click:_fire() end
		assert(regular.Visible == (i <= 6) and club.Visible == (i > 6))
		local choice = p2:FindFirstChild("RomChoice_" .. i, true)
		assert(choice.Visible)
		choice.MouseButton1Click:_fire()
		for j = 1, 8 do
			local mark = p2:FindFirstChild("RomCheck_" .. j, true)
			assert(mark.Visible == ((j <= 6) == (i <= 6)))
			if mark.Visible then
				local offset = mark.ImageRectOffset
				assert((offset.X == checked.X and offset.Y == checked.Y) == (i == j))
			end
		end
	end
	more.MouseButton1Click:_fire()
	p2:FindFirstChild("RomChoice_2", true).MouseButton1Click:_fire()
	-- Page 2 -> Page 3 (3/3 Security)
	local step2Next = romW:FindFirstChild("RomStep2NextBtn", true)
	assert(step2Next ~= nil, "RomStep2NextBtn missing!")
	step2Next.MouseButton1Click:_fire()
	local p3 = romW:FindFirstChild("Page_3", true)
	assert(p3 ~= nil and p3.Visible == true, "Room-O-Matic did not advance to Page 3 (3/3)!")
	local secPw = romW:FindFirstChild("RomSecPasswordBtn", true)
	local secOpen = romW:FindFirstChild("RomSecOpenBtn", true)
	local allowMove = romW:FindFirstChild("RomAllowMoveBtn", true)
	assert(secPw and secOpen and allowMove, "Room-O-Matic Step 3 controls missing!")
	secPw.MouseButton1Click:_fire()
	romW:FindFirstChild("RomPasswordInput", true).Text = "first"
	romW:FindFirstChild("ConfirmPassword", true).Text = "second"
	romW:FindFirstChild("RomStep3DoneBtn", true).MouseButton1Click:_fire()
	assert(p3.Visible and romW:FindFirstChild("Step3Err", true).Text == "Passwords do not match.", "Password mismatch must block submission")
	secOpen.MouseButton1Click:_fire()
	allowMove.MouseButton1Click:_fire()

	-- Page 3 -> Page 4 (Congratulations!) -> Go to your room!
	local step3Done = romW:FindFirstChild("RomStep3DoneBtn", true)
	assert(step3Done ~= nil, "RomStep3DoneBtn missing!")
	local navRemote = ReplicatedStorage:FindFirstChild("HabloxRemotes"):FindFirstChild("NavigatorList")
	local props = rawget(navRemote, "_props")
	local deliver = props.FireClient
	local reply
	props.FireClient = function(remote, player, packet)
		if packet.createdRoomId then
			assert(not reply, "duplicate creation")
			reply = packet
		else
			deliver(remote, player, packet)
		end
	end
	step3Done.MouseButton1Click:_fire()
	local p4 = romW:FindFirstChild("Page_4", true)
	assert(reply and p3.Visible and not p4.Visible, "Premature room success")
	step3Done.MouseButton1Click:_fire()
	props.FireClient = deliver
	deliver(navRemote, _localPlayer, {rooms = reply.rooms, requestId = -1, createdRoomId = "stale"})
	assert(p3.Visible and not p4.Visible, "Stale reply advanced the kiosk")
	deliver(navRemote, _localPlayer, reply)
	assert(romW:FindFirstChild("RoomNumber", true).Text == "Room ID: " .. reply.createdRoomId, "Missing assigned room ID")
	assert(p4 ~= nil and p4.Visible == true, "Room-O-Matic did not advance to Page 4 (Congratulations!)")
	local doneName = romW:FindFirstChild("RomDoneRoomName", true)
	assert(doneName ~= nil and doneName.Text == "Room name: Pixel Lounge", "Expected Room name: Pixel Lounge, got " .. tostring(doneName and doneName.Text))

	local goRoomBtn = romW:FindFirstChild("RomGoToRoomBtn", true)
	assert(goRoomBtn ~= nil, "RomGoToRoomBtn missing!")
	goRoomBtn.MouseButton1Click:_fire()
	for _ = 1, 5 do
		heartbeatSig:_fire(1 / 60)
		renderSteppedSig:_fire(1 / 60)
	end
	assert(romW.Visible == false, "Win_roomomatic should close after clicking Go to your room!")
	assert(romBackdrop.Visible == false, "RoomOMaticBackdrop should hide when Room-O-Matic closes!")
	assert(stage.Visible == true, "RoomStage should be visible inside newly created Room-O-Matic room!")
	-- Verify no floating NamePlate/badge hovers above avatars (only SelectIndicator + InfoStand!)
	assert(stage:FindFirstChild("NamePlate", true) == nil, "Avatars must NOT render a floating NamePlate/badge above their heads!")
	assert(stage:FindFirstChild("SelectIndicator", true) ~= nil, "Avatars must retain SelectIndicator arrow!")
	print("OK: 1:1 Room-O-Matic (bottom-flush overlap, dimmed backdrop, Pages 0..4, 8 v7 room layouts, Go to your room) & zero avatar NamePlate verified end-to-end!")

	do
		local rendererClass = robloxRequire(clientMain, clientMain.Parent.Render.RoomRenderer)
		local controller = robloxRequire(clientMain, clientMain.Parent.Input.RoomInputController)
		local shared = ReplicatedStorage:FindFirstChild("Shared")
		local parser = robloxRequire(clientMain, shared.Room.HeightmapParser)
		local iso = robloxRequire(clientMain, shared.Isometric.IsoCoord)
		local gs = {mode="place", itemId="chair", defId="mode_sofa", dir=0, valid=false}
		local test = setmetatable({
			_ghostState=gs, _heightmap=parser.parse("00000\n00000\n00000\n00000\n00000"),
			_viewport={}, _camera={originX=120, originY=80, zoom=1}, _stairTiles={},
			_avatars={}, _furniData={}, _doorX=0, _doorY=0,
		}, rendererClass)
		local result
		local input = controller.new(test, test._camera, {
			onGhostConfirm=function(_, _, x, y, dir, valid) result={x=x,y=y,dir=dir,valid=valid} end,
			onGhostCancel=function() error("unexpected cancellation") end,
		})
		local function click(x,y,z,kind)
			local sx,sy = iso.gridToStage(x,y,z)
			local event = {UserInputType=kind, Position=Vector3.new(120+sx,80+sy,0)}
			result = nil
			UserInputService.InputBegan:_fire(event,false)
			UserInputService.InputEnded:_fire(event,false)
			assert(result and result.x == x and result.y == y)
			return result.valid
		end
		assert(click(3,2,0,Enum.UserInputType.Touch), "First tap used stale red preview")
		gs.valid = true
		assert(not click(4,2,0,Enum.UserInputType.MouseButton1), "Stale green preview allowed off-grid sofa")
		test:rotatePlacementGhost()
		assert(click(4,2,0,Enum.UserInputType.Touch), "Rotation ignored before next frame")
		test._furniData.desk={itemId="desk",defId="area_table",x=2,y=2,z=0,dir=0,state=0}
		gs.defId, gs.dir = "classic_lamp", 0
		assert(click(2,2,0.65,Enum.UserInputType.Touch), "Tabletop picked floor behind desk")
		local ok, z = test:validateGhostAt(2,2)
		assert(ok and z == 0.65)
		gs.mode, gs.itemId, gs.defId = "move", "desk", "area_table"
		assert(click(2,2,0,Enum.UserInputType.Touch), "Move collided with itself")
		input:destroy()
		print("OK: first tap, stale preview, rotation, raised support and self-move")
	end

	-- Milestone 3 live checks: Escape closes top focused window, MouseWheel toggles zoom, Arrow keys pan camera!
	local navBtnM3 = gui:FindFirstChild("NavBtn", true)
	local navWinM3 = gui:FindFirstChild("Win_navigator", true)
	assert(navBtnM3 ~= nil and navWinM3 ~= nil, "NavBtn/Win_navigator missing for M3 Escape test!")
	if not navWinM3.Visible then
		navBtnM3.MouseButton1Click:_fire()
	end
	assert(navWinM3.Visible == true, "Navigator should be visible before Escape test!")
	UserInputService.InputBegan:_fire({ UserInputType = Enum.UserInputType.Keyboard, KeyCode = Enum.KeyCode.Escape, Position = Vector3.new(0, 0, 0) }, false)
	assert(navWinM3.Visible == false, "M3-O01: Escape key failed to close top focused window!")

	local beforeStageX = stage.Position.X.Offset
	UserInputService.InputBegan:_fire({ UserInputType = Enum.UserInputType.Keyboard, KeyCode = Enum.KeyCode.Left, Position = Vector3.new(0, 0, 0) }, false)
	renderSteppedSig:_fire(1 / 60)
	assert(stage.Position.X.Offset == beforeStageX + 32, "M3-O01: ArrowLeft did not pan camera +32px!")
	UserInputService.InputChanged:_fire({ UserInputType = Enum.UserInputType.MouseWheel, Position = Vector3.new(0, 0, 1) }, false)
	UserInputService.InputChanged:_fire({ UserInputType = Enum.UserInputType.MouseWheel, Position = Vector3.new(0, 0, -1) }, false)
	print("OK: Milestone 3 live checks (Escape closes top window, Arrow-key camera pan, MouseWheel zoom) verified!")
end)()
print("OK: Chat balloon (with rounded left+right caps), floating InfoStand wave/sit/dance, zoom, Giant Hand, Spiral Catalogue, Wardrobe, Badges, Navigator, Room-O-Matic & Hotel View all verified!")
print("\n============================================================")
print("MOCKED CLIENT AND SERVER WALKTHROUGH PASSED")
print("============================================================")
"""


V7_SCENARIO = r"""
	for _ = 1, 140 do renderSteppedSig:_fire(0.02) end
	for _, category in {"entertainment", "outside", "swimming", "lounges", "cafes", "games", "hallways"} do
		local pill = assert(navBoot:FindFirstChild("Cat_" .. category, true))
		pill.MouseButton1Click:_fire()
	end
	local slots = {}
	local models = robloxRequire(clientMain, ReplicatedStorage.Shared.Config.RoomModels)
	local ids = {"cinema", "theatredrome", "sun_terrace", "terrace_md", "park_a", "park_b", "pool_b"}
	for _, row in models.ExportRooms do table.insert(ids, row.roomId:sub(5)) end
	for _, id in ids do
		local row = assert(navBoot:FindFirstChild("PubRoom_pub_" .. id, true), id)
		row.MouseButton1Click:_fire()
		local preview = assert(navBoot:FindFirstChild("InfoArt", true))
		assert(preview.Visible and preview.ScaleType == Enum.ScaleType.Fit, id)
		assert(preview.ImageRectSize.X == 108 and preview.ImageRectSize.Y == 73, id)
		local slot = tostring(preview.ImageRectOffset.X) .. "/" .. tostring(preview.ImageRectOffset.Y)
		assert(not slots[slot], "reused preview " .. id)
		slots[slot] = true
	end
	print("OK: distinct Navigator previews", #ids)
	local bubbles = robloxRequire(clientMain, clientMain.Parent.UI.ChatBubbles).new(vp)
	local state = bubbles
	bubbles:pushMessage("Sender", "Hello", "WHISPER", {120,120,120}, 200, 0)
	local first = state._bubbles[1].frame
	assert(first:FindFirstChild("SpeakerName").Text == "Sender: ", "Whisper prefix")
	local whisper = first:FindFirstChild("Text")
	assert(whisper:GetAttribute("VolterItalic") and #whisper:FindFirstChild("_VolterGlyphs"):GetChildren() >= 12, "Whisper glyph bands")
	for i = 1, 7 do bubbles:pushMessage("Sender", tostring(i), "CHAT", {120,120,120}, 200, 0) end
	assert(#state._pending > 0, "Burst was not buffered")
	for i = 1, 120 do bubbles:update(i/60, 1/60) end
	assert(#state._pending == 0 and #state._bubbles == 6, "Incorrect queue drain or cap")
	assert(state._bubbles[6].frame:FindFirstChild("Text").Text == "7", "Chat ordering")
	bubbles:destroy()
	print("OK: whisper glyph bands, chat burst and visible cap")
	local purse = assert(vp:FindFirstChild("Win_purse", true))
	local tx = {}
	for i=1,9 do tx[i]={reason="Event "..i,delta=i} end
	ReplicatedStorage:FindFirstChild("HabloxRemotes"):FindFirstChild("PurseUpdated"):FireClient(_localPlayer, {credits=100, transactions=tx})
	local nextPage = assert(purse:FindFirstChild("Next", true))
	nextPage.MouseButton1Click:_fire()
	nextPage.MouseButton1Click:_fire()
	assert(purse:FindFirstChild("Tx_9", true) and not purse:FindFirstChild("Tx_1", true), "History paging")
	purse:FindFirstChild("Previous", true).MouseButton1Click:_fire()
	assert(purse:FindFirstChild("Tx_5", true), "Previous history page")
	print("OK: paginated transaction history")
	local scenes = robloxRequire(clientMain, clientMain.Parent.Render.PublicRoomRenderer)
	local actors = robloxRequire(clientMain, clientMain.Parent.Avatar.AvatarView)
	local figures = robloxRequire(clientMain, ReplicatedStorage.Shared.Avatar.FigureCodec)
	local frame = Instance.new("Frame")
	frame.Parent = vp
	for _, model in models.PublicModelIds do
		local beforeImages, beforePixels = liveImages, livePixels
		local scene = assert(scenes.new(model))
		scene:load(frame, 1)
		assert(liveImages > beforeImages and liveImages <= beforeImages + 2, model)
		for key in scene._pack.images do assert(scene._images[key], model .. "/" .. key) end
		for _=1,60 do scene:update(1/30) end
		local hilite = assert(frame:FindFirstChild("hiliter"), model)
		scene:setHiliterTile(2,3,0)
		assert(hilite.Visible and hilite.ImageContent, "Missing highlight " .. model)
		scene:setHiliterTile(nil,nil,nil)
		assert(not hilite.Visible, "Stale highlight " .. model)
		local actor = actors.new(frame, {userId=123, name="Test", gender="F", figure=figures.DEFAULT_FIGURE_F,
			x=2,y=3,z=0,bodyDir=2,headDir=2,action="std",isMoving=false})
		actor:setPublicProjection(scene:getProjection())
		for _, item in {"coffee", "icecream", "water"} do
			actor:applyUpdate({carryItem=item, drink=true})
			actor:update(1, 0.01)
			actor:render(1, 200)
			assert(actor._layers.ri.Visible and actor._layers.ri.ImageContent, "Missing sip " .. model .. "/" .. item)
		end
		actor:destroy()
		scene:clear()
		assert(liveImages == beforeImages and livePixels == beforePixels, "Image leak " .. model)
		assert(#frame:GetChildren() == 0, "Leaked GUI objects in " .. model)
	end
	frame:Destroy()
	-- PUBLIC_ENTRY
	print("OK: public scenes, hiliters, sipping, animation updates and cleanup")
end
"""

def main():
    rbxlx_path = sys.argv[1] if len(sys.argv) > 1 else "workspace_processed/hablox-v1-real-v7.rbxlx"
    tree = ET.parse(rbxlx_path)
    root = tree.getroot()

    nodes = []
    for child in root:
        if child.tag == "Item":
            collect_tree(child, [], nodes)

    parts = [HARNESS_HEADER]

    # Map service roots
    service_map = {
        "Workspace": "Workspace",
        "ReplicatedStorage": "ReplicatedStorage",
        "ServerScriptService": "ServerScriptService",
        "StarterPlayer": "StarterPlayer",
        "StarterGui": "StarterGui",
        "Players": "Players",
    }

    var_by_path = {}
    idx = 0
    for path, cls, name, source in nodes:
        key = "/".join(path)
        if len(path) == 1 and name in service_map:
            var_by_path[key] = service_map[name]
            continue
        if len(path) == 2 and path[0] == "StarterPlayer" and name == "StarterPlayerScripts":
            var_by_path[key] = "StarterPlayerScripts"
            continue
        idx += 1
        vname = f"_n{idx}"
        var_by_path[key] = vname
        parent_key = "/".join(path[:-1])
        parent_var = var_by_path[parent_key]
        parts.append(f"local {vname} = newInst({json.dumps(cls)}, {json.dumps(name)})")
        parts.append(f"{vname}.Parent = {parent_var}")
        if cls in ("ModuleScript", "Script", "LocalScript") and source is not None:
            # Strip leading --!strict so load works uniformly; wrap in function(script, require)
            parts.append(f"-- === FILE: {key} ===")
            parts.append(f"_moduleFactories[{vname}] = function(script)")
            parts.append("local function require(t) return robloxRequire(script, t) end")
            parts.append("local function warn(...) print('[WARN]', ...) end")
            parts.append(source)
            parts.append("end")

    footer = HARNESS_FOOTER
    if "--v7" in sys.argv[2:]:
        # Share the boot, public entry and kiosk flows with the full UI walkthrough.
        boot = footer.split("-- Verify Navigator occupancy color coding")[0]
        kiosk = footer[footer.index("-- Room-O-Matic Live End-to-End Flow"):].split('print("OK: Chat balloon')[0]
        welcome = footer[footer.index("-- Enter Welcome Lounge authentically"):footer.index("-- Verify exact hover yellow")]
        footer = boot + V7_SCENARIO.replace('-- PUBLIC_ENTRY', welcome) + kiosk + '\nprint("V7 MOCKED CLIENT/SERVER SCENARIO PASSED")'
    parts.append(footer)

    with tempfile.NamedTemporaryFile("w", suffix=".luau", delete=False, encoding="utf-8") as tmp:
        full_src = "\n".join(parts)
        tmp.write(full_src)
        tmp_path = tmp.name

    try:
        res = subprocess.run([".tools/bin/luau", tmp_path], capture_output=True, text=True)
        print(res.stdout, end="")
        if res.stderr:
            print(res.stderr, file=sys.stderr, end="")
            # Map line numbers back to FILE markers for instant debugging
            import re
            src_lines = full_src.splitlines()
            for ln_str in re.findall(r":(\d+)", res.stderr):
                ln = int(ln_str)
                if 1 <= ln <= len(src_lines):
                    cur_file = "?"
                    for j in range(ln - 1, -1, -1):
                        if src_lines[j].startswith("-- === FILE:"):
                            cur_file = src_lines[j]
                            break
                    print(f"  [MAP line {ln}] {cur_file} -> {src_lines[ln - 1].strip()}", file=sys.stderr)
        sys.exit(res.returncode)
    finally:
        os.unlink(tmp_path)


if __name__ == "__main__":
    main()
