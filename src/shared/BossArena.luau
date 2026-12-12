--!strict
-- What each boss does to the courtyard while you fight it: the dragon sets
-- it alight, the serpent fills it with pink mist and floating crystal, the
-- golem raises dust and shakes pebbles loose, the treant brings falling
-- leaves and spores, the guardian forge sparks and soot, the titan falling
-- ash and violet motes. Client.Controllers.BossArena builds and runs it,
-- round your own bench only.
--
-- Places are in studs from the ground under the nail: x to the right as the
-- camera sees it, y up, z towards the camera. The boss stands 6 to 11
-- studs behind the nail (Shared.Logic.BossSpot), the camera at about
-- (0, 4.7, 12.1), and the courtyard's walls run along x = -6.5 and 6.4. Nothing is placed between
-- the camera and the bench (SIGHTLINE), so the nails always read.
--
-- An arena's strength runs from BASE as the fight starts to 1 as a nail
-- nears home (`strength`), and each layer joins in from its own `from`
-- (`share`): the fire spreads as the fight goes on. The boss's signature
-- move flares everything for a moment (`flare`). Glows come from soft dots
-- and flames, never streaks: every particle faces the camera.

local Config = require(script.Parent.Config)

local BossArena = {}

export type Texture = "flame" | "puff" | "mist" | "dot" | "shard" | "leaf" | "flake" | "pebble"

export type Layer = {
	name: string,
	texture: Texture,
	offset: Vector3, -- centre of the box it fills
	size: Vector3,
	colors: { string }, -- hex, over each particle's life (evenly spaced)
	sizes: { number }, -- studs, over each particle's life (evenly spaced)
	sizeJitter: number,
	opacity: number, -- at its most solid
	fadeIn: number, -- share of its life spent fading in...
	fadeOut: number, -- ...and out
	blink: boolean?, -- fireflies: on and off through its life
	rate: number, -- a second, at full strength
	lifetime: { number }, -- min, max
	speed: { number }, -- min, max
	direction: "up" | "down" | "any",
	spread: number, -- degrees either side of `direction`
	acceleration: Vector3,
	drag: number,
	spin: number, -- most degrees a second
	swirl: number, -- push of its slowly turning eddies (0: none)
	glow: number, -- LightEmission
	lit: number, -- LightInfluence
	brightness: number,
	fps: { number }?, -- a flipbook's frames a second (min, max)
	from: number, -- strength at which it starts; full at strength 1
	flare: number, -- particles thrown out at once by a flare
}

export type Light = {
	offset: Vector3,
	color: string,
	brightness: number, -- at full strength
	range: number,
	flicker: number, -- share of its brightness that flickers
}

export type Grade = {
	tint: string, -- TintColor at full strength
	saturation: number, -- added to the scene's
	contrast: number,
	brightness: number,
	haze: string, -- the Atmosphere's colour leans this way...
	hazeAmount: number, -- ...this far
}

export type Arena = {
	layers: { Layer },
	lights: { Light },
	grade: Grade,
}

-- texture name -> how its image is laid out
BossArena.TEXTURES = {
	flame = "4x4",
	puff = "1x1",
	mist = "1x1",
	dot = "1x1",
	shard = "1x1",
	leaf = "2x2",
	flake = "2x2",
	pebble = "1x1",
} :: { [Texture]: "1x1" | "2x2" | "4x4" }

-- The box between the camera and the bench that stays clear.
BossArena.SIGHTLINE = {
	min = Vector3.new(-4.6, 0, -2.5),
	max = Vector3.new(4.6, 6, 13),
}

BossArena.BASE = 0.5 -- strength as the fight starts
BossArena.RISE = 3 -- seconds for the arena to come in as the boss arrives
BossArena.FADE = 2.5 -- seconds for it to die away once the fight ends
BossArena.FLARE_TIME = 2.4 -- seconds a flare lasts
BossArena.FLARE_BOOST = 0.4 -- strength a flare adds at its height
BossArena.PULSE = 0.35 -- share of a flare's particles a thud (landing, slam) throws out

