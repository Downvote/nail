--!strict
-- Calm background music: Shared.Playlist's tracks, shuffled, one after
-- another, each fading in and out slowly with a short quiet gap between,
-- all through one quiet SoundGroup under the hits. The next track loads
-- while the current one plays; a track that won't load is skipped. M turns
-- the music off and on again.

local ContentProvider = game:GetService("ContentProvider")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Playlist = require(ReplicatedStorage.Shared.Playlist)

local LOAD_TIMEOUT = 15 -- seconds to wait for a track before skipping it

type Track = Playlist.Track

local Music = {}

local group: SoundGroup? = nil
local muted = false
local ducked = false

local function makeSound(track: Track, into: SoundGroup): Sound
	local sound = Instance.new("Sound")
	sound.Name = track.title
	sound.SoundId = `rbxassetid://{track.id}`
	sound.Volume = 0
	sound.SoundGroup = into
	sound.Parent = into
	task.spawn(function()
		pcall(function()
			ContentProvider:PreloadAsync({ sound })
		end)
	end)
	return sound
end

local function loaded(sound: Sound): boolean
	local deadline = os.clock() + LOAD_TIMEOUT
	while not sound.IsLoaded and os.clock() < deadline do
		task.wait(0.25)
	end
	return sound.IsLoaded and sound.TimeLength > Playlist.FADE * 2
end

local function fade(sound: Sound, volume: number)
	TweenService
		:Create(sound, TweenInfo.new(Playlist.FADE, Enum.EasingStyle.Sine), { Volume = volume })
		:Play()
end

-- Plays one track to its end, fading it in and out.
local function play(sound: Sound)
	sound:Play()
	fade(sound, 1)
	local fadeAt = sound.TimeLength - Playlist.FADE
	while sound.Parent and sound.IsPlaying and sound.TimePosition < fadeAt do
		task.wait(0.25)
	end
	fade(sound, 0)
	task.wait(Playlist.FADE)
end

local function level()
	local into = group
	if into then
		local volume = if muted or ducked then 0 else Playlist.VOLUME
		TweenService:Create(into, TweenInfo.new(0.6), { Volume = volume }):Play()
	end
end

function Music.init()
	local made = Instance.new("SoundGroup")
	made.Name = "Music"
	made.Volume = Playlist.VOLUME
	made.Parent = SoundService
	group = made
	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if processed or input.KeyCode ~= Enum.KeyCode.M then
			return
		end
		muted = not muted
		level()
	end)
end

-- Fades the music away while something nearer plays (a sandbox jukebox),
-- and back after.
function Music.duck(on: boolean)
	if ducked ~= on then
		ducked = on
		level()
	end
end

function Music.start()
	local into = group
	if not into then
		return
	end
	task.wait(Playlist.START_DELAY)
	local random = Random.new()
	local function pick(n: number): number
		return random:NextInteger(1, n)
	end
	local count = #Playlist.TRACKS
	local order = Playlist.shuffle(count, nil, pick)
	local step = 1
	local sound = makeSound(Playlist.TRACKS[order[step]], into)
	while true do
		-- line up the next track (reshuffling when the list runs out)
		local nextStep = step + 1
		if nextStep > count then
			order = Playlist.shuffle(count, order[count], pick)
			nextStep = 1
		end
		local nextSound = makeSound(Playlist.TRACKS[order[nextStep]], into)
		if loaded(sound) then
			play(sound)
		end
		sound:Destroy()
		step = nextStep
		sound = nextSound
		task.wait(Playlist.GAP)
	end
end

return Music
