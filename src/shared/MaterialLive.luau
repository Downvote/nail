--!strict
-- Materials that live: a slow drift of colour over opal and aurora, a faint
-- glow off fire, holy, storm, spirit and star materials, soft clouds, blobs
-- or specks drifting across water, lava and the night sky, and see-through
-- gems, ice and ghosts. Request: "Have materials have shifting colors, faint
-- glows, effects, animated textures, is translucent, etc. Make as many as
-- possible, where suitable".
--
-- Pure data and maths, from each material's id, family, accent colour and
-- rarity (rarer lives more): the client's LiveLook draws it on slabs, hammer
-- parts and the menus' big previews, and Client.Controllers.BenchTone drifts
-- the colour of the looks in the world. Plain woods, stones and metals stay
-- as they are. Nothing here draws streaks: glows are even over the whole
-- part, and the drifting overlays are soft clouds, round blobs and dots.

local Config = require(script.Parent.Config)
local Types = require(script.Parent.Types)

local MaterialLive = {}

-- The drifting overlays (TextureIds names, white so a Texture's colour
-- tints them; tools/textures/make_textures.py draws them).
export type Drift = "LiveCloud" | "LiveBlobs" | "LiveSpecks"

-- How a glow moves: a slow breath, a flame's soft flutter, or a storm's dim
-- hum with now and then a flash, eased in and out.
export type Pulse = "breathe" | "flame" | "storm"

export type Shift = {
	colors: { string }, -- hex tints it drifts through, round and round
	period: number, -- seconds for the whole round
	depth: number, -- 0..1: how far toward them the look is tinted
}

export type Glow = {
	color: string, -- hex
	strength: number, -- 0..1
	pulse: Pulse,
	period: number, -- seconds per breath
}

export type Flow = {
	texture: Drift,
	color: string, -- hex
	opacity: number, -- 0..1 at its strongest
	speed: number, -- studs per second across a slab
	studs: number, -- studs per tile on a slab
	-- the tile is never smaller than this share of the part's longest side,
	-- so no face shows the image repeating (specks may repeat: random dots)
	span: number,
	angle: number, -- radians: the way it drifts across a face
}

export type Live = {
	shift: Shift?,
	glow: Glow?,
	flow: Flow?,
	clear: number?, -- how see-through a slab of it is (Transparency)
}

---------------------------------------------------------------------------
-- Small helpers
---------------------------------------------------------------------------
local function hexRgb(hex: string): (number, number, number)
	local r = tonumber(string.sub(hex, 2, 3), 16) or 255
	local g = tonumber(string.sub(hex, 4, 5), 16) or 255
	local b = tonumber(string.sub(hex, 6, 7), 16) or 255
	return r / 255, g / 255, b / 255
end

local function rgbHex(r: number, g: number, b: number): string
	local function byte(v: number): number
		return math.clamp(math.floor(v * 255 + 0.5), 0, 255)
	end
	return string.format("#%02X%02X%02X", byte(r), byte(g), byte(b))
end

local function luminance(hex: string): number
	local r, g, b = hexRgb(hex)
	return 0.3 * r + 0.59 * g + 0.11 * b
end

-- `hex` taken `k` of the way to white
local function lighten(hex: string, k: number): string
	local r, g, b = hexRgb(hex)
	return rgbHex(r + (1 - r) * k, g + (1 - g) * k, b + (1 - b) * k)
end

-- A number 0..1 fixed for each id, so materials don't breathe in step.
function MaterialLive.phase(id: string): number
	local h = 7
	for i = 1, #id do
		h = (h * 31 + string.byte(id, i)) % 1000003
	end
	return (h % 1000) / 1000
end

-- 0 for the commonest materials, 1 for the rarest (1 in 100 million).
local function rarity(chance: number): number
	return math.clamp(math.log10(math.max(chance, 1)) / 8, 0, 1)
end

local function has(id: string, words: { string }): boolean
	for _, word in words do
		if string.find(id, word, 1, true) then
			return true
		end
	end
	return false
end