local function v(x: number, y: number, z: number): Vector3
	return Vector3.new(x, y, z)
end

-- A layer with the usual settings, changed by `over`.
local function layer(over: { [string]: any }): Layer
	local l: { [string]: any } = {
		sizeJitter = 0,
		opacity = 0.5,
		fadeIn = 0.2,
		fadeOut = 0.35,
		speed = { 0.2, 0.5 },
		direction = "any",
		spread = 180,
		acceleration = Vector3.zero,
		drag = 0,
		spin = 0,
		swirl = 0,
		glow = 0,
		lit = 0,
		brightness = 1,
		from = 0,
		flare = 0,
	}
	for key, value in over do
		l[key] = value
	end
	return (l :: any) :: Layer
end

-- the same layer, mirrored to the other side of the courtyard
local function mirrored(l: Layer, name: string): Layer
	local m = table.clone(l)
	m.name = name
	m.offset = Vector3.new(-l.offset.X, l.offset.Y, l.offset.Z)
	return m
end

-- Dragon: fire runs along both sides of the courtyard and, as the fight goes
-- on, behind it and up round the bench's corners; embers rise through
-- it all and smoke gathers overhead.
local dragonFireLeft = layer({
	name = "FireLeft",
	texture = "flame",
	offset = v(-5.4, 0.9, -10.5),
	size = v(1.4, 0.3, 15),
	colors = { "#FFFFFF", "#FFE8D0", "#FFB89A" },
	sizes = { 1.6, 2.6, 1.2 },
	sizeJitter = 0.4,
	opacity = 0.95,
	fadeIn = 0.1,
	fadeOut = 0.45,
	rate = 26,
	lifetime = { 0.7, 1.15 },
	speed = { 0.6, 1.6 },
	direction = "up",
	spread = 12,
	acceleration = v(0, 1.5, 0),
	glow = 1,
	brightness = 1.3,
	fps = { 18, 26 },
	from = 0.3,
	flare = 24,
})

