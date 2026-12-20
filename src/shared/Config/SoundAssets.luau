--!strict
-- Optional experience-authorized Roblox audio IDs for the three exported clips.
-- Empty entries leave the built-in cues active until the assets are published.
local assets: {[string]: string} = {
	-- console_msg = "rbxassetid://...",  -- con_new_message.mp3
	-- console_sent = "rbxassetid://...", -- con_message_sent.mp3
	-- cash_register = "rbxassetid://...", -- naw_snd_cash.mp3
}
return table.freeze(assets)