---------------------------------------------------------------------------
-- Shifting colour: tints drifted through (light ones, so the paint keeps
-- its depth). First group whose words are in the id wins.
---------------------------------------------------------------------------
local RAINBOW = { "#FF9A9A", "#FFD98A", "#B4FF9A", "#8AE6FF", "#B09AFF", "#FF9AE6" }

type ShiftGroup = { words: { string }, colors: { string }, depth: number }

local SHIFTS: { ShiftGroup } = {
	{
		-- play of colour: opals, prisms, rainbows, beetle shells and the
		-- materials made of every possibility
		words = {
			"opal",
			"rainbow",
			"prism",
			"kaleidoscope",
			"omni",
			"everything",
			"multiverse",
			"infinit",
			"possibility",
			"chaos",
			"missingtexture",
			"mirror",
			"luck",
			"wishing",
			"wishlight",
			"wishstone",
			"fairy",
			"faeglass",
			"pixie",
			"unicorn",
			"peacock",
			"bismuth",
			"labradorite",
			"hypercube",
			"dimension",
			"realityshard",
			"paradox",
			"lucid",
			"mirage",
			"illusion",
			"scarab",
			"moonbow",
			"twinworld",
		},
		colors = RAINBOW,
		depth = 0.3,
	},
	{
		words = { "aurora", "boreal" },
		colors = { "#8AFFC0", "#8AE0FF", "#C49AFF" },
		depth = 0.3,
	},
	{
		words = {
			"nebula",
			"galaxy",
			"galactic",
			"cosmicweb",
			"hyperspace",
			"wormhole",
			"spacetime",
			"pocketuniverse",
			"quasar",
		},
		colors = { "#FF9ADE", "#9AB0FF", "#D09AFF" },
		depth = 0.26,
	},
	{
		words = {
			"dream",
			"reverie",
			"twilight",
			"lullaby",
			"slumber",
			"gloam",
			"oracle",
			"scry",
			"astral",
			"aether",
			"ether",
			"veil",
			"limbo",
		},
		colors = { "#D2B0FF", "#FFB0D8", "#B0D0FF" },
		depth = 0.22,
	},
	{
		words = {
			"whirlpool",
			"maelstrom",
			"tide",
			"ocean",
			"aqua",
			"siren",
			"leviathan",
			"seaglass",
		},
		colors = { "#9AE0FF", "#9AFFE0", "#B0C8FF" },
		depth = 0.2,
	},
	{
		-- a pearl's and a moonstone's soft sheen
		words = { "pearl", "moonstone", "moonopal", "nacre", "celestite" },
		colors = { "#FFD6EC", "#D6F2FF", "#FFF2D6" },
		depth = 0.18,
	},
}

-- The rarest materials with an accent breathe toward it.
local BREATH_FROM = 100000 -- Mythic and rarer