local DRAGON: Arena = {
	layers = {
		dragonFireLeft,
		mirrored(dragonFireLeft, "FireRight"),
		layer({
			name = "FireBack",
			texture = "flame",
			offset = v(0, 0.9, -17),
			size = v(11, 0.3, 1.5),
			colors = { "#FFFFFF", "#FFE8D0", "#FFB89A" },
			sizes = { 1.8, 3, 1.4 },
			sizeJitter = 0.5,
			opacity = 0.95,
			fadeIn = 0.1,
			fadeOut = 0.45,
			rate = 22,
			lifetime = { 0.8, 1.3 },
			speed = { 0.6, 1.6 },
			direction = "up",
			spread = 12,
			acceleration = v(0, 1.5, 0),
			glow = 1,
			brightness = 1.3,
			fps = { 18, 26 },
			from = 0.55,
			flare = 20,
		}),
		layer({
			name = "FireCornerLeft",
			texture = "flame",
			offset = v(-7.2, 0.8, -1),
			size = v(1.4, 0.3, 4),
			colors = { "#FFFFFF", "#FFE8D0", "#FFB89A" },
			sizes = { 1.4, 2.2, 1 },
			sizeJitter = 0.35,
			opacity = 0.9,
			fadeIn = 0.1,
			fadeOut = 0.45,
			rate = 9,
			lifetime = { 0.6, 1 },
			speed = { 0.5, 1.4 },
			direction = "up",
			spread = 12,
			acceleration = v(0, 1.5, 0),
			glow = 1,
			brightness = 1.2,
			fps = { 18, 26 },
			from = 0.75,
			flare = 8,
		}),
		layer({
			name = "FireCornerRight",
			texture = "flame",
			offset = v(7.2, 0.8, -1),
			size = v(1.4, 0.3, 4),
			colors = { "#FFFFFF", "#FFE8D0", "#FFB89A" },
			sizes = { 1.4, 2.2, 1 },
			sizeJitter = 0.35,
			opacity = 0.9,
			fadeIn = 0.1,
			fadeOut = 0.45,
			rate = 9,
			lifetime = { 0.6, 1 },
			speed = { 0.5, 1.4 },
			direction = "up",
			spread = 12,
			acceleration = v(0, 1.5, 0),
			glow = 1,
			brightness = 1.2,
			fps = { 18, 26 },
			from = 0.75,
			flare = 8,
		}),
		layer({
			name = "Embers",
			texture = "dot",
			offset = v(0, 2.5, -10.5),
			size = v(13, 4, 16),
			colors = { "#FFE6A0", "#FF9A40", "#E0502A" },
			sizes = { 0.14, 0.11, 0.05 },
			sizeJitter = 0.03,
			opacity = 0.95,
			fadeIn = 0.1,
			fadeOut = 0.4,
			rate = 30,
			lifetime = { 2.5, 4.5 },
			speed = { 0.6, 1.6 },
			direction = "up",
			spread = 40,
			acceleration = v(0, 0.8, 0),
			drag = 0.3,
			swirl = 0.9,
			glow = 1,
			brightness = 2,
			from = 0,
			flare = 90,
		}),
		layer({
			name = "Smoke",
			texture = "puff",
			offset = v(0, 7.5, -15),
			size = v(14, 3, 10),
			colors = { "#4A302A", "#2E2226" },
			sizes = { 6, 9, 12 },
			sizeJitter = 1.5,
			opacity = 0.4,
			rate = 2.6,
			lifetime = { 6, 9 },
			speed = { 0.4, 0.9 },
			direction = "up",
			spread = 35,
			spin = 6,
			swirl = 0.15,
			lit = 0.3,
			from = 0.35,
			flare = 4,
		}),
		layer({
			name = "HeatGlow",
			texture = "mist",
			offset = v(0, 1.6, -11),
			size = v(11, 1, 14),
			colors = { "#FF8A3A", "#FF5A2A" },
			sizes = { 7, 9 },
			sizeJitter = 1,
			opacity = 0.12,
			rate = 2,
			lifetime = { 5, 7 },
			speed = { 0.1, 0.3 },
			spin = 4,
			swirl = 0.1,
			glow = 0.8,
			from = 0.2,
			flare = 3,
		}),
	},
	lights = {
		{
			offset = v(-5.2, 1.6, -9),
			color = "#FF8A3A",
			brightness = 1.2,
			range = 14,
			flicker = 0.35,
		},
		{
			offset = v(5.2, 1.6, -9),
			color = "#FF8A3A",
			brightness = 1.2,
			range = 14,
			flicker = 0.35,
		},
		{ offset = v(0, 2, -16), color = "#FF6A2A", brightness = 1.4, range = 16, flicker = 0.3 },
	},
	grade = {
		tint = "#FFE0CC",
		saturation = 0.1,
		contrast = 0.08,
		brightness = -0.02,
		haze = "#B0502A",
		hazeAmount = 0.55,
	},
}

