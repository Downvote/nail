--!strict
-- All tunable gameplay numbers and content tables live here.
-- NOTE: replicated to clients. Nothing secret; the server never trusts a
-- client-reported value from this file.

local Types = require(script.Parent.Types)

type MaterialDef = Types.MaterialDef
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
Config.PERFECT_HALF = 0.5 -- times the power's window and the nail's (Run.windows)
Config.GOOD_HALF = 0.95 -- times the power's window and the nail's (Run.windows)
Config.MAX_TILT = math.rad(35) -- nail tilt at |bend| = 1

---------------------------------------------------------------------------
-- Strike tuning
---------------------------------------------------------------------------
Config.BASE_DEPTH = 0.07 -- fraction of a nail per strike at power 1, hardness 1
Config.QUALITY_DEPTH = { Perfect = 1, Good = 0.6, Off = 0.25, Miss = 0 }
Config.BEND_PER_OFFSET = 2.0 -- bend per sway unit outside the perfect window
Config.PERFECT_STRAIGHTEN = 0.1 -- perfect hits pull bend this much toward 0
Config.BENT_DEPTH_PENALTY = 0.5 -- depth lost at full bend (scales linearly)
Config.OFF_SNAP = 3 -- off-centre hits on one nail that snap it (a revive saves it)

-- Every hit that touches the nail adds to the combo, even a glancing one; only
-- a clean miss breaks it (and empties the bar).
Config.COMBO_GAIN = { Perfect = 0.14, Good = 0.06, Off = 0.03, Miss = -1 }
Config.COMBO_BONUS = 2.0 -- strength = 1 + fill * COMBO_BONUS
-- There's no timer: the bar holds until a miss (or a lost nail) empties it,
-- and an AUTO strike leaves it as it is.
-- Each hit in a row speeds the sway up by this much, up to the cap
-- (1.5x at a 5-hit streak). Back to normal speed after a miss.
-- Every hammer sways at the same speed: no stat or effect changes it.
Config.COMBO_SWAY_STEP = 0.1
Config.COMBO_SWAY_MAX = 1.5

-- No cooldown between strikes. This tiny gap (faster than anyone clicks) only
-- stops one strike timestamp from being sent over and over.
Config.MIN_STRIKE_GAP = 0.06
Config.START_DELAY = 1.5 -- seconds before the hammer starts swinging
-- Materials rolled ahead of the one on the bench, so their paint is loaded
-- before they drop in. Each is rolled with the luck the run will have when
-- it comes up; lucky perfects and a frenzy count toward the one rolled then.
Config.MATERIAL_QUEUE = 5
-- AUTO hammers nails up to the material that the commonest AUTO_SHARE of
-- what the hammer finds lies below (Run.autoCap).
Config.AUTO_SHARE = 0.9
-- Lucky perfects add luck while the combo lasts, at most this many times
-- the hammer's own (the combo has no timer, so it needs a ceiling).
Config.LUCKY_PERFECT_MAX = 1
Config.RESUME_DELAY = 1 -- seconds after un-pausing before it swings again
Config.NAIL_TRANSITION = 1.6 -- pause between nails
Config.SNAP_BREATHER = 1.2 -- after a nail is lost, extra seconds before the next one comes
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
Config.PROFILE_VERSION = 8
Config.AUTOSAVE_INTERVAL = 60
Config.MAX_HAMMERS = 100
Config.SELL_CONFIRM_ORDER = 3 -- selling a hammer of this rarity order (Rare) and up asks twice

