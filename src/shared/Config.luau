--!strict
-- All tunable gameplay numbers and content tables live here.
-- NOTE: replicated to clients. Nothing secret; the server never trusts a
-- client-reported value from this file.

local Types = require(script.Parent.Types)

type MaterialDef = Types.MaterialDef
type LevelDef = Types.LevelDef
type RarityDef = Types.RarityDef
type HammerTemplate = Types.HammerTemplate
type EffectDef = Types.EffectDef
type BossDef = Types.BossDef

local function deepFreeze<T>(t: T): T
	if type(t) == "table" and not table.isfrozen(t :: any) then
		for _, v in t :: any do
			deepFreeze(v)
		end
		table.freeze(t :: any)
	end
	return t
end

local Config = {}

---------------------------------------------------------------------------
-- Geometry (studs). Logic and visuals share these so what you see is what
-- the server scores. "Sway units" = studs / SWAY_HALF_WIDTH, so the hammer
-- always travels between -1 and +1.
---------------------------------------------------------------------------
Config.SWAY_HALF_WIDTH = 3.2
Config.NAIL_EXPOSED = 3.4 -- nail length above the surface at depth 0
Config.NAIL_HEAD_RADIUS = 0.45
Config.HAMMER_FACE_HALF = 0.9 -- times hammer size
Config.PERFECT_HALF = 0.5 -- times the power's window and the level's windowMult
Config.GOOD_HALF = 0.95 -- times the power's window and the level's windowMult
Config.MAX_TILT = math.rad(35) -- nail tilt at |bend| = 1

---------------------------------------------------------------------------
-- Strike tuning
---------------------------------------------------------------------------
Config.BASE_DEPTH = 0.07 -- fraction of a nail per strike at power 1, hardness 1
Config.QUALITY_DEPTH = { Perfect = 1, Good = 0.6, Off = 0.25, Miss = 0 }
Config.BEND_PER_OFFSET = 2.0 -- bend per sway unit outside the perfect window
Config.PERFECT_STRAIGHTEN = 0.1 -- perfect hits pull bend this much toward 0
Config.BENT_DEPTH_PENALTY = 0.5 -- depth lost at full bend (scales linearly)
-- Break-through: when this many perfect hits at a strike's strength would
-- drive a fresh nail, the nail's first strike (any hit that touches it)
-- drives it whole, then carries on through each next material that is just
-- as weak against the blow, until one holds. At most BREAK_THROUGH_MAX nails
-- per strike.
Config.BREAK_THROUGH_HITS = 3
Config.BREAK_THROUGH_MAX = 50

-- Every hit that touches the nail adds to the combo, even a glancing one; only
-- a clean miss breaks it (and empties the bar).
Config.COMBO_GAIN = { Perfect = 0.14, Good = 0.06, Off = 0.03, Miss = -1 }
Config.COMBO_BONUS = 2.0 -- strength = 1 + fill * COMBO_BONUS
-- Both scale with the hammer's combo speed: it keeps the combo longer.
Config.COMBO_GRACE = 1.0 -- seconds after a strike before the bar drains
Config.COMBO_DRAIN = 0.22 -- fill lost per second once draining
-- Each hit in a row speeds the sway up by this much, up to the cap
-- (1.5x at a 5-hit streak). Back to normal speed after a miss or when the bar runs dry.
Config.COMBO_SWAY_STEP = 0.1
Config.COMBO_SWAY_MAX = 1.5

-- No cooldown between strikes. This tiny gap (faster than anyone clicks) only
-- stops one strike timestamp from being sent over and over.
Config.MIN_STRIKE_GAP = 0.06
Config.START_DELAY = 1.5 -- seconds before the hammer starts swinging
Config.RESUME_DELAY = 1 -- seconds after un-pausing before it swings again
Config.NAIL_TRANSITION = 1.6 -- pause between nails
Config.NAIL_LENGTH_MM = 100

-- How stale a client strike timestamp may be (seconds): a base allowance for
-- frame time and jitter, plus a share of the player's round-trip ping, capped.
-- Wider windows forgive lag but let a cheater pick a better moment.
Config.STRIKE_LAG_BASE = 0.1
Config.STRIKE_LAG_PING_SHARE = 0.75
Config.STRIKE_LAG_MAX = 0.45
Config.STRIKE_FUTURE_TOLERANCE = 0.05