-- Serpent: pink mist pools on the ground and hangs in the air, with
-- crystal shards and glints floating through it.
local SERPENT: Arena = {
	layers = {
		layer({
			name = "GroundMist",
			texture = "mist",
			offset = v(0, 1.3, -10.5),
			size = v(12, 0.6, 16),
			colors = { "#F6B0EA", "#D2A0FF" },
			sizes = { 6, 9 },
			sizeJitter = 1.2,
			opacity = 0.4,
			rate = 4,
			lifetime = { 8, 12 },
			speed = { 0.2, 0.5 },
			spin = 3,
			swirl = 0.25,
			glow = 0.35,
			lit = 0.3,
			from = 0,
			flare = 5,
		}),
		layer({
			name = "HangingMist",
			texture = "puff",
			offset = v(0, 4.5, -15),
			size = v(14, 4, 10),
			colors = { "#EEA8F2", "#B898FF" },
			sizes = { 7, 10, 12 },
			sizeJitter = 1.5,
			opacity = 0.18,
			rate = 2,
			lifetime = { 10, 14 },
			speed = { 0.15, 0.4 },
			spin = 4,
			swirl = 0.15,
			glow = 0.4,
			lit = 0.3,
			from = 0.3,
			flare = 3,
		}),
		layer({
			name = "MistCornerLeft",
			texture = "mist",
			offset = v(-6.7, 1.1, -0.5),
			size = v(2.4, 0.4, 5),
			colors = { "#F6B0EA", "#D2A0FF" },
			sizes = { 5, 7 },
			sizeJitter = 1,
			opacity = 0.3,
			rate = 1.2,
			lifetime = { 8, 11 },
			speed = { 0.1, 0.3 },
			spin = 3,
			glow = 0.35,
			lit = 0.3,
			from = 0.65,
			flare = 2,
		}),
		layer({
			name = "MistCornerRight",
			texture = "mist",
			offset = v(6.7, 1.1, -0.5),
			size = v(2.4, 0.4, 5),
			colors = { "#F6B0EA", "#D2A0FF" },
			sizes = { 5, 7 },
			sizeJitter = 1,
			opacity = 0.3,
			rate = 1.2,
			lifetime = { 8, 11 },
			speed = { 0.1, 0.3 },
			spin = 3,
			glow = 0.35,
			lit = 0.3,
			from = 0.65,
			flare = 2,
		}),
		layer({
			name = "Shards",
			texture = "shard",
			offset = v(0, 3.5, -11),
			size = v(13, 5, 14),
			colors = { "#FFE0FA", "#D8B4FF" },
			sizes = { 0.32, 0.36, 0.3 },
			sizeJitter = 0.08,
			opacity = 0.9,
			rate = 5,
			lifetime = { 4, 6 },
			speed = { 0.2, 0.5 },
			direction = "up",
			spread = 60,
			spin = 70,
			swirl = 0.3,
			glow = 0.6,
			lit = 0.2,
			brightness = 1.2,
			from = 0.15,
			flare = 26,
		}),
		layer({
			name = "Glints",
			texture = "dot",
			offset = v(0, 3, -10.5),
			size = v(13, 5, 16),
			colors = { "#FFD8F6", "#E8B8FF" },
			sizes = { 0.1, 0.12, 0.08 },
			sizeJitter = 0.02,
			opacity = 0.9,
			rate = 14,
			lifetime = { 3, 5 },
			speed = { 0.2, 0.6 },
			swirl = 0.4,
			glow = 1,
			brightness = 1.6,
			from = 0,
			flare = 45,
		}),
	},
	lights = {
		{ offset = v(0, 2, -12), color = "#E59BFF", brightness = 0.8, range = 18, flicker = 0.08 },
		{
			offset = v(-5, 1.2, -6),
			color = "#FF9BE0",
			brightness = 0.5,
			range = 10,
			flicker = 0.08,
		},
		{ offset = v(5, 1.2, -6), color = "#FF9BE0", brightness = 0.5, range = 10, flicker = 0.08 },
	},
	grade = {
		tint = "#FFE4F6",
		saturation = 0.06,
		contrast = 0,
		brightness = 0.01,
		haze = "#D88CE0",
		hazeAmount = 0.6,
	},
}