---------------------------------------------------------------------------
-- Faint glow: even over the whole part (a soft film and a little light on
-- what's round it), never in streaks. Colour from the material's accent
-- where it is light enough to read as light, else the group's.
---------------------------------------------------------------------------
type GlowGroup = { words: { string }, color: string, strength: number, pulse: Pulse }

local GLOWS: { GlowGroup } = {
	{
		-- living light: fireflies, glow-worms, anglerfish, glowing caps
		words = {
			"firefly",
			"glowworm",
			"angler",
			"jelly",
			"funguswood",
			"mushroomwood",
			"everspore",
			"wispcap",
			"wispwood",
			"wisplantern",
		},
		color = "#D8FF8A",
		strength = 0.55,
		pulse = "breathe",
	},
	{
		words = {
			"fire",
			"flame",
			"lava",
			"magma",
			"molten",
			"ember",
			"blaze",
			"cinder",
			"solar",
			"sunstone",
			"suncrown",
			"sunbeam",
			"sunshrine",
			"phoenix",
			"kilonova",
			"supernova",
			"redgiant",
			"bluegiant",
			"protostar",
			"hearth",
			"bigbang",
			"sulfur",
			"brimstone",
			"prominence",
			"plasma",
			"volcan",
		},
		color = "#FF9A4A",
		strength = 0.75,
		pulse = "flame",
	},
	{
		words = {
			"storm",
			"lightning",
			"thunder",
			"spark",
			"magnetar",
			"pulsar",
			"tempest",
			"bolt",
			"fulgurite",
		},
		color = "#A8D8FF",
		strength = 0.65,
		pulse = "storm",
	},
	{
		words = {
			"holy",
			"angel",
			"seraph",
			"heaven",
			"glory",
			"halo",
			"hymn",
			"psalm",
			"choir",
			"cherub",
			"miracle",
			"blessed",
			"luminite",
			"lantern",
			"afterglow",
			"dewlight",
			"lightstone",
			"dawnstar",
			"daybreak",
			"zenith",
			"grail",
			"paradise",
			"throne",
			"starcrown",
			"godforge",
			"godseye",
			"empyrean",
			"firmament",
			"sanctum",
			"reliquary",
			"manna",
			"ambrosia",
			"elysium",
			"nimbus",
			"spheresong",
			"solidsunbeam",
			"wishlight",
		},
		color = "#FFE9A8",
		strength = 0.6,
		pulse = "breathe",
	},
	{
		words = { "slime", "venom", "toxic", "acid" },
		color = "#9DFF6A",
		strength = 0.55,
		pulse = "breathe",
	},
	{
		words = {
			"arcane",
			"mana",
			"rune",
			"sigil",
			"glyph",
			"magus",
			"enchant",
			"spell",
			"witch",
			"hexbark",
			"ward",
			"leystone",
			"alchemy",
			"scry",
			"oracle",
			"astral",
			"aether",
			"golem",
			"druid",
			"dryad",
			"fae",
			"pixie",
			"fairy",
			"unicorn",
			"wishing",
			"dream",
			"illusion",
			"chaos",
			"timecrystal",
			"paradox",
			"seal",
		},
		color = "#B48CFF",
		strength = 0.5,
		pulse = "breathe",
	},
	{
		words = {
			"spirit",
			"soul",
			"ghost",
			"phantom",
			"wraith",
			"banshee",
			"haunt",
			"specter",
			"limbo",
			"veil",
			"whisper",
		},
		color = "#A8F0FF",
		strength = 0.45,
		pulse = "breathe",
	},
	{
		words = {
			"void",
			"abyss",
			"darkmatter",
			"blackhole",
			"nightmare",
			"shadow",
			"antimatter",
			"darknebula",
			"eclipse",
			"cursed",
			"gloam",
			"singularity",
			"neutronium",
		},
		color = "#9A6BFF",
		strength = 0.45,
		pulse = "breathe",
	},
	{
		words = {
			"star",
			"comet",
			"meteor",
			"nebula",
			"galaxy",
			"galactic",
			"celestial",
			"cosmic",
			"moonlantern",
			"moonstone",
			"lunar",
			"constellation",
			"zodiac",
			"whitedwarf",
			"wormhole",
			"quasar",
		},
		color = "#CFE0FF",
		strength = 0.4,
		pulse = "breathe",
	},
}

-- not glowing, though their names say so
local GLOW_NOT =
	{ "starling", "starshiphull", "sunkenbronze", "frozenflame", "meteorite", "meteornickel" }

-- Any other material with a light accent, of these families, glows a
-- little in it.
local GLOW_FAMILIES: { [string]: boolean } = { elemental = true, cosmic = true }
local GLOW_PLAIN = 0.3

---------------------------------------------------------------------------
-- Drifting overlays
---------------------------------------------------------------------------
type FlowGroup = {
	words: { string },
	texture: Drift,
	opacity: number,
	speed: number,
	studs: number,
	span: number,
}

local FLOWS: { FlowGroup } = {
	{
		words = {
			"lava",
			"magma",
			"molten",
			"slime",
			"jelly",
			"plasma",
			"solar",
			"prominence",
			"sulfurlava",
		},
		texture = "LiveBlobs",
		opacity = 0.34,
		speed = 0.12,
		studs = 4,
		span = 1,
	},
	{
		words = {
			"water",
			"ocean",
			"tide",
			"river",
			"whirlpool",
			"maelstrom",
			"rain",
			"mist",
			"fog",
			"cloud",
			"nimbus",
			"wind",
			"zephyr",
			"gale",
			"skyglass",
			"skyriver",
			"skywhale",
			"aurora",
			"veil",
			"ether",
			"ghost",
			"phantom",
			"spirit",
			"soul",
			"wraith",
			"banshee",
			"haunt",
			"gossamer",
			"limbo",
			"nebula",
			"stormstone",
			"stormrock",
			"tempest",
			"aqua",
			"siren",
			"dreamsnow",
			"dewlight",
		},
		texture = "LiveCloud",
		opacity = 0.28,
		speed = 0.25,
		studs = 6,
		span = 1,
	},
	{
		words = {
			"star",
			"galaxy",
			"galactic",
			"constellation",
			"cosmic",
			"void",
			"stardust",
			"firmament",
			"universe",
			"astral",
			"zodiac",
			"moondust",
			"comet",
			"quasar",
			"pulsar",
			"darkmatter",
			"blackhole",
			"wormhole",
			"spheresong",
			"elysiumdust",
			"limbodust",
		},
		texture = "LiveSpecks",
		opacity = 0.5,
		speed = 0.08,
		studs = 3,
		span = 0.5,
	},
}

local FLOW_NOT = { "starling", "starshiphull", "cloudcedar", "cloudmarble", "cloudstone" }

---------------------------------------------------------------------------
-- See-through: gems, ice and glass, jellies and water, ghosts and mist.
---------------------------------------------------------------------------
type ClearGroup = { words: { string }, clear: number, anyFamily: boolean }

local CLEARS: { ClearGroup } = {
	{
		words = {
			"ghost",
			"phantom",
			"spirit",
			"wraith",
			"wisp",
			"soul",
			"ether",
			"veil",
			"gossamer",
			"mist",
			"fog",
			"banshee",
		},
		clear = 0.3,
		anyFamily = true,
	},
	{
		words = { "jelly", "slime", "bubble", "dew", "water", "snowglobe", "tear" },
		clear = 0.25,
		anyFamily = false,
	},
	{
		words = {
			"ice",
			"frost",
			"glass",
			"crystal",
			"quartz",
			"diamond",
			"prism",
			"hail",
			"comaice",
		},
		clear = 0.22,
		anyFamily = false,
	},
}

-- gems that light doesn't pass through
local OPAQUE_GEMS = {
	"jade",
	"malachite",
	"lapis",
	"tigerseye",
	"agate",
	"onyx",
	"opal",
	"labradorite",
	"turquoise",
	"geode",
	"jasper",
	"pearl",
	"tektite",
}
local CLEAR_GEM = 0.15
-- frozen ground, frosted rock, sand and shell stay solid (and "ice" is in
-- "solstice" and "cosmiceggshell")
local CLEAR_NOT = { "permafrost", "froststone", "solstice", "cosmiceggshell", "hourglasssand" }
-- solid things whose names have see-through words in them
local CLEAR_NOT_FAMILY: { [string]: boolean } = { wood = true, metal = true, stone = true }
local CLEAR_MAX = 0.36

---------------------------------------------------------------------------
-- Building each material's life
---------------------------------------------------------------------------
local function shiftOf(m: Types.MaterialDef, r: number): Shift?
	for _, group in SHIFTS do
		if has(m.id, group.words) then
			return {
				colors = group.colors,
				period = 10 + 6 * MaterialLive.phase(m.id .. "~shift"),
				depth = group.depth * (0.75 + 0.35 * r),
			}
		end
	end
	local accent = m.accent
	if accent and m.chance >= BREATH_FROM and luminance(accent) > 0.25 then
		return {
			colors = { "#FFFFFF", lighten(accent, 0.25) },
			period = 8 + 4 * MaterialLive.phase(m.id .. "~shift"),
			depth = 0.14 + 0.1 * r,
		}
	end
	return nil
end

local function glowColor(m: Types.MaterialDef, fallback: string): string
	local accent = m.accent
	if accent and luminance(accent) > 0.4 then
		return accent
	end
	return fallback
end

local function glowOf(m: Types.MaterialDef, r: number): Glow?
	if has(m.id, GLOW_NOT) then
		return nil
	end
	local scale = 0.55 + 0.45 * r
	local period = 3 + 3 * MaterialLive.phase(m.id .. "~glow")
	for _, group in GLOWS do
		if has(m.id, group.words) then
			return {
				color = glowColor(m, group.color),
				strength = group.strength * scale,
				pulse = group.pulse,
				period = period,
			}
		end
	end
	local accent = m.accent
	if accent and GLOW_FAMILIES[m.family] and luminance(accent) > 0.4 then
		return { color = accent, strength = GLOW_PLAIN * scale, pulse = "breathe", period = period }
	end
	return nil
end

local function flowOf(m: Types.MaterialDef, r: number): Flow?
	if has(m.id, FLOW_NOT) then
		return nil
	end
	for _, group in FLOWS do
		if has(m.id, group.words) then
			local accent = m.accent
			local color = if accent and luminance(accent) > 0.35
				then lighten(accent, 0.3)
				else lighten(m.color, 0.6)
			return {
				texture = group.texture,
				color = color,
				opacity = group.opacity * (0.7 + 0.3 * r),
				speed = group.speed,
				studs = group.studs,
				span = group.span,
				angle = MaterialLive.phase(m.id .. "~flow") * 2 * math.pi,
			}
		end
	end
	return nil
end

local function clearOf(m: Types.MaterialDef, r: number): number?
	local base: number? = nil
	for _, group in CLEARS do
		if has(m.id, group.words) and (group.anyFamily or not CLEAR_NOT_FAMILY[m.family]) then
			base = group.clear
			break
		end
	end
	if not base and m.family == "gem" then
		base = CLEAR_GEM
	end
	if not base or has(m.id, CLEAR_NOT) or (m.family == "gem" and has(m.id, OPAQUE_GEMS)) then
		return nil
	end
	return math.min(CLEAR_MAX, base + 0.05 * r)
end

local BY_ID: { [string]: Live } = {}
for _, m in Config.MATERIALS do
	local r = rarity(m.chance)
	local live: Live = {
		shift = shiftOf(m, r),
		glow = glowOf(m, r),
		flow = flowOf(m, r),
		clear = clearOf(m, r),
	}
	if live.shift or live.glow or live.flow or live.clear then
		BY_ID[m.id] = live
	end
end
MaterialLive.BY_ID = BY_ID

-- A material's life, or nil for one that stays as painted.
function MaterialLive.get(materialId: string): Live?
	return BY_ID[materialId]
end

---------------------------------------------------------------------------
-- Over time
---------------------------------------------------------------------------
local function smooth(x: number): number
	return x * x * (3 - 2 * x)
end

-- The colour multiplier (r, g, b, each 0..1) a shifting material wears at
-- time `t` (seconds): its tints in turn, eased from one to the next, each
-- brought up to full brightness so only the hue changes, `depth` of the way
-- from white.
-- each shift's colours as numbers, read once (tint runs 20 times a second)
local parsed: { [Shift]: { number } } = {}

local function rgbOf(shift: Shift): { number }
	local rgb = parsed[shift]
	if not rgb then
		rgb = {}
		for _, hex in shift.colors do
			local r, g, b = hexRgb(hex)
			table.insert(rgb, r)
			table.insert(rgb, g)
			table.insert(rgb, b)
		end
		parsed[shift] = rgb
	end
	return rgb
end

function MaterialLive.tint(shift: Shift, t: number, phase: number): (number, number, number)
	local count = #shift.colors
	local p = ((t / shift.period + phase) % 1) * count
	local i = math.floor(p)
	local f = smooth(p - i)
	local rgb = rgbOf(shift)
	local a, z = i * 3, ((i + 1) % count) * 3
	local r1, g1, b1 = rgb[a + 1], rgb[a + 2], rgb[a + 3]
	local r2, g2, b2 = rgb[z + 1], rgb[z + 2], rgb[z + 3]
	local r, g, b = r1 + (r2 - r1) * f, g1 + (g2 - g1) * f, b1 + (b2 - b1) * f
	local top = math.max(r, g, b, 1e-6)
	r, g, b = r / top, g / top, b / top
	local d = shift.depth
	return 1 + (r - 1) * d, 1 + (g - 1) * d, 1 + (b - 1) * d
end

-- A fixed pseudo-random 0..1 for an integer step and a phase.
local function hash(n: number, phase: number): number
	local v = math.sin(n * 12.9898 + phase * 78.233) * 43758.5453
	return v - math.floor(v)
end

-- A storm's flash (request: "make storm/lightning flashes ease into the
-- flash and then ease out instead of just flashing"): it eases up to full
-- over FLASH_RISE seconds, holds FLASH_HOLD, then eases back down over
-- FLASH_FALL. FLASH_RATE times a second a flash may start, one time in
-- 1 / FLASH_CHANCE.
local FLASH_RISE = 0.15
local FLASH_HOLD = 0.05
local FLASH_FALL = 0.45
local FLASH_CHANCE = 0.06
MaterialLive.FLASH_RATE = 6
-- seconds from a flash's start to the middle of its brightest moment
MaterialLive.FLASH_PEAK = FLASH_RISE + FLASH_HOLD / 2

-- How lit a storm's flash is `u` seconds after it started, 0..1: an
-- ease-in-out up, a moment at full, an ease-in-out down.
function MaterialLive.flash(u: number): number
	if u <= 0 then
		return 0
	end
	if u < FLASH_RISE then
		return 0.5 - 0.5 * math.cos(math.pi * u / FLASH_RISE)
	end
	u -= FLASH_RISE
	if u <= FLASH_HOLD then
		return 1
	end
	u -= FLASH_HOLD
	if u < FLASH_FALL then
		return 0.5 + 0.5 * math.cos(math.pi * u / FLASH_FALL)
	end
	return 0
end

-- the most chances back a flash still lit now can have started
local FLASH_BACK = math.ceil((FLASH_RISE + FLASH_HOLD + FLASH_FALL) * MaterialLive.FLASH_RATE)

-- How bright a glow is at time `t`, 0..1 (times its strength when drawn).
function MaterialLive.level(glow: Glow, t: number, phase: number): number
	local x = t / glow.period + phase
	if glow.pulse == "flame" then
		local tau = 2 * math.pi
		local n = 0.5 * math.sin(t * 5.3 + phase * tau)
			+ 0.3 * math.sin(t * 8.9 + phase * 11)
			+ 0.2 * math.sin(t * 13.7 + phase * 23)
		return math.clamp(0.82 + 0.18 * n, 0, 1)
	elseif glow.pulse == "storm" then
		-- a dim hum, and now and then a flash eased in and out over it
		local hum = 0.58 + 0.06 * math.sin(x * 2 * math.pi)
		local rate = MaterialLive.FLASH_RATE
		local now = math.floor(t * rate)
		local lit = 0
		for step = now - FLASH_BACK, now do
			if hash(step, phase) > 1 - FLASH_CHANCE then
				lit = math.max(lit, MaterialLive.flash(t - step / rate))
			end
		end
		return hum + (1 - hum) * lit
	end
	return 0.7 + 0.3 * (0.5 + 0.5 * math.sin(x * 2 * math.pi))
end

-- How many materials have each kind of life (for docs and tests).
function MaterialLive.counts(): { [string]: number }
	local out = { shift = 0, glow = 0, flow = 0, clear = 0, any = 0 }
	for _, live in BY_ID do
		out.any += 1
		if live.shift then
			out.shift += 1
		end
		if live.glow then
			out.glow += 1
		end
		if live.flow then
			out.flow += 1
		end
		if live.clear then
			out.clear += 1
		end
	end
	return out
end

MaterialLive.hexRgb = hexRgb

return MaterialLive
