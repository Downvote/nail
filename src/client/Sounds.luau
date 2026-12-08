--!strict
-- Sound effects. These use sounds bundled with the Roblox client so the game
-- works without uploading anything; swap in your own rbxassetid:// ids here.

local SoundService = game:GetService("SoundService")

local IDS: { [string]: { id: string, volume: number } } = {
	hit = { id = "rbxasset://sounds/action_jump_land.mp3", volume = 0.9 },
	perfect = { id = "rbxasset://sounds/electronicpingshort.wav", volume = 0.6 },
	whoosh = { id = "rbxasset://sounds/swoosh.wav", volume = 0.35 },
	snap = { id = "rbxasset://sounds/clickfast.wav", volume = 1 },
	click = { id = "rbxasset://sounds/clickfast.wav", volume = 0.4 },
	reward = { id = "rbxasset://sounds/electronicpingshort.wav", volume = 0.7 },
}

local Sounds = {}

local cache: { [string]: Sound } = {}

local function get(name: string): Sound?
	local existing = cache[name]
	if existing then
		return existing
	end
	local def = IDS[name]
	if not def then
		return nil
	end
	local sound = Instance.new("Sound")
	sound.Name = `Sfx_{name}`
	sound.SoundId = def.id
	sound.Volume = def.volume
	sound.Parent = SoundService
	cache[name] = sound
	return sound
end

-- Plays a one-shot copy so overlapping plays don't cut each other off.
function Sounds.play(name: string, pitch: number?)
	local template = get(name)
	if not template then
		return
	end
	local sound = template:Clone()
	sound.PlaybackSpeed = (pitch or 1) * (0.95 + math.random() * 0.1)
	sound.Parent = SoundService
	sound:Play()
	sound.Ended:Once(function()
		sound:Destroy()
	end)
	task.delay(5, function()
		if sound.Parent then
			sound:Destroy()
		end
	end)
end

return Sounds