-- Golem: dust rises off the paving and hangs in the air; grit drifts, and
-- pebbles shake loose from above (most on a slam).
local GOLEM: Arena = {
	layers = {
		layer({
			name = "DustFloor",
			texture = "mist",
			offset = v(0, 1.2, -10.5),
			size = v(12, 0.6, 16),
			colors = { "#C2B49C", "#A89C8C" },
			sizes = { 5, 8 },
			sizeJitter = 1,
			opacity = 0.32,
			rate = 3,
			lifetime = { 6, 9 },
			speed = { 0.3, 0.7 },
			direction = "up",
			spread = 60,
			spin = 4,
			swirl = 0.2,
			lit = 0.7,
			from = 0,
			flare = 10,
		}),
		layer({
			name = "DustHaze",
			texture = "puff",
			offset = v(0, 4, -15),
			size = v(14, 4, 10),
			colors = { "#BCAE98", "#A0968A" },
			sizes = { 8, 11, 13 },
			sizeJitter = 1.5,
			opacity = 0.16,
			rate = 1.5,
			lifetime = { 9, 13 },
			speed = { 0.15, 0.4 },
			spin = 4,
			swirl = 0.12,
			lit = 0.7,
			from = 0.3,
			flare = 3,
		}),
		layer({
			name = "Pebbles",
			texture = "pebble",
			offset = v(0, 11, -11.5),
			size = v(12, 1, 12),
			colors = { "#9A948C" },
			sizes = { 0.32, 0.32 },
			sizeJitter = 0.1,
			opacity = 1,
			fadeIn = 0.05,
			fadeOut = 0.08,
			rate = 1.5,
			lifetime = { 1, 1.05 },
			speed = { 0, 1 },
			direction = "down",
			spread = 10,
			acceleration = v(0, -20, 0),
			spin = 200,
			lit = 1,
			from = 0.45,
			flare = 28,
		}),
		layer({
			name = "Grit",
			texture = "dot",
			offset = v(0, 3, -10.5),
			size = v(13, 5, 16),
			colors = { "#7A6E62" },
			sizes = { 0.08, 0.08 },
			sizeJitter = 0.02,
			opacity = 0.5,
			rate = 10,
			lifetime = { 4, 7 },
			speed = { 0.2, 0.5 },
			swirl = 0.35,
			lit = 1,
			from = 0,
			flare = 40,
		}),
		layer({
			name = "AmberMotes",
			texture = "dot",
			offset = v(0, 2.5, -11),
			size = v(10, 4, 10),
			colors = { "#FFD27A", "#FFB84A" },
			sizes = { 0.1, 0.08 },
			sizeJitter = 0.02,
			opacity = 0.85,
			rate = 4,
			lifetime = { 3, 5 },
			speed = { 0.2, 0.5 },
			direction = "up",
			spread = 50,
			swirl = 0.3,
			glow = 1,
			brightness = 1.6,
			from = 0.5,
			flare = 12,
		}),
	},
	lights = {
		{
			offset = v(0, 1.5, -12),
			color = "#FFB84A",
			brightness = 0.45,
			range = 12,
			flicker = 0.1,
		},
	},
	grade = {
		tint = "#F4ECE0",
		saturation = -0.15,
		contrast = 0.05,
		brightness = 0,
		haze = "#B4A490",
		hazeAmount = 0.5,
	},
}

local treantLeaves = layer({
	name = "LeavesGreen",
	texture = "leaf",
	offset = v(0, 10.5, -10.5),
	size = v(15, 1.5, 16),
	colors = { "#9CC04A", "#86A83C" },
	sizes = { 0.42, 0.42 },
	sizeJitter = 0.1,
	opacity = 1,
	fadeIn = 0.1,
	fadeOut = 0.2,
	rate = 6,
	lifetime = { 6, 8 },
	speed = { 0.3, 0.8 },
	direction = "down",
	spread = 30,
	acceleration = v(0, -1.4, 0),
	drag = 0.9,
	spin = 50,
	swirl = 1.2,
	lit = 1,
	fps = { 3, 7 },
	from = 0,
	flare = 30,
})
local treantGold = table.clone(treantLeaves)
treantGold.name = "LeavesGold"
treantGold.colors = { "#E2B444", "#C8822E" }
treantGold.rate = 5
treantGold.from = 0.4

