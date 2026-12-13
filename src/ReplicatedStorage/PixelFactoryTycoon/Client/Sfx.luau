--[[
	Sfx
	---
	Quiet interface cues from Roblox's built-in sound library. No uploads, no
	asset ids, low volume. Six pooled Sound instances play every cue, so a tap
	never creates an Instance.

	The mute flag is saved on the server (profile.soundMuted), so the setting
	stays when the player rejoins. Sfx.muted is only the local reflection.
]]

local SoundService = game:GetService("SoundService")

local Sfx = {}

Sfx.muted = false
Sfx.POOL = 6

-- Built-in samples that ship with the client. Pitch and volume make the
-- different cues read apart.
local CUES = {
	click = { id = "rbxasset://sounds/clickfast.wav", volume = 0.16, pitch = 1.9 },
	buy = { id = "rbxasset://sounds/switch.wav", volume = 0.20, pitch = 1.15 },
	upgrade = { id = "rbxasset://sounds/snap.mp3", volume = 0.18, pitch = 1.35 },
	claim = { id = "rbxasset://sounds/electronicpingshort.wav", volume = 0.16, pitch = 1.3 },
	contract = { id = "rbxasset://sounds/electronicpingshort.wav", volume = 0.20, pitch = 1.7 },
	collect = { id = "rbxasset://sounds/electronicpingshort.wav", volume = 0.14, pitch = 0.9 },
	rebirth = { id = "rbxasset://sounds/electronicpingshort.wav", volume = 0.22, pitch = 0.65 },
}

local pool: { Sound } = {}
local cursor = 1
local lastPlayed: { [string]: number } = {}

function Sfx.init()
	if #pool > 0 then
		return
	end
	for _ = 1, Sfx.POOL do
		local sound = Instance.new("Sound")
		sound.Name = "PFT_Sfx"
		sound.Volume = 0.2
		sound.SoundId = ""
		sound.Parent = SoundService
		table.insert(pool, sound)
	end
end

function Sfx.setMuted(muted: boolean)
	Sfx.muted = muted == true
end

function Sfx.isMuted(): boolean
	return Sfx.muted
end

function Sfx.play(name: string)
	if Sfx.muted then
		return
	end
	local cue = CUES[name]
	if not cue or #pool == 0 then
		return
	end
	local now = os.clock()
	if now - (lastPlayed[name] or 0) < 0.05 then
		return
	end
	lastPlayed[name] = now

	local sound = pool[cursor]
	cursor = cursor % #pool + 1
	if not sound then
		return
	end
	sound.SoundId = cue.id
	sound.Volume = cue.volume
	sound.PlaybackSpeed = cue.pitch
	sound.TimePosition = 0
	sound:Play()
end

return Sfx