---------------------------------------------------------------------------
-- Economy / persistence
---------------------------------------------------------------------------
Config.PROFILE_VERSION = 5
Config.AUTOSAVE_INTERVAL = 60
Config.MAX_HAMMERS = 100
Config.SELL_CONFIRM_ORDER = 3 -- selling a hammer of this rarity order (Rare) and up asks twice
Config.HISTORY_LENGTH = 20 -- runs kept for Run History
Config.STATION_COUNT = 12
Config.STATION_SPACING = 64

---------------------------------------------------------------------------
-- Levels: how hard the nail is, by how far into the run it is. These are
-- the old material ladder's numbers; past the last level the run goes
-- endless, each extra level scaled by the ENDLESS_* factors.
---------------------------------------------------------------------------
Config.LEVELS = {
	{ hardness = 1, swayPeriod = 2.6, windowMult = 1, bendFactor = 0.7, coinsPerMm = 1 },
	{ hardness = 1.6, swayPeriod = 2.45, windowMult = 0.9, bendFactor = 0.8, coinsPerMm = 2 },
	{ hardness = 2.5, swayPeriod = 2.3, windowMult = 0.81, bendFactor = 0.9, coinsPerMm = 4 },
	{ hardness = 4, swayPeriod = 2.15, windowMult = 0.73, bendFactor = 1.02, coinsPerMm = 8 },
	{ hardness = 6.5, swayPeriod = 2, windowMult = 0.66, bendFactor = 1.15, coinsPerMm = 15 },
	{ hardness = 10, swayPeriod = 1.9, windowMult = 0.6, bendFactor = 1.3, coinsPerMm = 28 },
	{ hardness = 16, swayPeriod = 1.8, windowMult = 0.55, bendFactor = 1.45, coinsPerMm = 50 },
	{ hardness = 25, swayPeriod = 1.7, windowMult = 0.51, bendFactor = 1.62, coinsPerMm = 90 },
	{ hardness = 40, swayPeriod = 1.6, windowMult = 0.48, bendFactor = 1.8, coinsPerMm = 160 },
	{ hardness = 65, swayPeriod = 1.5, windowMult = 0.45, bendFactor = 2, coinsPerMm = 300 },
} :: { LevelDef }

Config.ENDLESS_HARDNESS = 1.6
Config.ENDLESS_COINS = 1.6
Config.ENDLESS_SWAY = 0.97
Config.ENDLESS_MIN_SWAY = 1.25
Config.ENDLESS_WINDOW = 0.95 -- timing windows keep shrinking...
Config.ENDLESS_MIN_WINDOW = 0.25
Config.ENDLESS_BEND = 1.05 -- ...and mistakes keep bending harder
Config.ENDLESS_MAX_BEND = 3

-- A rarer material is a little harder and pays much more:
--   hardness x (1 + MATERIAL_HARDNESS * log10(chance))
--   coins    x chance ^ MATERIAL_COINS
Config.MATERIAL_HARDNESS = 0.06
Config.MATERIAL_COINS = 0.35

---------------------------------------------------------------------------
-- Luck. Every nail's material is rolled: material X (1 in X) or anything
-- rarer comes up with chance luck / X. A run's luck starts at 1 and each
-- material broken adds LUCK_PER_BREAK times the hammer's luck stat, so a
-- run climbs the more it breaks, and a luckier hammer climbs faster.
---------------------------------------------------------------------------
Config.LUCK_PER_BREAK = 1

-- The next material is announced as the old one splits. Rarer ones hold the
-- breather between nails a little longer for their reveal (seconds added,
-- by rarity order); a boss takes BOSS_INTRO to arrive.
Config.REVEAL_EXTRA = { 0, 0, 0.3, 0.6, 1.0, 1.4, 1.8, 2.2 }