-- Treant: leaves fall and flutter through golden spores and fireflies, over
-- a low green mist.
local TREANT: Arena = {
	layers = {
		treantLeaves,
		treantGold,
		layer({
			name = "Spores",
			texture = "dot",
			offset = v(0, 2.5, -10.5),
			size = v(13, 4, 16),
			colors = { "#FFE88A", "#FFD24A" },
			sizes = { 0.09, 0.1, 0.07 },
			sizeJitter = 0.02,
			opacity = 0.9,
			rate = 12,
			lifetime = { 4, 7 },
			speed = { 0.1, 0.4 },
			direction = "up",
			spread = 70,
			swirl = 0.3,
			glow = 1,
			brightness = 1.6,
			from = 0,
			flare = 40,
		}),
		layer({
			name = "Fireflies",
			texture = "dot",
			offset = v(0, 2, -9),
			size = v(13, 3, 12),
			colors = { "#DAFF7A" },
			sizes = { 0.16, 0.16 },
			sizeJitter = 0.03,
			opacity = 1,
			blink = true,
			rate = 4,
			lifetime = { 5, 8 },
			speed = { 0.2, 0.5 },
			swirl = 0.6,
			glow = 1,
			brightness = 2,
			from = 0.3,
			flare = 10,
		}),
		layer({
			name = "GroveMist",
			texture = "mist",
			offset = v(0, 1.2, -11),
			size = v(12, 0.6, 14),
			colors = { "#A8C896", "#8EB08A" },
			sizes = { 6, 9 },
			sizeJitter = 1,
			opacity = 0.2,
			rate = 2.5,
			lifetime = { 8, 12 },
			speed = { 0.1, 0.3 },
			spin = 3,
			swirl = 0.15,
			glow = 0.2,
			lit = 0.5,
			from = 0.2,
			flare = 3,
		}),
	},
	lights = {
		{ offset = v(0, 3, -12), color = "#FFD24A", brightness = 0.55, range = 16, flicker = 0.1 },
	},
	grade = {
		tint = "#F2FFE2",
		saturation = 0.08,
		contrast = 0.03,
		brightness = 0,
		haze = "#8AB070",
		hazeAmount = 0.5,
	},
}

local guardianSparks = layer({
	name = "SparksLeft",
	texture = "dot",
	offset = v(-5.4, 0.4, -10),
	size = v(0.8, 0.2, 12),
	colors = { "#FFF2B8", "#FF9A3A", "#C8401A" },
	sizes = { 0.1, 0.08, 0.04 },
	sizeJitter = 0.02,
	opacity = 1,
	fadeIn = 0.05,
	fadeOut = 0.3,
	rate = 16,
	lifetime = { 0.9, 1.4 },
	speed = { 4, 7 },
	direction = "up",
	spread = 22,
	acceleration = v(0, -9, 0),
	glow = 1,
	brightness = 2.2,
	from = 0.2,
	flare = 40,
})

