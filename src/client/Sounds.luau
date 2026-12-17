--!strict
-- Sound effects, all from the Creator Store: free, public sound effects by
-- Pro Sound Effects (a verified studio whose library is licensed for use in
-- any Roblox experience) and Roblox's own UI sounds. Nothing is uploaded.
--
-- Each cue has a few takes. A play picks one at random (never the same take
-- twice in a row) and varies its pitch a little, so repeated hits don't
-- sound canned. A cue with a `length` plays only the start of its takes and
-- fades out, so a long take gives just its first hit.
--
-- The names next to the ids are the Creator Store titles, for whoever wants
-- to audition or swap them.

local ContentProvider = game:GetService("ContentProvider")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")

local MaterialSound = require(ReplicatedStorage.Shared.MaterialSound)
local SoundIds = require(ReplicatedStorage.Shared.SoundIds)

type Take = MaterialSound.Take
type Cue = MaterialSound.Cue

local FADE_TIME = 0.08

local CUES: { [string]: Cue } = {
	-- the hammer's face on the nail head
	tink = {
		volume = 0.32,
		length = 0.4,
		takes = {
			{ id = 9113133466, name = "Anvil Hits Ringing Metal Clinks Blacksmith 4" },
			{ id = 9113133597, name = "Anvil Hits Ringing Metal Clinks Blacksmith 6" },
			{ id = 9113133643, name = "Anvil Hits Ringing Metal Clinks Blacksmith 8" },
		},
	},
	-- a heavy blow into rock (the boss's landings; blocks use
	-- Shared.MaterialSound's voices)
	hitStone = {
		volume = 0.75,
		takes = {
			{ id = 9118622414, name = "Rock Impacts 7 (hit rock with wood)" },
			{ id = 9118629789, name = "Rock Impacts 23 (hit granite with wood)" },
		},
	},
	-- a deep thud under hard blows, and blocks landing
	thump = {
		volume = 0.7,
		length = 0.7,
		takes = {
			{ id = 9126267420, name = "Wood Hit Giant Wood Beam Dull Thuds Knocks 11" },
			{ id = 9120885468, name = "Wood Hit Giant Wood Beam Dull Thuds Knocks 7" },
		},
	},
	-- a perfect strike rings out
	perfect = {
		volume = 0.4,
		takes = {
			{ id = 9126073064, name = "Synth Sparkle Tone High Pitch Bell Tone Ding 3" },
			{ id = 9126073026, name = "Synth Sparkle Tone High Pitch Bell Tone Ding 1" },
		},
	},
	whoosh = {
		volume = 0.4,
		takes = {
			{ id = 9120972321, name = "Wood Whoosh Slicing Air Quick Swings 4" },
			{ id = 9120972444, name = "Wood Whoosh Slicing Air Quick Swings 1" },
		},
	},
	-- a nail bending over, a block cracking in two
	snap = {
		volume = 0.6,
		length = 0.8,
		takes = {
			{ id = 9116847765, name = "Metal Snaps Resonant Venetian Blind Cracks 1" },
		},
	},
	click = {
		volume = 0.5,
		takes = {
			{ id = 15675032796, name = "Roblox_UI_Small_Click" },
		},
	},
	-- one coin's worth of reward: chests found, rows counting in
	coin = {
		volume = 0.5,
		length = 0.5,
		takes = {
			{ id = 9113848418, name = "Coin Bounce 2" },
		},
	},
	-- a bigger moment: a nail driven, a new best, a chest opened
	reward = {
		volume = 0.45,
		takes = {
			{ id = 9126073001, name = "Synth Sparkle Tone High Pitch Bell Tone Ding 4" },
		},
	},
}

-- The menus' own sounds, from the mockups' sound tour (synthesised by
-- tools/sounds/synth.py, uploaded by tools/sounds/upload.py into
-- Shared.SoundIds): a wooden knock as a tab opens, each page's own note
-- after it (a stone tap, a bottle's clink, coins, an anvil's ping, the
-- wheel's tick), the wheel ticking past its pegs and a chime as it stops.
-- Until a sound's upload is in SoundIds its cue plays `instead`.
local OWN: { { cue: string, file: string, volume: number, instead: string } } = {
	{ cue = "knock", file = "tab_knock", volume = 0.45, instead = "click" },
	{ cue = "stoneTap", file = "materials_stone_tap", volume = 0.4, instead = "click" },
	{ cue = "clink", file = "potion_clink", volume = 0.42, instead = "click" },
	{ cue = "jingle", file = "coin_jingle", volume = 0.42, instead = "coin" },
	{ cue = "anvil", file = "anvil_ping", volume = 0.38, instead = "tink" },
	{ cue = "tick", file = "wheel_tick", volume = 0.34, instead = "click" },
	{ cue = "chime", file = "wheel_win_chime", volume = 0.48, instead = "reward" },
	-- the polish pass (request: "Do 1-8"): the Market's restock bell, a
	-- sold-out stamp and the Daily Wheel's top-prize fanfare
	{ cue = "bell", file = "shop_bell", volume = 0.4, instead = "reward" },
	{ cue = "stamp", file = "sold_stamp", volume = 0.5, instead = "thump" },
	{ cue = "fanfare", file = "prize_fanfare", volume = 0.45, instead = "reward" },
}
for _, own in OWN do
	local id = tonumber(string.match(SoundIds[own.file] or "", "(%d+)$") or "")
	CUES[own.cue] = if id
		then { volume = own.volume, takes = { { id = id, name = own.file } } }
		else CUES[own.instead]
end

-- A blow into each material: its voice, and a quieter layer on top for
-- fire, lightning, water and stars (Shared.MaterialSound decides which).
local MATERIAL_CUES: { [string]: Cue } = {}
for voice, cue in MaterialSound.VOICES do
	MATERIAL_CUES[`voice.{voice}`] = cue
end
for layer, cue in MaterialSound.LAYERS do
	MATERIAL_CUES[`layer.{layer}`] = cue
end
for name, cue in MATERIAL_CUES do
	CUES[name] = cue
end

-- The note each page sounds as its tab opens (after the knock).
local PAGE_NOTE: { [string]: string } = {
	materials = "stoneTap",
	potions = "clink",
	market = "jingle",
	hammer = "anvil",
	wheel = "tick",
}

local Sounds = {}

local templates: { [number]: Sound } = {}
local lastTake: { [string]: number } = {}

local function template(take: Take): Sound
	local existing = templates[take.id]
	if existing then
		return existing
	end
	local sound = Instance.new("Sound")
	sound.Name = take.name
	sound.SoundId = `rbxassetid://{take.id}`
	sound.Parent = SoundService
	templates[take.id] = sound
	return sound
end

-- Fetch every take up front, so the first hit isn't late or silent: the
-- game's own cues first, then every material's.
task.spawn(function()
	local first: { Instance } = {}
	local rest: { Instance } = {}
	for name, cue in CUES do
		local into = if MATERIAL_CUES[name] then rest else first
		for _, take in cue.takes do
			table.insert(into, template(take))
		end
	end
	for _, batch in { first, rest } do
		pcall(function()
			ContentProvider:PreloadAsync(batch)
		end)
	end
end)

local function loaded(take: Take): boolean
	local sound = templates[take.id]
	return sound ~= nil and sound.IsLoaded
end

local function pick(name: string, cue: Cue): Take
	local count = #cue.takes
	local index = math.random(count)
	if count > 1 and index == lastTake[name] then
		index = index % count + 1
	end
	if not loaded(cue.takes[index]) then
		-- a take still loading would start late, after the blow it's for:
		-- the next one that's in instead, if any is
		for step = 1, count - 1 do
			local k = (index + step - 1) % count + 1
			if loaded(cue.takes[k]) then
				index = k
				break
			end
		end
	end
	lastTake[name] = index
	return cue.takes[index]
end

-- Plays a one-shot copy of cue `name`, so overlapping plays don't cut each
-- other off. `pitch` and `volume` scale the cue's own.
function Sounds.play(name: string, pitch: number?, volume: number?)
	local cue = CUES[name]
	if not cue then
		return
	end
	local sound = template(pick(name, cue)):Clone()
	local speed = (pitch or 1) * (0.95 + math.random() * 0.1)
	sound.PlaybackSpeed = speed
	sound.Volume = cue.volume * (volume or 1)
	sound.Parent = SoundService
	sound:Play()
	local length = cue.length
	if length then
		-- cut the take short: fade out, then stop
		local fadeAt = math.max(length - FADE_TIME, 0) / speed
		task.delay(fadeAt, function()
			if sound.Parent then
				TweenService:Create(sound, TweenInfo.new(FADE_TIME / speed), { Volume = 0 }):Play()
			end
		end)
		task.delay(length / speed + 0.05, function()
			if sound.Parent then
				sound:Destroy()
			end
		end)
	end
	sound.Ended:Once(function()
		sound:Destroy()
	end)
	task.delay(5, function()
		if sound.Parent then
			sound:Destroy()
		end
	end)
end

-- A tab opening: a wooden knock, then its page's own note a moment after
-- (closing back to the bench just knocks, lower).
function Sounds.tab(page: string)
	if page == "work" then
		Sounds.play("knock", 0.85)
		return
	end
	Sounds.play("knock")
	local note = PAGE_NOTE[page]
	if note then
		task.delay(0.035, function()
			Sounds.play(note, 1, 0.9)
		end)
	end
end

-- What a blow into each material plays, worked out once per material.
type Hit = { voice: string, layer: string?, pitch: number }
local hits: { [string]: Hit } = {}

local function hitOf(material: MaterialSound.Matter): Hit
	local hit = hits[material.name]
	if not hit then
		local voice, layer = MaterialSound.of(material)
		hit = {
			voice = `voice.{voice}`,
			layer = if layer then `layer.{layer}` else nil,
			pitch = MaterialSound.pitch(material),
		}
		hits[material.name] = hit
	end
	return hit
end

-- Fetches the takes a blow into a material plays ahead of all the others
-- (Controllers.TexturePreload asks for the slab on the bench and the queue
-- behind it), so the first blow into it isn't late.
local warmed: { [string]: true } = {}
function Sounds.warm(material: MaterialSound.Matter)
	local hit = hitOf(material)
	local batch: { Instance } = {}
	for _, name in { hit.voice, hit.layer or hit.voice } do
		local cue = CUES[name]
		if cue and not warmed[name] then
			warmed[name] = true
			for _, take in cue.takes do
				table.insert(batch, template(take))
			end
		end
	end
	if #batch > 0 then
		task.spawn(function()
			pcall(function()
				ContentProvider:PreloadAsync(batch)
			end)
		end)
	end
end

-- A blow going into a block: its material's voice at the material's own
-- small pitch offset, and its layer on top. `pitch` and `volume` scale both.
function Sounds.hit(material: MaterialSound.Matter, pitch: number?, volume: number?)
	local hit = hitOf(material)
	Sounds.play(hit.voice, (pitch or 1) * hit.pitch, volume)
	if hit.layer then
		Sounds.play(hit.layer, pitch, volume)
	end
end

return Sounds