---------------------------------------------------------------------------
-- Rarities, by chance: a material is the first rarity whose `below` its
-- chance is under. A hammer has its material's rarity.
---------------------------------------------------------------------------
Config.RARITIES = {
	{ id = "Common", order = 1, color = "#B6A6AA", below = 10, scrapValue = 5 },
	{ id = "Uncommon", order = 2, color = "#86CC5E", below = 100, scrapValue = 20 },
	{ id = "Rare", order = 3, color = "#5AA8FF", below = 1000, scrapValue = 80 },
	{ id = "Epic", order = 4, color = "#C77DFF", below = 10000, scrapValue = 300 },
	{ id = "Legendary", order = 5, color = "#FFB347", below = 100000, scrapValue = 1200 },
	{ id = "Mythic", order = 6, color = "#FF4D6D", below = 1000000, scrapValue = 5000 },
	{ id = "Cosmic", order = 7, color = "#A66BFF", below = 10000000, scrapValue = 20000 },
	{ id = "Transcendent", order = 8, color = "#FFB8F4", below = math.huge, scrapValue = 100000 },
} :: { RarityDef }

local function rarityOf(chance: number): string
	for _, rarity in Config.RARITIES do
		if chance < rarity.below then
			return rarity.id
		end
	end
	return "Transcendent"
end

---------------------------------------------------------------------------
-- Materials, commonest first. The first ten are the old ladder: with the
-- starter hammer a run climbs them about one a nail, as it always did.
-- Every material gives its own hammer when it breaks. The rarest are
-- guarded by bosses (Config.BOSSES).
---------------------------------------------------------------------------
type MaterialSpec = {
	id: string,
	name: string,
	chance: number,
	family: Types.MaterialFamily,
	color: string,
	accent: string?,
	impact: Types.ImpactKind,
	robloxMaterial: string,
	boss: string?,
	description: string,
	hammerName: string?,
	effects: { EffectDef }?,
	effectName: string?,
	headColor: string?,
	handleColor: string?,
}

local function m(
	id: string,
	name: string,
	chance: number,
	family: Types.MaterialFamily,
	color: string,
	impact: Types.ImpactKind,
	robloxMaterial: string,
	description: string,
	extra: { [string]: any }?
): MaterialSpec
	local spec: { [string]: any } = {
		id = id,
		name = name,
		chance = chance,
		family = family,
		color = color,
		impact = impact,
		robloxMaterial = robloxMaterial,
		description = description,
	}
	if extra then
		for key, value in extra do
			spec[key] = value
		end
	end
	return spec :: any
end

local function fx(kind: Types.EffectKind, value: number, extra: { [string]: number }?): EffectDef
	local effect: { [string]: any } = { kind = kind, value = value }
	if extra then
		for key, v in extra do
			effect[key] = v
		end
	end
	return effect :: any
end