-- Guardian: sparks fountain up from the courtyard's edges as at a forge,
-- soot gathers overhead and ash drifts down, in a cold steel light.
local GUARDIAN: Arena = {
	layers = {
		guardianSparks,
		mirrored(guardianSparks, "SparksRight"),
		layer({
			name = "Soot",
			texture = "puff",
			offset = v(0, 7, -15),
			size = v(14, 3, 10),
			colors = { "#3A3842", "#2A2830" },
			sizes = { 6, 9, 12 },
			sizeJitter = 1.5,
			opacity = 0.32,
			rate = 2.2,
			lifetime = { 7, 10 },
			speed = { 0.4, 0.8 },
			direction = "up",
			spread = 35,
			spin = 5,
			swirl = 0.15,
			lit = 0.4,
			from = 0.3,
			flare = 4,
		}),
		layer({
			name = "Ash",
			texture = "flake",
			offset = v(0, 10, -10.5),
			size = v(14, 1.5, 16),
			colors = { "#A4A2AA", "#86848E" },
			sizes = { 0.16, 0.16 },
			sizeJitter = 0.05,
			opacity = 0.9,
			rate = 8,
			lifetime = { 7, 10 },
			speed = { 0.2, 0.5 },
			direction = "down",
			spread = 30,
			acceleration = v(0, -0.6, 0),
			drag = 0.6,
			spin = 40,
			swirl = 0.6,
			lit = 1,
			fps = { 3, 6 },
			from = 0,
			flare = 20,
		}),
		layer({
			name = "Embers",
			texture = "dot",
			offset = v(0, 2, -11),
			size = v(12, 3, 14),
			colors = { "#FFD08A", "#FF7A2A" },
			sizes = { 0.1, 0.05 },
			sizeJitter = 0.02,
			opacity = 0.9,
			rate = 8,
			lifetime = { 2.5, 4 },
			speed = { 0.5, 1.2 },
			direction = "up",
			spread = 40,
			acceleration = v(0, 0.6, 0),
			drag = 0.3,
			swirl = 0.7,
			glow = 1,
			brightness = 2,
			from = 0.5,
			flare = 30,
		}),
		layer({
			name = "SteelHaze",
			texture = "mist",
			offset = v(0, 1.3, -11),
			size = v(12, 0.6, 14),
			colors = { "#8E96AE", "#7A8098" },
			sizes = { 6, 9 },
			sizeJitter = 1,
			opacity = 0.16,
			rate = 2,
			lifetime = { 8, 11 },
			speed = { 0.1, 0.3 },
			spin = 3,
			swirl = 0.12,
			glow = 0.1,
			lit = 0.5,
			from = 0,
			flare = 3,
		}),
	},
	lights = {
		{ offset = v(-5.4, 1, -9), color = "#FF7A2A", brightness = 0.9, range = 10, flicker = 0.4 },
		{ offset = v(5.4, 1, -9), color = "#FF7A2A", brightness = 0.9, range = 10, flicker = 0.4 },
	},
	grade = {
		tint = "#E6EEFF",
		saturation = -0.1,
		contrast = 0.12,
		brightness = 0,
		haze = "#707890",
		hazeAmount = 0.5,
	},
}

