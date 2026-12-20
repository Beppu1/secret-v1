--!strict
--[[
	SoundController.luau
	Milestone 5 classic 2005-2006 Habbo Hotel sound effect manager.
	Provides clean, rate-limited classic acoustic cues (console beep, doorbell chime,
	cash register credits chime, furni click, dice roll, drink sip, UI click, room enter,
	trade complete) with a live Mute toggle and graceful headless/Studio fallback.
]]

local SoundService = game:GetService("SoundService")
local SoundAssets = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared").Config.SoundAssets)

export type SoundEvent =
	"console_msg"
	| "console_sent"
	| "doorbell"
	| "cash_register"
	| "furni_place"
	| "furni_pickup"
	| "ui_click"
	| "room_enter"
	| "trade_complete"
	| "dice_roll"
	| "drink_sip"
	| "chat_pop"
	| "error_buzz"

export type SoundControllerInstance = {
	play: (self: SoundControllerInstance, eventName: SoundEvent) -> boolean,
	setMuted: (self: SoundControllerInstance, muted: boolean) -> (),
	isMuted: (self: SoundControllerInstance) -> boolean,
	toggleMute: (self: SoundControllerInstance) -> boolean,
	setVolume: (self: SoundControllerInstance, scale: number) -> number,
	getVolume: (self: SoundControllerInstance) -> number,
	getLastPlayed: (self: SoundControllerInstance) -> SoundEvent?,
	destroy: (self: SoundControllerInstance) -> (),
}

type SoundSpec = {
	soundId: string,
	volume: number,
	playbackSpeed: number,
	cooldownSec: number,
}

type SoundControllerState = {
	_muted: boolean,
	_volumeScale: number,
	_lastPlayedAt: { [string]: number },
	_lastEvent: SoundEvent?,
	_soundFolder: Instance?,
	_sounds: { [string]: Sound },
}

local SoundController = {}
SoundController.__index = SoundController

-- Roblox built-in safe audio IDs tuned in pitch/volume to evoke crisp 2005 Habbo UI SFX
local SOUND_SPECS: { [string]: SoundSpec } = {
	console_sent = {
		soundId = "rbxasset://sounds/electronicpingshort.wav",
		volume = 0.38,
		playbackSpeed = 1.05,
		cooldownSec = 0.25,
	},
	console_msg = {
		soundId = "rbxasset://sounds/electronicpingshort.wav",
		volume = 0.42,
		playbackSpeed = 1.35,
		cooldownSec = 0.25,
	},
	doorbell = {
		soundId = "rbxasset://sounds/electronicpingshort.wav",
		volume = 0.48,
		playbackSpeed = 0.92,
		cooldownSec = 0.6,
	},
	cash_register = {
		soundId = "rbxasset://sounds/action_get_up.mp3",
		volume = 0.45,
		playbackSpeed = 1.45,
		cooldownSec = 0.25,
	},
	furni_place = {
		soundId = "rbxasset://sounds/button.wav",
		volume = 0.35,
		playbackSpeed = 0.85,
		cooldownSec = 0.08,
	},
	furni_pickup = {
		soundId = "rbxasset://sounds/button.wav",
		volume = 0.32,
		playbackSpeed = 1.25,
		cooldownSec = 0.08,
	},
	ui_click = {
		soundId = "rbxasset://sounds/button.wav",
		volume = 0.25,
		playbackSpeed = 1.12,
		cooldownSec = 0.05,
	},
	room_enter = {
		soundId = "rbxasset://sounds/swoosh.wav",
		volume = 0.30,
		playbackSpeed = 1.15,
		cooldownSec = 0.35,
	},
	trade_complete = {
		soundId = "rbxasset://sounds/electronicpingshort.wav",
		volume = 0.50,
		playbackSpeed = 1.55,
		cooldownSec = 0.4,
	},
	dice_roll = {
		soundId = "rbxasset://sounds/button.wav",
		volume = 0.36,
		playbackSpeed = 1.60,
		cooldownSec = 0.15,
	},
	drink_sip = {
		soundId = "rbxasset://sounds/button.wav",
		volume = 0.28,
		playbackSpeed = 0.72,
		cooldownSec = 0.25,
	},
	chat_pop = {
		soundId = "rbxasset://sounds/button.wav",
		volume = 0.16,
		playbackSpeed = 1.48,
		cooldownSec = 0.18,
	},
	error_buzz = {
		soundId = "rbxasset://sounds/electronicpingshort.wav",
		volume = 0.36,
		playbackSpeed = 0.62,
		cooldownSec = 0.35,
	},
}

function SoundController.new(): SoundControllerInstance
	local sounds: { [string]: Sound } = {}
	local folder: Instance? = nil

	local ok, createdFolder = pcall(function()
		local f = Instance.new("Folder")
		f.Name = "HabloxClassicSFX"
		f.Parent = SoundService
		return f
	end)
	if ok and createdFolder ~= nil then
		folder = createdFolder
		for eventName, spec in SOUND_SPECS do
			pcall(function()
				local snd = Instance.new("Sound")
				snd.Name = "SFX_" .. eventName
				local original = SoundAssets[eventName]
				snd.SoundId = original or spec.soundId
				snd.Volume = spec.volume
				snd.PlaybackSpeed = if original then 1 else spec.playbackSpeed
				snd.Parent = createdFolder
				sounds[eventName] = snd
			end)
		end
	end

	local self: SoundControllerState = {
		_muted = false,
		_volumeScale = 1.0,
		_lastPlayedAt = {},
		_lastEvent = nil,
		_soundFolder = folder,
		_sounds = sounds,
	}
	setmetatable(self :: any, SoundController)
	return (self :: any) :: SoundControllerInstance
end

function SoundController.play(self: SoundControllerState, eventName: SoundEvent): boolean
	if self._muted then
		return false
	end
	local spec = SOUND_SPECS[eventName]
	if spec == nil then
		return false
	end
	local nowSec = os.clock()
	local prev = self._lastPlayedAt[eventName] or 0
	if (nowSec - prev) < spec.cooldownSec then
		return false
	end
	self._lastPlayedAt[eventName] = nowSec
	self._lastEvent = eventName

	local snd = self._sounds[eventName]
	if snd ~= nil then
		pcall(function()
			snd:Play()
		end)
	end
	return true
end

function SoundController.setMuted(self: SoundControllerState, muted: boolean)
	self._muted = muted
end

function SoundController.isMuted(self: SoundControllerState): boolean
	return self._muted
end

function SoundController.toggleMute(self: SoundControllerState): boolean
	self._muted = not self._muted
	return self._muted
end

function SoundController.setVolume(self: SoundControllerState, scale: number): number
	local clamped = math.clamp(scale, 0, 1)
	self._volumeScale = clamped
	for eventName, snd in self._sounds do
		local spec = SOUND_SPECS[eventName]
		if spec ~= nil then
			pcall(function()
				snd.Volume = spec.volume * clamped
			end)
		end
	end
	return clamped
end

function SoundController.getVolume(self: SoundControllerState): number
	return self._volumeScale
end

function SoundController.getLastPlayed(self: SoundControllerState): SoundEvent?
	return self._lastEvent
end

function SoundController.destroy(self: SoundControllerState)
	if self._soundFolder ~= nil then
		pcall(function()
			(self._soundFolder :: Instance):Destroy()
		end)
		self._soundFolder = nil
	end
	table.clear(self._sounds)
end

return SoundController