local MATERIAL_SPECS: { MaterialSpec } = {
	-- the old ladder
	m(
		"balsa",
		"Balsa",
		2,
		"wood",
		"#E2AA6C",
		"wood",
		"Wood",
		"Light as a feather and soft as butter."
	),
	m(
		"pine",
		"Pine",
		3,
		"wood",
		"#CF8548",
		"wood",
		"Wood",
		"A friendly softwood with a few stubborn knots."
	),
	m(
		"oak",
		"Oak",
		4,
		"wood",
		"#A5603A",
		"wood",
		"Wood",
		"A sturdy hardwood. Steady hands drive it clean."
	),
	m(
		"brick",
		"Brick",
		5,
		"stone",
		"#B0614A",
		"stone",
		"Brick",
		"Fired clay that bites back at sloppy blows."
	),
	m(
		"concrete",
		"Concrete",
		6,
		"stone",
		"#A39AA4",
		"stone",
		"Concrete",
		"Dense and dusty. Every strike counts."
	),
	m(
		"granite",
		"Granite",
		8,
		"stone",
		"#7C7282",
		"stone",
		"Granite",
		"Old mountain stone. Only true strikes sink in."
	),
	m(
		"steel",
		"Steel",
		10,
		"metal",
		"#A7ABB5",
		"metal",
		"DiamondPlate",
		"Plate steel that rings with every hit."
	),
	m(
		"titanium",
		"Titanium",
		12,
		"metal",
		"#6A6F7C",
		"metal",
		"Metal",
		"Aerospace metal that shrugs off weak swings."
	),
	m(
		"obsidian",
		"Obsidian",
		15,
		"stone",
		"#241B30",
		"crystal",
		"Basalt",
		"Volcanic glass, sharp and unforgiving.",
		{
			accent = "#7B3FC4",
		}
	),
	m(
		"adamantite",
		"Adamantite",
		20,
		"metal",
		"#3FB8C9",
		"metal",
		"Metal",
		"The legendary ore. And the forge goes deeper.",
		{
			accent = "#9CF5FF",
		}
	),
	-- beyond the ladder
	m(
		"marble",
		"Marble",
		25,
		"stone",
		"#E9E3EC",
		"stone",
		"Marble",
		"Polished white stone with grey veins."
	),
	m("silver", "Silver", 30, "metal", "#C9CED8", "metal", "Metal", "Bright, soft and ringing."),
	m(
		"quartz",
		"Quartz",
		40,
		"gem",
		"#F3DCEB",
		"crystal",
		"Glass",
		"Milky rose crystal in tight columns."
	),
	m(
		"coral",
		"Coral",
		50,
		"organic",
		"#F07A6A",
		"stone",
		"Pebble",
		"Reef coral, brittle and full of holes."
	),
	m(
		"gold",
		"Gold",
		60,
		"metal",
		"#F2B33A",
		"metal",
		"Foil",
		"Heavy, warm and worth every swing."
	),
	m(
		"amethyst",
		"Amethyst",
		75,
		"gem",
		"#9A5CD6",
		"crystal",
		"Glass",
		"Purple crystal that splits in clean planes."
	),
	m(
		"fossil",
		"Fossil Stone",
		100,
		"stone",
		"#C9B48E",
		"stone",
		"Sandstone",
		"Sandstone with old shells pressed inside."
	),
	m(
		"ice",
		"Ice",
		125,
		"elemental",
		"#A8DDF5",
		"crystal",
		"Ice",
		"Glacier ice that never melts at the forge.",
		{
			accent = "#E6FBFF",
		}
	),
	m(
		"emerald",
		"Emerald",
		150,
		"gem",
		"#2FBF6A",
		"crystal",
		"Glass",
		"Deep green gemstone, flawless and hard."
	),
	m(
		"runestone",
		"Runestone",
		200,
		"stone",
		"#6E7A8C",
		"stone",
		"Slate",
		"Carved slate whose runes still glow.",
		{
			accent = "#6FD3FF",
		}
	),
	m(
		"sapphire",
		"Sapphire",
		250,
		"gem",
		"#2F62E0",
		"crystal",
		"Glass",
		"Blue as the deep sea, hard as steel."
	),
	m("ruby", "Ruby", 300, "gem", "#D8283C", "crystal", "Glass", "A red stone with a fire inside."),
	m(
		"damascus",
		"Damascus",
		400,
		"metal",
		"#8C909B",
		"metal",
		"Metal",
		"Folded steel rippled like water."
	),
	m(
		"enchantedbark",
		"Enchanted Bark",
		500,
		"wood",
		"#6B4A3A",
		"wood",
		"Wood",
		"Bark grown around glowing sap.",
		{
			accent = "#7CFFB0",
		}
	),
	m(
		"magma",
		"Magma Rock",
		750,
		"elemental",
		"#3A2020",
		"stone",
		"CrackedLava",
		"Cooling rock with a molten heart.",
		{
			accent = "#FF7A1A",
		}
	),
	m(
		"topaz",
		"Topaz",
		1000,
		"gem",
		"#F5A623",
		"crystal",
		"Glass",
		"Golden gem that brings fortune.",
		{
			effects = { fx("coins", 0.5) },
		}
	),
	m(
		"moonwood",
		"Moonwood",
		1500,
		"wood",
		"#B8C6E8",
		"wood",
		"Wood",
		"Pale wood grown only under moonlight.",
		{
			accent = "#E4EEFF",
			effects = { fx("wideWindow", 0.1) },
		}
	),
	m(
		"meteorite",
		"Meteorite Iron",
		2000,
		"metal",
		"#4A4550",
		"metal",
		"Metal",
		"Iron that fell burning from the sky.",
		{
			accent = "#FFB060",
			effects = { fx("doubleTap", 1, { every = 10 }) },
		}
	),
	m(
		"cluster",
		"Crystal Cluster",
		2500,
		"gem",
		"#C8A8FF",
		"crystal",
		"Glass",
		"A knot of crystals grown together.",
		{
			effects = { fx("luckyPerfect", 0.1) },
		}
	),
	m(
		"lightning",
		"Lightning Crystal",
		4000,
		"elemental",
		"#5A6CFF",
		"crystal",
		"Glass",
		"Crackles where the bolt struck.",
		{
			accent = "#FFF36A",
			effects = { fx("doubleTap", 1, { every = 7 }) },
		}
	),
	m(
		"lunar",
		"Lunar Crystal",
		5000,
		"gem",
		"#CFC8FF",
		"crystal",
		"Glass",
		"Cold crystal lit like the moon.",
		{
			accent = "#FFFFFF",
			effects = { fx("steady", 0.4) },
		}
	),
	m(
		"mithril",
		"Mithril",
		7500,
		"metal",
		"#9FD8FF",
		"metal",
		"Metal",
		"Light as silk, strong as dragonbone.",
		{
			effects = { fx("ironWill", 0.35) },
		}
	),
	m(
		"opal",
		"Opal",
		10000,
		"gem",
		"#F0E8F8",
		"crystal",
		"Glass",
		"Every colour at once, shifting as you look.",
		{
			effects = { fx("luckyPerfect", 0.15) },
		}
	),
	m(
		"livingwood",
		"Living Wood",
		15000,
		"wood",
		"#6B8A3A",
		"wood",
		"Wood",
		"Still growing, even cut.",
		{
			accent = "#A8FF6A",
			effects = { fx("revive", 1, { keep = 0 }) },
		}
	),
	m(
		"orichalcum",
		"Orichalcum",
		25000,
		"metal",
		"#E0884A",
		"metal",
		"Foil",
		"The lost city's red-gold metal.",
		{
			effects = { fx("coins", 1) },
		}
	),
	m(
		"frostheart",
		"Frostheart",
		40000,
		"elemental",
		"#6FC8FF",
		"crystal",
		"Ice",
		"Ice from the heart of a glacier.",
		{
			accent = "#DFF8FF",
			effects = { fx("steady", 0.6) },
		}
	),
	m(
		"prism",
		"Prism Crystal",
		50000,
		"gem",
		"#F4F0FF",
		"crystal",
		"Glass",
		"Splits light into rainbows.",
		{
			accent = "#FFFFFF",
			effects = { fx("wideWindow", 0.2) },
		}
	),
	m(
		"molten",
		"Molten Metal",
		75000,
		"elemental",
		"#FF6A1A",
		"metal",
		"CrackedLava",
		"Metal still glowing from the furnace.",
		{
			accent = "#FFD27A",
			effects = { fx("frenzy", 1.5, { every = 30, duration = 8, luck = 2 }) },
		}
	),
	m(
		"soulsteel",
		"Soulsteel",
		100000,
		"metal",
		"#3A4A5A",
		"metal",
		"Metal",
		"Steel quenched in spirit fire.",
		{
			accent = "#6AFFD8",
			effects = { fx("revive", 1, { keep = 0.5 }), fx("ironWill", 0.3) },
			effectName = "Soul Bound",
		}
	),
	m(
		"aether",
		"Aether Crystal",
		150000,
		"cosmic",
		"#B8F0FF",
		"crystal",
		"Glass",
		"Crystal of the upper sky.",
		{
			accent = "#FFFFFF",
			effects = { fx("luckyPerfect", 0.25) },
		}
	),
	m(
		"celestial",
		"Celestial Ore",
		250000,
		"cosmic",
		"#3A3A8A",
		"metal",
		"Metal",
		"Ore that holds a night sky.",
		{
			accent = "#FFD86A",
			effects = { fx("frenzy", 2, { every = 25, duration = 10, luck = 3 }) },
		}
	),
	m(
		"void",
		"Void Crystal",
		400000,
		"cosmic",
		"#2A0A4A",
		"crystal",
		"Glass",
		"A crystal that swallows light.",
		{
			accent = "#B04AFF",
			effects = { fx("doubleTap", 1, { every = 5 }) },
		}
	),
	m(
		"starlight",
		"Starlight Ore",
		600000,
		"cosmic",
		"#FFF2C8",
		"metal",
		"Foil",
		"Fallen starlight, cooled to metal.",
		{
			accent = "#FFFFFF",
			effects = { fx("wideWindow", 0.25), fx("luckyPerfect", 0.2) },
			effectName = "Guiding Star",
		}
	),
	m(
		"nebula",
		"Nebula",
		800000,
		"cosmic",
		"#6A2A9A",
		"crystal",
		"Glass",
		"A cloud of newborn stars, made solid.",
		{
			accent = "#FF6AD8",
			effects = {
				fx("frenzy", 2, { every = 30, duration = 15, luck = 4 }),
				fx("revive", 1, { keep = 0 }),
			},
			effectName = "Cosmic Resonance",
		}
	),
	-- guarded by bosses
	m(
		"heartwood",
		"Heartwood",
		1000000,
		"wood",
		"#8A5A2A",
		"wood",
		"Wood",
		"The Ancient Treant's living core.",
		{
			accent = "#FFD24A",
			boss = "treant",
			effects = { fx("revive", 2, { keep = 0.5 }) },
			effectName = "Regrowth",
		}
	),
	m(
		"golemstone",
		"Golem Stone",
		2500000,
		"stone",
		"#8A8A94",
		"stone",
		"Slate",
		"Rune-bound stone from the Stone Golem.",
		{
			accent = "#FFB84A",
			boss = "golem",
			effects = { fx("ironWill", 0.6), fx("steady", 0.5) },
			effectName = "Unshakable",
		}
	),
	m(
		"guardianiron",
		"Guardian Iron",
		5000000,
		"metal",
		"#5A5560",
		"metal",
		"Metal",
		"Plate torn from the Iron Guardian.",
		{
			accent = "#FF7A2A",
			boss = "guardian",
			effects = { fx("revive", 1, { keep = 1 }), fx("doubleTap", 1, { every = 6 }) },
			effectName = "Bulwark",
		}
	),
	m(
		"serpentcrystal",
		"Serpent Crystal",
		10000000,
		"gem",
		"#8A7AFF",
		"crystal",
		"Glass",
		"Scales of the Crystal Serpent.",
		{
			accent = "#E0D8FF",
			boss = "serpent",
			effects = { fx("luckyPerfect", 0.4), fx("wideWindow", 0.3) },
			effectName = "Prism Coil",
		}
	),
	m(
		"dragonscale",
		"Dragonscale",
		25000000,
		"organic",
		"#B8303A",
		"stone",
		"Slate",
		"Scales of the Scale Dragon, harder than steel.",
		{
			accent = "#FFB040",
			boss = "dragon",
			effects = {
				fx("revive", 1, { keep = 0.5 }),
				fx("frenzy", 2.5, { every = 25, duration = 12, luck = 4 }),
			},
			effectName = "Dragon's Resilience",
		}
	),
	m(
		"titanobsidian",
		"Titan Obsidian",
		100000000,
		"stone",
		"#1A1020",
		"crystal",
		"Basalt",
		"The Obsidian Titan's burning hide.",
		{
			accent = "#D040FF",
			boss = "titan",
			hammerName = "Titan Hammer",
			effects = {
				fx("frenzy", 3, { every = 20, duration = 15, luck = 5 }),
				fx("revive", 1, { keep = 1 }),
				fx("doubleTap", 1, { every = 5 }),
			},
			effectName = "Titan's Wrath",
		}
	),
}