---------------------------------------------------------------------------
-- Building hammers (Logic/Parts, Logic/Build). Breaking a material puts it
-- in your stash; a hammer is built from three of them, one per slot:
--   head    Power   (depth per hit, and the rarity it strikes like)
--   handle  Control (the sweet spot's size: the timing windows)
--   socket  Luck and Ability (the socket material's ability)
-- Any material goes in any slot. Each specialises in one (Config.MATERIALS'
-- `specialty`) and is at its best there; elsewhere it gives PART_OFF of
-- what it would (of the bonus over nothing, for control and luck), and a
-- socket that doesn't specialise in abilities works its ability at
-- ABILITY_OFF strength. The boss materials are good everywhere ("all").
---------------------------------------------------------------------------
Config.PART_OFF = 0.5
Config.ABILITY_OFF = 0.6
-- Mutations a material can break with (at most one; rolled rarest first, so
-- each comes up with 1 in its chance). A mutated part's stats are
-- multiplied: power and luck outright, control and ability on their bonus.
-- A part's rarity is its material's chance times its mutation's.
Config.MUTATIONS = {
	{
		id = "polished",
		name = "Polished",
		chance = 15,
		color = "#DDEBFF",
		power = 1.2,
		control = 1.2,
		luck = 1.2,
		ability = 1.2,
	},
	{
		id = "tempered",
		name = "Tempered",
		chance = 50,
		color = "#FF8A3D",
		power = 1.75,
		control = 1,
		luck = 1,
		ability = 1,
	},
	{
		id = "balanced",
		name = "Balanced",
		chance = 50,
		color = "#5EC8FF",
		power = 1,
		control = 1.75,
		luck = 1,
		ability = 1,
	},
	{
		id = "charmed",
		name = "Charmed",
		chance = 50,
		color = "#7CFF6B",
		power = 1,
		control = 1,
		luck = 1.75,
		ability = 1,
	},
	{
		id = "runed",
		name = "Runed",
		chance = 60,
		color = "#C77DFF",
		power = 1,
		control = 1,
		luck = 1,
		ability = 1.75,
	},
	{
		id = "gilded",
		name = "Gilded",
		chance = 200,
		color = "#FFD34D",
		power = 1.6,
		control = 1.6,
		luck = 1.6,
		ability = 1.6,
	},
	{
		id = "prismatic",
		name = "Prismatic",
		chance = 1000,
		color = "#FF8AF0",
		power = 2.25,
		control = 2.25,
		luck = 2.25,
		ability = 2.25,
	},
	{
		id = "celestial",
		name = "Celestial",
		chance = 5000,
		color = "#B8A6FF",
		power = 3,
		control = 3,
		luck = 3,
		ability = 3,
	},
} :: { Types.MutationDef }
-- A new player's hammer: the commonest power material for its head, the
-- commonest control one for its handle and the commonest ability one for
-- its socket (nothing that common has luck to give). Checked by the specs.
Config.STARTER_BUILD = { head = "pine", handle = "balsa", socket = "birch" } :: Types.BuildParts
Config.STATION_COUNT = 12
Config.STATION_SPACING = 64

---------------------------------------------------------------------------
-- The nail: how hard it is depends only on its material, never on how far
-- into the run it is. Every nail sways and bends the same; a rarer
-- material is harder, has tighter timing windows and pays more (and a nail
-- rarer than the hammer is harder again, easing in, below):
--   hardness = strike(chance) / strike(1)
--   coins    = NAIL.coinsPerMm * chance ^ MATERIAL_COINS (per mm)
-- where strike(c) = 1 + POWER_MULT_SCALE * sqrt(HAMMER_POWER * c ^
-- HAMMER_POWER_EXP), the strike of a fresh hammer from that material. So a
-- fresh hammer drives a nail of its own material in the same number of
-- perfect hits whatever its rarity (about 12 with no combo), rarer ones in
-- more and commoner ones in fewer (never fewer than EASE_MIN_STRIKES).
---------------------------------------------------------------------------
Config.NAIL = { swayPeriod = 2.6, windowMult = 1, bendFactor = 0.7, coinsPerMm = 1 }
Config.MATERIAL_COINS = 0.35

-- Timing windows (perfect and good): a rarer material's are tighter,
-- WINDOW_PER_DECADE for each decade of its rarity (1 in 10: x0.88, 1 in
-- 1,000: x0.68, 1 in a million: x0.46). A hammer's power and Wide Window
-- effects widen them as before.
Config.WINDOW_PER_DECADE = 0.88

-- A nail rarer than the hammer is harder, the more so the further past the
-- hammer's own rarity it is, but it eases in rather than jumping: the
-- decades past count as past^2 / (past + GAP_EASE) (Logic/Run.past), so
-- just past the hammer it is barely harder (half a decade counts as 0.25,
-- one as 0.67, two as 1.6, three as 2.57: about one decade less once well
-- past). For each decade so counted:
--   the timing windows narrow by WINDOW_PER_GAP (a decade past x0.71, two
--     x0.44, three x0.27), never under WINDOW_MIN of the base;
--   each hit drives DEPTH_PER_GAP as deep (a decade past takes 1.6 times
--     the hits, two 3 times, three 6 times);
--   a glancing hit bends the nail BEND_PER_GAP times as far (a decade past
--     x1.25, two x1.7, three x2.4).
-- The hammer sways at the same speed over every nail, whatever its rarity;
-- only a combo speeds it up (COMBO_SWAY_MAX).
Config.GAP_EASE = 0.5
Config.WINDOW_PER_GAP = 0.6
Config.WINDOW_MIN = 0.1
Config.DEPTH_PER_GAP = 0.5
Config.BEND_PER_GAP = 1.4

---------------------------------------------------------------------------
-- The bench under the courtyard's even light (Client.Controllers.
-- CourtyardMesh: white ambient and a stop brighter) is drawn about `gain`
-- times brighter than its paint, which washes out the slab and hammer.
-- While that light is on, each painted slab and hammer is dimmed
-- (SurfaceAppearance.Color, Client.Controllers.BenchTone) so that the
-- bright end of its colour map (Shared.LookTone) lands at `target`:
--   dim = clamp(target / (gain * brightEnd), least, most)   (linear light)
-- A dark look is never dimmed (`most` is 1): only those bright enough to
-- wash out are. `least` keeps the brightest readable. Every slab and hammer
-- is measured (tools/tone.py), and the slabs' colour maps are levelled when
-- painted (tools/maps/levels.py), so none is near black or near white.
-- `gain` is an estimate made outside Studio: raise it if the bench still
-- looks washed out, lower it if it looks too dark.
---------------------------------------------------------------------------
Config.BENCH_TONE = {
	gain = 2.6,
	target = 0.55,
	most = 1,
	least = 0.25,
	-- a look with no measurement (not painted yet) counts as this bright
	unknown = 0.45,
}

---------------------------------------------------------------------------
-- Luck. Every nail's material is rolled: material X (1 in X) or anything
-- rarer comes up with chance luck / X. The luck is the equipped hammer's
-- own (its luck stat) on every nail; it doesn't climb as more are broken.
-- Lucky perfects add to it while the combo lasts, and a frenzy multiplies it.
---------------------------------------------------------------------------

---------------------------------------------------------------------------
-- A hammer against nails commoner than itself (1 in chance < its rank):
-- it drives them more easily, by its strength alone, but never in fewer
-- than EASE_MIN_STRIKES perfect hits with no combo (a full combo triples a
-- hit, so even the commonest nail takes three).
---------------------------------------------------------------------------
Config.EASE_MIN_STRIKES = 8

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
	specialty: Types.Specialty?,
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
	-- Common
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
		"stone",
		"Stone",
		7,
		"stone",
		"#8C8A94",
		"stone",
		"Rock",
		"Plain grey fieldstone. Everything starts somewhere."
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
		"birch",
		"Birch",
		9,
		"wood",
		"#E8D6B4",
		"wood",
		"Wood",
		"Pale, papery and pleasantly springy."
	),
	-- Uncommon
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
		"bamboo",
		"Bamboo",
		11,
		"wood",
		"#B7C247",
		"wood",
		"Wood",
		"Hollow, ringed and surprisingly stubborn."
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
		"iron",
		"Iron",
		13,
		"metal",
		"#7A7C86",
		"metal",
		"Metal",
		"Honest grey iron, hammered flat and riveted down."
	),
	m(
		"copper",
		"Copper",
		14,
		"metal",
		"#C8683E",
		"metal",
		"Metal",
		"Warm orange metal with a green streak of patina."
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
		"sandstone",
		"Sandstone",
		16,
		"stone",
		"#E0A35E",
		"stone",
		"Sandstone",
		"Desert stone laid down one grain at a time."
	),
	m(
		"limestone",
		"Limestone",
		17,
		"stone",
		"#D8CDB8",
		"stone",
		"Limestone",
		"Soft, chalky and full of tiny shells."
	),
	m(
		"slate",
		"Slate",
		18,
		"stone",
		"#4F5664",
		"stone",
		"Slate",
		"Dark, thin-layered and quick to split."
	),
	m(
		"basalt",
		"Basalt",
		19,
		"stone",
		"#3E3C44",
		"stone",
		"Basalt",
		"Cooled lava, dense and dark."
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
	m(
		"bronze",
		"Bronze",
		21,
		"metal",
		"#B07A3A",
		"metal",
		"Metal",
		"Copper and tin, the metal of old heroes."
	),
	m(
		"cherrywood",
		"Cherrywood",
		22,
		"wood",
		"#B0543E",
		"wood",
		"Wood",
		"Rich red-brown wood that darkens with age."
	),
	m(
		"willow",
		"Willow",
		23,
		"wood",
		"#9C8A58",
		"wood",
		"Wood",
		"Bends in the wind, never breaks."
	),
	m(
		"brass",
		"Brass",
		24,
		"metal",
		"#D4A848",
		"metal",
		"Metal",
		"Bright yellow brass, polished by many hands."
	),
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
	m(
		"bone",
		"Bone",
		26,
		"organic",
		"#E6D7B8",
		"stone",
		"Limestone",
		"Sun-bleached and surprisingly hard."
	),
	m(
		"shell",
		"Shell",
		28,
		"organic",
		"#F3D8CC",
		"crystal",
		"Marble",
		"Pearly ridges from the bottom of the sea."
	),
	m("silver", "Silver", 30, "metal", "#C9CED8", "metal", "Metal", "Bright, soft and ringing."),
	m(
		"leather",
		"Leather",
		31,
		"organic",
		"#7A4A2E",
		"wood",
		"Leather",
		"Tanned, stitched and tough as old boots."
	),
	m(
		"palmwood",
		"Palm Wood",
		33,
		"wood",
		"#B88A54",
		"wood",
		"Wood",
		"Fibrous trunk wood from a sunny shore."
	),
	m(
		"mossstone",
		"Moss Stone",
		36,
		"stone",
		"#6E7A5A",
		"stone",
		"Slate",
		"Old stone wearing a green coat."
	),
	m(
		"rustyiron",
		"Rusty Iron",
		39,
		"metal",
		"#8A4A2A",
		"metal",
		"CorrodedMetal",
		"Iron that spent a winter outside."
	),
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
		"ebonwood",
		"Ebonwood",
		42,
		"wood",
		"#3A2A30",
		"wood",
		"Wood",
		"Black, heavy wood that sinks in water."
	),
	m(
		"hide",
		"Hide",
		46,
		"organic",
		"#9A6A44",
		"wood",
		"Leather",
		"Rawhide stretched tight over a frame."
	),
	m(
		"feather",
		"Feather",
		49,
		"organic",
		"#E8E4EC",
		"wood",
		"Fabric",
		"Light as air. How does this even work?"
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
		"fur",
		"Fur",
		54,
		"organic",
		"#B49A7E",
		"wood",
		"Fabric",
		"Warm, fluffy and absolutely not for nailing."
	),
	m(
		"autumnwood",
		"Autumnwood",
		59,
		"wood",
		"#C06A2A",
		"wood",
		"Wood",
		"Wood from a tree that is always in autumn."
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
		"platinum",
		"Platinum",
		64,
		"metal",
		"#D8DCE4",
		"metal",
		"Metal",
		"Heavier than gold and never tarnishes."
	),
	m(
		"plating",
		"Iron Plating",
		69,
		"metal",
		"#6C7480",
		"metal",
		"DiamondPlate",
		"Riveted plates from a ship's hull."
	),
	m(
		"dunestone",
		"Dune Stone",
		74,
		"stone",
		"#E6C27A",
		"stone",
		"Sandstone",
		"Packed sand that remembers the wind."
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
		"pearl",
		"Pearl",
		81,
		"organic",
		"#F4ECF4",
		"crystal",
		"Marble",
		"A grain of sand that grew up.",
		{
			accent = "#FFF4FF",
		}
	),
	m(
		"vinewood",
		"Vinewood",
		88,
		"wood",
		"#A07A4A",
		"wood",
		"Wood",
		"Ivy took a liking to this plank."
	),
	m(
		"mosswood",
		"Mosswood",
		96,
		"wood",
		"#6A5A3A",
		"wood",
		"Wood",
		"Damp forest wood, soft with moss."
	),
	-- Rare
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
		"aquamarine",
		"Aquamarine",
		110,
		"gem",
		"#6FD3D8",
		"crystal",
		"Glass",
		"Sea-green clarity in a stone."
	),
	m(
		"rosequartz",
		"Rose Quartz",
		120,
		"gem",
		"#F2A8C0",
		"crystal",
		"Glass",
		"Soft pink and a little cloudy."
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
		"jade",
		"Jade",
		130,
		"gem",
		"#4FAE7A",
		"crystal",
		"Glass",
		"Polished green stone, cool to the touch."
	),
	m(
		"chitin",
		"Chitin",
		140,
		"organic",
		"#4A3E4A",
		"stone",
		"Slate",
		"Insect armour, glossy and segmented.",
		{
			accent = "#9A7AD0",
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
		"amber",
		"Amber",
		160,
		"organic",
		"#F0A030",
		"crystal",
		"Glass",
		"Old sap with something trapped inside.",
		{
			accent = "#FFC060",
		}
	),
	m(
		"slime",
		"Slime",
		170,
		"organic",
		"#7ACC3A",
		"crystal",
		"Glass",
		"Wobbly, gooey and weirdly satisfying to hit.",
		{
			accent = "#A8FF5A",
		}
	),
	m(
		"geode",
		"Geode",
		180,
		"stone",
		"#7A6A8A",
		"stone",
		"Rock",
		"Plain on the outside, glittering inside.",
		{
			accent = "#B88AFF",
		}
	),
	m(
		"ruinstone",
		"Ruinstone",
		190,
		"stone",
		"#A09A88",
		"stone",
		"Cobblestone",
		"Carved blocks from a forgotten temple."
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
		"petrifiedwood",
		"Petrified Wood",
		210,
		"wood",
		"#9A7A6A",
		"stone",
		"Granite",
		"A tree that turned to stone over ten million years."
	),
	m(
		"blossomwood",
		"Blossomwood",
		220,
		"wood",
		"#F2A6B8",
		"wood",
		"Wood",
		"Always in bloom, even indoors."
	),
	m(
		"thornwood",
		"Thornwood",
		230,
		"wood",
		"#5A3A2A",
		"wood",
		"Wood",
		"Handle with care. Seriously."
	),
	m(
		"funguswood",
		"Funguswood",
		240,
		"wood",
		"#6A5A7A",
		"wood",
		"Wood",
		"Glowing toadstools grow from its cracks.",
		{
			accent = "#6AC8FF",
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
	m(
		"mushroomwood",
		"Mushroomwood",
		260,
		"wood",
		"#C04A3A",
		"wood",
		"Wood",
		"Red caps, white spots, questionable hammer."
	),
	m(
		"rootwood",
		"Rootwood",
		270,
		"wood",
		"#6A4A2A",
		"wood",
		"Wood",
		"Twisted roots that never stopped growing.",
		{
			accent = "#A8FF6A",
		}
	),
	m(
		"twistedvine",
		"Twisted Vine",
		280,
		"wood",
		"#5A7A3A",
		"wood",
		"Wood",
		"Green vines wound tight around old wood."
	),
	m("ruby", "Ruby", 300, "gem", "#D8283C", "crystal", "Glass", "A red stone with a fire inside."),
	m(
		"flowerstone",
		"Flowerstone",
		310,
		"stone",
		"#C8B8C0",
		"stone",
		"Slate",
		"Stone with flowers that grow in the cracks."
	),
	m(
		"gearplate",
		"Gearplate",
		330,
		"metal",
		"#6A6460",
		"metal",
		"Metal",
		"Cogs and plates from some great machine."
	),
	m(
		"carbonfiber",
		"Carbon Fiber",
		350,
		"metal",
		"#2A2C30",
		"metal",
		"Fabric",
		"Woven, light and stiffer than steel."
	),
	m(
		"machinealloy",
		"Machine Alloy",
		380,
		"metal",
		"#8A9098",
		"metal",
		"Metal",
		"Machined to a thousandth of an inch.",
		{
			accent = "#FF9A3A",
		}
	),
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
		"clearcrystal",
		"Crystal",
		410,
		"gem",
		"#C8E0F8",
		"crystal",
		"Glass",
		"Clear as a mountain stream."
	),
	m(
		"froststone",
		"Froststone",
		440,
		"elemental",
		"#9AC8E8",
		"crystal",
		"Ice",
		"Cold enough to stick to your fingers."
	),
	m(
		"oceanstone",
		"Ocean Stone",
		470,
		"elemental",
		"#2A7AB8",
		"crystal",
		"Glass",
		"The sound of waves, in rock form.",
		{
			accent = "#6AE0FF",
		}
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
		"windstone",
		"Windstone",
		510,
		"elemental",
		"#A8C8C0",
		"stone",
		"Slate",
		"Carved by a thousand years of wind."
	),
	m(
		"volcanicrock",
		"Volcanic Rock",
		540,
		"elemental",
		"#4A3A3A",
		"stone",
		"Basalt",
		"Still warm from the mountain.",
		{
			accent = "#FF6A2A",
		}
	),
	m(
		"earthcore",
		"Earthcore",
		580,
		"elemental",
		"#7A5A3A",
		"stone",
		"Ground",
		"Packed earth and roots from deep underground."
	),
	m(
		"earthstone",
		"Earthstone",
		630,
		"elemental",
		"#8A7A4A",
		"stone",
		"Ground",
		"A rock with grass growing on its back."
	),
	m(
		"coralscale",
		"Coral Scale",
		670,
		"organic",
		"#E86A7A",
		"stone",
		"Pebble",
		"Scales from something that lives on the reef."
	),
	m(
		"shellplate",
		"Shellplate",
		720,
		"organic",
		"#D8C8E8",
		"crystal",
		"Marble",
		"Overlapping shells, tougher than steel."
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
		"amberwood",
		"Amberwood",
		780,
		"wood",
		"#D88A2A",
		"wood",
		"Wood",
		"Wood soaked through with glowing sap.",
		{
			accent = "#FFB040",
		}
	),
	m(
		"verdant",
		"Verdant Stone",
		840,
		"stone",
		"#5A8A3A",
		"stone",
		"Slate",
		"Moss and fern have claimed it."
	),
	m(
		"crystalstone",
		"Crystalstone",
		900,
		"stone",
		"#7A8AA8",
		"stone",
		"Slate",
		"Grey stone with blue crystals breaking through.",
		{
			accent = "#8AC8FF",
		}
	),
	m(
		"ancientwood",
		"Ancient Wood",
		960,
		"wood",
		"#76563A",
		"wood",
		"Wood",
		"From a tree older than the kingdom."
	),
	-- Epic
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
		"diamond",
		"Diamond",
		1100,
		"gem",
		"#E8F4FF",
		"crystal",
		"Glass",
		"The hardest thing there is. Almost.",
		{
			accent = "#FFFFFF",
			effects = { fx("luckyPerfect", 0.08) },
		}
	),
	m(
		"blackopal",
		"Black Opal",
		1200,
		"gem",
		"#2A2A4A",
		"crystal",
		"Glass",
		"Dark as night with a rainbow inside.",
		{
			accent = "#6AFFC8",
			effects = { fx("luckyPerfect", 0.081) },
		}
	),
	m(
		"watercrystal",
		"Water Crystal",
		1300,
		"elemental",
		"#3A8AE8",
		"crystal",
		"Glass",
		"Water that forgot how to flow.",
		{
			accent = "#6AD8FF",
			effects = { fx("doubleTap", 1, { every = 10 }) },
		}
	),
	m(
		"frostcrystal",
		"Frostbite Crystal",
		1400,
		"elemental",
		"#B8E0FF",
		"crystal",
		"Ice",
		"A snowflake the size of your fist.",
		{
			accent = "#E8F8FF",
			effects = { fx("doubleTap", 1, { every = 10 }) },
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
		"flamecrystal",
		"Flame Crystal",
		1600,
		"elemental",
		"#FF7A2A",
		"crystal",
		"Neon",
		"Fire, frozen in the act of burning.",
		{
			accent = "#FFB040",
			effects = { fx("doubleTap", 1, { every = 10 }) },
		}
	),
	m(
		"blazestone",
		"Blazestone",
		1700,
		"elemental",
		"#E84A1A",
		"stone",
		"CrackedLava",
		"Smoulders when you look at it.",
		{
			accent = "#FF8A2A",
			effects = { fx("doubleTap", 1, { every = 10 }) },
		}
	),
	m(
		"emberstone",
		"Emberstone",
		1800,
		"elemental",
		"#5A2A20",
		"stone",
		"CrackedLava",
		"Coals that never go out.",
		{
			accent = "#FF6A1A",
			effects = { fx("doubleTap", 1, { every = 9 }) },
		}
	),
	m(
		"lavastone",
		"Lava Stone",
		1900,
		"elemental",
		"#3C1E1C",
		"stone",
		"CrackedLava",
		"Crust over a river of lava.",
		{
			accent = "#FF5A10",
			effects = { fx("doubleTap", 1, { every = 9 }) },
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
		"stormstone",
		"Stormstone",
		2100,
		"elemental",
		"#6A6A9A",
		"stone",
		"Slate",
		"A thundercloud, pressed into stone.",
		{
			accent = "#B8A8FF",
			effects = { fx("doubleTap", 1, { every = 9 }) },
		}
	),
	m(
		"thunderstone",
		"Thunderstone",
		2200,
		"elemental",
		"#4A3A7A",
		"stone",
		"Slate",
		"It crackles when it rains.",
		{
			accent = "#C8A8FF",
			effects = { fx("doubleTap", 1, { every = 9 }) },
		}
	),
	m(
		"windcrystal",
		"Wind Crystal",
		2300,
		"elemental",
		"#A8E8F0",
		"crystal",
		"Glass",
		"Hums when the breeze blows through.",
		{
			accent = "#E0FFFF",
			effects = { fx("doubleTap", 1, { every = 9 }) },
		}
	),
	m(
		"aqualite",
		"Aqualite",
		2400,
		"gem",
		"#2AA8D8",
		"crystal",
		"Glass",
		"Glows like a tropical lagoon.",
		{
			accent = "#7AF0FF",
			effects = { fx("luckyPerfect", 0.095) },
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
		"wyvernscale",
		"Wyvern Scale",
		2600,
		"organic",
		"#6A8AC8",
		"stone",
		"Slate",
		"Shed by a wyvern in flight.",
		{
			effects = { fx("wideWindow", 0.1) },
		}
	),
	m(
		"serpentscale",
		"Serpent Scale",
		2700,
		"organic",
		"#2A8A6A",
		"stone",
		"Slate",
		"Smooth, cold and slightly hypnotic.",
		{
			effects = { fx("wideWindow", 0.102) },
		}
	),
	m(
		"basiliskhide",
		"Basilisk Hide",
		2900,
		"organic",
		"#4A4A3A",
		"stone",
		"Slate",
		"Don't meet its gaze.",
		{
			accent = "#E8C84A",
			effects = { fx("wideWindow", 0.103) },
		}
	),
	m(
		"chimeraplate",
		"Chimera Plate",
		3200,
		"organic",
		"#C8B89A",
		"stone",
		"Slate",
		"Part lion, part goat, all armour.",
		{
			effects = { fx("wideWindow", 0.105) },
		}
	),
	m(
		"spiritwood",
		"Spiritwood",
		3400,
		"wood",
		"#3A4A7A",
		"wood",
		"Wood",
		"Whispers when the wind blows.",
		{
			accent = "#6AC8FF",
			effects = { fx("wideWindow", 0.11) },
		}
	),
	m(
		"crystalbark",
		"Crystal Bark",
		3700,
		"wood",
		"#7E6A86",
		"wood",
		"Wood",
		"Bark that grew crystals instead of leaves.",
		{
			accent = "#C8A8FF",
			effects = { fx("wideWindow", 0.112) },
		}
	),
	m(
		"livingrock",
		"Living Rock",
		3900,
		"stone",
		"#6A6050",
		"stone",
		"Rock",
		"It moved. It definitely moved.",
		{
			accent = "#FFC040",
			effects = { fx("ironWill", 0.34) },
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
		"circuitalloy",
		"Circuit Alloy",
		4300,
		"metal",
		"#2A3A5A",
		"metal",
		"Metal",
		"Somebody built a computer into it.",
		{
			accent = "#3AE8FF",
			effects = { fx("coins", 0.527) },
		}
	),
	m(
		"lightstone",
		"Lightstone",
		4600,
		"stone",
		"#F8E8B8",
		"stone",
		"Marble",
		"Warm light shines from inside.",
		{
			accent = "#FFF0A8",
			effects = { fx("ironWill", 0.35) },
		}
	),
	m(
		"shadowstone",
		"Shadowstone",
		4900,
		"stone",
		"#2A2238",
		"stone",
		"Slate",
		"Light goes in and does not come out.",
		{
			accent = "#8A4AFF",
			effects = { fx("ironWill", 0.355) },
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
			effects = { fx("wideWindow", 0.116) },
		}
	),
	m(
		"cursedstone",
		"Cursed Stone",
		5300,
		"stone",
		"#3A2A3A",
		"stone",
		"Slate",
		"Strange things happen near it.",
		{
			accent = "#FF3A6A",
			effects = { fx("ironWill", 0.36) },
		}
	),
	m(
		"spiritstone",
		"Spiritstone",
		5700,
		"stone",
		"#5A6A9A",
		"stone",
		"Slate",
		"A spirit lives inside. It is friendly.",
		{
			accent = "#FFC86A",
			effects = { fx("ironWill", 0.365) },
		}
	),
	m(
		"enchantedstone",
		"Enchanted Stone",
		6200,
		"stone",
		"#5A3A8A",
		"stone",
		"Slate",
		"A spell circle glows on its face.",
		{
			accent = "#C86AFF",
			effects = { fx("ironWill", 0.37) },
		}
	),
	m(
		"glyphstone",
		"Glyphstone",
		6600,
		"stone",
		"#4A4A6A",
		"stone",
		"Slate",
		"Covered in letters nobody can read.",
		{
			accent = "#8AB8FF",
			effects = { fx("ironWill", 0.375) },
		}
	),
	m(
		"asteroidiron",
		"Asteroid Iron",
		7200,
		"metal",
		"#5A5050",
		"metal",
		"Metal",
		"Fell from the sky last Tuesday.",
		{
			accent = "#FF8A3A",
			effects = { fx("coins", 0.573) },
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
		"moonrock",
		"Moonrock",
		7700,
		"cosmic",
		"#B8B8C0",
		"stone",
		"Rock",
		"Brought back from the moon. Don't ask how.",
		{
			effects = { fx("luckyPerfect", 0.116) },
		}
	),
	m(
		"stormore",
		"Storm Ore",
		8300,
		"elemental",
		"#2A4A8A",
		"metal",
		"Metal",
		"Ore that holds a charge.",
		{
			accent = "#6AC8FF",
			effects = { fx("doubleTap", 1, { every = 7 }) },
		}
	),
	m(
		"stormrock",
		"Stormrock",
		8900,
		"elemental",
		"#3A4048",
		"stone",
		"Basalt",
		"Rock split by a lightning strike.",
		{
			accent = "#5AA8FF",
			effects = { fx("doubleTap", 1, { every = 7 }) },
		}
	),
	m(
		"lightningore",
		"Lightning Ore",
		9600,
		"elemental",
		"#3A3448",
		"metal",
		"Metal",
		"Struck so often it started to like it.",
		{
			accent = "#FFD84A",
			effects = { fx("doubleTap", 1, { every = 7 }) },
		}
	),
	-- Legendary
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
		"leviathanscale",
		"Leviathan Scale",
		11000,
		"organic",
		"#2A5A9A",
		"stone",
		"Slate",
		"From something very big, very deep.",
		{
			accent = "#6AE0FF",
			effects = { fx("wideWindow", 0.16) },
		}
	),
	m(
		"phoenixplume",
		"Phoenix Plume",
		12000,
		"organic",
		"#FF6A2A",
		"wood",
		"Fabric",
		"Feathers that burn and never burn out.",
		{
			accent = "#FFC040",
			effects = { fx("wideWindow", 0.162) },
		}
	),
	m(
		"abyssalscale",
		"Abyssal Scale",
		13000,
		"organic",
		"#3A2A6A",
		"stone",
		"Slate",
		"Scales from the bottom of the deepest trench.",
		{
			accent = "#B06AFF",
			effects = { fx("wideWindow", 0.164) },
		}
	),
	m(
		"lavacrystal",
		"Lava Crystal",
		14000,
		"elemental",
		"#C83A1A",
		"crystal",
		"CrackedLava",
		"Crystal grown inside a volcano.",
		{
			accent = "#FF8A2A",
			effects = { fx("frenzy", 1.42, { every = 30, duration = 8, luck = 2 }) },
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
		"spiritglass",
		"Spirit Glass",
		16000,
		"gem",
		"#8AC8E8",
		"crystal",
		"Glass",
		"You can see ghosts through it.",
		{
			accent = "#C8F0FF",
			effects = { fx("luckyPerfect", 0.148) },
		}
	),
	m(
		"manacrystal",
		"Mana Crystal",
		17000,
		"gem",
		"#3A6AE8",
		"crystal",
		"Glass",
		"Pure magic, solid enough to hold.",
		{
			accent = "#8AB8FF",
			effects = { fx("luckyPerfect", 0.15) },
		}
	),
	m(
		"holycrystal",
		"Holy Crystal",
		18000,
		"gem",
		"#F8F0D8",
		"crystal",
		"Glass",
		"Blessed, polished and slightly smug.",
		{
			accent = "#FFE88A",
			effects = { fx("luckyPerfect", 0.152) },
		}
	),
	m(
		"arcanecrystal",
		"Arcane Crystal",
		19000,
		"gem",
		"#A86AE8",
		"crystal",
		"Glass",
		"Hums with old magic.",
		{
			accent = "#E0A8FF",
			effects = { fx("luckyPerfect", 0.154) },
		}
	),
	m(
		"arcanestone",
		"Arcane Stone",
		20000,
		"stone",
		"#4A3A8A",
		"stone",
		"Slate",
		"A rune circle turns slowly on its face.",
		{
			accent = "#B88AFF",
			effects = { fx("ironWill", 0.44) },
		}
	),
	m(
		"enchantedore",
		"Enchanted Ore",
		21000,
		"metal",
		"#5A4A8A",
		"metal",
		"Metal",
		"Ore mined from a wizard's cellar.",
		{
			accent = "#E06AFF",
			effects = { fx("coins", 0.92) },
		}
	),
	m(
		"soulstone",
		"Soulstone",
		22000,
		"stone",
		"#5A2A5A",
		"stone",
		"Slate",
		"Warm, and faintly beating.",
		{
			accent = "#FF6AD8",
			effects = { fx("ironWill", 0.45) },
		}
	),
	m(
		"sealstone",
		"Sealstone",
		23000,
		"stone",
		"#E8D8C8",
		"stone",
		"Marble",
		"Keeps something locked away.",
		{
			accent = "#FF6A6A",
			effects = { fx("ironWill", 0.455) },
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
		"spellwood",
		"Spellwood",
		26000,
		"wood",
		"#4A3A2A",
		"wood",
		"Wood",
		"Carved from a wizard's staff.",
		{
			accent = "#FFD86A",
			effects = { fx("revive", 1, { keep = 0.12 }) },
		}
	),
	m(
		"witchwood",
		"Witchwood",
		27000,
		"wood",
		"#3A2A4A",
		"wood",
		"Wood",
		"Gathered at midnight under a full moon.",
		{
			accent = "#A86AFF",
			effects = { fx("revive", 1, { keep = 0.13 }) },
		}
	),
	m("dreamroot", "Dreamroot", 29000, "wood", "#6A5A9A", "wood", "Wood", "Grows only in sleep.", {
		accent = "#C8A8FF",
		effects = { fx("revive", 1, { keep = 0.14 }) },
	}),
	m(
		"dreamstone",
		"Dreamstone",
		32000,
		"stone",
		"#8A9AD8",
		"stone",
		"Slate",
		"Soft as a cloud, heavy as a sigh.",
		{
			accent = "#E8E8FF",
			effects = { fx("ironWill", 0.475) },
		}
	),
	m(
		"timewornrelic",
		"Timeworn Relic",
		34000,
		"stone",
		"#9A8A6A",
		"stone",
		"Sandstone",
		"Older than the clocks that measure it.",
		{
			accent = "#FFD86A",
			effects = { fx("ironWill", 0.48) },
		}
	),
	m(
		"illusionstone",
		"Illusion Stone",
		37000,
		"gem",
		"#B8A8E8",
		"crystal",
		"Glass",
		"Is it there? Probably.",
		{
			accent = "#E8D8FF",
			effects = { fx("luckyPerfect", 0.174) },
		}
	),
	m(
		"aurumalloy",
		"Aurum Alloy",
		39000,
		"metal",
		"#E8C04A",
		"metal",
		"Foil",
		"Gold, made hard enough to work with.",
		{
			accent = "#FFE88A",
			effects = { fx("coins", 1.04) },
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
			effects = { fx("wideWindow", 0.174) },
		}
	),
	m(
		"astralalloy",
		"Astral Alloy",
		43000,
		"metal",
		"#8A8AE8",
		"metal",
		"Metal",
		"Forged under starlight.",
		{
			accent = "#C8C8FF",
			effects = { fx("coins", 1.053) },
		}
	),
	m(
		"obsidianmetal",
		"Obsidian Metal",
		46000,
		"metal",
		"#2A2030",
		"metal",
		"Metal",
		"Volcanic glass, folded like steel.",
		{
			accent = "#C86AFF",
			effects = { fx("coins", 1.067) },
		}
	),
	m(
		"luminite",
		"Luminite",
		49000,
		"gem",
		"#E8D8FF",
		"crystal",
		"Glass",
		"Bright enough to read by.",
		{
			accent = "#FFFFFF",
			effects = { fx("luckyPerfect", 0.182) },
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
		"sunstone",
		"Sunstone",
		53000,
		"cosmic",
		"#F8A83A",
		"crystal",
		"Glass",
		"A piece of a sunrise.",
		{
			accent = "#FFD86A",
			effects = { fx("frenzy", 1.62, { every = 30, duration = 8, luck = 2.367 }) },
		}
	),
	m(
		"moonstone",
		"Moonstone",
		57000,
		"cosmic",
		"#C8D0F0",
		"crystal",
		"Glass",
		"Soft blue glow, like moonlight on water.",
		{
			accent = "#E8F0FF",
			effects = { fx("frenzy", 1.63, { every = 30, duration = 8, luck = 2.383 }) },
		}
	),
	m(
		"starstone",
		"Starstone",
		62000,
		"cosmic",
		"#3A3A7A",
		"stone",
		"Slate",
		"Has a star stuck in it.",
		{
			accent = "#FFE88A",
			effects = { fx("frenzy", 1.64, { every = 30, duration = 8, luck = 2.4 }) },
		}
	),
	m(
		"starlite",
		"Starlite",
		66000,
		"cosmic",
		"#5A5AA8",
		"crystal",
		"Glass",
		"Starlight that settled into crystal.",
		{
			accent = "#FFF8C8",
			effects = { fx("frenzy", 1.65, { every = 30, duration = 8, luck = 2.417 }) },
		}
	),
	m(
		"cometore",
		"Comet Ore",
		72000,
		"cosmic",
		"#3A5AA8",
		"metal",
		"Metal",
		"Chipped off a comet's tail.",
		{
			accent = "#8AE0FF",
			effects = { fx("frenzy", 1.66, { every = 30, duration = 8, luck = 2.433 }) },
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
		"meteor",
		"Meteor",
		77000,
		"cosmic",
		"#7A3A2A",
		"stone",
		"CrackedLava",
		"Still burning from the way down.",
		{
			accent = "#FF8A3A",
			effects = { fx("frenzy", 1.67, { every = 30, duration = 8, luck = 2.45 }) },
		}
	),
	m(
		"abyssalstone",
		"Abyssal Stone",
		83000,
		"stone",
		"#3A1A4A",
		"stone",
		"Slate",
		"Looks back at you.",
		{
			accent = "#C83AFF",
			effects = { fx("ironWill", 0.54) },
		}
	),
	m(
		"goldenwood",
		"Goldenwood",
		89000,
		"wood",
		"#D8A83A",
		"wood",
		"Wood",
		"Wood from a tree with golden leaves.",
		{
			accent = "#FFE08A",
			effects = { fx("revive", 1, { keep = 0.29 }) },
		}
	),
	m(
		"celestialcrystal",
		"Celestial Crystal",
		96000,
		"gem",
		"#5A6AE8",
		"crystal",
		"Glass",
		"Holds a tiny night sky.",
		{
			accent = "#E8F0FF",
			effects = { fx("luckyPerfect", 0.2) },
		}
	),
	-- Mythic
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
		"dreamcrystal",
		"Dream Crystal",
		110000,
		"gem",
		"#E8B8F0",
		"crystal",
		"Glass",
		"Pastel colours that drift like sleep.",
		{
			accent = "#FFE0FF",
			effects = {
				fx("luckyPerfect", 0.25),
				fx("wideWindow", 0.2),
			},
			effectName = "Lucid Dream",
		}
	),
	m(
		"chaoscrystal",
		"Chaos Crystal",
		120000,
		"gem",
		"#C82A8A",
		"crystal",
		"Glass",
		"No two looks are the same.",
		{
			accent = "#FF4AD8",
			effects = {
				fx("luckyPerfect", 0.254),
				fx("wideWindow", 0.203),
			},
			effectName = "Wild Magic",
		}
	),
	m(
		"timecrystal",
		"Time Crystal",
		130000,
		"gem",
		"#C8A85A",
		"crystal",
		"Glass",
		"Ticks, quietly, forever.",
		{
			accent = "#FFE8A8",
			effects = {
				fx("luckyPerfect", 0.258),
				fx("wideWindow", 0.206),
			},
			effectName = "Borrowed Time",
		}
	),
	m(
		"astralsigil",
		"Astral Sigil",
		140000,
		"cosmic",
		"#3C2A70",
		"stone",
		"Slate",
		"A star map that points somewhere.",
		{
			accent = "#FFD86A",
			effects = {
				fx("frenzy", 1.848, { every = 25, duration = 10, luck = 2.62 }),
				fx("luckyPerfect", 0.212),
			},
			effectName = "Star Map",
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
		"voidwood",
		"Voidwood",
		160000,
		"wood",
		"#2A1A3A",
		"wood",
		"Wood",
		"Grew from a crack in reality.",
		{
			accent = "#A84AFF",
			effects = {
				fx("revive", 1, { keep = 0.432 }),
				fx("wideWindow", 0.137),
			},
			effectName = "Hollow Bark",
		}
	),
	m(
		"voidstone",
		"Voidstone",
		170000,
		"cosmic",
		"#1A1028",
		"stone",
		"Basalt",
		"A hole in the world, shaped like a rock.",
		{
			accent = "#8A3AFF",
			effects = {
				fx("frenzy", 1.88, { every = 25, duration = 10, luck = 2.7 }),
				fx("luckyPerfect", 0.22),
			},
			effectName = "Event Horizon",
		}
	),
	m(
		"cosmicalloy",
		"Cosmic Alloy",
		180000,
		"metal",
		"#3A2A7A",
		"metal",
		"Metal",
		"Metal forged in a dying star.",
		{
			accent = "#E06AFF",
			effects = {
				fx("coins", 1.496),
				fx("doubleTap", 1, { every = 7 }),
			},
			effectName = "Starforged",
		}
	),
	m(
		"stardust",
		"Stardust Ore",
		190000,
		"cosmic",
		"#4C3C8E",
		"stone",
		"Slate",
		"Sparkles that never stop sparkling.",
		{
			accent = "#FFF0C8",
			effects = {
				fx("frenzy", 1.912, { every = 25, duration = 10, luck = 2.78 }),
				fx("luckyPerfect", 0.228),
			},
			effectName = "Glitterfall",
		}
	),
	m(
		"cometcrystal",
		"Comet Crystal",
		210000,
		"cosmic",
		"#5A9AE8",
		"crystal",
		"Glass",
		"Burns bright, burns fast.",
		{
			accent = "#C8F0FF",
			effects = {
				fx("frenzy", 1.928, { every = 25, duration = 10, luck = 2.82 }),
				fx("luckyPerfect", 0.232),
			},
			effectName = "Tailwind",
		}
	),
	m(
		"nebulacrystal",
		"Nebula Crystal",
		230000,
		"cosmic",
		"#6A3AA8",
		"crystal",
		"Glass",
		"A whole nebula in your hand.",
		{
			accent = "#FF8AE8",
			effects = {
				fx("frenzy", 1.944, { every = 25, duration = 10, luck = 2.86 }),
				fx("luckyPerfect", 0.236),
			},
			effectName = "Stellar Nursery",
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
		"nebulaore",
		"Nebula Ore",
		260000,
		"cosmic",
		"#2A1A4A",
		"stone",
		"Slate",
		"Ore laced with starlit gas.",
		{
			accent = "#C86AFF",
			effects = {
				fx("frenzy", 1.96, { every = 25, duration = 10, luck = 2.9 }),
				fx("luckyPerfect", 0.24),
			},
			effectName = "Gas Giant",
		}
	),
	m(
		"galaxycrystal",
		"Galaxy Crystal",
		280000,
		"cosmic",
		"#3A2A8A",
		"crystal",
		"Glass",
		"A spiral galaxy, crystal clear.",
		{
			accent = "#E8A8FF",
			effects = {
				fx("frenzy", 1.976, { every = 25, duration = 10, luck = 2.94 }),
				fx("luckyPerfect", 0.244),
			},
			effectName = "Spiral Arm",
		}
	),
	m(
		"aurorastone",
		"Aurora Stone",
		300000,
		"cosmic",
		"#2A4A5A",
		"stone",
		"Slate",
		"The northern lights, set in stone.",
		{
			accent = "#6AFFC8",
			effects = {
				fx("frenzy", 1.992, { every = 25, duration = 10, luck = 2.98 }),
				fx("luckyPerfect", 0.248),
			},
			effectName = "Northern Lights",
		}
	),
	m(
		"eclipsestone",
		"Eclipse Stone",
		330000,
		"cosmic",
		"#1A1A2A",
		"stone",
		"Basalt",
		"When the moon covers the sun.",
		{
			accent = "#FFD86A",
			effects = {
				fx("frenzy", 2.008, { every = 25, duration = 10, luck = 3.02 }),
				fx("luckyPerfect", 0.252),
			},
			effectName = "Totality",
		}
	),
	m(
		"constellation",
		"Constellation",
		360000,
		"cosmic",
		"#1A2A5A",
		"stone",
		"Slate",
		"Connect the dots. It's a hammer.",
		{
			accent = "#E8F0FF",
			effects = {
				fx("frenzy", 2.024, { every = 25, duration = 10, luck = 3.06 }),
				fx("luckyPerfect", 0.256),
			},
			effectName = "Join the Dots",
		}
	),
	m(
		"planetarycore",
		"Planetary Core",
		390000,
		"cosmic",
		"#C84A2A",
		"stone",
		"CrackedLava",
		"The middle of a planet. Hot.",
		{
			accent = "#FFB040",
			effects = {
				fx("frenzy", 2.04, { every = 25, duration = 10, luck = 3.1 }),
				fx("luckyPerfect", 0.26),
			},
			effectName = "Core Pressure",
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
		"blackhole",
		"Black Hole Ore",
		430000,
		"cosmic",
		"#0A0A14",
		"crystal",
		"Basalt",
		"Heavier than it has any right to be.",
		{
			accent = "#C86AFF",
			effects = {
				fx("frenzy", 2.056, { every = 25, duration = 10, luck = 3.14 }),
				fx("luckyPerfect", 0.264),
			},
			effectName = "Singularity",
		}
	),
	m(
		"antimatter",
		"Antimatter",
		470000,
		"cosmic",
		"#E8E0FF",
		"crystal",
		"Neon",
		"Please don't drop it.",
		{
			accent = "#FF6AFF",
			effects = {
				fx("frenzy", 2.072, { every = 25, duration = 10, luck = 3.18 }),
				fx("luckyPerfect", 0.268),
			},
			effectName = "Annihilation",
		}
	),
	m(
		"supernova",
		"Supernova",
		510000,
		"cosmic",
		"#FF7A30",
		"crystal",
		"Neon",
		"The last light of a star.",
		{
			accent = "#FFE08A",
			effects = {
				fx("frenzy", 2.088, { every = 25, duration = 10, luck = 3.22 }),
				fx("luckyPerfect", 0.272),
			},
			effectName = "Last Light",
		}
	),
	m(
		"aetherium",
		"Aetherium",
		560000,
		"cosmic",
		"#E8F0FF",
		"crystal",
		"Glass",
		"Lighter than air, harder than diamond.",
		{
			accent = "#C8F8FF",
			effects = {
				fx("frenzy", 2.104, { every = 25, duration = 10, luck = 3.26 }),
				fx("luckyPerfect", 0.276),
			},
			effectName = "Weightless",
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
		"realityshard",
		"Reality Shard",
		610000,
		"cosmic",
		"#4A8AE8",
		"crystal",
		"Glass",
		"A broken piece of everything.",
		{
			accent = "#E8F8FF",
			effects = {
				fx("frenzy", 2.12, { every = 25, duration = 10, luck = 3.3 }),
				fx("luckyPerfect", 0.28),
			},
			effectName = "Fractured Fate",
		}
	),
	m(
		"origincrystal",
		"Origin Crystal",
		670000,
		"cosmic",
		"#F8E8F8",
		"crystal",
		"Glass",
		"Where it all began.",
		{
			accent = "#FFFFFF",
			effects = {
				fx("frenzy", 2.136, { every = 25, duration = 10, luck = 3.34 }),
				fx("luckyPerfect", 0.284),
			},
			effectName = "First Light",
		}
	),
	m(
		"genesis",
		"Genesis Stone",
		730000,
		"cosmic",
		"#E8C88A",
		"stone",
		"Marble",
		"The first stone of the first world.",
		{
			accent = "#FFFFFF",
			effects = {
				fx("frenzy", 2.152, { every = 25, duration = 10, luck = 3.38 }),
				fx("luckyPerfect", 0.288),
			},
			effectName = "Creation",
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
	m(
		"solarite",
		"Solarite",
		810000,
		"cosmic",
		"#F8B83A",
		"metal",
		"Foil",
		"Forged on the surface of the sun.",
		{
			accent = "#FFF0A8",
			effects = {
				fx("frenzy", 2.168, { every = 25, duration = 10, luck = 3.42 }),
				fx("luckyPerfect", 0.292),
			},
			effectName = "Solar Flare",
		}
	),
	m(
		"astralstone",
		"Astral Stone",
		880000,
		"cosmic",
		"#3A3E8E",
		"stone",
		"Slate",
		"A planet with its own little ring.",
		{
			accent = "#C8B8FF",
			effects = {
				fx("frenzy", 2.184, { every = 25, duration = 10, luck = 3.46 }),
				fx("luckyPerfect", 0.296),
			},
			effectName = "Orbit",
		}
	),
	m(
		"abyssalcore",
		"Abyssal Core",
		960000,
		"cosmic",
		"#4A0A3A",
		"crystal",
		"Glass",
		"The heart of the deep dark.",
		{
			accent = "#FF3AB8",
			effects = {
				fx("frenzy", 2.2, { every = 25, duration = 10, luck = 3.5 }),
				fx("luckyPerfect", 0.3),
			},
			effectName = "Abyssal Pull",
		}
	),
	-- Cosmic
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
			effects = { fx("ironWill", 0.6), fx("wideWindow", 0.145) },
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
	-- Transcendent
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
--   luck       = chance / (HAMMER_LUCK_NAILS * d ^ HAMMER_LUCK_EXP),
--                d = log10(chance), at least 1      (1 = no bonus)
--   comboGain  = HAMMER_COMBO_GAIN * log10(chance)   (fraction)
---------------------------------------------------------------------------
Config.STARTER_HAMMER = "rusty"
Config.HAMMER_POWER = 10
Config.HAMMER_POWER_EXP = 0.72
-- A hammer's luck is innate, from how rare it is (there's no climb as you
-- break more). Since anything as rare as 1 in X comes up with chance
-- luck / X, a 1-in-X hammer finds a material as rare as itself about every
-- HAMMER_LUCK_NAILS * d ^ HAMMER_LUCK_EXP nails: 8 at 1 in 10, about 20 at
-- 1 in 100, 33 at 1,000, 49 at 10,000, 65 at 100,000, 82 at 1,000,000. So
-- the next hammer up is always within reach; materials commoner than a
-- hammer's luck stop coming up with it (equip a lesser one for those).
Config.HAMMER_LUCK_NAILS = 8
Config.HAMMER_LUCK_EXP = 1.3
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

-- What each material is best at as a hammer part, unless it says
-- (Config.SPECIALTY_OF): its family's cycle, by its place in the family
-- (commonest first), so every family has some of each. Boss materials are
-- good in every slot.
local SPECIALTY_CYCLE: { [string]: { Types.Specialty } } = {
	wood = { "control", "power", "control", "ability", "luck" },
	stone = { "power", "control", "power", "ability", "luck" },
	metal = { "power", "luck", "power", "control", "ability" },
	gem = { "luck", "control", "luck", "ability", "power" },
	organic = { "control", "ability", "luck", "control", "power" },
	elemental = { "ability", "power", "ability", "luck", "control" },
	cosmic = { "luck", "ability", "power", "luck", "control" },
}
Config.SPECIALTY_OF = {
	-- the ones whose name says it
	iron = "power",
	steel = "power",
	titanium = "power",
	granite = "power",
	obsidian = "power",
	adamantite = "power",
	diamond = "power",
	meteorite = "power",
	gold = "luck",
	silver = "luck",
	platinum = "luck",
	pearl = "luck",
	jade = "luck",
	feather = "control",
	leather = "control",
	bamboo = "control",
	willow = "control",
	slime = "control",
	lightning = "ability",
	stormstone = "ability",
	thunderstone = "ability",
} :: { [string]: Types.Specialty }

-- An ability for every material without one of its own: its family's
-- kind, stronger the rarer it is (d = decades of its chance).
--   wood, organic  True Aim      windows 3% + 2.5% a decade wider
--   stone          Iron Will     8% + 7% a decade less bending
--   metal          Gilded        10% + 10% a decade more coins
--   gem, cosmic    Lucky Strikes 2% + 1.5% a decade of luck per Perfect
--   elemental      Double Tap    every 14 - 2 a decade seconds (at least 8)
local function round3(x: number): number
	return math.floor(x * 1000 + 0.5) / 1000
end

local function familyAbility(family: Types.MaterialFamily, chance: number): EffectDef
	local d = math.log10(chance)
	if family == "wood" or family == "organic" then
		return fx("wideWindow", round3(0.03 + 0.025 * d))
	elseif family == "stone" then
		return fx("ironWill", round3(0.08 + 0.07 * d))
	elseif family == "metal" then
		return fx("coins", round3(0.1 + 0.1 * d))
	elseif family == "elemental" then
		return fx("doubleTap", 1, { every = math.max(8, math.floor(14 - 2 * d + 0.5)) })
	end
	return fx("luckyPerfect", round3(0.02 + 0.015 * d))
end

local familyCount: { [string]: number } = {}

Config.MATERIALS = {} :: { MaterialDef }
Config.HAMMERS = {
	{
		id = "rusty",
		name = "Rusty Hammer",
		description = "Your grandfather's first hammer. Rusty, but it still swings true.",
		material = nil,
		chance = 1,
		rarity = "Common",
		stats = { power = 0, luck = 1, comboGain = 0 },
		effects = {},
		headColor = "#5C5456",
		handleColor = "#9E5F3A",
	},
} :: { HammerTemplate }

for _, spec in MATERIAL_SPECS do
	local hammerId = spec.id
	local nth = (familyCount[spec.family] or 0) + 1
	familyCount[spec.family] = nth
	local cycle = SPECIALTY_CYCLE[spec.family]
	local specialty: Types.Specialty = if spec.boss
		then "all"
		else spec.specialty or Config.SPECIALTY_OF[spec.id] or cycle[(nth - 1) % #cycle + 1]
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
		specialty = specialty,
		effects = spec.effects or { familyAbility(spec.family, spec.chance) },
		effectName = spec.effectName,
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
			luck = math.max(
				1,
				round2(
					spec.chance
						/ (Config.HAMMER_LUCK_NAILS * math.max(decades, 1) ^ Config.HAMMER_LUCK_EXP)
				)
			),
			comboGain = math.floor(Config.HAMMER_COMBO_GAIN * decades * 100 + 0.5) / 100,
		},
		effects = def.effects,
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

-- Bosses are switched off for now: their materials never come up (each one's
-- odds go to the material just below it), the QA summon is refused and
-- their models aren't loaded. Everything else about them is still here;
-- set this to true to bring them back.
Config.BOSSES_ENABLED = false

-- Boss fights (see Logic/Boss).
Config.BOSS_INTRO = 4.5 -- seconds from the boss material's reveal to the first swing
-- A boss stands right behind the bench, facing the camera, as close as its
-- fight lets it (Shared.BossReach, measured by tools/bosses/reach.py):
-- nothing of it within BossReach.LOW of the ground comes nearer the nail
-- than BOSS_CLEAR.low (the bench's back edge, and a little room), and
-- nothing at all nearer than BOSS_CLEAR.high (just behind the nails, so it
-- never covers them). Shared.Logic.BossSpot works it out.
Config.BOSS_CLEAR = { low = 2.2, high = 1.2 }
Config.BOSS_DISTANCE = 11 -- studs behind the nail, for a boss with no measurement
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
-- Power is the one stat (a hammer's own, from its template: hammers have no
-- levels). It makes every strike drive further and widens the timing
-- windows, both with diminishing returns (Logic/Stats):
--   strike = 1 + POWER_MULT_SCALE * sqrt(power)    (100 is x1.5, 400 x2)
--   window = 1 + WINDOW_SCALE * log10(1 + power / 10), at most WINDOW_MAX
---------------------------------------------------------------------------
Config.POWER_MULT_SCALE = 0.05
Config.WINDOW_SCALE = 0.25
Config.WINDOW_MAX = 2.2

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
Config.MUTATION_BY_ID = index(Config.MUTATIONS)

return deepFreeze(Config)