-- Titan: ash falls, violet motes rise from the ground, a dark haze hangs
-- low and, late in the fight, red embers break loose.
local TITAN: Arena = {
	layers = {
		layer({
			name = "Ash",
			texture = "flake",
			offset = v(0, 10, -10.5),
			size = v(14, 1.5, 16),
			colors = { "#4A444C", "#5E5460" },
			sizes = { 0.2, 0.2 },
			sizeJitter = 0.06,
			opacity = 0.95,
			rate = 14,
			lifetime = { 6, 9 },
			speed = { 0.3, 0.6 },
			direction = "down",
			spread = 30,
			acceleration = v(0, -0.8, 0),
			drag = 0.6,
			spin = 40,
			swirl = 0.5,
			lit = 1,
			fps = { 3, 6 },
			from = 0,
			flare = 40,
		}),
		layer({
			name = "VoidMotes",
			texture = "dot",
			offset = v(0, 2, -10.5),
			size = v(13, 3, 16),
			colors = { "#F0A0FF", "#C060F0", "#8A30C0" },
			sizes = { 0.14, 0.12, 0.06 },
			sizeJitter = 0.03,
			opacity = 0.95,
			rate = 16,
			lifetime = { 3, 5 },
			speed = { 0.4, 1 },
			direction = "up",
			spread = 40,
			acceleration = v(0, 0.5, 0),
			drag = 0.3,
			swirl = 0.5,
			glow = 1,
			brightness = 2,
			from = 0,
			flare = 45,
		}),
		layer({
			name = "DarkHaze",
			texture = "puff",
			offset = v(0, 4.5, -15),
			size = v(14, 4, 10),
			colors = { "#2E1A36", "#24142A" },
			sizes = { 8, 11, 13 },
			sizeJitter = 1.5,
			opacity = 0.32,
			rate = 2.4,
			lifetime = { 8, 12 },
			speed = { 0.15, 0.4 },
			spin = 4,
			swirl = 0.12,
			lit = 0.3,
			from = 0.25,
			flare = 4,
		}),
		layer({
			name = "GroundSmoke",
			texture = "mist",
			offset = v(0, 1.2, -10.5),
			size = v(12, 0.6, 16),
			colors = { "#6A3460", "#3E2042" },
			sizes = { 6, 9 },
			sizeJitter = 1,
			opacity = 0.3,
			rate = 3.5,
			lifetime = { 7, 10 },
			speed = { 0.1, 0.3 },
			spin = 3,
			swirl = 0.15,
			glow = 0.15,
			lit = 0.4,
			from = 0,
			flare = 6,
		}),
		layer({
			name = "RedEmbers",
			texture = "dot",
			offset = v(0, 1.5, -11),
			size = v(12, 2, 14),
			colors = { "#FFB080", "#FF4A2A" },
			sizes = { 0.1, 0.05 },
			sizeJitter = 0.02,
			opacity = 0.95,
			rate = 8,
			lifetime = { 2, 3.5 },
			speed = { 0.5, 1.2 },
			direction = "up",
			spread = 35,
			drag = 0.3,
			swirl = 0.6,
			glow = 1,
			brightness = 2,
			from = 0.6,
			flare = 30,
		}),
	},
	lights = {
		{
			offset = v(0, 1.5, -12),
			color = "#D040FF",
			brightness = 0.85,
			range = 16,
			flicker = 0.15,
		},
		{ offset = v(-5, 1, -6), color = "#FF4A3A", brightness = 0.4, range = 9, flicker = 0.3 },
		{ offset = v(5, 1, -6), color = "#FF4A3A", brightness = 0.4, range = 9, flicker = 0.3 },
	},
	grade = {
		tint = "#ECDDF4",
		saturation = -0.12,
		contrast = 0.12,
		brightness = -0.04,
		haze = "#4A2A5A",
		hazeAmount = 0.6,
	},
}

BossArena.ARENAS = {
	dragon = DRAGON,
	serpent = SERPENT,
	golem = GOLEM,
	treant = TREANT,
	guardian = GUARDIAN,
	titan = TITAN,
} :: { [string]: Arena }

local function smoothstep(t: number): number
	t = math.clamp(t, 0, 1)
	return t * t * (3 - 2 * t)
end

-- How strong the arena is for a fight at this depth (the deepest nail's):
-- BASE as it starts, 1 as a nail goes home.
function BossArena.strength(depth: number): number
	local start = Config.BOSS_START_DEPTH
	local progress = math.clamp((depth - start) / (1 - start), 0, 1)
	return BossArena.BASE + (1 - BossArena.BASE) * progress
end

-- How much of a layer shows at this strength: none below its `from`, all
-- of it at 1.
function BossArena.share(from: number, strength: number): number
	return math.clamp((strength - from) / math.max(1 - from, 1e-3), 0, 1)
end

-- A flare's swell, `t` seconds after it began: up fast, then dying away.
function BossArena.flare(t: number): number
	if t < 0 or t >= BossArena.FLARE_TIME then
		return 0
	end
	local up = 0.25
	if t < up then
		return smoothstep(t / up)
	end
	local tail = (t - up) / (BossArena.FLARE_TIME - up)
	return (1 - tail) * math.exp(-tail * 2.5)
end

-- The arena coming in as the boss arrives (0 to 1 over RISE).
function BossArena.ramp(t: number): number
	return smoothstep(t / BossArena.RISE)
end

-- The arena dying away after the fight (1 to 0 over FADE).
function BossArena.fade(t: number): number
	return 1 - smoothstep(t / BossArena.FADE)
end

-- Particles a layer keeps in the air at full strength.
function BossArena.load(l: Layer): number
	return l.rate * l.lifetime[2]
end

return BossArena