---------------------------------------------------------------------------
-- Hammers: the starter, and one for every material. A material's hammer
-- takes its stats from how rare the material is (these formulas), its
-- effects from the material's list.
--   power      = HAMMER_POWER * chance ^ HAMMER_POWER_EXP
--   luck       = chance ^ HAMMER_LUCK_EXP            (1 = no bonus)
--   comboSpeed = HAMMER_COMBO_SPEED * log10(chance)  (fraction)
--   comboGain  = HAMMER_COMBO_GAIN * log10(chance)   (fraction)
---------------------------------------------------------------------------
Config.STARTER_HAMMER = "rusty"
Config.HAMMER_POWER = 10
Config.HAMMER_POWER_EXP = 0.72
Config.HAMMER_LUCK_EXP = 0.26
Config.HAMMER_COMBO_SPEED = 0.05
Config.HAMMER_COMBO_GAIN = 0.3

-- Two significant figures, so stats read cleanly.
local function round2(x: number): number
	if x <= 0 then
		return 0
	end
	local scale = 10 ^ (math.floor(math.log10(x)) - 1)
	return math.floor(x / scale + 0.5) * scale
end

local function darker(hex: string, by: number): string
	local r = tonumber(hex:sub(2, 3), 16) :: number
	local g = tonumber(hex:sub(4, 5), 16) :: number
	local b = tonumber(hex:sub(6, 7), 16) :: number
	return string.format(
		"#%02X%02X%02X",
		math.floor(r * by + 0.5),
		math.floor(g * by + 0.5),
		math.floor(b * by + 0.5)
	)
end

local HANDLE_BY_FAMILY: { [string]: string } = {
	wood = "#8A5A33",
	stone = "#7A5232",
	metal = "#3A3A44",
	gem = "#4A3A5C",
	elemental = "#3A2E3E",
	organic = "#5C3A2A",
	cosmic = "#2A1E40",
}

Config.MATERIALS = {} :: { MaterialDef }
Config.HAMMERS = {
	{
		id = "rusty",
		name = "Rusty Hammer",
		description = "Your grandfather's first hammer. Rusty, but it still swings true.",
		material = nil,
		chance = 1,
		rarity = "Common",
		stats = { power = 0, luck = 1, comboSpeed = 0, comboGain = 0 },
		effects = {},
		headColor = "#5C5456",
		handleColor = "#9E5F3A",
	},
} :: { HammerTemplate }

for _, spec in MATERIAL_SPECS do
	local hammerId = spec.id
	local def: MaterialDef = {
		id = spec.id,
		name = spec.name,
		description = spec.description,
		chance = spec.chance,
		family = spec.family,
		color = spec.color,
		accent = spec.accent,
		impact = spec.impact,
		robloxMaterial = spec.robloxMaterial,
		boss = spec.boss,
		hammer = hammerId,
	}
	table.insert(Config.MATERIALS, def)

	local decades = math.log10(spec.chance)
	local template: HammerTemplate = {
		id = hammerId,
		name = spec.hammerName or `{spec.name} Hammer`,
		description = spec.description,
		material = spec.id,
		chance = spec.chance,
		rarity = rarityOf(spec.chance),
		stats = {
			power = round2(Config.HAMMER_POWER * spec.chance ^ Config.HAMMER_POWER_EXP),
			luck = math.floor(spec.chance ^ Config.HAMMER_LUCK_EXP * 100 + 0.5) / 100,
			comboSpeed = math.floor(Config.HAMMER_COMBO_SPEED * decades * 100 + 0.5) / 100,
			comboGain = math.floor(Config.HAMMER_COMBO_GAIN * decades * 100 + 0.5) / 100,
		},
		effects = spec.effects or {},
		effectName = spec.effectName,
		headColor = spec.headColor or spec.color,
		handleColor = spec.handleColor or HANDLE_BY_FAMILY[spec.family] or darker(spec.color, 0.45),
	}
	table.insert(Config.HAMMERS, template)
end

---------------------------------------------------------------------------
-- Bosses. Each guards one material; the fight is three nails in its slab,
-- won when any is driven home and lost when one snaps or is torn out. A
-- fight cycles its phases in order (see Logic/Boss).
---------------------------------------------------------------------------
Config.BOSSES = {
	{
		id = "treant",
		name = "Ancient Treant",
		title = "Guardian of the Grove",
		material = "heartwood",
		phases = { "pattern" },
		color = "#8A5A2A",
		glow = "#FFD24A",
	},
	{
		id = "golem",
		name = "Stone Golem",
		title = "The Unmoving",
		material = "golemstone",
		phases = { "rising" },
		color = "#8A8A94",
		glow = "#FFB84A",
	},
	{
		id = "guardian",
		name = "Iron Guardian",
		title = "Warden of the Forge",
		material = "guardianiron",
		phases = { "target", "rising" },
		color = "#5A5560",
		glow = "#FF7A2A",
	},
	{
		id = "serpent",
		name = "Crystal Serpent",
		title = "Coil of Light",
		material = "serpentcrystal",
		phases = { "pattern", "target" },
		color = "#8A7AFF",
		glow = "#E0D8FF",
	},
	{
		id = "dragon",
		name = "Scale Dragon",
		title = "Lord of Embers",
		material = "dragonscale",
		phases = { "target", "pattern" },
		color = "#B8303A",
		glow = "#FFB040",
	},
	{
		id = "titan",
		name = "Obsidian Titan",
		title = "The World Breaker",
		material = "titanobsidian",
		phases = { "target", "rising", "pattern" },
		color = "#1A1020",
		glow = "#D040FF",
	},
} :: { BossDef }

-- Boss fights (see Logic/Boss).
Config.BOSS_INTRO = 4.5 -- seconds from the boss material's reveal to the first swing
Config.BOSS_NAIL_X = 0.625 -- sway units from the middle to the side nails
Config.BOSS_START_DEPTH = 0.15 -- the three nails stand tapped in this far
Config.BOSS_DEPTH = 0.09 -- depth a Perfect drives at an empty combo bar
Config.BOSS_WRONG_BEND = 0.34 -- bend from hitting the wrong nail
Config.BOSS_PHASE_GOAL = { target = 6, rising = 18, pattern = 2 } -- to move on to the next phase
Config.BOSS_PHASE_GAP = 1.4 -- breather when the phase changes
Config.BOSS_RISE_TAP = 0.045 -- depth each tap drives while the boss pulls
Config.BOSS_RISE_SPEED = 0.06 -- the pull starts at this depth per second...
Config.BOSS_RISE_ACCEL = 0.022 -- ...and speeds up by this much each second
Config.BOSS_PATTERN_START = 3 -- nails in the first pattern...
Config.BOSS_PATTERN_MAX = 5 -- ...one more each time, up to this
Config.BOSS_FLASH = 0.42 -- seconds each nail of a pattern glows
Config.BOSS_FLASH_GAP = 0.16 -- and the dark between them

---------------------------------------------------------------------------
-- Training: the equipped hammer works a practice nail on the bench by
-- itself, one blow every TRAIN_INTERVAL seconds, and each blow adds power.
-- Power is the one stat: with the hammer's own power added, it makes every
-- strike in a run drive further and widens the timing windows, both with
-- diminishing returns (Logic/Training):
--   strike = 1 + TRAIN_MULT_SCALE * sqrt(power)    (100 is x1.5, 400 x2)
--   window = 1 + WINDOW_SCALE * log10(1 + power / 10), at most WINDOW_MAX
-- A blow earns TRAIN_BASE_GAIN * (1 + sqrt(hammer power / 100)): the starter
-- earns 1 a blow, better hammers more.
---------------------------------------------------------------------------
Config.TRAIN_INTERVAL = 1.0
Config.TRAIN_FIRST_DELAY = 0.6 -- from pressing Start to the first blow
Config.TRAIN_BASE_GAIN = 1
Config.TRAIN_MULT_SCALE = 0.05
Config.WINDOW_SCALE = 0.25
Config.WINDOW_MAX = 2.2
Config.TRAIN_BLOWS_PER_NAIL = 6 -- the practice nail is flush after this many, then a fresh one goes in

-- In a frenzy the timing windows open up by this much too.
Config.FRENZY_WINDOW = 1.3

---------------------------------------------------------------------------
-- Lookups by id
---------------------------------------------------------------------------
local function index<T>(list: { T }): { [string]: T }
	local out: { [string]: T } = {}
	for _, item in list do
		out[(item :: any).id] = item
	end
	return out
end

Config.RARITY_BY_ID = index(Config.RARITIES)
Config.MATERIAL_BY_ID = index(Config.MATERIALS)
Config.HAMMER_BY_ID = index(Config.HAMMERS)
Config.BOSS_BY_ID = index(Config.BOSSES)

return deepFreeze(Config)
