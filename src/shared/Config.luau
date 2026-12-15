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
-- Every hammer is the basic hammer (tools/slabs/basichammer.py), its head,
-- handle and fittings each wearing its material's slab look
-- (Client.HammerModel); the per-material hammer meshes (Server.Systems.
-- HammerMeshes) and the socket meshes (Server.Systems.SocketMeshes) are
-- not loaded. False draws hammers as before.
Config.BASIC_HAMMER = true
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
Config.STEADY_MAX_BEND = 0.9 -- with Steady Hand working, a nail bends no further than this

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
-- it comes up.
Config.MATERIAL_QUEUE = 5
-- AUTO hammers nails up to the material that the commonest AUTO_SHARE of
-- what the hammer finds lies below (Run.autoCap).
Config.AUTO_SHARE = 0.9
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
Config.PROFILE_VERSION = 11
Config.AUTOSAVE_INTERVAL = 60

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
-- multiplied: power outright, control and ability on their bonus. None
-- touches luck: a socket's luck is its material's alone.
-- A part's rarity is its material's chance times its mutation's.
Config.MUTATIONS = {
	{
		id = "polished",
		name = "Polished",
		chance = 15,
		color = "#DDEBFF",
		power = 1.2,
		control = 1.2,
		ability = 1.2,
	},
	{
		id = "tempered",
		name = "Tempered",
		chance = 50,
		color = "#FF8A3D",
		power = 1.75,
		control = 1,
		ability = 1,
	},
	{
		id = "balanced",
		name = "Balanced",
		chance = 50,
		color = "#5EC8FF",
		power = 1,
		control = 1.75,
		ability = 1,
	},
	{
		id = "charmed",
		name = "Charmed",
		chance = 50,
		color = "#7CFF6B",
		power = 1.35,
		control = 1.35,
		ability = 1,
	},
	{
		id = "runed",
		name = "Runed",
		chance = 60,
		color = "#C77DFF",
		power = 1,
		control = 1,
		ability = 1.75,
	},
	{
		id = "gilded",
		name = "Gilded",
		chance = 200,
		color = "#FFD34D",
		power = 1.6,
		control = 1.6,
		ability = 1.6,
	},
	{
		id = "prismatic",
		name = "Prismatic",
		chance = 1000,
		color = "#FF8AF0",
		power = 2.25,
		control = 2.25,
		ability = 2.25,
	},
	{
		id = "celestial",
		name = "Celestial",
		chance = 5000,
		color = "#B8A6FF",
		power = 3,
		control = 3,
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
-- material is harder and has tighter timing windows (and a nail rarer
-- than the hammer is harder again, easing in, below):
--   hardness = strike(chance) / strike(1)
-- where strike(c) = 1 + POWER_MULT_SCALE * sqrt(HAMMER_POWER * c ^
-- HAMMER_POWER_EXP), the strike of a fresh hammer from that material. So a
-- fresh hammer drives a nail of its own material in the same number of
-- perfect hits whatever its rarity (about 12 with no combo), rarer ones in
-- more and commoner ones in fewer (never fewer than EASE_MIN_STRIKES).
---------------------------------------------------------------------------
Config.NAIL = { swayPeriod = 2.6, windowMult = 1, bendFactor = 0.7 }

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
-- past). A built hammer's two working parts are counted apart: the timing
-- windows go by how far the nail is past its handle's material (Logic/
-- Run.handlePast), the depth and the bend by how far past its head's power
-- (Run.past). So a handle commoner than the nail makes the nail hard to
-- time however rare the head. For each decade so counted:
--   the timing windows narrow by WINDOW_PER_GAP (a decade past the handle
--     x0.71, two x0.44, three x0.27), never under WINDOW_MIN of the base;
--   each hit drives DEPTH_PER_GAP as deep (a decade past the head takes
--     1.6 times the hits, two 3 times, three 6 times);
--   a glancing hit bends the nail BEND_PER_GAP times as far (a decade past
--     the head x1.25, two x1.7, three x2.4).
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

---------------------------------------------------------------------------
-- Rarities, by chance: a material is the first rarity whose `below` its
-- chance is under. A hammer has its material's rarity. Each rarity up to
-- Cosmic spans a decade; above a million they span half a decade (request:
-- "make more materials and rarities, up to 100 million").
---------------------------------------------------------------------------
Config.RARITIES = {
	{ id = "Common", order = 1, color = "#B6A6AA", below = 10 },
	{ id = "Uncommon", order = 2, color = "#86CC5E", below = 100 },
	{ id = "Rare", order = 3, color = "#5AA8FF", below = 1000 },
	{ id = "Epic", order = 4, color = "#C77DFF", below = 10000 },
	{ id = "Legendary", order = 5, color = "#FFB347", below = 100000 },
	{ id = "Mythic", order = 6, color = "#FF4D6D", below = 1000000 },
	{ id = "Cosmic", order = 7, color = "#A66BFF", below = 3000000 },
	{ id = "Ethereal", order = 8, color = "#7FE8D8", below = 10000000 },
	{ id = "Divine", order = 9, color = "#FFE27A", below = 30000000 },
	{ id = "Transcendent", order = 10, color = "#FFB8F4", below = math.huge },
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
		"driftwood",
		"Driftwood",
		27,
		"wood",
		"#A39C8E",
		"wood",
		"Wood",
		"Silver-grey and smooth after years lost at sea.",
		{
			specialty = "control",
		}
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
	m(
		"terracotta",
		"Terracotta",
		29,
		"stone",
		"#C2643A",
		"stone",
		"Brick",
		"Flowerpot clay, baked a cheerful orange.",
		{
			specialty = "power",
		}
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
		"pewter",
		"Pewter",
		32,
		"metal",
		"#8E9196",
		"metal",
		"Metal",
		"Soft grey tankard metal. Dents like a dream.",
		{
			specialty = "power",
		}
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
		"pumice",
		"Pumice",
		34,
		"stone",
		"#CAC4B6",
		"stone",
		"Rock",
		"So full of holes it floats in the bath.",
		{
			specialty = "control",
		}
	),
	m(
		"castiron",
		"Cast Iron",
		35,
		"metal",
		"#44403E",
		"metal",
		"Metal",
		"Seasoned like Grandma's skillet, twice as heavy.",
		{
			specialty = "luck",
		}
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
		"eggshell",
		"Eggshell",
		37,
		"organic",
		"#E8D9BE",
		"stone",
		"Plaster",
		"Crunchy, speckled and somehow holding together.",
		{
			specialty = "control",
		}
	),
	m(
		"pinecone",
		"Pinecone",
		38,
		"organic",
		"#8A5632",
		"wood",
		"Wood",
		"Sticky, scaly and smells like a pine forest.",
		{
			specialty = "ability",
		}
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
		"seaglass",
		"Sea Glass",
		43,
		"gem",
		"#8FC9B0",
		"crystal",
		"Glass",
		"A broken bottle the waves polished into treasure.",
		{
			specialty = "luck",
		}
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
		"hailstone",
		"Hailstone",
		51,
		"elemental",
		"#C4DCEB",
		"crystal",
		"Ice",
		"Packed hail from a summer storm. Still rattling.",
		{
			specialty = "ability",
		}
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
		"fireflybark",
		"Firefly Bark",
		62,
		"wood",
		"#4E5234",
		"wood",
		"Wood",
		"Fireflies picked this log and never left.",
		{
			accent = "#E8FF7A",
			specialty = "power",
		}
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
		"campfirecoal",
		"Campfire Coal",
		76,
		"elemental",
		"#3A302E",
		"stone",
		"Basalt",
		"Still warm from last night's marshmallows.",
		{
			accent = "#FF8A3A",
			specialty = "power",
		}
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
		"skyfallpebble",
		"Skyfall Pebble",
		91,
		"cosmic",
		"#5E5650",
		"stone",
		"Rock",
		"A pebble that fell out of the sky. Finders keepers!",
		{
			accent = "#FFB46A",
			specialty = "luck",
		}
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
		"zebrawood",
		"Zebrawood",
		106,
		"wood",
		"#C8A878",
		"wood",
		"Wood",
		"Bold dark stripes, like it ran off with a zebra.",
		{
			specialty = "control",
		}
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
		"nickelsilver",
		"Nickel Silver",
		119,
		"metal",
		"#B8BCB0",
		"metal",
		"Metal",
		"Not a speck of silver in it. Don't tell anyone.",
		{
			specialty = "power",
		}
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
		"soapstone",
		"Soapstone",
		135,
		"stone",
		"#8A9A8A",
		"stone",
		"Slate",
		"So soft you could carve it with a spoon.",
		{
			specialty = "power",
		}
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
		"tortoiseshell",
		"Tortoiseshell",
		153,
		"organic",
		"#9A5A2A",
		"stone",
		"Marble",
		"Mottled amber plates, polished to a glossy shine.",
		{
			specialty = "luck",
		}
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
		"rosegold",
		"Rose Gold",
		173,
		"metal",
		"#D8988A",
		"metal",
		"Foil",
		"Gold with a blush. Very fancy hammering.",
		{
			specialty = "control",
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
		"purpleheart",
		"Purpleheart",
		195,
		"wood",
		"#7A3A6A",
		"wood",
		"Wood",
		"A real tree with real purple wood. Honestly!",
		{
			specialty = "ability",
		}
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
		"tigerseye",
		"Tiger's Eye",
		219,
		"gem",
		"#B8842A",
		"crystal",
		"Glass",
		"Silky gold bands that shift when you tilt it.",
		{
			specialty = "control",
		}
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
		"honeycomb",
		"Honeycomb",
		248,
		"organic",
		"#E8A830",
		"wood",
		"SmoothPlastic",
		"Sticky golden wax. The bees would like it back.",
		{
			specialty = "control",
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
	m(
		"tektite",
		"Tektite",
		290,
		"cosmic",
		"#2E3A2A",
		"crystal",
		"Glass",
		"Sky-glass splashed up when a meteor hit.",
		{
			specialty = "ability",
		}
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
		"lodestone",
		"Lodestone",
		320,
		"stone",
		"#3A3A40",
		"stone",
		"Rock",
		"Magnetic rock. Your nails keep jumping onto it!",
		{
			specialty = "ability",
		}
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
		"malachite",
		"Malachite",
		360,
		"gem",
		"#2A8A5A",
		"crystal",
		"Marble",
		"Swirly green bands, like a forest in a whirlpool.",
		{
			specialty = "luck",
		}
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
		"fulgurite",
		"Fulgurite",
		390,
		"elemental",
		"#B8A88A",
		"crystal",
		"Sandstone",
		"Sand that got struck by lightning and turned to glass.",
		{
			specialty = "ability",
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
		"thunderegg",
		"Thunderegg",
		450,
		"stone",
		"#9A7A68",
		"stone",
		"Rock",
		"Crack it open and there's a star inside!",
		{
			specialty = "luck",
		}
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
		"bismuth",
		"Bismuth",
		520,
		"metal",
		"#8A9AD0",
		"metal",
		"Foil",
		"Rainbow staircases that grew all on their own.",
		{
			specialty = "ability",
		}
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
		"rowanwood",
		"Rowanwood",
		570,
		"wood",
		"#9A7A5A",
		"wood",
		"Wood",
		"Bright red berries that keep the bad luck away.",
		{
			accent = "#FF4A3A",
			specialty = "luck",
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
		"lapislazuli",
		"Lapis Lazuli",
		650,
		"gem",
		"#2A4AA8",
		"crystal",
		"Marble",
		"Deep blue stone sprinkled with flecks of gold.",
		{
			accent = "#FFD86A",
			specialty = "ability",
		}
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
		"brimstone",
		"Brimstone",
		740,
		"elemental",
		"#E0C23A",
		"stone",
		"Sandstone",
		"Smells like rotten eggs and burns blue. Lovely!",
		{
			accent = "#6AB8FF",
			specialty = "luck",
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
		"glowwormsilk",
		"Glowworm Silk",
		830,
		"organic",
		"#C8D8E0",
		"wood",
		"Fabric",
		"Cave threads strung with little glowing beads.",
		{
			accent = "#7AE8FF",
			specialty = "power",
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
		"chondrite",
		"Chondrite",
		940,
		"cosmic",
		"#6E6458",
		"stone",
		"Rock",
		"Older than the Earth and full of tiny round pebbles.",
		{
			accent = "#FFC890",
			specialty = "power",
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
			effects = { fx("doubleFind", 0.1) },
		}
	),
	m(
		"songwood",
		"Songwood",
		1040,
		"wood",
		"#C0705A",
		"wood",
		"Wood",
		"Hums a little tune every time you hit it.",
		{
			specialty = "control",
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
			effects = { fx("doubleFind", 0.08) },
		}
	),
	m(
		"septarian",
		"Septarian",
		1140,
		"stone",
		"#8A6A4A",
		"stone",
		"Rock",
		"A cracked mud ball stuffed with honey-gold crystal.",
		{
			specialty = "power",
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
			effects = { fx("doubleFind", 0.081) },
		}
	),
	m(
		"mammothtusk",
		"Mammoth Tusk",
		1240,
		"organic",
		"#D8C49A",
		"stone",
		"Limestone",
		"Dug out of the ice. Still a little chilly.",
		{
			specialty = "control",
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
		"permafrost",
		"Permafrost",
		1350,
		"elemental",
		"#6A5A4E",
		"stone",
		"Ground",
		"Ground that has been frozen since the mammoths.",
		{
			specialty = "control",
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
		"hagstone",
		"Hagstone",
		1470,
		"stone",
		"#8A8478",
		"stone",
		"Rock",
		"Peek through its holes to spot the fairies.",
		{
			specialty = "control",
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
		"clockbrass",
		"Clockbrass",
		1590,
		"metal",
		"#B8863A",
		"metal",
		"Metal",
		"Tick, tock, whirr. It keeps perfect time.",
		{
			specialty = "power",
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
		"peridot",
		"Peridot",
		1740,
		"gem",
		"#9AC83A",
		"crystal",
		"Glass",
		"Lime-green gem born deep inside a volcano.",
		{
			specialty = "power",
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
		"martiansand",
		"Martian Sand",
		1890,
		"cosmic",
		"#B8583A",
		"stone",
		"Sandstone",
		"Rusty red dust from the planet next door.",
		{
			specialty = "luck",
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
		"frostbirch",
		"Frostbirch",
		2060,
		"wood",
		"#D0E0EA",
		"wood",
		"Wood",
		"A birch that grew up in a blizzard and loved it.",
		{
			specialty = "power",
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
		"scarabshell",
		"Scarab Shell",
		2250,
		"organic",
		"#3A9A4A",
		"stone",
		"Slate",
		"Beetle armour with a jewel-green shine.",
		{
			specialty = "ability",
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
			effects = { fx("doubleFind", 0.095) },
		}
	),
	m(
		"coldiron",
		"Cold Iron",
		2450,
		"metal",
		"#4A5266",
		"metal",
		"Metal",
		"Fairies can't stand it. Hammers love it.",
		{
			specialty = "luck",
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
			effects = { fx("doubleFind", 0.1) },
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
		"wisteriabough",
		"Wisteria Bough",
		2670,
		"wood",
		"#A88AD0",
		"wood",
		"Wood",
		"Drips with lilac blossoms all year long.",
		{
			specialty = "control",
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
		"tourmaline",
		"Tourmaline",
		3000,
		"gem",
		"#E0607A",
		"crystal",
		"Glass",
		"Pink in the middle, green at the edges. Juicy!",
		{
			specialty = "luck",
		}
	),
	m(
		"labradorite",
		"Labradorite",
		3100,
		"stone",
		"#4E5E62",
		"stone",
		"Slate",
		"Dull grey until you tilt it. Then: blue fire!",
		{
			specialty = "power",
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
		"cometice",
		"Comet Ice",
		3500,
		"cosmic",
		"#A8D4E4",
		"crystal",
		"Glacier",
		"A dirty snowball from the edge of the solar system.",
		{
			specialty = "control",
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
		"whirlpoolstone",
		"Whirlpool Stone",
		3800,
		"elemental",
		"#1E6A8A",
		"stone",
		"Slate",
		"A tiny whirlpool spins forever in its face.",
		{
			specialty = "ability",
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
		"cloudstone",
		"Cloudstone",
		4100,
		"elemental",
		"#E2E6EE",
		"stone",
		"Marble",
		"A soft white cloud, talked into staying put.",
		{
			specialty = "power",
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
			effects = { fx("doubleFind", 0.105) },
		}
	),
	m(
		"wishingcopper",
		"Wishing Copper",
		4400,
		"metal",
		"#D88A4A",
		"metal",
		"Metal",
		"Melted down from wishing-well coins. Make a wish!",
		{
			specialty = "power",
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
		"tanzanite",
		"Tanzanite",
		4800,
		"gem",
		"#4A3AB8",
		"crystal",
		"Glass",
		"Blue one way, violet the other. Can't decide!",
		{
			specialty = "control",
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
		"fireopal",
		"Fire Opal",
		5200,
		"gem",
		"#F0702A",
		"crystal",
		"Glass",
		"An orange opal with a campfire dancing inside.",
		{
			specialty = "luck",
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
		"lanternwood",
		"Lanternwood",
		5800,
		"wood",
		"#5A3A28",
		"wood",
		"Wood",
		"Little lanterns sprout on it every autumn.",
		{
			accent = "#FFC86A",
			specialty = "ability",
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
		"cinderglass",
		"Cinderglass",
		6300,
		"elemental",
		"#5A1E1A",
		"crystal",
		"Glass",
		"Dark volcano glass with hot coals sealed inside.",
		{
			accent = "#FF7A2A",
			specialty = "ability",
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
		"peacockplume",
		"Peacock Plume",
		6800,
		"organic",
		"#1A6A6A",
		"wood",
		"Fabric",
		"A hundred eyes, and every one of them winks.",
		{
			accent = "#4AD8FF",
			specialty = "luck",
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
			effects = { fx("doubleFind", 0.115) },
		}
	),
	m(
		"anglerfishhide",
		"Anglerfish Hide",
		7400,
		"organic",
		"#2E2A3A",
		"wood",
		"Leather",
		"Follow the little light. What could go wrong?",
		{
			accent = "#B8FFE0",
			specialty = "control",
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
			effects = { fx("doubleFind", 0.116) },
		}
	),
	m(
		"balllightning",
		"Ball Lightning",
		8100,
		"elemental",
		"#4A4A9A",
		"crystal",
		"Glass",
		"Little balls of lightning, bottled in crystal.",
		{
			accent = "#D8F0FF",
			specialty = "luck",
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
		"stargarnet",
		"Star Garnet",
		8800,
		"gem",
		"#8A1C2E",
		"crystal",
		"Glass",
		"A deep red gem with a little star caught inside.",
		{
			accent = "#FFE0E8",
			specialty = "ability",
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
		"pallasite",
		"Pallasite",
		9500,
		"cosmic",
		"#7A7A6A",
		"metal",
		"Metal",
		"Space iron studded with honey-green gems.",
		{
			accent = "#D8F06A",
			specialty = "luck",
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
			effects = { fx("doubleFind", 0.15) },
		}
	),
	m(
		"hengestone",
		"Hengestone",
		10400,
		"stone",
		"#8E8A80",
		"stone",
		"Granite",
		"Stood in a ring on a hill for ages, waiting for you.",
		{
			specialty = "ability",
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
		"wardiron",
		"Ward Iron",
		11100,
		"metal",
		"#5E6A78",
		"metal",
		"Metal",
		"Iron the fair folk won't touch, cold even in summer.",
		{
			specialty = "control",
		}
	),
	m(
		"griffinquill",
		"Griffin Quill",
		11900,
		"organic",
		"#B8874A",
		"wood",
		"Fabric",
		"A griffin moulted this, and it wants it back.",
		{
			specialty = "power",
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
		"mandrakeroot",
		"Mandrake Root",
		12800,
		"wood",
		"#A88468",
		"wood",
		"Wood",
		"It screams when you pull it up, so just hammer it.",
		{
			specialty = "luck",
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
		"thunderoak",
		"Thunder Oak",
		13700,
		"wood",
		"#6A4A34",
		"wood",
		"Wood",
		"An old oak that has been struck a hundred times.",
		{
			specialty = "control",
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
			effects = { fx("frenzy", 1.42, { every = 30, duration = 8 }) },
		}
	),
	m(
		"hydrascale",
		"Hydra Scale",
		14700,
		"organic",
		"#3E7A46",
		"stone",
		"Slate",
		"Chip one scale off and two grow back.",
		{
			specialty = "control",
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
		"runesteel",
		"Runesteel",
		15700,
		"metal",
		"#6E7C8E",
		"metal",
		"Metal",
		"Steel with old words hammered into every fold.",
		{
			specialty = "ability",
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
			effects = { fx("doubleFind", 0.148) },
		}
	),
	m(
		"druidstone",
		"Druidstone",
		16900,
		"stone",
		"#5E7050",
		"stone",
		"Slate",
		"Mossy, mumbling and older than the forest.",
		{
			specialty = "luck",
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
			effects = { fx("doubleFind", 0.15) },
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
			effects = { fx("doubleFind", 0.152) },
		}
	),
	m(
		"quakestone",
		"Quakestone",
		18100,
		"elemental",
		"#8D6A4D",
		"stone",
		"Ground",
		"Hum near it and the whole floor starts to wobble.",
		{
			specialty = "control",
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
			effects = { fx("doubleFind", 0.154) },
		}
	),
	m(
		"sunkenbronze",
		"Sunken Bronze",
		19400,
		"metal",
		"#4E8A78",
		"metal",
		"CorrodedMetal",
		"Salvaged from a city the sea swallowed whole.",
		{
			specialty = "power",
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
		"skyglass",
		"Skyglass",
		20800,
		"cosmic",
		"#4A7A3A",
		"crystal",
		"Glass",
		"Green glass made where a falling star hit the ground.",
		{
			specialty = "ability",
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
			effects = { fx("doubleFind", 0.184) },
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
		"krakenhide",
		"Kraken Hide",
		22300,
		"organic",
		"#7A6880",
		"wood",
		"Leather",
		"Rubbery, salty and covered in tiny suckers.",
		{
			specialty = "ability",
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
		"manticorespine",
		"Manticore Spine",
		24000,
		"organic",
		"#A04A36",
		"stone",
		"Leather",
		"Lion in front, scorpion behind, spikes all over.",
		{
			specialty = "luck",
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
			effects = { fx("doubleFind", 0.2) },
		}
	),
	m(
		"imperialjade",
		"Imperial Jade",
		25700,
		"gem",
		"#2E9A5A",
		"crystal",
		"Glass",
		"Fit for an emperor's seal, if he can lift it.",
		{
			specialty = "power",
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
	m(
		"sphinxstone",
		"Sphinxstone",
		28000,
		"stone",
		"#D8B070",
		"stone",
		"Sandstone",
		"Answer its riddle or keep on hammering.",
		{
			specialty = "power",
		}
	),
	m("dreamroot", "Dreamroot", 29000, "wood", "#6A5A9A", "wood", "Wood", "Grows only in sleep.", {
		accent = "#C8A8FF",
		effects = { fx("revive", 1, { keep = 0.14 }) },
	}),
	m(
		"tempestglass",
		"Tempest Glass",
		30000,
		"elemental",
		"#5A6E8E",
		"crystal",
		"Glass",
		"A tiny thunderstorm rattles around inside.",
		{
			specialty = "ability",
		}
	),
	m(
		"everfrost",
		"Everfrost",
		31000,
		"elemental",
		"#8EC8EE",
		"crystal",
		"Ice",
		"Ice so old its frozen bubbles have forgotten summer.",
		{
			accent = "#E8FAFF",
			specialty = "power",
		}
	),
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
		"crownruby",
		"Crown Ruby",
		33000,
		"gem",
		"#C0203C",
		"crystal",
		"Glass",
		"Pried from a crown that nobody dares to wear.",
		{
			specialty = "luck",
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
		"oathsteel",
		"Oathsteel",
		36000,
		"metal",
		"#9AA4B8",
		"metal",
		"Metal",
		"Forged on a promise, and it never forgets one.",
		{
			specialty = "luck",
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
			effects = { fx("doubleFind", 0.174) },
		}
	),
	m(
		"dryadbark",
		"Dryad Bark",
		38000,
		"wood",
		"#7C8A48",
		"wood",
		"Wood",
		"Knock politely, someone lives inside this bark.",
		{
			specialty = "power",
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
			effects = { fx("doubleFind", 0.208) },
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
		"maelstrom",
		"Maelstrom Rock",
		42000,
		"elemental",
		"#2A6A9A",
		"stone",
		"Slate",
		"A whirlpool caught in stone, still gurgling.",
		{
			accent = "#9AF0FF",
			specialty = "ability",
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
			effects = { fx("doubleFind", 0.211) },
		}
	),
	m(
		"hoardgold",
		"Hoard Gold",
		45000,
		"metal",
		"#E0A838",
		"metal",
		"Foil",
		"Scooped from under a sleeping wyrm, very quietly.",
		{
			accent = "#FF4A5A",
			specialty = "power",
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
			effects = { fx("doubleFind", 0.213) },
		}
	),
	m(
		"unicornhorn",
		"Unicorn Horn",
		48000,
		"organic",
		"#EDE2EE",
		"crystal",
		"Marble",
		"Spiralled, pearly and only a little bit magic.",
		{
			specialty = "control",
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
			effects = { fx("doubleFind", 0.182) },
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
		"drakefire",
		"Drakefire",
		52000,
		"elemental",
		"#6A2418",
		"stone",
		"CrackedLava",
		"Rock a drake has breathed on for a thousand years.",
		{
			accent = "#FF7A2A",
			specialty = "luck",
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
			effects = { fx("frenzy", 1.62, { every = 30, duration = 8 }) },
		}
	),
	m(
		"oraclestone",
		"Oracle Stone",
		55000,
		"stone",
		"#C8B898",
		"stone",
		"Limestone",
		"It saw you coming long before you did.",
		{
			accent = "#6AE0FF",
			specialty = "control",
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
			effects = { fx("frenzy", 1.63, { every = 30, duration = 8 }) },
		}
	),
	m(
		"sirentear",
		"Siren Tear",
		59000,
		"gem",
		"#3AB0C8",
		"crystal",
		"Glass",
		"Sea-glass wept by a siren who sang off-key.",
		{
			accent = "#C8FFF8",
			specialty = "control",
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
			effects = { fx("frenzy", 1.64, { every = 30, duration = 8 }) },
		}
	),
	m(
		"zodiacstone",
		"Zodiac Stone",
		64000,
		"cosmic",
		"#23485A",
		"stone",
		"Slate",
		"Read your fortune in its stars, then hit it.",
		{
			accent = "#FFE08A",
			specialty = "power",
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
			effects = { fx("frenzy", 1.65, { every = 30, duration = 8 }) },
		}
	),
	m(
		"wyrmpearl",
		"Wyrm Pearl",
		68000,
		"organic",
		"#F0C8C0",
		"crystal",
		"Marble",
		"A pearl the size of a fist, coughed up by a wyrm.",
		{
			accent = "#FFF0E0",
			specialty = "power",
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
			effects = { fx("frenzy", 1.66, { every = 30, duration = 8 }) },
		}
	),
	m(
		"fairywood",
		"Fairywood",
		73000,
		"wood",
		"#7A5A48",
		"wood",
		"Wood",
		"Step into its mushroom ring at your own risk.",
		{
			accent = "#FFB0F0",
			specialty = "control",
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
			effects = { fx("frenzy", 1.5, { every = 30, duration = 8 }) },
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
			effects = { fx("frenzy", 1.67, { every = 30, duration = 8 }) },
		}
	),
	m(
		"faeglass",
		"Fae Glass",
		78000,
		"gem",
		"#C8E8D8",
		"crystal",
		"Glass",
		"Fairies blew this glass from morning dew.",
		{
			accent = "#FFD8F8",
			specialty = "luck",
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
		"solsticestone",
		"Solstice Stone",
		84000,
		"cosmic",
		"#C8904A",
		"stone",
		"Sandstone",
		"Lines up with the sun on the longest day of the year.",
		{
			accent = "#FFD86A",
			specialty = "luck",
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
		"wyrmeye",
		"Wyrmeye",
		90000,
		"gem",
		"#D89A2A",
		"crystal",
		"Glass",
		"A gem with a slit pupil that blinks sometimes.",
		{
			accent = "#FFE070",
			specialty = "ability",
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
			effects = { fx("doubleFind", 0.2) },
		}
	),
	m(
		"starwyrmscale",
		"Starwyrm Scale",
		97000,
		"cosmic",
		"#1E3A5E",
		"stone",
		"Slate",
		"Shed by a wyrm that swims between the stars.",
		{
			accent = "#FFF0B0",
			specialty = "control",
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
		"yesterwood",
		"Yesterwood",
		103000,
		"wood",
		"#8A6A4E",
		"wood",
		"Wood",
		"Cut down tomorrow and planted yesterday, somehow.",
		{
			specialty = "ability",
			effects = {
				fx("revive", 1, { keep = 0.452 }),
				fx("wideWindow", 0.141),
			},
			effectName = "Deja Vu",
		}
	),
	m(
		"sundialstone",
		"Sundial Stone",
		108000,
		"stone",
		"#C8B48A",
		"stone",
		"Limestone",
		"Tells perfect time, as long as it's sunny.",
		{
			specialty = "power",
			effects = {
				fx("ironWill", 0.524),
				fx("wideWindow", 0.102),
			},
			effectName = "Shadow Clock",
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
				fx("doubleFind", 0.25),
				fx("wideWindow", 0.2),
			},
			effectName = "Lucid Dream",
		}
	),
	m(
		"clockworkbrass",
		"Clockwork Brass",
		114000,
		"metal",
		"#C89A3E",
		"metal",
		"Metal",
		"Ticks, tocks and clanks with every swing.",
		{
			specialty = "control",
			effects = {
				fx("doubleFind", 0.257),
				fx("doubleTap", 1, { every = 7 }),
			},
			effectName = "Wind-Up",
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
				fx("doubleFind", 0.254),
				fx("wideWindow", 0.203),
			},
			effectName = "Wild Magic",
		}
	),
	m(
		"echostone",
		"Echo Stone",
		121000,
		"stone",
		"#8A9AA0",
		"stone",
		"Slate",
		"Hit it once and hear it three times.",
		{
			specialty = "ability",
			effects = {
				fx("ironWill", 0.529),
				fx("wideWindow", 0.104),
			},
			effectName = "Encore",
		}
	),
	m(
		"hexbark",
		"Hexbark",
		127000,
		"wood",
		"#3A4A3A",
		"wood",
		"Wood",
		"Somebody carved a grudge into this tree.",
		{
			specialty = "luck",
			effects = {
				fx("revive", 1, { keep = 0.469 }),
				fx("wideWindow", 0.146),
			},
			effectName = "Hex Mark",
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
				fx("doubleFind", 0.258),
				fx("wideWindow", 0.206),
			},
			effectName = "Borrowed Time",
		}
	),
	m(
		"hourglasssand",
		"Hourglass Sand",
		134000,
		"elemental",
		"#E8C08A",
		"stone",
		"Sand",
		"Falls upward on Tuesdays, for no good reason.",
		{
			specialty = "control",
			effects = {
				fx("frenzy", 1.947, { every = 25, duration = 10 }),
				fx("doubleTap", 1, { every = 7 }),
			},
			effectName = "Turn the Glass",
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
				fx("frenzy", 1.848, { every = 25, duration = 10 }),
				fx("doubleFind", 0.212),
			},
			effectName = "Star Map",
		}
	),
	m(
		"pillowstone",
		"Pillowstone",
		142000,
		"stone",
		"#C8C0D8",
		"stone",
		"Plaster",
		"Looks soft enough to nap on, but it really isn't.",
		{
			specialty = "luck",
			effects = {
				fx("ironWill", 0.537),
				fx("wideWindow", 0.108),
			},
			effectName = "Power Nap",
		}
	),
	m(
		"aeonoak",
		"Aeon Oak",
		149000,
		"wood",
		"#6E5236",
		"wood",
		"Wood",
		"Count its rings and you'll be here all century.",
		{
			specialty = "control",
			effects = {
				fx("revive", 1, { keep = 0.482 }),
				fx("wideWindow", 0.149),
			},
			effectName = "Countless Rings",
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
			effects = { fx("doubleFind", 0.25) },
		}
	),
	m(
		"futurefossil",
		"Future Fossil",
		158000,
		"stone",
		"#A0A88A",
		"stone",
		"Sandstone",
		"A fossil of something nobody has invented yet.",
		{
			specialty = "power",
			effects = {
				fx("ironWill", 0.542),
				fx("wideWindow", 0.11),
			},
			effectName = "Ahead of Time",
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
		"miragecopper",
		"Mirage Copper",
		166000,
		"metal",
		"#D0784A",
		"metal",
		"Foil",
		"Is it really there, or just very hot?",
		{
			specialty = "ability",
			effects = {
				fx("doubleFind", 0.276),
				fx("doubleTap", 1, { every = 7 }),
			},
			effectName = "Shimmer",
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
				fx("frenzy", 1.88, { every = 25, duration = 10 }),
				fx("doubleFind", 0.22),
			},
			effectName = "Event Horizon",
		}
	),
	m(
		"snowglobe",
		"Snowglobe",
		175000,
		"elemental",
		"#A8D0E8",
		"crystal",
		"Glass",
		"Shake it and a tiny blizzard starts inside.",
		{
			specialty = "ability",
			effects = {
				fx("frenzy", 1.989, { every = 24, duration = 10 }),
				fx("doubleTap", 1, { every = 7 }),
			},
			effectName = "Shake It Up",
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
				fx("doubleFind", 0.299),
				fx("doubleTap", 1, { every = 7 }),
			},
			effectName = "Starforged",
		}
	),
	m(
		"midnightgarnet",
		"Midnight Garnet",
		185000,
		"gem",
		"#7A1A34",
		"crystal",
		"Glass",
		"Only sparkles when the clock strikes twelve.",
		{
			specialty = "power",
			effects = {
				fx("doubleFind", 0.286),
				fx("wideWindow", 0.218),
			},
			effectName = "Witching Hour",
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
				fx("frenzy", 1.912, { every = 25, duration = 10 }),
				fx("doubleFind", 0.228),
			},
			effectName = "Glitterfall",
		}
	),
	m(
		"sunscarab",
		"Sun Scarab",
		200000,
		"organic",
		"#7E9A2E",
		"stone",
		"Slate",
		"The little beetle that rolls the sun across the sky.",
		{
			specialty = "control",
			effects = {
				fx("wideWindow", 0.27),
				fx("revive", 1, { keep = 0.55 }),
			},
			effectName = "Sunroller",
		}
	),
	m(
		"wishbone",
		"Wishbone",
		206000,
		"organic",
		"#E8D6B0",
		"stone",
		"Limestone",
		"Snap it for a wish, or hammer it for a nail.",
		{
			specialty = "ability",
			effects = {
				fx("wideWindow", 0.271),
				fx("revive", 1, { keep = 0.552 }),
			},
			effectName = "Lucky Break",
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
				fx("frenzy", 1.928, { every = 25, duration = 10 }),
				fx("doubleFind", 0.232),
			},
			effectName = "Tailwind",
		}
	),
	m(
		"crescentsilver",
		"Crescent Silver",
		220000,
		"metal",
		"#B8C4D8",
		"metal",
		"Metal",
		"Forged only when the moon is a thin smile.",
		{
			specialty = "power",
			effects = {
				fx("doubleFind", 0.29),
				fx("doubleTap", 1, { every = 7 }),
			},
			effectName = "Waxing Moon",
		}
	),
	m(
		"dreamsheepwool",
		"Dreamsheep Wool",
		229000,
		"organic",
		"#C8D4F0",
		"wood",
		"Fabric",
		"Shorn from the sheep you count at bedtime.",
		{
			specialty = "luck",
			effects = {
				fx("wideWindow", 0.274),
				fx("revive", 1, { keep = 0.56 }),
			},
			effectName = "Counting Sheep",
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
				fx("frenzy", 1.944, { every = 25, duration = 10 }),
				fx("doubleFind", 0.236),
			},
			effectName = "Stellar Nursery",
		}
	),
	m(
		"frozenflame",
		"Frozen Flame",
		240000,
		"elemental",
		"#F0A070",
		"crystal",
		"Ice",
		"A campfire someone paused mid-crackle.",
		{
			accent = "#FFD8A0",
			specialty = "power",
			effects = {
				fx("frenzy", 2.039, { every = 24, duration = 11 }),
				fx("doubleTap", 1, { every = 6 }),
			},
			effectName = "Cold Fire",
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
			effects = { fx("frenzy", 2, { every = 25, duration = 10 }) },
		}
	),
	m(
		"lullabywillow",
		"Lullaby Willow",
		255000,
		"wood",
		"#5E8A8A",
		"wood",
		"Wood",
		"Fireflies hum it to sleep every night.",
		{
			accent = "#FFF0A0",
			specialty = "power",
			effects = {
				fx("revive", 1, { keep = 0.525 }),
				fx("wideWindow", 0.162),
			},
			effectName = "Sweet Dreams",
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
				fx("frenzy", 1.96, { every = 25, duration = 10 }),
				fx("doubleFind", 0.24),
			},
			effectName = "Gas Giant",
		}
	),
	m(
		"leystone",
		"Leystone",
		270000,
		"stone",
		"#4A6A5A",
		"stone",
		"Slate",
		"Sits right where the old magic roads cross.",
		{
			accent = "#8AFFC8",
			specialty = "control",
			effects = {
				fx("ironWill", 0.567),
				fx("wideWindow", 0.122),
			},
			effectName = "Ley Surge",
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
				fx("frenzy", 1.976, { every = 25, duration = 10 }),
				fx("doubleFind", 0.244),
			},
			effectName = "Spiral Arm",
		}
	),
	m(
		"starsilk",
		"Starsilk",
		290000,
		"organic",
		"#2E4A7A",
		"wood",
		"Fabric",
		"A star spider spun it between two moons.",
		{
			accent = "#FFF4C8",
			specialty = "control",
			effects = {
				fx("wideWindow", 0.281),
				fx("revive", 1, { keep = 0.577 }),
			},
			effectName = "Silken Night",
		}
	),
	m(
		"orrerybronze",
		"Orrery Bronze",
		299000,
		"metal",
		"#A86E34",
		"metal",
		"Metal",
		"Little planets orbit its corners on brass arms.",
		{
			accent = "#8AD8FF",
			specialty = "luck",
			effects = {
				fx("doubleFind", 0.305),
				fx("doubleTap", 1, { every = 6 }),
			},
			effectName = "Clockwork Sky",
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
				fx("frenzy", 1.992, { every = 25, duration = 10 }),
				fx("doubleFind", 0.248),
			},
			effectName = "Northern Lights",
		}
	),
	m(
		"alchemygold",
		"Alchemy Gold",
		320000,
		"metal",
		"#D8B848",
		"metal",
		"Foil",
		"Lead yesterday, gold today, soup tomorrow?",
		{
			accent = "#9AFF6A",
			specialty = "power",
			effects = {
				fx("doubleFind", 0.309),
				fx("doubleTap", 1, { every = 6 }),
			},
			effectName = "Transmute",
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
				fx("frenzy", 2.008, { every = 25, duration = 10 }),
				fx("doubleFind", 0.252),
			},
			effectName = "Totality",
		}
	),
	m(
		"moontide",
		"Moontide",
		340000,
		"elemental",
		"#2E6AB0",
		"crystal",
		"Glass",
		"Rises and falls with the moon, even indoors.",
		{
			accent = "#E8F0FF",
			specialty = "ability",
			effects = {
				fx("frenzy", 2.095, { every = 24, duration = 11 }),
				fx("doubleTap", 1, { every = 6 }),
			},
			effectName = "High Tide",
		}
	),
	m(
		"eternalember",
		"Eternal Ember",
		350000,
		"elemental",
		"#8A2A1A",
		"stone",
		"CrackedLava",
		"Lit on the first night and never once put out.",
		{
			accent = "#FF8A2A",
			specialty = "luck",
			effects = {
				fx("frenzy", 2.099, { every = 24, duration = 11 }),
				fx("doubleTap", 1, { every = 6 }),
			},
			effectName = "Undying Flame",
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
				fx("frenzy", 2.024, { every = 25, duration = 10 }),
				fx("doubleFind", 0.256),
			},
			effectName = "Join the Dots",
		}
	),
	m(
		"scryingstone",
		"Scrying Stone",
		370000,
		"stone",
		"#5A5068",
		"stone",
		"Marble",
		"Peer into its orb and see your next nail.",
		{
			accent = "#7AE8FF",
			specialty = "power",
			effects = {
				fx("ironWill", 0.583),
				fx("wideWindow", 0.128),
			},
			effectName = "Far Sight",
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
				fx("frenzy", 2.04, { every = 25, duration = 10 }),
				fx("doubleFind", 0.26),
			},
			effectName = "Core Pressure",
		}
	),
	m(
		"reverieopal",
		"Reverie Opal",
		392000,
		"gem",
		"#F0D8E8",
		"crystal",
		"Glass",
		"Stare too long and you'll wake up somewhere else.",
		{
			accent = "#FFE8C8",
			specialty = "luck",
			effects = {
				fx("doubleFind", 0.317),
				fx("wideWindow", 0.24),
			},
			effectName = "Drift Off",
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
		"daydreamberyl",
		"Daydream Beryl",
		410000,
		"gem",
		"#E8E08A",
		"crystal",
		"Glass",
		"Sunny, fluffy and miles away in thought.",
		{
			accent = "#FFF8D8",
			specialty = "control",
			effects = {
				fx("doubleFind", 0.319),
				fx("wideWindow", 0.241),
			},
			effectName = "Head in Clouds",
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
				fx("frenzy", 2.056, { every = 25, duration = 10 }),
				fx("doubleFind", 0.264),
			},
			effectName = "Singularity",
		}
	),
	m(
		"wardsteel",
		"Wardsteel",
		440000,
		"metal",
		"#4A5E7A",
		"metal",
		"Metal",
		"Monsters bounce off it, and so do bad swings.",
		{
			accent = "#FFB86A",
			specialty = "control",
			effects = {
				fx("doubleFind", 0.325),
				fx("doubleTap", 1, { every = 6 }),
			},
			effectName = "Warding Seal",
		}
	),
	m(
		"magussapphire",
		"Magus Sapphire",
		460000,
		"gem",
		"#2A4AC8",
		"crystal",
		"Glass",
		"Every wizard's staff wants one on top.",
		{
			accent = "#A8D8FF",
			specialty = "luck",
			effects = {
				fx("doubleFind", 0.324),
				fx("wideWindow", 0.244),
			},
			effectName = "Arcane Surge",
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
				fx("frenzy", 2.072, { every = 25, duration = 10 }),
				fx("doubleFind", 0.268),
			},
			effectName = "Annihilation",
		}
	),
	m(
		"moonlantern",
		"Moonlantern Wood",
		490000,
		"wood",
		"#8D4A2D",
		"wood",
		"Wood",
		"Paper lanterns grow on it like fruit.",
		{
			accent = "#FFC860",
			specialty = "control",
			effects = {
				fx("revive", 1, { keep = 0.577 }),
				fx("wideWindow", 0.177),
			},
			effectName = "Lantern Walk",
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
				fx("frenzy", 2.088, { every = 25, duration = 10 }),
				fx("doubleFind", 0.272),
			},
			effectName = "Last Light",
		}
	),
	m(
		"moonmothwing",
		"Moonmoth Wing",
		520000,
		"organic",
		"#A8D8A0",
		"wood",
		"Fabric",
		"Dusty, pale green and covered in sleepy eyes.",
		{
			accent = "#F0E8FF",
			specialty = "power",
			effects = {
				fx("wideWindow", 0.298),
				fx("revive", 1, { keep = 0.619 }),
			},
			effectName = "Moth to Flame",
		}
	),
	m(
		"nightmareonyx",
		"Nightmare Onyx",
		540000,
		"gem",
		"#2E2236",
		"crystal",
		"Glass",
		"Something blinks inside it when the lights go out.",
		{
			accent = "#FF4A6A",
			specialty = "ability",
			effects = {
				fx("doubleFind", 0.331),
				fx("wideWindow", 0.249),
			},
			effectName = "Bad Dream",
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
				fx("frenzy", 2.104, { every = 25, duration = 10 }),
				fx("doubleFind", 0.276),
			},
			effectName = "Weightless",
		}
	),
	m(
		"timelessamber",
		"Timeless Amber",
		570000,
		"organic",
		"#E89A2A",
		"crystal",
		"Glass",
		"A single second, trapped in sap forever.",
		{
			accent = "#FFE0A0",
			specialty = "control",
			effects = {
				fx("wideWindow", 0.3),
				fx("revive", 1, { keep = 0.626 }),
			},
			effectName = "Frozen Moment",
		}
	),
	m(
		"starbirch",
		"Starbirch",
		590000,
		"wood",
		"#DCDCE8",
		"wood",
		"Wood",
		"Its knots are tiny stars that blink at dusk.",
		{
			accent = "#FFE88A",
			specialty = "ability",
			effects = {
				fx("revive", 1, { keep = 0.591 }),
				fx("wideWindow", 0.181),
			},
			effectName = "Starlit Grove",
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
			effects = { fx("wideWindow", 0.25), fx("doubleFind", 0.2) },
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
				fx("frenzy", 2.12, { every = 25, duration = 10 }),
				fx("doubleFind", 0.28),
			},
			effectName = "Fractured Fate",
		}
	),
	m(
		"thunderorb",
		"Thunderorb",
		630000,
		"elemental",
		"#5A5E7A",
		"crystal",
		"Glass",
		"Little balls of thunder roll around inside.",
		{
			accent = "#FFF06A",
			specialty = "control",
			effects = {
				fx("frenzy", 2.193, { every = 23, duration = 11 }),
				fx("doubleTap", 1, { every = 6 }),
			},
			effectName = "Chain Spark",
		}
	),
	m(
		"lodestardiamond",
		"Lodestar Diamond",
		660000,
		"gem",
		"#D8ECFF",
		"crystal",
		"Glass",
		"It always points home, whichever way you hold it.",
		{
			accent = "#FFF8D0",
			specialty = "power",
			effects = {
				fx("doubleFind", 0.339),
				fx("wideWindow", 0.255),
			},
			effectName = "True North",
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
				fx("frenzy", 2.136, { every = 25, duration = 10 }),
				fx("doubleFind", 0.284),
			},
			effectName = "First Light",
		}
	),
	m(
		"sunspotstone",
		"Sunspot Stone",
		710000,
		"cosmic",
		"#E86A1A",
		"stone",
		"CrackedLava",
		"A chunk of the sun's freckles, still toasty.",
		{
			specialty = "luck",
			effects = {
				fx("frenzy", 2.212, { every = 23, duration = 11 }),
				fx("doubleFind", 0.299),
			},
			effectName = "Solar Freckle",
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
				fx("frenzy", 2.152, { every = 25, duration = 10 }),
				fx("doubleFind", 0.288),
			},
			effectName = "Creation",
		}
	),
	m(
		"zenithstone",
		"Zenith Stone",
		740000,
		"cosmic",
		"#6AB8E8",
		"crystal",
		"Glass",
		"A slice of noon sky with the sun dead centre.",
		{
			accent = "#FFF4C0",
			specialty = "ability",
			effects = {
				fx("frenzy", 2.219, { every = 23, duration = 11 }),
				fx("doubleFind", 0.301),
			},
			effectName = "Overhead Sun",
		}
	),
	m(
		"equinoxstone",
		"Equinox Stone",
		790000,
		"cosmic",
		"#C88A6A",
		"stone",
		"Slate",
		"Half sunrise, half moonrise, perfectly balanced.",
		{
			accent = "#FFE08A",
			specialty = "power",
			effects = {
				fx("frenzy", 2.229, { every = 23, duration = 11 }),
				fx("doubleFind", 0.304),
			},
			effectName = "Day and Night",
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
				fx("frenzy", 2, { every = 30, duration = 15 }),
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
				fx("frenzy", 2.168, { every = 25, duration = 10 }),
				fx("doubleFind", 0.292),
			},
			effectName = "Solar Flare",
		}
	),
	m(
		"strawberrymoon",
		"Strawberry Moon",
		830000,
		"cosmic",
		"#E87A8A",
		"stone",
		"Rock",
		"A pink full moon, sweet enough to bite.",
		{
			accent = "#FFE0E8",
			specialty = "luck",
			effects = {
				fx("frenzy", 2.237, { every = 23, duration = 12 }),
				fx("doubleFind", 0.306),
			},
			effectName = "Pink Moonrise",
		}
	),
	m(
		"firmamentshard",
		"Firmament Shard",
		870000,
		"cosmic",
		"#1E3A7A",
		"crystal",
		"Glass",
		"A chip off the great blue dome the stars hang on.",
		{
			accent = "#FFF0C8",
			specialty = "control",
			effects = {
				fx("frenzy", 2.244, { every = 23, duration = 12 }),
				fx("doubleFind", 0.308),
			},
			effectName = "Sky Vault",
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
				fx("frenzy", 2.184, { every = 25, duration = 10 }),
				fx("doubleFind", 0.296),
			},
			effectName = "Orbit",
		}
	),
	m(
		"starmarble",
		"Star Marble",
		920000,
		"cosmic",
		"#2A8A9A",
		"crystal",
		"Glass",
		"Someone lost their marbles, and one held a galaxy.",
		{
			accent = "#FFE8F8",
			specialty = "luck",
			effects = {
				fx("frenzy", 2.253, { every = 23, duration = 12 }),
				fx("doubleFind", 0.31),
			},
			effectName = "Lost Marbles",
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
				fx("frenzy", 2.2, { every = 25, duration = 10 }),
				fx("doubleFind", 0.3),
			},
			effectName = "Abyssal Pull",
		}
	),
	m(
		"wishingstar",
		"Wishing Star",
		970000,
		"cosmic",
		"#F8D86A",
		"crystal",
		"Foil",
		"Close your eyes, swing hard and make a wish!",
		{
			accent = "#FFF8E0",
			specialty = "ability",
			effects = {
				fx("frenzy", 2.262, { every = 23, duration = 12 }),
				fx("doubleFind", 0.312),
			},
			effectName = "Make a Wish",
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
		"moondust",
		"Moon Dust",
		1010000,
		"cosmic",
		"#B4B0AA",
		"stone",
		"Sand",
		"Fine grey powder from the moon, packed tight and still clingy.",
		{
			specialty = "power",
			effects = {
				fx("frenzy", 2.268, { every = 23, duration = 12 }),
				fx("doubleFind", 0.314),
			},
			effectName = "Low Gravity",
		}
	),
	m(
		"regolith",
		"Regolith",
		1020000,
		"stone",
		"#8A7A68",
		"stone",
		"Pebble",
		"Moon soil, pressed flat by a few billion years of quiet.",
		{
			specialty = "ability",
			effects = {
				fx("ironWill", 0.631),
				fx("wideWindow", 0.15),
			},
			effectName = "Footprint",
		}
	),
	m(
		"craterwood",
		"Craterwood",
		1030000,
		"wood",
		"#A49A90",
		"wood",
		"Wood",
		"Ashen wood from a tree that grew inside a crater.",
		{
			specialty = "luck",
			effects = {
				fx("revive", 1, { keep = 0.636 }),
				fx("wideWindow", 0.194),
			},
			effectName = "Pockmark",
		}
	),
	m(
		"meteornickel",
		"Meteor Nickel",
		1050000,
		"metal",
		"#8C9098",
		"metal",
		"Metal",
		"Space iron etched with a crosshatch no forge can copy.",
		{
			specialty = "ability",
			effects = {
				fx("doubleFind", 0.369),
				fx("doubleTap", 1, { every = 6 }),
			},
			effectName = "Heavy Landing",
		}
	),
	m(
		"comaice",
		"Coma Ice",
		1060000,
		"elemental",
		"#B8D4E2",
		"crystal",
		"Ice",
		"A dirty snowball from the far edge of the sky.",
		{
			specialty = "ability",
			effects = {
				fx("frenzy", 2.276, { every = 23, duration = 12 }),
				fx("doubleTap", 1, { every = 6 }),
			},
			effectName = "Dirty Snowball",
		}
	),
	m(
		"tardigrade",
		"Tardigrade Hide",
		1080000,
		"organic",
		"#C4A484",
		"wood",
		"Leather",
		"Tough enough to take a stroll outside the airlock.",
		{
			specialty = "ability",
			effects = {
				fx("wideWindow", 0.319),
				fx("revive", 1, { keep = 0.672 }),
			},
			effectName = "Water Bear",
		}
	),
	m(
		"celestite",
		"Celestite",
		1100000,
		"gem",
		"#8EC4EA",
		"crystal",
		"Glass",
		"Sky-blue crystals, as if somebody bottled a clear day.",
		{
			specialty = "luck",
			effects = {
				fx("doubleFind", 0.361),
				fx("wideWindow", 0.269),
			},
			effectName = "Clear Skies",
		}
	),
	m(
		"marebasalt",
		"Mare Basalt",
		1110000,
		"stone",
		"#3E3C46",
		"stone",
		"Basalt",
		"Dark lava from the moon's seas, which never held a drop of water.",
		{
			specialty = "luck",
			effects = {
				fx("ironWill", 0.635),
				fx("wideWindow", 0.152),
			},
			effectName = "Sea of Tranquility",
		}
	),
	m(
		"asteroidrubble",
		"Asteroid Rubble",
		1120000,
		"cosmic",
		"#6E5E50",
		"stone",
		"Rock",
		"Loose space rocks that agreed to stick together. Mostly.",
		{
			specialty = "luck",
			effects = {
				fx("frenzy", 2.285, { every = 23, duration = 12 }),
				fx("doubleFind", 0.318),
			},
			effectName = "Rubble Pile",
		}
	),
	m(
		"orbitalfoil",
		"Orbital Foil",
		1140000,
		"metal",
		"#D8A838",
		"metal",
		"Foil",
		"Crinkly gold foil that kept a space probe snug for decades.",
		{
			specialty = "power",
			effects = {
				fx("doubleFind", 0.373),
				fx("doubleTap", 1, { every = 6 }),
			},
			effectName = "Heat Shield",
		}
	),
	m(
		"sunspotmaple",
		"Sunspot Maple",
		1160000,
		"wood",
		"#C04A28",
		"wood",
		"Wood",
		"Fiery red maple freckled with dark sunspots.",
		{
			specialty = "control",
			effects = {
				fx("revive", 1, { keep = 0.645 }),
				fx("wideWindow", 0.197),
			},
			effectName = "Sunspot",
		}
	),
	m(
		"redplanetrock",
		"Red Planet Rock",
		1170000,
		"stone",
		"#B5532E",
		"stone",
		"Sandstone",
		"Red dust from a cold, dry world next door.",
		{
			specialty = "power",
			effects = {
				fx("ironWill", 0.638),
				fx("wideWindow", 0.153),
			},
			effectName = "Dust Devil",
		}
	),
	m(
		"nitrogenice",
		"Nitrogen Ice",
		1190000,
		"elemental",
		"#E4BEC6",
		"crystal",
		"Glacier",
		"Pink ice from a world so cold its air froze solid.",
		{
			specialty = "power",
			effects = {
				fx("frenzy", 2.294, { every = 22, duration = 12 }),
				fx("doubleTap", 1, { every = 6 }),
			},
			effectName = "Deep Freeze",
		}
	),
	m(
		"asteroidreef",
		"Asteroid Reef",
		1200000,
		"organic",
		"#3AA89A",
		"stone",
		"Pebble",
		"Coral that grew on a drifting asteroid. Nobody knows how.",
		{
			specialty = "luck",
			effects = {
				fx("wideWindow", 0.322),
				fx("revive", 1, { keep = 0.68 }),
			},
			effectName = "Drifting Reef",
		}
	),
	m(
		"jovianagate",
		"Jovian Agate",
		1220000,
		"gem",
		"#D0905A",
		"crystal",
		"Marble",
		"Banded like a gas giant, right down to the storm spot.",
		{
			specialty = "control",
			effects = {
				fx("doubleFind", 0.365),
				fx("wideWindow", 0.272),
			},
			effectName = "Great Storm",
		}
	),
	m(
		"moonlet",
		"Moonlet",
		1240000,
		"cosmic",
		"#C2B8AA",
		"stone",
		"Rock",
		"Too small to be a moon, too proud to be a rock.",
		{
			specialty = "control",
			effects = {
				fx("frenzy", 2.301, { every = 22, duration = 12 }),
				fx("doubleFind", 0.322),
			},
			effectName = "Pocket Moon",
		}
	),
	m(
		"icemoonfir",
		"Icemoon Fir",
		1250000,
		"wood",
		"#8EAAB8",
		"wood",
		"Wood",
		"A frosty fir from a moon where winter never ends.",
		{
			specialty = "power",
			effects = {
				fx("revive", 1, { keep = 0.651 }),
				fx("wideWindow", 0.199),
			},
			effectName = "Frostfall",
		}
	),
	m(
		"impactbreccia",
		"Impact Breccia",
		1270000,
		"stone",
		"#7E6A5E",
		"stone",
		"Granite",
		"Rock smashed to bits by a meteor and welded back together.",
		{
			specialty = "control",
			effects = {
				fx("ironWill", 0.641),
				fx("wideWindow", 0.155),
			},
			effectName = "Shockwave",
		}
	),
	m(
		"impactglass",
		"Impact Glass",
		1290000,
		"stone",
		"#33452E",
		"crystal",
		"Glass",
		"Sky-glass splashed out by a meteor strike, dark and dimpled.",
		{
			specialty = "power",
			effects = {
				fx("ironWill", 0.642),
				fx("wideWindow", 0.156),
			},
			effectName = "Splashdown",
		}
	),
	m(
		"starshiphull",
		"Starship Hull",
		1300000,
		"metal",
		"#8C96A4",
		"metal",
		"DiamondPlate",
		"Riveted hull plate, still warm from coming back down.",
		{
			specialty = "luck",
			effects = {
				fx("doubleFind", 0.38),
				fx("doubleTap", 1, { every = 6 }),
			},
			effectName = "Liftoff",
		}
	),
	m(
		"gravitystone",
		"Gravity Stone",
		1330000,
		"stone",
		"#9A7E50",
		"stone",
		"Slate",
		"Little pebbles circle it like moons and refuse to land.",
		{
			specialty = "ability",
			effects = {
				fx("ironWill", 0.644),
				fx("wideWindow", 0.156),
			},
			effectName = "Gravity Well",
		}
	),
	m(
		"olivinemeteor",
		"Olivine Meteor",
		1340000,
		"metal",
		"#6E6862",
		"metal",
		"Metal",
		"Space iron packed with green gems, like a stained-glass window.",
		{
			accent = "#B8F06A",
			specialty = "power",
			effects = {
				fx("doubleFind", 0.381),
				fx("doubleTap", 1, { every = 5 }),
			},
			effectName = "Olivine Heart",
		}
	),
	m(
		"lunargeode",
		"Lunar Geode",
		1360000,
		"stone",
		"#9AA2B4",
		"stone",
		"Rock",
		"A dull moon pebble hiding a cave of pale blue crystal.",
		{
			accent = "#BFE6FF",
			specialty = "luck",
			effects = {
				fx("ironWill", 0.645),
				fx("wideWindow", 0.157),
			},
			effectName = "Hidden Moonlight",
		}
	),
	m(
		"comettail",
		"Comet Tail",
		1380000,
		"cosmic",
		"#9AD4F0",
		"crystal",
		"Ice",
		"A sliver of comet tail, always pointing away from the sun.",
		{
			accent = "#E8FBFF",
			specialty = "luck",
			effects = {
				fx("frenzy", 2.318, { every = 22, duration = 12 }),
				fx("doubleFind", 0.326),
			},
			effectName = "Perihelion",
		}
	),
	m(
		"moonmoth",
		"Moon Moth",
		1400000,
		"organic",
		"#B4D89A",
		"wood",
		"Fabric",
		"Powdery green wings with two big eyespots that watch you.",
		{
			accent = "#F0FFD8",
			specialty = "control",
			effects = {
				fx("wideWindow", 0.326),
				fx("revive", 1, { keep = 0.691 }),
			},
			effectName = "Eyespot",
		}
	),
	m(
		"cometperidot",
		"Comet Peridot",
		1420000,
		"gem",
		"#7CC83A",
		"crystal",
		"Glass",
		"Bright green gems that hitched a ride on a comet.",
		{
			accent = "#D8FF8A",
			specialty = "luck",
			effects = {
				fx("doubleFind", 0.371),
				fx("wideWindow", 0.277),
			},
			effectName = "Green Flash",
		}
	),
	m(
		"starfallcedar",
		"Starfall Cedar",
		1440000,
		"wood",
		"#6E3E2A",
		"wood",
		"Wood",
		"Fallen stars got caught in its branches and stayed.",
		{
			accent = "#FFE07A",
			specialty = "control",
			effects = {
				fx("revive", 1, { keep = 0.662 }),
				fx("wideWindow", 0.202),
			},
			effectName = "Falling Star",
		}
	),
	m(
		"sulfurlava",
		"Sulfur Lava",
		1460000,
		"elemental",
		"#E2C02A",
		"stone",
		"CrackedLava",
		"Yellow lava from a moon that just won't stop erupting.",
		{
			accent = "#FFF27A",
			specialty = "ability",
			effects = {
				fx("frenzy", 2.327, { every = 22, duration = 12 }),
				fx("doubleTap", 1, { every = 5 }),
			},
			effectName = "Brimstone",
		}
	),
	m(
		"bluemoon",
		"Blue Moon",
		1480000,
		"cosmic",
		"#5A8AE0",
		"stone",
		"Marble",
		"You only find one once in a blue moon. Obviously.",
		{
			accent = "#E0F0FF",
			specialty = "ability",
			effects = {
				fx("frenzy", 2.329, { every = 22, duration = 12 }),
				fx("doubleFind", 0.329),
			},
			effectName = "Once in a Blue Moon",
		}
	),
	m(
		"moonsilver",
		"Moonsilver",
		1500000,
		"metal",
		"#C4CCDA",
		"metal",
		"Metal",
		"Silver that shines its brightest at midnight.",
		{
			accent = "#F2F6FF",
			specialty = "control",
			effects = {
				fx("doubleFind", 0.387),
				fx("doubleTap", 1, { every = 5 }),
			},
			effectName = "Moonlit Edge",
		}
	),
	m(
		"starjelly",
		"Starjelly",
		1520000,
		"organic",
		"#7A6AE8",
		"crystal",
		"Glass",
		"A jellyfish that swims between the stars. Do not hug.",
		{
			accent = "#E8B0FF",
			specialty = "power",
			effects = {
				fx("wideWindow", 0.329),
				fx("revive", 1, { keep = 0.697 }),
			},
			effectName = "Gentle Sting",
		}
	),
	m(
		"starsapphire",
		"Star Sapphire",
		1540000,
		"gem",
		"#2A48B8",
		"crystal",
		"Glass",
		"A deep blue sapphire with a six-pointed star floating inside.",
		{
			accent = "#EAF2FF",
			specialty = "ability",
			effects = {
				fx("doubleFind", 0.375),
				fx("wideWindow", 0.279),
			},
			effectName = "Six-Ray Star",
		}
	),
	m(
		"crescentmarble",
		"Crescent Marble",
		1560000,
		"stone",
		"#DEDAE6",
		"stone",
		"Marble",
		"White marble carved with every phase of the moon.",
		{
			accent = "#FFF6D8",
			specialty = "power",
			effects = {
				fx("ironWill", 0.651),
				fx("wideWindow", 0.16),
			},
			effectName = "Waxing Crescent",
		}
	),
	m(
		"methanelake",
		"Methane Lake",
		1580000,
		"elemental",
		"#C88432",
		"crystal",
		"Glass",
		"A lake from a cold orange moon, where the rain is gas.",
		{
			accent = "#FFD08A",
			specialty = "luck",
			effects = {
				fx("frenzy", 2.34, { every = 22, duration = 12 }),
				fx("doubleTap", 1, { every = 5 }),
			},
			effectName = "Cold Rain",
		}
	),
	m(
		"moonvine",
		"Moonvine",
		1600000,
		"wood",
		"#6E8C82",
		"wood",
		"Wood",
		"Silver-green vines that bloom only under a full moon.",
		{
			accent = "#E8F4FF",
			specialty = "ability",
			effects = {
				fx("revive", 1, { keep = 0.671 }),
				fx("wideWindow", 0.204),
			},
			effectName = "Night Bloom",
		}
	),
	m(
		"bloodmoon",
		"Blood Moon",
		1630000,
		"cosmic",
		"#8E1E2A",
		"stone",
		"Rock",
		"The moon in our shadow, red as a cooling ember.",
		{
			accent = "#FF8A6A",
			specialty = "power",
			effects = {
				fx("frenzy", 2.344, { every = 22, duration = 12 }),
				fx("doubleFind", 0.333),
			},
			effectName = "Red Shadow",
		}
	),
	m(
		"starcoreiron",
		"Starcore Iron",
		1650000,
		"metal",
		"#7D3A2D",
		"metal",
		"Metal",
		"Iron from the heart of a star, the last thing it ever made.",
		{
			accent = "#FFB060",
			specialty = "ability",
			effects = {
				fx("doubleFind", 0.392),
				fx("doubleTap", 1, { every = 5 }),
			},
			effectName = "Stellar Forge",
		}
	),
	m(
		"shootingstarfish",
		"Shooting Starfish",
		1670000,
		"organic",
		"#F07E3A",
		"stone",
		"Pebble",
		"It fell from the sky into a rock pool and kept twinkling.",
		{
			accent = "#FFE68A",
			specialty = "control",
			effects = {
				fx("wideWindow", 0.332),
				fx("revive", 1, { keep = 0.704 }),
			},
			effectName = "Tidal Twinkle",
		}
	),
	m(
		"starruby",
		"Star Ruby",
		1700000,
		"gem",
		"#C42040",
		"crystal",
		"Glass",
		"A red gem with a little star that follows the light.",
		{
			accent = "#FFE0E8",
			specialty = "power",
			effects = {
				fx("doubleFind", 0.379),
				fx("wideWindow", 0.282),
			},
			effectName = "Asterism",
		}
	),
	m(
		"protostar",
		"Protostar",
		1720000,
		"cosmic",
		"#B8664A",
		"crystal",
		"Glass",
		"A baby star, still wrapped up in its dusty blanket.",
		{
			accent = "#FFD8A8",
			specialty = "luck",
			effects = {
				fx("frenzy", 2.353, { every = 22, duration = 12 }),
				fx("doubleFind", 0.335),
			},
			effectName = "Ignition",
		}
	),
	m(
		"pulsarpine",
		"Pulsar Pine",
		1740000,
		"wood",
		"#2E4A5E",
		"wood",
		"Wood",
		"Its knots blink on and off, steady as a heartbeat.",
		{
			accent = "#7AE8FF",
			specialty = "luck",
			effects = {
				fx("revive", 1, { keep = 0.677 }),
				fx("wideWindow", 0.206),
			},
			effectName = "Heartbeat",
		}
	),
	m(
		"glassrain",
		"Glass Rain",
		1770000,
		"elemental",
		"#2A70C0",
		"crystal",
		"Glass",
		"A deep blue storm where it rains glass, sideways.",
		{
			accent = "#C8E8FF",
			specialty = "control",
			effects = {
				fx("frenzy", 2.358, { every = 22, duration = 12 }),
				fx("doubleTap", 1, { every = 5 }),
			},
			effectName = "Sideways Rain",
		}
	),
	m(
		"wishstone",
		"Wishstone",
		1800000,
		"stone",
		"#3E4E8A",
		"stone",
		"Slate",
		"Catch a falling star and this is what it cools into.",
		{
			accent = "#FFE8A0",
			specialty = "control",
			effects = {
				fx("ironWill", 0.658),
				fx("wideWindow", 0.163),
			},
			effectName = "Wish Granted",
		}
	),
	m(
		"starlingplume",
		"Starling Plume",
		1820000,
		"organic",
		"#2C3048",
		"wood",
		"Fabric",
		"Speckled with real stars, not just the painted kind.",
		{
			accent = "#FFF0B0",
			specialty = "ability",
			effects = {
				fx("wideWindow", 0.334),
				fx("revive", 1, { keep = 0.71 }),
			},
			effectName = "Murmuration",
		}
	),
	m(
		"moonopal",
		"Moon Opal",
		1840000,
		"gem",
		"#DCE2F2",
		"crystal",
		"Glass",
		"Milky opal that holds a quiet little pool of moonlight.",
		{
			accent = "#C8FFF0",
			specialty = "luck",
			effects = {
				fx("doubleFind", 0.382),
				fx("wideWindow", 0.284),
			},
			effectName = "Moonglow",
		}
	),
	m(
		"redgiant",
		"Red Giant",
		1870000,
		"cosmic",
		"#E0502A",
		"crystal",
		"Glass",
		"A swollen old star, warm and very, very large.",
		{
			accent = "#FFA060",
			specialty = "control",
			effects = {
				fx("frenzy", 2.366, { every = 22, duration = 12 }),
				fx("doubleFind", 0.339),
			},
			effectName = "Swollen Sun",
		}
	),
	m(
		"orrerybrass",
		"Orrery Brass",
		1900000,
		"metal",
		"#C8963A",
		"metal",
		"Metal",
		"Brass arms swing tiny planets around a tiny sun.",
		{
			accent = "#FFE6A0",
			specialty = "power",
			effects = {
				fx("doubleFind", 0.399),
				fx("doubleTap", 1, { every = 5 }),
			},
			effectName = "Clockwork Orbit",
		}
	),
	m(
		"ionstorm",
		"Ion Storm",
		1920000,
		"elemental",
		"#4A4AB0",
		"stone",
		"Slate",
		"Storm clouds full of ball lightning. Mind your hair.",
		{
			accent = "#A8F0FF",
			specialty = "ability",
			effects = {
				fx("frenzy", 2.371, { every = 22, duration = 12 }),
				fx("doubleTap", 1, { every = 5 }),
			},
			effectName = "Ball Lightning",
		}
	),
	m(
		"meteormangrove",
		"Meteor Mangrove",
		1950000,
		"wood",
		"#5A4632",
		"wood",
		"Wood",
		"Roots that grew around hot meteor pebbles and hugged them tight.",
		{
			accent = "#FF9A4A",
			specialty = "control",
			effects = {
				fx("revive", 1, { keep = 0.687 }),
				fx("wideWindow", 0.209),
			},
			effectName = "Fallen Roots",
		}
	),
	m(
		"starwhalehide",
		"Starwhale Hide",
		1970000,
		"organic",
		"#2A3A6A",
		"wood",
		"Leather",
		"Hide of a whale that swims the dark between the stars.",
		{
			accent = "#CFE8FF",
			specialty = "luck",
			effects = {
				fx("wideWindow", 0.336),
				fx("revive", 1, { keep = 0.716 }),
			},
			effectName = "Whalesong",
		}
	),
	m(
		"signalquartz",
		"Signal Quartz",
		2000000,
		"gem",
		"#B8A0F0",
		"crystal",
		"Glass",
		"Hums with radio chatter from a star far, far away.",
		{
			accent = "#E8DDFF",
			specialty = "control",
			effects = {
				fx("doubleFind", 0.386),
				fx("wideWindow", 0.287),
			},
			effectName = "First Contact",
		}
	),
	m(
		"whitedwarf",
		"White Dwarf",
		2030000,
		"cosmic",
		"#E4EAF4",
		"crystal",
		"Glass",
		"A dead star's last ember, the size of a pebble.",
		{
			accent = "#FFFFFF",
			specialty = "luck",
			effects = {
				fx("frenzy", 2.379, { every = 22, duration = 12 }),
				fx("doubleFind", 0.342),
			},
			effectName = "Last Ember",
		}
	),
	m(
		"starspidersilk",
		"Star Spider Silk",
		2060000,
		"organic",
		"#D8D0E8",
		"wood",
		"Fabric",
		"Spun between two planets, with stars caught in it like dew.",
		{
			accent = "#FFF8D8",
			specialty = "control",
			effects = {
				fx("wideWindow", 0.338),
				fx("revive", 1, { keep = 0.719 }),
			},
			effectName = "Web of Stars",
		}
	),
	m(
		"neutronium",
		"Neutronium",
		2080000,
		"metal",
		"#5A6A8E",
		"metal",
		"Metal",
		"A spoonful weighs as much as a mountain. Lift with your knees.",
		{
			accent = "#CFE8FF",
			specialty = "luck",
			effects = {
				fx("doubleFind", 0.404),
				fx("doubleTap", 1, { every = 5 }),
			},
			effectName = "Crushing Weight",
		}
	),
	m(
		"prominence",
		"Prominence",
		2100000,
		"elemental",
		"#E8601A",
		"crystal",
		"Neon",
		"A loop of sun-fire that leapt off the surface and froze.",
		{
			accent = "#FFC04A",
			specialty = "power",
			effects = {
				fx("frenzy", 2.385, { every = 22, duration = 12 }),
				fx("doubleTap", 1, { every = 5 }),
			},
			effectName = "Flare Arc",
		}
	),
	m(
		"eclipseebony",
		"Eclipse Ebony",
		2140000,
		"wood",
		"#2E2226",
		"wood",
		"Wood",
		"Black wood with a ring of gold round every knot.",
		{
			accent = "#FFC24A",
			specialty = "power",
			effects = {
				fx("revive", 1, { keep = 0.694 }),
				fx("wideWindow", 0.211),
			},
			effectName = "Diamond Ring",
		}
	),
	m(
		"rosenebula",
		"Rose Nebula",
		2170000,
		"cosmic",
		"#E05A8A",
		"crystal",
		"Glass",
		"A pink cloud of gas that blooms like a rose.",
		{
			accent = "#FFD0E8",
			specialty = "ability",
			effects = {
				fx("frenzy", 2.39, { every = 22, duration = 12 }),
				fx("doubleFind", 0.345),
			},
			effectName = "Rosebloom",
		}
	),
	m(
		"starlitspinel",
		"Starlit Spinel",
		2200000,
		"gem",
		"#C83AB0",
		"crystal",
		"Glass",
		"A pink-violet gem that twinkles even in the dark.",
		{
			accent = "#FFC8F0",
			specialty = "luck",
			effects = {
				fx("doubleFind", 0.39),
				fx("wideWindow", 0.289),
			},
			effectName = "Twinkle Twinkle",
		}
	),
	m(
		"alienalloy",
		"Alien Alloy",
		2230000,
		"metal",
		"#2E9A5E",
		"metal",
		"Metal",
		"Nobody on Earth made this. The bolts are the wrong shape.",
		{
			accent = "#9AFFB0",
			specialty = "power",
			effects = {
				fx("doubleFind", 0.407),
				fx("doubleTap", 1, { every = 5 }),
			},
			effectName = "Close Encounter",
		}
	),
	m(
		"binarystar",
		"Binary Star",
		2260000,
		"cosmic",
		"#F0C84A",
		"crystal",
		"Glass",
		"Two stars locked in a dance, round and round forever.",
		{
			accent = "#FFF4C8",
			specialty = "power",
			effects = {
				fx("frenzy", 2.397, { every = 22, duration = 12 }),
				fx("doubleFind", 0.346),
			},
			effectName = "Twin Suns",
		}
	),
	m(
		"cometeel",
		"Comet Eel",
		2300000,
		"organic",
		"#24506E",
		"stone",
		"Slate",
		"A long eel that rides comet tails, crackling as it goes.",
		{
			accent = "#8AFFF0",
			specialty = "power",
			effects = {
				fx("wideWindow", 0.341),
				fx("revive", 1, { keep = 0.727 }),
			},
			effectName = "Static Coil",
		}
	),
	m(
		"starsignstone",
		"Starsign Stone",
		2330000,
		"stone",
		"#22305E",
		"stone",
		"Slate",
		"Twelve carved signs circle a sky of tiny gold stars.",
		{
			accent = "#FFD27A",
			specialty = "power",
			effects = {
				fx("ironWill", 0.67),
				fx("wideWindow", 0.168),
			},
			effectName = "Star Sign",
		}
	),
	m(
		"solarwind",
		"Solar Wind",
		2360000,
		"elemental",
		"#F2D27A",
		"crystal",
		"ForceField",
		"A gust straight off the sun, caught and pressed solid.",
		{
			accent = "#FFF6C8",
			specialty = "ability",
			effects = {
				fx("frenzy", 2.403, { every = 22, duration = 12 }),
				fx("doubleTap", 1, { every = 5 }),
			},
			effectName = "Particle Gale",
		}
	),
	m(
		"nebulawillow",
		"Nebula Willow",
		2400000,
		"wood",
		"#8E4AA0",
		"wood",
		"Wood",
		"Its drooping fronds drip with tiny pink newborn stars.",
		{
			accent = "#FF9AE0",
			specialty = "control",
			effects = {
				fx("revive", 1, { keep = 0.703 }),
				fx("wideWindow", 0.214),
			},
			effectName = "Weeping Stars",
		}
	),
	m(
		"pulsar",
		"Pulsar",
		2420000,
		"cosmic",
		"#3A5AD8",
		"crystal",
		"Glass",
		"A spinning dead star that blinks like a lighthouse.",
		{
			accent = "#BFF0FF",
			specialty = "luck",
			effects = {
				fx("frenzy", 2.407, { every = 22, duration = 12 }),
				fx("doubleFind", 0.349),
			},
			effectName = "Lighthouse",
		}
	),
	m(
		"icegiantzircon",
		"Ice Giant Zircon",
		2460000,
		"gem",
		"#2AB0C4",
		"crystal",
		"Glass",
		"A cold blue world squeezed down into one bright gem.",
		{
			accent = "#C8FFFF",
			specialty = "ability",
			effects = {
				fx("doubleFind", 0.394),
				fx("wideWindow", 0.293),
			},
			effectName = "Polar Vortex",
		}
	),
	m(
		"starplasma",
		"Star Plasma",
		2490000,
		"elemental",
		"#D83A9A",
		"crystal",
		"Neon",
		"Hotter than fire, and much pinker than you'd think.",
		{
			accent = "#FFB0E8",
			specialty = "luck",
			effects = {
				fx("frenzy", 2.412, { every = 22, duration = 12 }),
				fx("doubleTap", 1, { every = 5 }),
			},
			effectName = "Fourth State",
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
		"catseyenebula",
		"Cat's Eye Nebula",
		2530000,
		"cosmic",
		"#2E9A80",
		"crystal",
		"Glass",
		"A dying star staring back at you, green and unblinking.",
		{
			accent = "#9AFFD8",
			specialty = "control",
			effects = {
				fx("frenzy", 2.414, { every = 22, duration = 12 }),
				fx("doubleFind", 0.351),
			},
			effectName = "Unblinking",
		}
	),
	m(
		"darknebula",
		"Dark Nebula",
		2560000,
		"cosmic",
		"#3E2C2A",
		"crystal",
		"Glass",
		"A cloud of dust so thick the stars behind it go dim.",
		{
			accent = "#FFB8A0",
			specialty = "luck",
			effects = {
				fx("frenzy", 2.416, { every = 22, duration = 12 }),
				fx("doubleFind", 0.351),
			},
			effectName = "Hidden Stars",
		}
	),
	m(
		"galaxybonsai",
		"Galaxy Bonsai",
		2600000,
		"wood",
		"#3A2E5E",
		"wood",
		"Wood",
		"A tiny tree, patiently pruned into a spiral galaxy.",
		{
			accent = "#E8D0FF",
			specialty = "ability",
			effects = {
				fx("revive", 1, { keep = 0.709 }),
				fx("wideWindow", 0.215),
			},
			effectName = "Tiny Cosmos",
		}
	),
	m(
		"magnetar",
		"Magnetar",
		2630000,
		"cosmic",
		"#6A3AD8",
		"crystal",
		"Glass",
		"A star so magnetic it would pull the nails from your pocket.",
		{
			accent = "#E0A8FF",
			specialty = "ability",
			effects = {
				fx("frenzy", 2.421, { every = 22, duration = 12 }),
				fx("doubleFind", 0.353),
			},
			effectName = "Polarity",
		}
	),
	m(
		"cosmiceggshell",
		"Cosmic Eggshell",
		2670000,
		"organic",
		"#E8D8B0",
		"crystal",
		"Marble",
		"Something enormous hatched from this. It's out there now.",
		{
			accent = "#FFE8FF",
			specialty = "control",
			effects = {
				fx("wideWindow", 0.345),
				fx("revive", 1, { keep = 0.738 }),
			},
			effectName = "Hatchling",
		}
	),
	m(
		"kilonovagold",
		"Kilonova Gold",
		2700000,
		"metal",
		"#F0B42A",
		"metal",
		"Foil",
		"Gold from two dead stars crashing together. Every ring has some.",
		{
			accent = "#FFE88A",
			specialty = "control",
			effects = {
				fx("doubleFind", 0.417),
				fx("doubleTap", 1, { every = 5 }),
			},
			effectName = "Golden Collision",
		}
	),
	m(
		"diamondplanet",
		"Diamond Planet",
		2740000,
		"gem",
		"#D4ECFA",
		"crystal",
		"Glass",
		"A whole world made of diamond, shrunk down to a slab.",
		{
			accent = "#FFFFFF",
			specialty = "power",
			effects = {
				fx("doubleFind", 0.399),
				fx("wideWindow", 0.296),
			},
			effectName = "Carbon World",
		}
	),
	m(
		"bluegiantflame",
		"Blue Giant Flame",
		2800000,
		"elemental",
		"#3A7AFF",
		"crystal",
		"Neon",
		"The hottest stars burn blue. This one's still going.",
		{
			accent = "#BFE4FF",
			specialty = "control",
			effects = {
				fx("frenzy", 2.431, { every = 22, duration = 12 }),
				fx("doubleTap", 1, { every = 5 }),
			},
			effectName = "Blue Inferno",
		}
	),
	m(
		"darkmatter",
		"Dark Matter",
		2820000,
		"cosmic",
		"#2A2A40",
		"stone",
		"Basalt",
		"You can't see it, but you can definitely stub your toe on it.",
		{
			accent = "#8A7AFF",
			specialty = "power",
			effects = {
				fx("frenzy", 2.432, { every = 22, duration = 12 }),
				fx("doubleFind", 0.355),
			},
			effectName = "Unseen Mass",
		}
	),
	m(
		"cosmicweb",
		"Cosmic Web",
		2860000,
		"cosmic",
		"#24365E",
		"stone",
		"Slate",
		"Threads of galaxies strung right across all of space.",
		{
			accent = "#C8E8FF",
			specialty = "luck",
			effects = {
				fx("frenzy", 2.434, { every = 22, duration = 12 }),
				fx("doubleFind", 0.356),
			},
			effectName = "Filament",
		}
	),
	m(
		"wormhole",
		"Wormhole",
		2900000,
		"cosmic",
		"#3A1A6A",
		"crystal",
		"Glass",
		"Go in one side, come out the other. Hopefully.",
		{
			accent = "#8AF0FF",
			specialty = "control",
			effects = {
				fx("frenzy", 2.436, { every = 22, duration = 12 }),
				fx("doubleFind", 0.356),
			},
			effectName = "Shortcut",
		}
	),
	m(
		"quasar",
		"Quasar",
		2940000,
		"cosmic",
		"#F8D070",
		"crystal",
		"Neon",
		"The brightest thing in the sky, a billion light years off.",
		{
			accent = "#FFFFFF",
			specialty = "luck",
			effects = {
				fx("frenzy", 2.438, { every = 22, duration = 12 }),
				fx("doubleFind", 0.357),
			},
			effectName = "Brightest Light",
		}
	),
	m(
		"galacticcore",
		"Galactic Core",
		2980000,
		"cosmic",
		"#F0B86A",
		"crystal",
		"Glass",
		"The crowded golden heart of a galaxy, packed with old stars.",
		{
			accent = "#FFF0C8",
			specialty = "ability",
			effects = {
				fx("frenzy", 2.441, { every = 22, duration = 12 }),
				fx("doubleFind", 0.358),
			},
			effectName = "Heart of the Galaxy",
		}
	),
	-- Ethereal
	m(
		"ghostbirch",
		"Ghost Birch",
		3000000,
		"wood",
		"#D6DCE4",
		"wood",
		"Wood",
		"Pale and papery, and a little see-through after dark.",
		{
			specialty = "luck",
			effects = {
				fx("revive", 1, { keep = 0.721 }),
				fx("wideWindow", 0.219),
			},
			effectName = "Fade Away",
		}
	),
	m(
		"mistslate",
		"Mistslate",
		3060000,
		"stone",
		"#5E6878",
		"stone",
		"Slate",
		"Cold slate that breathes out a thin morning fog.",
		{
			specialty = "ability",
			effects = {
				fx("ironWill", 0.683),
				fx("wideWindow", 0.174),
			},
			effectName = "Fogbound",
		}
	),
	m(
		"ghostiron",
		"Ghost Iron",
		3100000,
		"metal",
		"#9AA2AE",
		"metal",
		"Metal",
		"Iron so faded your hand nearly slips right through it.",
		{
			specialty = "ability",
			effects = {
				fx("doubleFind", 0.424),
				fx("doubleTap", 1, { every = 5 }),
			},
			effectName = "Pass Through",
		}
	),
	m(
		"wraithbone",
		"Wraithbone",
		3140000,
		"organic",
		"#D2CFC0",
		"stone",
		"Limestone",
		"Old bones that rattle a little when nobody's around.",
		{
			specialty = "ability",
			effects = {
				fx("wideWindow", 0.35),
				fx("revive", 1, { keep = 0.749 }),
			},
			effectName = "Chill to the Bone",
		}
	),
	m(
		"mistfrost",
		"Mistfrost",
		3200000,
		"elemental",
		"#B0C8D8",
		"crystal",
		"Ice",
		"Frost that grows out of thin fog overnight.",
		{
			specialty = "ability",
			effects = {
				fx("frenzy", 2.452, { every = 21, duration = 13 }),
				fx("doubleTap", 1, { every = 5 }),
			},
			effectName = "Rime Touch",
		}
	),
	m(
		"ghostquartz",
		"Ghost Quartz",
		3230000,
		"gem",
		"#E2E6F0",
		"crystal",
		"Glass",
		"Milky crystal with a fainter crystal hiding inside.",
		{
			specialty = "luck",
			effects = {
				fx("doubleFind", 0.406),
				fx("wideWindow", 0.301),
			},
			effectName = "Phase Shift",
		}
	),
	m(
		"limbodust",
		"Limbo Dust",
		3270000,
		"cosmic",
		"#8A8098",
		"stone",
		"Sand",
		"Grey dust swept up from the place between places.",
		{
			specialty = "power",
			effects = {
				fx("frenzy", 2.455, { every = 21, duration = 13 }),
				fx("doubleFind", 0.361),
			},
			effectName = "Lost in Limbo",
		}
	),
	m(
		"mistwillow",
		"Mistwillow",
		3300000,
		"wood",
		"#8E9E88",
		"wood",
		"Wood",
		"It weeps a little fog onto the floor every dawn.",
		{
			specialty = "control",
			effects = {
				fx("revive", 1, { keep = 0.728 }),
				fx("wideWindow", 0.221),
			},
			effectName = "Morning Fog",
		}
	),
	m(
		"mistsilver",
		"Mistsilver",
		3360000,
		"metal",
		"#B8C6D0",
		"metal",
		"Metal",
		"Soft silver that fogs over if you breathe on it.",
		{
			specialty = "power",
			effects = {
				fx("doubleFind", 0.428),
				fx("doubleTap", 1, { every = 5 }),
			},
			effectName = "Silver Lining",
		}
	),
	m(
		"ghostmarble",
		"Ghostmarble",
		3400000,
		"stone",
		"#C8D4CC",
		"stone",
		"Marble",
		"Grave-cold marble. You can feel it across the room.",
		{
			specialty = "luck",
			effects = {
				fx("ironWill", 0.688),
				fx("wideWindow", 0.177),
			},
			effectName = "Cold Spot",
		}
	),
	m(
		"ghostmothwing",
		"Ghostmoth Wing",
		3450000,
		"organic",
		"#B8A898",
		"wood",
		"Fabric",
		"Dusty wings that flutter toward any light they see.",
		{
			specialty = "luck",
			effects = {
				fx("wideWindow", 0.353),
				fx("revive", 1, { keep = 0.756 }),
			},
			effectName = "Moth to Flame",
		}
	),
	m(
		"fogbank",
		"Fogbank",
		3500000,
		"elemental",
		"#9CA4AC",
		"stone",
		"Slate",
		"A chunk of fog so thick you can nail it down.",
		{
			specialty = "power",
			effects = {
				fx("frenzy", 2.466, { every = 21, duration = 13 }),
				fx("doubleTap", 1, { every = 5 }),
			},
			effectName = "Pea Souper",
		}
	),
	m(
		"phantomberyl",
		"Phantom Beryl",
		3550000,
		"gem",
		"#8AD0C0",
		"crystal",
		"Glass",
		"So clear that ghosts use it as a window.",
		{
			specialty = "control",
			effects = {
				fx("doubleFind", 0.41),
				fx("wideWindow", 0.303),
			},
			effectName = "Ghost Image",
		}
	),
	m(
		"hushstone",
		"Hushstone",
		3600000,
		"stone",
		"#A8B8AE",
		"stone",
		"Slate",
		"Every hit lands without a sound. Spooky, right?",
		{
			specialty = "power",
			effects = {
				fx("ironWill", 0.691),
				fx("wideWindow", 0.178),
			},
			effectName = "Hush Now",
		}
	),
	m(
		"phantompewter",
		"Phantom Pewter",
		3640000,
		"metal",
		"#8A9A92",
		"metal",
		"Metal",
		"Pewter from a haunted tavern. Cheers still echo off it.",
		{
			specialty = "luck",
			effects = {
				fx("doubleFind", 0.432),
				fx("doubleTap", 1, { every = 5 }),
			},
			effectName = "Last Orders",
		}
	),
	m(
		"cloudcedar",
		"Cloud Cedar",
		3700000,
		"wood",
		"#B98A6A",
		"wood",
		"Wood",
		"Grows so tall its top is always lost in cloud.",
		{
			specialty = "power",
			effects = {
				fx("revive", 1, { keep = 0.738 }),
				fx("wideWindow", 0.224),
			},
			effectName = "Head in the Clouds",
		}
	),
	m(
		"gossamer",
		"Gossamer",
		3740000,
		"organic",
		"#DCE2EE",
		"wood",
		"Fabric",
		"Spider silk so fine it's mostly made of morning.",
		{
			specialty = "control",
			effects = {
				fx("wideWindow", 0.355),
				fx("revive", 1, { keep = 0.762 }),
			},
			effectName = "Fine Thread",
		}
	),
	m(
		"hollowecho",
		"Hollow Echo",
		3800000,
		"stone",
		"#A89C84",
		"stone",
		"Cobblestone",
		"Hit it once and it answers twice. Then twice more.",
		{
			specialty = "control",
			effects = {
				fx("ironWill", 0.694),
				fx("wideWindow", 0.179),
			},
			effectName = "Echo Echo",
		}
	),
	m(
		"rattlechain",
		"Rattlechain",
		3840000,
		"metal",
		"#7A6458",
		"metal",
		"CorrodedMetal",
		"Old ghost chains that rattle by themselves at midnight.",
		{
			specialty = "power",
			effects = {
				fx("doubleFind", 0.435),
				fx("doubleTap", 1, { every = 5 }),
			},
			effectName = "Rattle and Moan",
		}
	),
	m(
		"dreamchalk",
		"Dreamchalk",
		3900000,
		"stone",
		"#EACCE0",
		"stone",
		"Limestone",
		"Soft pastel chalk that draws what you were dreaming.",
		{
			specialty = "power",
			effects = {
				fx("ironWill", 0.695),
				fx("wideWindow", 0.18),
			},
			effectName = "Daydream Doodle",
		}
	),
	m(
		"ghostcoral",
		"Ghostcoral",
		3950000,
		"organic",
		"#E8C8C4",
		"stone",
		"Pebble",
		"Reef coral from a sea that isn't there anymore.",
		{
			specialty = "power",
			effects = {
				fx("wideWindow", 0.356),
				fx("revive", 1, { keep = 0.766 }),
			},
			effectName = "Lost Reef",
		}
	),
	m(
		"wraithsteel",
		"Wraithsteel",
		4000000,
		"metal",
		"#5A6470",
		"metal",
		"Metal",
		"Folded steel with a cold breath in every ripple.",
		{
			specialty = "control",
			effects = {
				fx("doubleFind", 0.437),
				fx("doubleTap", 1, { every = 5 }),
			},
			effectName = "Wraith Edge",
		}
	),
	m(
		"soulmaple",
		"Soul Maple",
		4050000,
		"wood",
		"#C8503A",
		"wood",
		"Wood",
		"Its leaves fall upward, then drift back when you look.",
		{
			specialty = "control",
			effects = {
				fx("revive", 1, { keep = 0.745 }),
				fx("wideWindow", 0.226),
			},
			effectName = "Last Leaf",
		}
	),
	m(
		"spiritcairn",
		"Spirit Cairn",
		4100000,
		"stone",
		"#6E8A6A",
		"stone",
		"Slate",
		"Stack them up and lost spirits find their way home.",
		{
			specialty = "ability",
			effects = {
				fx("ironWill", 0.697),
				fx("wideWindow", 0.181),
			},
			effectName = "Wayfinder",
		}
	),
	m(
		"dreamfleece",
		"Dreamfleece",
		4160000,
		"organic",
		"#F0D0C8",
		"wood",
		"Fabric",
		"Sheared from the sheep you count at night.",
		{
			specialty = "control",
			effects = {
				fx("wideWindow", 0.358),
				fx("revive", 1, { keep = 0.77 }),
			},
			effectName = "Counting Sheep",
		}
	),
	m(
		"whispersteel",
		"Whispersteel",
		4200000,
		"metal",
		"#4E6A6E",
		"metal",
		"Metal",
		"Put your ear to it and it tells you secrets.",
		{
			specialty = "ability",
			effects = {
				fx("doubleFind", 0.439),
				fx("doubleTap", 1, { every = 5 }),
			},
			effectName = "Secret Keeper",
		}
	),
	m(
		"dewlight",
		"Dewlight",
		4300000,
		"elemental",
		"#9CD88A",
		"crystal",
		"Glass",
		"Morning dew that caught the sunrise and kept it.",
		{
			accent = "#E8FFF4",
			specialty = "ability",
			effects = {
				fx("frenzy", 2.499, { every = 21, duration = 13 }),
				fx("doubleTap", 1, { every = 5 }),
			},
			effectName = "Morning Dew",
		}
	),
	m(
		"mistopal",
		"Mist Opal",
		4330000,
		"gem",
		"#C8E0D0",
		"crystal",
		"Glass",
		"Clouds of soft colour drift slowly across its face.",
		{
			accent = "#E8FFF8",
			specialty = "luck",
			effects = {
				fx("doubleFind", 0.418),
				fx("wideWindow", 0.309),
			},
			effectName = "Fogbow",
		}
	),
	m(
		"wispwood",
		"Wispwood",
		4400000,
		"wood",
		"#3A5A3A",
		"wood",
		"Wood",
		"Little lights bob around it. Best not to follow them.",
		{
			accent = "#9CFFD0",
			specialty = "ability",
			effects = {
				fx("revive", 1, { keep = 0.751 }),
				fx("wideWindow", 0.228),
			},
			effectName = "Follow the Lights",
		}
	),
	m(
		"etherglass",
		"Etherglass",
		4450000,
		"cosmic",
		"#A8D0F0",
		"crystal",
		"Glass",
		"Glass blown from the air above the highest sky.",
		{
			accent = "#F0FAFF",
			specialty = "luck",
			effects = {
				fx("frenzy", 2.504, { every = 21, duration = 13 }),
				fx("doubleFind", 0.374),
			},
			effectName = "Thin Air",
		}
	),
	m(
		"wispcap",
		"Wispcap",
		4500000,
		"organic",
		"#6A5A48",
		"wood",
		"Ground",
		"Mushrooms that light the way for lost spirits.",
		{
			accent = "#8AE8FF",
			specialty = "ability",
			effects = {
				fx("wideWindow", 0.36),
				fx("revive", 1, { keep = 0.776 }),
			},
			effectName = "Spore Lantern",
		}
	),
	m(
		"ghostflame",
		"Ghostflame",
		4600000,
		"elemental",
		"#3AA8A0",
		"crystal",
		"Glass",
		"A fire that burns cold and never asks for wood.",
		{
			accent = "#A8FFF0",
			specialty = "luck",
			effects = {
				fx("frenzy", 2.51, { every = 21, duration = 13 }),
				fx("doubleTap", 1, { every = 5 }),
			},
			effectName = "Cold Fire",
		}
	),
	m(
		"ghosttear",
		"Ghost Tear",
		4630000,
		"gem",
		"#A8E0F0",
		"crystal",
		"Glass",
		"Shed by a ghost who finally got to say goodbye.",
		{
			accent = "#E8FAFF",
			specialty = "ability",
			effects = {
				fx("doubleFind", 0.421),
				fx("wideWindow", 0.311),
			},
			effectName = "Bittersweet",
		}
	),
	m(
		"wispstone",
		"Wispstone",
		4700000,
		"stone",
		"#5A7A60",
		"stone",
		"Slate",
		"A friendly wisp lives inside and wanders out at night.",
		{
			accent = "#A8FFE8",
			specialty = "luck",
			effects = {
				fx("ironWill", 0.704),
				fx("wideWindow", 0.184),
			},
			effectName = "Wisp Trail",
		}
	),
	m(
		"wispcopper",
		"Wispcopper",
		4760000,
		"metal",
		"#D07A4A",
		"metal",
		"Metal",
		"Copper that sprouts little green wisps instead of rust.",
		{
			accent = "#A8FFD8",
			specialty = "power",
			effects = {
				fx("doubleFind", 0.446),
				fx("doubleTap", 1, { every = 5 }),
			},
			effectName = "Green Flame",
		}
	),
	m(
		"wisplantern",
		"Wisplantern Wood",
		4800000,
		"wood",
		"#8A4E2A",
		"wood",
		"Wood",
		"Seed pods hang from it like little paper lanterns.",
		{
			accent = "#FFB45A",
			specialty = "luck",
			effects = {
				fx("revive", 1, { keep = 0.758 }),
				fx("wideWindow", 0.23),
			},
			effectName = "Lantern Walk",
		}
	),
	m(
		"fireflyamber",
		"Firefly Amber",
		4900000,
		"organic",
		"#D87A20",
		"crystal",
		"Glass",
		"A whole summer evening of fireflies, set in amber.",
		{
			accent = "#FFF08A",
			specialty = "luck",
			effects = {
				fx("wideWindow", 0.363),
				fx("revive", 1, { keep = 0.782 }),
			},
			effectName = "Firefly Swarm",
		}
	),
	m(
		"candlestone",
		"Candlestone",
		4950000,
		"stone",
		"#E8D0A0",
		"stone",
		"Marble",
		"Old wax drips down it, and the wicks never burn out.",
		{
			accent = "#FFC860",
			specialty = "power",
			effects = {
				fx("ironWill", 0.706),
				fx("wideWindow", 0.185),
			},
			effectName = "Vigil",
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
		"lanternbrass",
		"Lanternbrass",
		5020000,
		"metal",
		"#C89A3A",
		"metal",
		"Foil",
		"Lantern brass with a flame that never needs oil.",
		{
			accent = "#FFD27A",
			specialty = "luck",
			effects = {
				fx("doubleFind", 0.448),
				fx("doubleTap", 1, { every = 5 }),
			},
			effectName = "Guiding Lamp",
		}
	),
	m(
		"bansheegale",
		"Banshee Gale",
		5100000,
		"elemental",
		"#6A7890",
		"stone",
		"Slate",
		"Wind that howls even when it's shut in a box.",
		{
			accent = "#D8F0FF",
			specialty = "control",
			effects = {
				fx("frenzy", 2.526, { every = 21, duration = 13 }),
				fx("doubleTap", 1, { every = 5 }),
			},
			effectName = "Wailing Wind",
		}
	),
	m(
		"ghostjelly",
		"Ghostjelly",
		5160000,
		"organic",
		"#C0B8F0",
		"crystal",
		"Glass",
		"A see-through jellyfish that swims through the air.",
		{
			accent = "#EEE8FF",
			specialty = "control",
			effects = {
				fx("wideWindow", 0.364),
				fx("revive", 1, { keep = 0.785 }),
			},
			effectName = "Sting of Fright",
		}
	),
	m(
		"ghostroot",
		"Ghostroot",
		5200000,
		"wood",
		"#B6B2C6",
		"wood",
		"Wood",
		"Its roots go down further than the ground does.",
		{
			accent = "#CFF2FF",
			specialty = "control",
			effects = {
				fx("revive", 1, { keep = 0.765 }),
				fx("wideWindow", 0.232),
			},
			effectName = "Grasping Roots",
		}
	),
	m(
		"ghostnebula",
		"Ghost Nebula",
		5300000,
		"cosmic",
		"#5A9A80",
		"crystal",
		"Glass",
		"A nebula shaped just like a ghost. It even says boo.",
		{
			accent = "#D8F4FF",
			specialty = "control",
			effects = {
				fx("frenzy", 2.532, { every = 21, duration = 13 }),
				fx("doubleFind", 0.381),
			},
			effectName = "Spectral Cloud",
		}
	),
	m(
		"hauntwood",
		"Hauntwood",
		5400000,
		"wood",
		"#4A3E52",
		"wood",
		"Wood",
		"The knots blink whenever you look away.",
		{
			accent = "#FFE06A",
			specialty = "power",
			effects = {
				fx("revive", 1, { keep = 0.768 }),
				fx("wideWindow", 0.232),
			},
			effectName = "Peekaboo",
		}
	),
	m(
		"mastfire",
		"Mastfire",
		5440000,
		"elemental",
		"#3A4A8A",
		"metal",
		"Metal",
		"Blue fire that dances on ship masts before a storm.",
		{
			accent = "#A8D8FF",
			specialty = "ability",
			effects = {
				fx("frenzy", 2.536, { every = 21, duration = 13 }),
				fx("doubleTap", 1, { every = 5 }),
			},
			effectName = "Sailor's Omen",
		}
	),
	m(
		"soulgarnet",
		"Soul Garnet",
		5500000,
		"gem",
		"#8A2038",
		"crystal",
		"Glass",
		"Deep red and warm, with a slow heartbeat inside.",
		{
			accent = "#FF8AA8",
			specialty = "power",
			effects = {
				fx("doubleFind", 0.428),
				fx("wideWindow", 0.316),
			},
			effectName = "Heartbeat",
		}
	),
	m(
		"gloamstone",
		"Gloamstone",
		5600000,
		"stone",
		"#3E3458",
		"stone",
		"Slate",
		"Cut at dusk, and it's stayed dusk inside ever since.",
		{
			accent = "#FFB86A",
			specialty = "control",
			effects = {
				fx("ironWill", 0.712),
				fx("wideWindow", 0.187),
			},
			effectName = "Blue Hour",
		}
	),
	m(
		"gloamsteel",
		"Gloamsteel",
		5700000,
		"metal",
		"#4A4A7A",
		"metal",
		"Metal",
		"Steel the colour of the sky just after sunset.",
		{
			accent = "#FFC8E8",
			specialty = "power",
			effects = {
				fx("doubleFind", 0.455),
				fx("doubleTap", 1, { every = 5 }),
			},
			effectName = "Nightfall",
		}
	),
	m(
		"slumberwood",
		"Slumberwood",
		5740000,
		"wood",
		"#9C88C0",
		"wood",
		"Wood",
		"Smells of lavender. Try not to yawn mid-swing.",
		{
			accent = "#EAD6FF",
			specialty = "control",
			effects = {
				fx("revive", 1, { keep = 0.772 }),
				fx("wideWindow", 0.234),
			},
			effectName = "Forty Winks",
		}
	),
	m(
		"slumberhoney",
		"Slumber Honey",
		5800000,
		"organic",
		"#F0C060",
		"crystal",
		"Glass",
		"One spoonful and you'll sleep like a bear in winter.",
		{
			accent = "#FFF0C0",
			specialty = "power",
			effects = {
				fx("wideWindow", 0.368),
				fx("revive", 1, { keep = 0.794 }),
			},
			effectName = "Sweet Dreams",
		}
	),
	m(
		"slumbersapphire",
		"Slumber Sapphire",
		5900000,
		"gem",
		"#3A4AB8",
		"crystal",
		"Glass",
		"Blue as the hour when everyone is fast asleep.",
		{
			accent = "#B8C8FF",
			specialty = "luck",
			effects = {
				fx("doubleFind", 0.431),
				fx("wideWindow", 0.318),
			},
			effectName = "Deep Sleep",
		}
	),
	m(
		"lullabystone",
		"Lullaby Stone",
		6000000,
		"stone",
		"#C8A8C8",
		"stone",
		"Slate",
		"Hums so softly that the nails fall asleep first.",
		{
			accent = "#FFF0C8",
			specialty = "power",
			effects = {
				fx("ironWill", 0.716),
				fx("wideWindow", 0.189),
			},
			effectName = "Rock-a-Bye",
		}
	),
	m(
		"dreamsnow",
		"Dreamsnow",
		6060000,
		"elemental",
		"#F0D0E0",
		"crystal",
		"Snow",
		"Pink snow that only falls in dreams. Still cold, though.",
		{
			accent = "#FFF0FA",
			specialty = "power",
			effects = {
				fx("frenzy", 2.554, { every = 21, duration = 13 }),
				fx("doubleTap", 1, { every = 5 }),
			},
			effectName = "Snow Day",
		}
	),
	m(
		"astralmist",
		"Astral Mist",
		6100000,
		"cosmic",
		"#6A4AB0",
		"crystal",
		"Glass",
		"The fog your spirit wanders through at night. Bring a scarf.",
		{
			accent = "#D8C8FF",
			specialty = "luck",
			effects = {
				fx("frenzy", 2.555, { every = 21, duration = 13 }),
				fx("doubleFind", 0.387),
			},
			effectName = "Out of Body",
		}
	),
	m(
		"glowwormoak",
		"Glowworm Oak",
		6200000,
		"wood",
		"#4A3A2C",
		"wood",
		"Wood",
		"Thousands of tiny glowworms call this old log home.",
		{
			accent = "#7AFFE0",
			specialty = "ability",
			effects = {
				fx("revive", 1, { keep = 0.779 }),
				fx("wideWindow", 0.236),
			},
			effectName = "Tiny Lanterns",
		}
	),
	m(
		"ghostowlplume",
		"Ghost Owl Plume",
		6300000,
		"organic",
		"#D8B890",
		"wood",
		"Fabric",
		"Owls bring it back from the other side, one feather at a time.",
		{
			accent = "#FFE8B0",
			specialty = "control",
			effects = {
				fx("wideWindow", 0.37),
				fx("revive", 1, { keep = 0.8 }),
			},
			effectName = "Night Watch",
		}
	),
	m(
		"spiritspark",
		"Spirit Spark",
		6400000,
		"elemental",
		"#6A5AC8",
		"crystal",
		"Glass",
		"A round little bolt of lightning that floats about, bored.",
		{
			accent = "#FFF0A0",
			specialty = "ability",
			effects = {
				fx("frenzy", 2.562, { every = 21, duration = 13 }),
				fx("doubleTap", 1, { every = 5 }),
			},
			effectName = "Rolling Thunder",
		}
	),
	m(
		"dawnwood",
		"Dawnwood",
		6500000,
		"wood",
		"#E8A890",
		"wood",
		"Wood",
		"Blushes pink every morning, right on time.",
		{
			accent = "#FFE2B8",
			specialty = "luck",
			effects = {
				fx("revive", 2, { keep = 0.782 }),
				fx("wideWindow", 0.237),
			},
			effectName = "First Blush",
		}
	),
	m(
		"dawnspinel",
		"Dawn Spinel",
		6600000,
		"gem",
		"#F06A7A",
		"crystal",
		"Glass",
		"Rosy red, like the sky right before the sun shows up.",
		{
			accent = "#FFD8B0",
			specialty = "control",
			effects = {
				fx("doubleFind", 0.436),
				fx("wideWindow", 0.321),
			},
			effectName = "Rosy Dawn",
		}
	),
	m(
		"dawnsilver",
		"Dawnsilver",
		6650000,
		"metal",
		"#E8C8C0",
		"metal",
		"Metal",
		"Silver that catches the first light of day and keeps it.",
		{
			accent = "#FFE0C0",
			specialty = "control",
			effects = {
				fx("doubleFind", 0.463),
				fx("doubleTap", 1, { every = 5 }),
			},
			effectName = "Daybreak",
		}
	),
	m(
		"sunshower",
		"Sunshower",
		6700000,
		"elemental",
		"#F0D878",
		"crystal",
		"Glass",
		"Rain falls from it while the sun shines through. Lucky!",
		{
			accent = "#FFF8D8",
			specialty = "luck",
			effects = {
				fx("frenzy", 2.57, { every = 21, duration = 13 }),
				fx("doubleTap", 1, { every = 5 }),
			},
			effectName = "Rain and Shine",
		}
	),
	m(
		"sunbeamtopaz",
		"Sunbeam Topaz",
		6800000,
		"gem",
		"#F8C040",
		"crystal",
		"Glass",
		"A sunbeam got stuck inside and decided to stay.",
		{
			accent = "#FFF4C0",
			specialty = "luck",
			effects = {
				fx("doubleFind", 0.437),
				fx("wideWindow", 0.322),
			},
			effectName = "Sunbeam",
		}
	),
	m(
		"cradlemoon",
		"Cradle Moon",
		6900000,
		"cosmic",
		"#E8E0C0",
		"crystal",
		"Glass",
		"A sleepy crescent moon, rocking gently in its sleep.",
		{
			accent = "#FFF8E0",
			specialty = "ability",
			effects = {
				fx("frenzy", 2.574, { every = 21, duration = 13 }),
				fx("doubleFind", 0.392),
			},
			effectName = "Moon Lullaby",
		}
	),
	m(
		"musicboxgold",
		"Music Box Gold",
		7000000,
		"metal",
		"#E0B050",
		"metal",
		"Foil",
		"Wind it up and it plays the tune you fell asleep to.",
		{
			accent = "#FFF0B8",
			specialty = "ability",
			effects = {
				fx("doubleFind", 0.465),
				fx("doubleTap", 1, { every = 5 }),
			},
			effectName = "Wind-Up Waltz",
		}
	),
	m(
		"nightmarehide",
		"Nightmare Hide",
		7100000,
		"organic",
		"#4A2A4A",
		"wood",
		"Leather",
		"Skin of the thing under the bed. It wants it back.",
		{
			accent = "#FF5A6A",
			specialty = "ability",
			effects = {
				fx("wideWindow", 0.373),
				fx("revive", 2, { keep = 0.809 }),
			},
			effectName = "Bad Dream",
		}
	),
	m(
		"veilscry",
		"Veilscry Stone",
		7200000,
		"stone",
		"#2D4A5D",
		"stone",
		"Slate",
		"Polished for seeing things that haven't happened yet.",
		{
			accent = "#9AF8FF",
			specialty = "ability",
			effects = {
				fx("ironWill", 0.724),
				fx("wideWindow", 0.193),
			},
			effectName = "Second Sight",
		}
	),
	m(
		"oracleopal",
		"Oracle Opal",
		7300000,
		"gem",
		"#6A4A9A",
		"crystal",
		"Glass",
		"It shows you tomorrow, but only the boring bits.",
		{
			accent = "#FFE8A0",
			specialty = "ability",
			effects = {
				fx("doubleFind", 0.44),
				fx("wideWindow", 0.324),
			},
			effectName = "Foresight",
		}
	),
	m(
		"dreamcomet",
		"Dreamcomet",
		7400000,
		"cosmic",
		"#E89AC0",
		"crystal",
		"Glass",
		"A comet that only flies past while you're asleep.",
		{
			accent = "#FFE0F0",
			specialty = "power",
			effects = {
				fx("frenzy", 2.585, { every = 21, duration = 13 }),
				fx("doubleFind", 0.394),
			},
			effectName = "Shooting Dream",
		}
	),
	m(
		"thresholdstone",
		"Threshold Stone",
		7500000,
		"stone",
		"#C8A890",
		"stone",
		"Marble",
		"Step over it and you're not quite anywhere.",
		{
			accent = "#8AF0FF",
			specialty = "luck",
			effects = {
				fx("ironWill", 0.726),
				fx("wideWindow", 0.194),
			},
			effectName = "Open Door",
		}
	),
	m(
		"veilwood",
		"Veilwood",
		7600000,
		"wood",
		"#B0C8B8",
		"wood",
		"Wood",
		"Thin as a curtain between here and somewhere else.",
		{
			accent = "#E8FAFF",
			specialty = "control",
			effects = {
				fx("revive", 2, { keep = 0.795 }),
				fx("wideWindow", 0.24),
			},
			effectName = "Behind the Curtain",
		}
	),
	m(
		"twilighttide",
		"Twilight Tide",
		7700000,
		"elemental",
		"#2A6A8A",
		"crystal",
		"Glass",
		"Sea water scooped up at sunset, still warm and gold.",
		{
			accent = "#FFB878",
			specialty = "control",
			effects = {
				fx("frenzy", 2.592, { every = 21, duration = 13 }),
				fx("doubleTap", 1, { every = 4 }),
			},
			effectName = "Turning Tide",
		}
	),
	m(
		"borealbronze",
		"Boreal Bronze",
		7800000,
		"metal",
		"#9A7A4A",
		"metal",
		"Metal",
		"Bronze that shimmers green whenever the north wind blows.",
		{
			accent = "#7AFFB8",
			specialty = "power",
			effects = {
				fx("doubleFind", 0.471),
				fx("doubleTap", 1, { every = 4 }),
			},
			effectName = "Polar Night",
		}
	),
	m(
		"auroraice",
		"Aurora Ice",
		7900000,
		"elemental",
		"#9AE8E0",
		"crystal",
		"Ice",
		"Ice that froze while the northern lights were out.",
		{
			accent = "#E0A8FF",
			specialty = "ability",
			effects = {
				fx("frenzy", 2.596, { every = 21, duration = 13 }),
				fx("doubleTap", 1, { every = 4 }),
			},
			effectName = "Night Shimmer",
		}
	),
	m(
		"borealite",
		"Borealite",
		8000000,
		"gem",
		"#C84A7A",
		"crystal",
		"Glass",
		"Pink and green lights ripple across it like a polar sky.",
		{
			accent = "#8AFFC0",
			specialty = "power",
			effects = {
				fx("doubleFind", 0.444),
				fx("wideWindow", 0.327),
			},
			effectName = "Polar Glow",
		}
	),
	m(
		"foxspiritfur",
		"Foxspirit Fur",
		8100000,
		"organic",
		"#E07A3A",
		"wood",
		"Fabric",
		"A fox spirit's tail fur, flickering with blue foxfire.",
		{
			accent = "#9AE8FF",
			specialty = "luck",
			effects = {
				fx("wideWindow", 0.377),
				fx("revive", 2, { keep = 0.818 }),
			},
			effectName = "Foxfire",
		}
	),
	m(
		"pixieglass",
		"Pixie Glass",
		8200000,
		"gem",
		"#B8F0D0",
		"crystal",
		"Glass",
		"Fairies make windows out of it. Very small windows.",
		{
			accent = "#FFD8F8",
			specialty = "luck",
			effects = {
				fx("doubleFind", 0.445),
				fx("wideWindow", 0.328),
			},
			effectName = "Fairy Ring",
		}
	),
	m(
		"skywhalehide",
		"Skywhale Hide",
		8300000,
		"organic",
		"#6A8AB8",
		"stone",
		"Slate",
		"Hide of a whale that swims through the clouds, singing.",
		{
			accent = "#E8F8FF",
			specialty = "control",
			effects = {
				fx("wideWindow", 0.378),
				fx("revive", 2, { keep = 0.82 }),
			},
			effectName = "Whale Song",
		}
	),
	m(
		"moonbow",
		"Moonbow",
		8500000,
		"elemental",
		"#D8C8F0",
		"crystal",
		"Glass",
		"A rainbow made of moonlight, pale and a little shy.",
		{
			accent = "#FFF8E8",
			specialty = "power",
			effects = {
				fx("frenzy", 2.607, { every = 20, duration = 13 }),
				fx("doubleTap", 1, { every = 4 }),
			},
			effectName = "Night Rainbow",
		}
	),
	m(
		"emberwisp",
		"Ember Wisp",
		8600000,
		"elemental",
		"#A83A20",
		"stone",
		"CrackedLava",
		"Tiny fire spirits nest in it and nibble on the edges.",
		{
			accent = "#FFC060",
			specialty = "ability",
			effects = {
				fx("frenzy", 2.609, { every = 20, duration = 13 }),
				fx("doubleTap", 1, { every = 4 }),
			},
			effectName = "Kindling",
		}
	),
	m(
		"soulfireopal",
		"Soulfire Opal",
		8700000,
		"gem",
		"#2D3A6D",
		"crystal",
		"Glass",
		"Blue flames dance inside, but it's cold to the touch.",
		{
			accent = "#7AE8FF",
			specialty = "control",
			effects = {
				fx("doubleFind", 0.447),
				fx("wideWindow", 0.329),
			},
			effectName = "Spirit Flare",
		}
	),
	m(
		"wishlight",
		"Wishlight",
		8800000,
		"cosmic",
		"#F0D060",
		"crystal",
		"Glass",
		"Fell out of the sky right after somebody made a wish.",
		{
			accent = "#FFF8D0",
			specialty = "luck",
			effects = {
				fx("frenzy", 2.613, { every = 20, duration = 13 }),
				fx("doubleFind", 0.401),
			},
			effectName = "Make a Wish",
		}
	),
	m(
		"dreamgatestone",
		"Dreamgate Stone",
		8900000,
		"stone",
		"#A85A88",
		"stone",
		"Marble",
		"Half of an archway that only opens while you sleep.",
		{
			accent = "#FFD8F8",
			specialty = "power",
			effects = {
				fx("ironWill", 0.734),
				fx("wideWindow", 0.197),
			},
			effectName = "Gatekeeper",
		}
	),
	m(
		"luciddiamond",
		"Lucid Diamond",
		9000000,
		"gem",
		"#C8D8FF",
		"crystal",
		"Glass",
		"Look into it and you know you're dreaming.",
		{
			accent = "#F8F8FF",
			specialty = "luck",
			effects = {
				fx("doubleFind", 0.449),
				fx("wideWindow", 0.33),
			},
			effectName = "Wide Awake",
		}
	),
	m(
		"pocketmoon",
		"Pocket Moon",
		9200000,
		"cosmic",
		"#7AA0E8",
		"stone",
		"Slate",
		"A whole blue moon, small enough to fit in your pocket.",
		{
			accent = "#E8F0FF",
			specialty = "control",
			effects = {
				fx("frenzy", 2.62, { every = 20, duration = 13 }),
				fx("doubleFind", 0.403),
			},
			effectName = "Moon Phase",
		}
	),
	m(
		"starwell",
		"Starwell",
		9300000,
		"cosmic",
		"#1E3A6A",
		"stone",
		"Slate",
		"Drop a coin in and a star climbs back out.",
		{
			accent = "#FFE8A8",
			specialty = "luck",
			effects = {
				fx("frenzy", 2.622, { every = 20, duration = 13 }),
				fx("doubleFind", 0.404),
			},
			effectName = "Wishing Well",
		}
	),
	m(
		"twilightrift",
		"Twilight Rift",
		9400000,
		"cosmic",
		"#6A3A8A",
		"crystal",
		"Glass",
		"A gap between day and night you could almost squeeze through.",
		{
			accent = "#FFB86A",
			specialty = "ability",
			effects = {
				fx("frenzy", 2.623, { every = 20, duration = 13 }),
				fx("doubleFind", 0.404),
			},
			effectName = "Slip Between",
		}
	),
	m(
		"afterglow",
		"Afterglow",
		9500000,
		"cosmic",
		"#F08A5A",
		"crystal",
		"Glass",
		"The warm light a star leaves behind when it's gone.",
		{
			accent = "#FFE0A8",
			specialty = "power",
			effects = {
				fx("frenzy", 2.625, { every = 20, duration = 13 }),
				fx("doubleFind", 0.405),
			},
			effectName = "Fading Light",
		}
	),
	m(
		"auroraveil",
		"Aurora Veil",
		9700000,
		"cosmic",
		"#1E5A50",
		"crystal",
		"Glass",
		"The northern lights, folded up like a silk scarf.",
		{
			accent = "#8AFFB0",
			specialty = "luck",
			effects = {
				fx("frenzy", 2.628, { every = 20, duration = 13 }),
				fx("doubleFind", 0.405),
			},
			effectName = "Sky Curtain",
		}
	),
	m(
		"worldseam",
		"Worldseam",
		9800000,
		"cosmic",
		"#2A2A5A",
		"stone",
		"Slate",
		"Where two worlds were stitched together, a bit crooked.",
		{
			accent = "#8AE8FF",
			specialty = "control",
			effects = {
				fx("frenzy", 2.63, { every = 20, duration = 13 }),
				fx("doubleFind", 0.406),
			},
			effectName = "Between Worlds",
		}
	),
	m(
		"worldtree",
		"Worldtree Bark",
		9900000,
		"wood",
		"#7A5A34",
		"wood",
		"Wood",
		"Its branches hold up the worlds, and its leaves are pure gold.",
		{
			accent = "#FFD86A",
			specialty = "power",
			effects = {
				fx("revive", 2, { keep = 0.816 }),
				fx("wideWindow", 0.246),
			},
			effectName = "Root of Worlds",
		}
	),
	-- Divine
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
			effects = { fx("doubleFind", 0.4), fx("wideWindow", 0.3) },
			effectName = "Prism Coil",
		}
	),
	m(
		"templecedar",
		"Temple Cedar",
		10100000,
		"wood",
		"#A8603E",
		"wood",
		"Wood",
		"Fragrant beams that once held up a temple roof.",
		{
			specialty = "control",
			effects = {
				fx("revive", 2, { keep = 0.817 }),
				fx("wideWindow", 0.247),
			},
			effectName = "Temple Beam",
		}
	),
	m(
		"altargranite",
		"Altar Granite",
		10200000,
		"stone",
		"#8C7C84",
		"stone",
		"Granite",
		"Worn smooth by a thousand years of offerings.",
		{
			specialty = "control",
			effects = {
				fx("ironWill", 0.741),
				fx("wideWindow", 0.2),
			},
			effectName = "Offering",
		}
	),
	m(
		"bellbronze",
		"Bellbronze",
		10300000,
		"metal",
		"#B07A3E",
		"metal",
		"Metal",
		"Cast for a bell that rings above the clouds.",
		{
			specialty = "luck",
			effects = {
				fx("doubleFind", 0.485),
				fx("doubleTap", 1, { every = 4 }),
			},
			effectName = "Toll of Heaven",
		}
	),
	m(
		"dovedown",
		"Dove Down",
		10400000,
		"organic",
		"#D4D0DC",
		"wood",
		"Fabric",
		"Soft grey down from the temple doves. Coo.",
		{
			specialty = "power",
			effects = {
				fx("wideWindow", 0.384),
				fx("revive", 2, { keep = 0.836 }),
			},
			effectName = "Peace Dove",
		}
	),
	m(
		"sacredolive",
		"Sacred Olive",
		10500000,
		"wood",
		"#7A8A44",
		"wood",
		"Wood",
		"Cut from the grove where the gods made peace.",
		{
			accent = "#B8E070",
			specialty = "ability",
			effects = {
				fx("revive", 2, { keep = 0.821 }),
				fx("wideWindow", 0.248),
			},
			effectName = "Olive Branch",
		}
	),
	m(
		"templepillar",
		"Temple Pillar",
		10700000,
		"stone",
		"#E2D6BE",
		"stone",
		"Limestone",
		"A fluted column chipped from a temple in the sky.",
		{
			specialty = "power",
			effects = {
				fx("ironWill", 0.743),
				fx("wideWindow", 0.201),
			},
			effectName = "Pillar of Strength",
		}
	),
	m(
		"censerbrass",
		"Censer Brass",
		10800000,
		"metal",
		"#A88038",
		"metal",
		"Metal",
		"Swing it on its chains and the room smells holy.",
		{
			specialty = "power",
			effects = {
				fx("doubleFind", 0.487),
				fx("doubleTap", 1, { every = 4 }),
			},
			effectName = "Incense Cloud",
		}
	),
	m(
		"relicbone",
		"Relic Bone",
		10900000,
		"organic",
		"#E0CCA0",
		"stone",
		"Limestone",
		"An old saint's knucklebone. Knock politely.",
		{
			specialty = "control",
			effects = {
				fx("wideWindow", 0.386),
				fx("revive", 2, { keep = 0.84 }),
			},
			effectName = "Holy Relic",
		}
	),
	m(
		"nimbusstone",
		"Nimbus Stone",
		11000000,
		"elemental",
		"#BBC4DB",
		"stone",
		"Slate",
		"A rain cloud that decided to get serious.",
		{
			accent = "#F0F4FF",
			specialty = "luck",
			effects = {
				fx("frenzy", 2.649, { every = 20, duration = 13 }),
				fx("doubleTap", 1, { every = 4 }),
			},
			effectName = "Rain of Blessings",
		}
	),
	m(
		"cherubquartz",
		"Cherub Quartz",
		11200000,
		"gem",
		"#F4C4D0",
		"crystal",
		"Glass",
		"Rosy and round-cheeked, like a sleepy cherub.",
		{
			specialty = "ability",
			effects = {
				fx("doubleFind", 0.458),
				fx("wideWindow", 0.337),
			},
			effectName = "Cherub's Kiss",
		}
	),
	m(
		"skypine",
		"Skypine",
		11300000,
		"wood",
		"#6AA898",
		"wood",
		"Wood",
		"A pine so tall its top pokes through heaven's floor.",
		{
			specialty = "luck",
			effects = {
				fx("revive", 2, { keep = 0.826 }),
				fx("wideWindow", 0.249),
			},
			effectName = "Above the Clouds",
		}
	),
	m(
		"covenantslate",
		"Covenant Slate",
		11400000,
		"stone",
		"#3E6A6A",
		"stone",
		"Slate",
		"Rules carved by a very large, very patient finger.",
		{
			specialty = "ability",
			effects = {
				fx("ironWill", 0.746),
				fx("wideWindow", 0.203),
			},
			effectName = "Written in Stone",
		}
	),
	m(
		"domecopper",
		"Dome Copper",
		11600000,
		"metal",
		"#4FAE96",
		"metal",
		"CorrodedMetal",
		"Green copper from the dome of a sky cathedral.",
		{
			specialty = "control",
			effects = {
				fx("doubleFind", 0.491),
				fx("doubleTap", 1, { every = 4 }),
			},
			effectName = "Verdigris",
		}
	),
	m(
		"heraldconch",
		"Herald Conch",
		11700000,
		"organic",
		"#F0A4B4",
		"crystal",
		"Marble",
		"Blow into it and the sea gods come to listen.",
		{
			specialty = "ability",
			effects = {
				fx("wideWindow", 0.388),
				fx("revive", 2, { keep = 0.845 }),
			},
			effectName = "Sea Trumpet",
		}
	),
	m(
		"zephyrstone",
		"Zephyr Stone",
		11800000,
		"elemental",
		"#A8DCCC",
		"stone",
		"Slate",
		"The gentle west wind, carved into a curl of stone.",
		{
			specialty = "control",
			effects = {
				fx("frenzy", 2.66, { every = 20, duration = 13 }),
				fx("doubleTap", 1, { every = 4 }),
			},
			effectName = "West Wind",
		}
	),
	m(
		"vesperamethyst",
		"Vesper Amethyst",
		12000000,
		"gem",
		"#7A4AB8",
		"crystal",
		"Glass",
		"Purple as the sky when the evening bells ring.",
		{
			accent = "#FFE8C0",
			specialty = "power",
			effects = {
				fx("doubleFind", 0.461),
				fx("wideWindow", 0.339),
			},
			effectName = "Vesper Bell",
		}
	),
	m(
		"mannabark",
		"Manna Bark",
		12100000,
		"wood",
		"#C2AE84",
		"wood",
		"Wood",
		"Sweet white flakes fall out whenever you knock it.",
		{
			specialty = "control",
			effects = {
				fx("revive", 2, { keep = 0.832 }),
				fx("wideWindow", 0.251),
			},
			effectName = "Manna Shower",
		}
	),
	m(
		"shrinealabaster",
		"Shrine Alabaster",
		12200000,
		"stone",
		"#EADCC6",
		"stone",
		"Marble",
		"Soft, milky stone that sculptors save for angels.",
		{
			specialty = "luck",
			effects = {
				fx("ironWill", 0.749),
				fx("wideWindow", 0.204),
			},
			effectName = "Sculptor's Touch",
		}
	),
	m(
		"trumpetbrass",
		"Trumpet Brass",
		12400000,
		"metal",
		"#E0B03A",
		"metal",
		"Metal",
		"Hammered from the trumpets that announce the gods.",
		{
			specialty = "ability",
			effects = {
				fx("doubleFind", 0.494),
				fx("doubleTap", 1, { every = 4 }),
			},
			effectName = "Trumpet Call",
		}
	),
	m(
		"skysteedhide",
		"Skysteed Hide",
		12500000,
		"organic",
		"#C8CCD8",
		"wood",
		"Leather",
		"From a flying horse that sheds a lot in spring.",
		{
			specialty = "luck",
			effects = {
				fx("wideWindow", 0.39),
				fx("revive", 2, { keep = 0.849 }),
			},
			effectName = "Winged Gallop",
		}
	),
	m(
		"holysnow",
		"Holy Snow",
		12700000,
		"elemental",
		"#EEF0F6",
		"crystal",
		"Snow",
		"Snow from heaven. It falls upward if you let it.",
		{
			specialty = "ability",
			effects = {
				fx("frenzy", 2.671, { every = 20, duration = 14 }),
				fx("doubleTap", 1, { every = 4 }),
			},
			effectName = "Soft Landing",
		}
	),
	m(
		"edenjade",
		"Eden Jade",
		12800000,
		"gem",
		"#319A61",
		"crystal",
		"Glass",
		"Green as the lawns of paradise, and just as cool.",
		{
			specialty = "luck",
			effects = {
				fx("doubleFind", 0.464),
				fx("wideWindow", 0.34),
			},
			effectName = "Garden Path",
		}
	),
	m(
		"oasispalm",
		"Oasis Palm",
		13000000,
		"wood",
		"#C89858",
		"wood",
		"Wood",
		"Shade from a beach where the sun never sets.",
		{
			specialty = "power",
			effects = {
				fx("revive", 2, { keep = 0.838 }),
				fx("wideWindow", 0.253),
			},
			effectName = "Endless Summer",
		}
	),
	m(
		"skystairslate",
		"Skystair Slate",
		13100000,
		"stone",
		"#6E7C98",
		"stone",
		"Slate",
		"One step from the staircase that climbs to heaven.",
		{
			specialty = "power",
			effects = {
				fx("ironWill", 0.753),
				fx("wideWindow", 0.206),
			},
			effectName = "Endless Stair",
		}
	),
	m(
		"angelsilver",
		"Angelsilver",
		13300000,
		"metal",
		"#C8D2E4",
		"metal",
		"Metal",
		"Silver so pure it rings like an angel laughing.",
		{
			specialty = "power",
			effects = {
				fx("doubleFind", 0.498),
				fx("doubleTap", 1, { every = 4 }),
			},
			effectName = "Angel's Peal",
		}
	),
	m(
		"sunwheelbeetle",
		"Sunwheel Beetle",
		13400000,
		"organic",
		"#7A9A30",
		"stone",
		"Slate",
		"Shell of the beetle that rolls the sun across the sky.",
		{
			specialty = "control",
			effects = {
				fx("wideWindow", 0.392),
				fx("revive", 2, { keep = 0.855 }),
			},
			effectName = "Rolling Sun",
		}
	),
	m(
		"heavenhail",
		"Heaven Hail",
		13600000,
		"elemental",
		"#9CC0E4",
		"crystal",
		"Ice",
		"Hail the size of fists, thrown by a cross sky.",
		{
			accent = "#E8F6FF",
			specialty = "power",
			effects = {
				fx("frenzy", 2.682, { every = 20, duration = 14 }),
				fx("doubleTap", 1, { every = 4 }),
			},
			effectName = "Hailstorm",
		}
	),
	m(
		"wingwood",
		"Wingwood",
		13700000,
		"wood",
		"#E0D4BC",
		"wood",
		"Wood",
		"Pale wood with a grain like folded feathers.",
		{
			specialty = "control",
			effects = {
				fx("revive", 2, { keep = 0.842 }),
				fx("wideWindow", 0.254),
			},
			effectName = "Featherfall",
		}
	),
	m(
		"cloudmarble",
		"Cloudmarble",
		13900000,
		"stone",
		"#DFE2F1",
		"stone",
		"Marble",
		"Marble so soft-looking you want to nap on it.",
		{
			accent = "#F4F8FF",
			specialty = "control",
			effects = {
				fx("ironWill", 0.756),
				fx("wideWindow", 0.207),
			},
			effectName = "Cloud Nine",
		}
	),
	m(
		"aegisplate",
		"Aegis Plate",
		14000000,
		"metal",
		"#7A92C0",
		"metal",
		"Metal",
		"A shield so shiny that monsters trip on the glare.",
		{
			specialty = "luck",
			effects = {
				fx("doubleFind", 0.5),
				fx("doubleTap", 1, { every = 4 }),
			},
			effectName = "Aegis",
		}
	),
	m(
		"goldenfleece",
		"Golden Fleece",
		14200000,
		"organic",
		"#E4AE3E",
		"wood",
		"Fabric",
		"Heroes sailed across the world for this rug.",
		{
			specialty = "power",
			effects = {
				fx("wideWindow", 0.393),
				fx("revive", 2, { keep = 0.859 }),
			},
			effectName = "Hero's Quest",
		}
	),
	m(
		"starriversilt",
		"Star River Silt",
		14400000,
		"cosmic",
		"#3E4A9A",
		"stone",
		"Sand",
		"Silt from the river of stars that crosses the sky.",
		{
			accent = "#F0F0FF",
			specialty = "luck",
			effects = {
				fx("frenzy", 2.691, { every = 20, duration = 14 }),
				fx("doubleFind", 0.421),
			},
			effectName = "Stardrift",
		}
	),
	m(
		"lotuswood",
		"Lotuswood",
		14600000,
		"wood",
		"#F0C0CC",
		"wood",
		"Wood",
		"Floats on still water and blooms when you strike it.",
		{
			accent = "#FFE8A0",
			specialty = "ability",
			effects = {
				fx("revive", 2, { keep = 0.847 }),
				fx("wideWindow", 0.255),
			},
			effectName = "Lotus Bloom",
		}
	),
	m(
		"votivestone",
		"Votive Stone",
		14700000,
		"stone",
		"#6A5A50",
		"stone",
		"Slate",
		"Dotted with little candle flames that never blow out.",
		{
			accent = "#FFC060",
			specialty = "power",
			effects = {
				fx("ironWill", 0.758),
				fx("wideWindow", 0.208),
			},
			effectName = "Candlelight",
		}
	),
	m(
		"templeelectrum",
		"Temple Electrum",
		14900000,
		"metal",
		"#CEC27A",
		"metal",
		"Foil",
		"Half gold, half silver, minted for temple coins.",
		{
			accent = "#FFF6C0",
			specialty = "power",
			effects = {
				fx("doubleFind", 0.504),
				fx("doubleTap", 1, { every = 4 }),
			},
			effectName = "Tribute",
		}
	),
	m(
		"angeltear",
		"Angel Tear",
		15000000,
		"gem",
		"#A4D4F0",
		"crystal",
		"Glass",
		"Shed by an angel at a very happy wedding.",
		{
			accent = "#E8F8FF",
			specialty = "control",
			effects = {
				fx("doubleFind", 0.47),
				fx("wideWindow", 0.345),
			},
			effectName = "Tears of Joy",
		}
	),
	m(
		"edenloam",
		"Eden Loam",
		15300000,
		"elemental",
		"#6A4A2E",
		"stone",
		"Ground",
		"Garden soil from paradise. Plant a nail, get a tree.",
		{
			accent = "#FFE07A",
			specialty = "ability",
			effects = {
				fx("frenzy", 2.701, { every = 20, duration = 14 }),
				fx("doubleTap", 1, { every = 4 }),
			},
			effectName = "Fertile Ground",
		}
	),
	m(
		"whitehartantler",
		"Whitehart Antler",
		15400000,
		"organic",
		"#EDE0C8",
		"stone",
		"Limestone",
		"Dropped by the white stag that leads heroes home.",
		{
			specialty = "control",
			effects = {
				fx("wideWindow", 0.396),
				fx("revive", 2, { keep = 0.865 }),
			},
			effectName = "Hart's Leap",
		}
	),
	m(
		"omencomet",
		"Omen Comet",
		15600000,
		"cosmic",
		"#4AB0D0",
		"crystal",
		"Glass",
		"A comet the gods send when something big is coming.",
		{
			accent = "#E0FFFF",
			specialty = "ability",
			effects = {
				fx("frenzy", 2.704, { every = 20, duration = 14 }),
				fx("doubleFind", 0.425),
			},
			effectName = "Sign from Above",
		}
	),
	m(
		"lyrewood",
		"Lyrewood",
		15800000,
		"wood",
		"#8A78B4",
		"wood",
		"Wood",
		"Hum near it and it hums right back, in tune.",
		{
			accent = "#FFE8A0",
			specialty = "luck",
			effects = {
				fx("revive", 2, { keep = 0.853 }),
				fx("wideWindow", 0.257),
			},
			effectName = "Harp Song",
		}
	),
	m(
		"pearlgate",
		"Pearlgate",
		16000000,
		"stone",
		"#EEE2E8",
		"stone",
		"Marble",
		"Chipped off the pearly gate. Nobody noticed. Probably.",
		{
			accent = "#FFF4FA",
			specialty = "ability",
			effects = {
				fx("ironWill", 0.762),
				fx("wideWindow", 0.21),
			},
			effectName = "Pearly Gates",
		}
	),
	m(
		"angelplume",
		"Angel Plume",
		16200000,
		"organic",
		"#F2EADC",
		"wood",
		"Fabric",
		"One feather from an angel's wing. They grow back.",
		{
			accent = "#FFF0B8",
			specialty = "ability",
			effects = {
				fx("wideWindow", 0.397),
				fx("revive", 2, { keep = 0.868 }),
			},
			effectName = "On Angel Wings",
		}
	),
	m(
		"blessedice",
		"Blessed Ice",
		16300000,
		"elemental",
		"#B4E2F6",
		"crystal",
		"Ice",
		"Holy water, frozen solid and twice as blessed.",
		{
			accent = "#F0FCFF",
			specialty = "luck",
			effects = {
				fx("frenzy", 2.711, { every = 20, duration = 14 }),
				fx("doubleTap", 1, { every = 4 }),
			},
			effectName = "Purify",
		}
	),
	m(
		"cherubrosegold",
		"Cherub Rose Gold",
		16500000,
		"metal",
		"#E4A08E",
		"metal",
		"Foil",
		"Soft pink gold, warm as a cherub's cheek.",
		{
			accent = "#FFD0D8",
			specialty = "control",
			effects = {
				fx("doubleFind", 0.509),
				fx("doubleTap", 1, { every = 4 }),
			},
			effectName = "Cupid's Aim",
		}
	),
	m(
		"psalmopal",
		"Psalm Opal",
		16700000,
		"gem",
		"#8ED8C8",
		"crystal",
		"Glass",
		"Every colour in it sings a different verse.",
		{
			accent = "#C8FFF0",
			specialty = "luck",
			effects = {
				fx("doubleFind", 0.475),
				fx("wideWindow", 0.348),
			},
			effectName = "Rainbow Psalm",
		}
	),
	m(
		"elysiumdust",
		"Elysium Dust",
		17000000,
		"cosmic",
		"#B8D890",
		"stone",
		"Sand",
		"Dust from the fields where heroes rest forever.",
		{
			accent = "#FFF8C0",
			specialty = "power",
			effects = {
				fx("frenzy", 2.718, { every = 20, duration = 14 }),
				fx("doubleFind", 0.428),
			},
			effectName = "Blessed Fields",
		}
	),
	m(
		"nectarwood",
		"Nectarwood",
		17100000,
		"wood",
		"#DC9636",
		"wood",
		"Wood",
		"Drips the nectar the gods drink at breakfast.",
		{
			accent = "#FFD070",
			specialty = "control",
			effects = {
				fx("revive", 2, { keep = 0.859 }),
				fx("wideWindow", 0.259),
			},
			effectName = "Sweet Nectar",
		}
	),
	m(
		"prophetstone",
		"Prophet Stone",
		17300000,
		"stone",
		"#4E5C7C",
		"stone",
		"Slate",
		"It already knows where your nail will land.",
		{
			accent = "#FFE08A",
			specialty = "luck",
			effects = {
				fx("ironWill", 0.766),
				fx("wideWindow", 0.212),
			},
			effectName = "Prophecy",
		}
	),
	m(
		"angelhair",
		"Angel Hair",
		17500000,
		"organic",
		"#F0DA9A",
		"wood",
		"Fabric",
		"Not the pasta. Fine golden curls from an angel.",
		{
			specialty = "luck",
			effects = {
				fx("wideWindow", 0.4),
				fx("revive", 2, { keep = 0.874 }),
			},
			effectName = "Golden Locks",
		}
	),
	m(
		"skyriver",
		"Skyriver",
		17700000,
		"elemental",
		"#3A96DC",
		"crystal",
		"Glass",
		"Water from the river that flows across the sky.",
		{
			accent = "#C0F0FF",
			specialty = "control",
			effects = {
				fx("frenzy", 2.724, { every = 20, duration = 14 }),
				fx("doubleTap", 1, { every = 4 }),
			},
			effectName = "Heavenly Flood",
		}
	),
	m(
		"seraphsteel",
		"Seraph Steel",
		18000000,
		"metal",
		"#B4C0D6",
		"metal",
		"Metal",
		"Forged for the swords that guard the garden gate.",
		{
			accent = "#FFD080",
			specialty = "ability",
			effects = {
				fx("doubleFind", 0.513),
				fx("doubleTap", 1, { every = 4 }),
			},
			effectName = "Flaming Sword",
		}
	),
	m(
		"fountainberyl",
		"Fountain Beryl",
		18100000,
		"gem",
		"#38C4BA",
		"crystal",
		"Glass",
		"Fished from the fountain that keeps the gods young.",
		{
			accent = "#C0FFF8",
			specialty = "ability",
			effects = {
				fx("doubleFind", 0.478),
				fx("wideWindow", 0.351),
			},
			effectName = "Fountain of Youth",
		}
	),
	m(
		"rosemoon",
		"Rose Moon",
		18400000,
		"cosmic",
		"#F0C0D4",
		"crystal",
		"Glass",
		"A pink moon that only rises over paradise.",
		{
			accent = "#FFF0F8",
			specialty = "luck",
			effects = {
				fx("frenzy", 2.73, { every = 20, duration = 14 }),
				fx("doubleFind", 0.431),
			},
			effectName = "Honeymoon",
		}
	),
	m(
		"haloash",
		"Halo Ash",
		18600000,
		"wood",
		"#D8C8A6",
		"wood",
		"Wood",
		"Every knot in its grain wears a tiny halo.",
		{
			accent = "#FFF0B0",
			specialty = "power",
			effects = {
				fx("revive", 2, { keep = 0.866 }),
				fx("wideWindow", 0.261),
			},
			effectName = "Haloed",
		}
	),
	m(
		"sanctumstone",
		"Sanctum Stone",
		18800000,
		"stone",
		"#D6C49C",
		"stone",
		"Marble",
		"Nothing bad can happen while you stand on it.",
		{
			accent = "#FFE8A0",
			specialty = "power",
			effects = {
				fx("ironWill", 0.77),
				fx("wideWindow", 0.214),
			},
			effectName = "Sanctuary",
		}
	),
	m(
		"ambrosiacomb",
		"Ambrosia Comb",
		19000000,
		"organic",
		"#EEA42E",
		"crystal",
		"Glass",
		"Honey of the gods. One taste and you live forever.",
		{
			accent = "#FFE080",
			specialty = "control",
			effects = {
				fx("wideWindow", 0.402),
				fx("revive", 2, { keep = 0.88 }),
			},
			effectName = "Food of the Gods",
		}
	),
	m(
		"rainbowspan",
		"Rainbow Span",
		19200000,
		"elemental",
		"#B48AE0",
		"crystal",
		"Glass",
		"A slice of the bridge the gods walk home on.",
		{
			accent = "#FFE0F8",
			specialty = "ability",
			effects = {
				fx("frenzy", 2.737, { every = 20, duration = 14 }),
				fx("doubleTap", 1, { every = 4 }),
			},
			effectName = "Pot of Gold",
		}
	),
	m(
		"halogold",
		"Halo Gold",
		19400000,
		"metal",
		"#F0C03E",
		"metal",
		"Foil",
		"Melted down from halos that slipped off in the rain.",
		{
			accent = "#FFF4B0",
			specialty = "power",
			effects = {
				fx("doubleFind", 0.517),
				fx("doubleTap", 1, { every = 4 }),
			},
			effectName = "Ring of Light",
		}
	),
	m(
		"hymnalquartz",
		"Hymnal Quartz",
		19700000,
		"gem",
		"#C8B8EE",
		"crystal",
		"Glass",
		"Tap it and a hundred tiny voices sing along.",
		{
			accent = "#F0E8FF",
			specialty = "power",
			effects = {
				fx("doubleFind", 0.482),
				fx("wideWindow", 0.353),
			},
			effectName = "Hallelujah",
		}
	),
	m(
		"seventhheaven",
		"Seventh Heaven",
		20000000,
		"cosmic",
		"#8AA6EE",
		"stone",
		"Slate",
		"Seven skies up, and the view is worth the climb.",
		{
			accent = "#FFF0C0",
			specialty = "control",
			effects = {
				fx("frenzy", 2.744, { every = 20, duration = 14 }),
				fx("doubleFind", 0.435),
			},
			effectName = "Seventh Sky",
		}
	),
	m(
		"seraphmarble",
		"Seraph Marble",
		20100000,
		"stone",
		"#F0EAE0",
		"stone",
		"Marble",
		"White marble laced with gold, with tiny wings carved in.",
		{
			specialty = "control",
			effects = {
				fx("ironWill", 0.773),
				fx("wideWindow", 0.215),
			},
			effectName = "Seraph's Grace",
		}
	),
	m(
		"paradisesilk",
		"Paradise Silk",
		20400000,
		"organic",
		"#E88CB8",
		"wood",
		"Fabric",
		"Spun by silkworms that only eat paradise leaves.",
		{
			specialty = "power",
			effects = {
				fx("wideWindow", 0.404),
				fx("revive", 2, { keep = 0.885 }),
			},
			effectName = "Smooth Talker",
		}
	),
	m(
		"glorycloud",
		"Glory Cloud",
		20600000,
		"elemental",
		"#F2C88E",
		"stone",
		"SmoothPlastic",
		"A sunset cloud that came down for a closer look.",
		{
			accent = "#FFF0C0",
			specialty = "power",
			effects = {
				fx("frenzy", 2.748, { every = 20, duration = 14 }),
				fx("doubleTap", 1, { every = 4 }),
			},
			effectName = "Golden Hour",
		}
	),
	m(
		"heavensapphire",
		"Heaven Sapphire",
		20800000,
		"gem",
		"#3A76E6",
		"crystal",
		"Glass",
		"Cut from the very blue of the noon sky.",
		{
			accent = "#B8E0FF",
			specialty = "luck",
			effects = {
				fx("doubleFind", 0.484),
				fx("wideWindow", 0.355),
			},
			effectName = "Blue Heaven",
		}
	),
	m(
		"dawnstar",
		"Dawnstar",
		21000000,
		"cosmic",
		"#E8B4D4",
		"crystal",
		"Glass",
		"The morning star, always the last to leave the party.",
		{
			accent = "#FFF8E0",
			specialty = "luck",
			effects = {
				fx("frenzy", 2.751, { every = 20, duration = 14 }),
				fx("doubleFind", 0.437),
			},
			effectName = "Morning Herald",
		}
	),
	m(
		"gloryroot",
		"Gloryroot",
		21300000,
		"wood",
		"#7A5636",
		"wood",
		"Wood",
		"Roots that grow up toward heaven instead of down.",
		{
			accent = "#FFE07A",
			specialty = "control",
			effects = {
				fx("revive", 2, { keep = 0.877 }),
				fx("wideWindow", 0.264),
			},
			effectName = "Deep Roots",
		}
	),
	m(
		"reliquarystone",
		"Reliquary Stone",
		21600000,
		"stone",
		"#8A3044",
		"stone",
		"Slate",
		"Something very holy and very small sleeps inside.",
		{
			accent = "#FFB0C0",
			specialty = "power",
			effects = {
				fx("ironWill", 0.777),
				fx("wideWindow", 0.217),
			},
			effectName = "Keepsake",
		}
	),
	m(
		"godseyeagate",
		"Godseye Agate",
		21800000,
		"gem",
		"#2E7A8A",
		"crystal",
		"Glass",
		"An agate with an eye in it. It never blinks.",
		{
			accent = "#FFD060",
			specialty = "control",
			effects = {
				fx("doubleFind", 0.486),
				fx("wideWindow", 0.356),
			},
			effectName = "All-Seeing",
		}
	),
	m(
		"grailgold",
		"Grail Gold",
		22000000,
		"metal",
		"#E2A43A",
		"metal",
		"Foil",
		"Beaten from a cup that never runs dry.",
		{
			accent = "#FF6A7A",
			specialty = "luck",
			effects = {
				fx("doubleFind", 0.523),
				fx("doubleTap", 1, { every = 4 }),
			},
			effectName = "Bottomless Cup",
		}
	),
	m(
		"heavenpearl",
		"Heaven Pearl",
		22300000,
		"organic",
		"#F0E6F2",
		"crystal",
		"Marble",
		"Big as an egg and bright as a full moon.",
		{
			accent = "#FFF0FF",
			specialty = "control",
			effects = {
				fx("wideWindow", 0.407),
				fx("revive", 2, { keep = 0.891 }),
			},
			effectName = "Pearl of Wisdom",
		}
	),
	m(
		"zenithglass",
		"Zenith Glass",
		22600000,
		"cosmic",
		"#86CCEE",
		"crystal",
		"Glass",
		"From the very highest point of the sky.",
		{
			accent = "#FFFFFF",
			specialty = "ability",
			effects = {
				fx("frenzy", 2.763, { every = 20, duration = 14 }),
				fx("doubleFind", 0.44),
			},
			effectName = "Straight Up",
		}
	),
	m(
		"miraclediamond",
		"Miracle Diamond",
		22900000,
		"gem",
		"#E2EEFA",
		"crystal",
		"Glass",
		"Flawless, of course. It has been blessed twice.",
		{
			accent = "#FFFFFF",
			specialty = "luck",
			effects = {
				fx("doubleFind", 0.488),
				fx("wideWindow", 0.357),
			},
			effectName = "Small Miracle",
		}
	),
	m(
		"wrathcloud",
		"Wrathcloud",
		23000000,
		"elemental",
		"#5A4E9A",
		"stone",
		"Slate",
		"A storm cloud with a very short temper.",
		{
			accent = "#FFF0A0",
			specialty = "ability",
			effects = {
				fx("frenzy", 2.766, { every = 19, duration = 14 }),
				fx("doubleTap", 1, { every = 4 }),
			},
			effectName = "Wrath of the Sky",
		}
	),
	m(
		"edenwood",
		"Edenwood",
		23400000,
		"wood",
		"#6E9244",
		"wood",
		"Wood",
		"From the very first garden, and still growing.",
		{
			accent = "#FF8AA0",
			specialty = "ability",
			effects = {
				fx("revive", 2, { keep = 0.884 }),
				fx("wideWindow", 0.266),
			},
			effectName = "First Garden",
		}
	),
	m(
		"sunshrinestone",
		"Sunshrine Stone",
		23700000,
		"stone",
		"#E8B860",
		"stone",
		"Sandstone",
		"Warm as noon, every hour of the day.",
		{
			accent = "#FFF0A0",
			specialty = "ability",
			effects = {
				fx("ironWill", 0.781),
				fx("wideWindow", 0.219),
			},
			effectName = "High Noon",
		}
	),
	m(
		"daybreaktopaz",
		"Daybreak Topaz",
		24000000,
		"gem",
		"#F49A50",
		"crystal",
		"Glass",
		"Catches the first ray of every morning and keeps it.",
		{
			accent = "#FFE0A0",
			specialty = "ability",
			effects = {
				fx("doubleFind", 0.49),
				fx("wideWindow", 0.359),
			},
			effectName = "Rosy Fingers",
		}
	),
	m(
		"boltforgediron",
		"Boltforged Iron",
		24200000,
		"metal",
		"#4A5A8E",
		"metal",
		"Metal",
		"Forged from thunderbolts thrown down in a huff.",
		{
			accent = "#FFF080",
			specialty = "power",
			effects = {
				fx("doubleFind", 0.528),
				fx("doubleTap", 1, { every = 4 }),
			},
			effectName = "Thunderbolt",
		}
	),
	m(
		"paradiseplume",
		"Paradise Plume",
		24500000,
		"organic",
		"#E84A7A",
		"wood",
		"Fabric",
		"Tail feather of a bird that only lives in paradise.",
		{
			accent = "#FFD060",
			specialty = "ability",
			effects = {
				fx("wideWindow", 0.409),
				fx("revive", 2, { keep = 0.898 }),
			},
			effectName = "Grand Display",
		}
	),
	m(
		"halonebula",
		"Halo Nebula",
		24800000,
		"cosmic",
		"#DE78AE",
		"crystal",
		"Glass",
		"A nebula that curled itself into a perfect halo.",
		{
			accent = "#FFE0F0",
			specialty = "power",
			effects = {
				fx("frenzy", 2.778, { every = 19, duration = 14 }),
				fx("doubleFind", 0.443),
			},
			effectName = "Halo Effect",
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
				fx("frenzy", 2.5, { every = 25, duration = 12 }),
			},
			effectName = "Dragon's Resilience",
		}
	),
	m(
		"solidsunbeam",
		"Solid Sunbeam",
		25100000,
		"elemental",
		"#FFE07A",
		"crystal",
		"Neon",
		"A ray of sunshine, caught and left to set.",
		{
			accent = "#FFFDE0",
			specialty = "luck",
			effects = {
				fx("frenzy", 2.78, { every = 19, duration = 14 }),
				fx("doubleTap", 1, { every = 4 }),
			},
			effectName = "Ray of Hope",
		}
	),
	m(
		"goldenbough",
		"Golden Bough",
		25400000,
		"wood",
		"#C48A2C",
		"wood",
		"Wood",
		"One branch, golden apples, and very jealous gods.",
		{
			accent = "#FFE8A0",
			specialty = "luck",
			effects = {
				fx("revive", 2, { keep = 0.891 }),
				fx("wideWindow", 0.268),
			},
			effectName = "Golden Harvest",
		}
	),
	m(
		"thronestone",
		"Thronestone",
		25700000,
		"stone",
		"#5A3C80",
		"stone",
		"Slate",
		"Chipped from the seat of the king of the gods.",
		{
			accent = "#FFD86A",
			specialty = "luck",
			effects = {
				fx("ironWill", 0.785),
				fx("wideWindow", 0.22),
			},
			effectName = "Divine Right",
		}
	),
	m(
		"crownemerald",
		"Crown Emerald",
		26000000,
		"gem",
		"#22A862",
		"crystal",
		"Glass",
		"The big green one, right at the front of the crown.",
		{
			accent = "#A0FFC0",
			specialty = "power",
			effects = {
				fx("doubleFind", 0.493),
				fx("wideWindow", 0.361),
			},
			effectName = "Crown Jewel",
		}
	),
	m(
		"chariotgold",
		"Chariot Gold",
		26300000,
		"metal",
		"#E2782E",
		"metal",
		"Foil",
		"Pried off the chariot that drags the sun around.",
		{
			accent = "#FFE070",
			specialty = "control",
			effects = {
				fx("doubleFind", 0.532),
				fx("doubleTap", 1, { every = 4 }),
			},
			effectName = "Dawn Ride",
		}
	),
	m(
		"spheresong",
		"Spheresong",
		26600000,
		"cosmic",
		"#4A3C9E",
		"stone",
		"Slate",
		"Every little planet in it hums a different note.",
		{
			accent = "#FFD8A0",
			specialty = "luck",
			effects = {
				fx("frenzy", 2.789, { every = 19, duration = 14 }),
				fx("doubleFind", 0.446),
			},
			effectName = "Music of Spheres",
		}
	),
	m(
		"seraphflame",
		"Seraph Flame",
		27000000,
		"elemental",
		"#F0582A",
		"stone",
		"CrackedLava",
		"The fire that dances around the highest angels.",
		{
			accent = "#FFD060",
			specialty = "control",
			effects = {
				fx("frenzy", 2.792, { every = 19, duration = 14 }),
				fx("doubleTap", 1, { every = 4 }),
			},
			effectName = "Purifying Fire",
		}
	),
	m(
		"throneruby",
		"Throne Ruby",
		27200000,
		"gem",
		"#C61E3A",
		"crystal",
		"Glass",
		"Prised from the armrest of the highest throne.",
		{
			accent = "#FF8A90",
			specialty = "luck",
			effects = {
				fx("doubleFind", 0.495),
				fx("wideWindow", 0.362),
			},
			effectName = "Crimson Throne",
		}
	),
	m(
		"godforgeiron",
		"Godforge Iron",
		27500000,
		"metal",
		"#5E5050",
		"metal",
		"Metal",
		"Fresh off the anvil of the smith of the gods.",
		{
			accent = "#FF8A3A",
			specialty = "ability",
			effects = {
				fx("doubleFind", 0.535),
				fx("doubleTap", 1, { every = 4 }),
			},
			effectName = "Anvil of the Gods",
		}
	),
	m(
		"starcrown",
		"Starcrown",
		27800000,
		"cosmic",
		"#2A3A80",
		"stone",
		"Slate",
		"Twelve stars in a ring, fit for the queen of heaven.",
		{
			accent = "#FFE880",
			specialty = "control",
			effects = {
				fx("frenzy", 2.796, { every = 19, duration = 14 }),
				fx("doubleFind", 0.448),
			},
			effectName = "Twelve Stars",
		}
	),
	m(
		"godhearth",
		"Godhearth",
		28000000,
		"elemental",
		"#C4462A",
		"stone",
		"CrackedLava",
		"The gods' own hearth fire. It has never gone out.",
		{
			accent = "#FFB040",
			specialty = "ability",
			effects = {
				fx("frenzy", 2.797, { every = 19, duration = 14 }),
				fx("doubleTap", 1, { every = 4 }),
			},
			effectName = "Eternal Hearth",
		}
	),
	m(
		"ardentspinel",
		"Ardent Spinel",
		28500000,
		"gem",
		"#EE5A7C",
		"crystal",
		"Glass",
		"Burns pink-hot, like a seraph's blush.",
		{
			accent = "#FFB8C8",
			specialty = "control",
			effects = {
				fx("doubleFind", 0.497),
				fx("wideWindow", 0.364),
			},
			effectName = "Burning Heart",
		}
	),
	m(
		"empyreanore",
		"Empyrean Ore",
		28800000,
		"cosmic",
		"#D24A9A",
		"metal",
		"Metal",
		"Mined from heaven's top floor, where it is all fire.",
		{
			accent = "#FFE0A0",
			specialty = "luck",
			effects = {
				fx("frenzy", 2.802, { every = 19, duration = 14 }),
				fx("doubleFind", 0.45),
			},
			effectName = "Highest Heaven",
		}
	),
	m(
		"firmamentstone",
		"Firmament Stone",
		29000000,
		"cosmic",
		"#2C50A8",
		"stone",
		"Slate",
		"A chip off the blue dome that holds the stars up.",
		{
			accent = "#FFF4C8",
			specialty = "ability",
			effects = {
				fx("frenzy", 2.803, { every = 19, duration = 14 }),
				fx("doubleFind", 0.45),
			},
			effectName = "Vault of Heaven",
		}
	),
	m(
		"suncrown",
		"Suncrown",
		29500000,
		"cosmic",
		"#F89430",
		"crystal",
		"Foil",
		"The crown the sun wears to very formal occasions.",
		{
			accent = "#FFF0A0",
			specialty = "power",
			effects = {
				fx("frenzy", 2.806, { every = 19, duration = 14 }),
				fx("doubleFind", 0.451),
			},
			effectName = "Solar Crown",
		}
	),
	m(
		"choirnebula",
		"Choir Nebula",
		29800000,
		"cosmic",
		"#7448D4",
		"crystal",
		"Glass",
		"A whole choir of angels, singing in a star cloud.",
		{
			accent = "#FFD8F8",
			specialty = "luck",
			effects = {
				fx("frenzy", 2.807, { every = 19, duration = 14 }),
				fx("doubleFind", 0.451),
			},
			effectName = "Angel Chorus",
		}
	),
	-- Transcendent
	m(
		"bedrockzero",
		"Bedrock Zero",
		30000000,
		"stone",
		"#5C5650",
		"stone",
		"Basalt",
		"The bottom layer of everything. There's nothing under it.",
		{
			specialty = "power",
			effects = {
				fx("ironWill", 0.792),
				fx("wideWindow", 0.224),
			},
			effectName = "Rock Bottom",
		}
	),
	m(
		"clockringoak",
		"Clockring Oak",
		30500000,
		"wood",
		"#A0683C",
		"wood",
		"Wood",
		"Its growth rings tick, very quietly, like a clock.",
		{
			specialty = "control",
			effects = {
				fx("revive", 2, { keep = 0.905 }),
				fx("wideWindow", 0.272),
			},
			effectName = "Ring Count",
		}
	),
	m(
		"neverruststeel",
		"Neverrust Steel",
		31000000,
		"metal",
		"#9EA6B2",
		"metal",
		"DiamondPlate",
		"Left out in the rain for a billion years. Still shiny.",
		{
			specialty = "power",
			effects = {
				fx("doubleFind", 0.541),
				fx("doubleTap", 1, { every = 4 }),
			},
			effectName = "Never Rust",
		}
	),
	m(
		"axiomstone",
		"Axiom Stone",
		31300000,
		"stone",
		"#DBD0EB",
		"stone",
		"Limestone",
		"It's true because it is. Try arguing with it.",
		{
			specialty = "control",
			effects = {
				fx("ironWill", 0.795),
				fx("wideWindow", 0.225),
			},
			effectName = "Self-Evident",
		}
	),
	m(
		"chickenoregg",
		"Chicken or Egg",
		31700000,
		"organic",
		"#EAD9B5",
		"wood",
		"Fabric",
		"Which came first? Honestly, this hammer did.",
		{
			specialty = "luck",
			effects = {
				fx("wideWindow", 0.417),
				fx("revive", 2, { keep = 0.917 }),
			},
			effectName = "Which Came First",
		}
	),
	m(
		"pausedrain",
		"Paused Rain",
		32000000,
		"elemental",
		"#5E94C8",
		"crystal",
		"Glass",
		"Rain that stopped mid-fall and never got going again.",
		{
			accent = "#D0F2FF",
			specialty = "power",
			effects = {
				fx("frenzy", 2.819, { every = 19, duration = 14 }),
				fx("doubleTap", 1, { every = 4 }),
			},
			effectName = "Freeze Frame",
		}
	),
	m(
		"hindsightquartz",
		"Hindsight Quartz",
		32400000,
		"gem",
		"#C8B0E0",
		"crystal",
		"Glass",
		"Crystal clear, but only once you look back at it.",
		{
			specialty = "luck",
			effects = {
				fx("doubleFind", 0.503),
				fx("wideWindow", 0.367),
			},
			effectName = "Hindsight",
		}
	),
	m(
		"pendulumbronze",
		"Pendulum Bronze",
		33000000,
		"metal",
		"#A86A32",
		"metal",
		"Metal",
		"Swings back and forth forever, and is never once late.",
		{
			specialty = "luck",
			effects = {
				fx("doubleFind", 0.544),
				fx("doubleTap", 1, { every = 4 }),
			},
			effectName = "Pendulum Swing",
		}
	),
	m(
		"foreverwood",
		"Foreverwood",
		33200000,
		"wood",
		"#B5A68C",
		"wood",
		"Wood",
		"Always looks exactly like it did yesterday.",
		{
			specialty = "power",
			effects = {
				fx("revive", 2, { keep = 0.912 }),
				fx("wideWindow", 0.274),
			},
			effectName = "Deja Vu",
		}
	),
	m(
		"fateweaversilk",
		"Fateweaver Silk",
		33600000,
		"organic",
		"#D88AA0",
		"wood",
		"Fabric",
		"Silk spun by the ones who weave everybody's fate.",
		{
			specialty = "control",
			effects = {
				fx("wideWindow", 0.418),
				fx("revive", 2, { keep = 0.921 }),
			},
			effectName = "Thread of Fate",
		}
	),
	m(
		"entropyash",
		"Entropy Ash",
		34000000,
		"elemental",
		"#8C8890",
		"stone",
		"Ground",
		"The very last ash from the very last fire there will be.",
		{
			specialty = "ability",
			effects = {
				fx("frenzy", 2.828, { every = 19, duration = 14 }),
				fx("doubleTap", 1, { every = 4 }),
			},
			effectName = "Heat Death",
		}
	),
	m(
		"momentgarnet",
		"Moment Garnet",
		34400000,
		"gem",
		"#A82A40",
		"crystal",
		"Glass",
		"One single second, pressed into a deep red stone.",
		{
			specialty = "ability",
			effects = {
				fx("doubleFind", 0.505),
				fx("wideWindow", 0.369),
			},
			effectName = "Split Second",
		}
	),
	m(
		"blankslate",
		"Blank Slate",
		35000000,
		"stone",
		"#5E6E80",
		"stone",
		"Slate",
		"Wipe it clean and start the whole universe over.",
		{
			specialty = "power",
			effects = {
				fx("ironWill", 0.8),
				fx("wideWindow", 0.227),
			},
			effectName = "Fresh Start",
		}
	),
	m(
		"hourglassbamboo",
		"Hourglass Bamboo",
		35200000,
		"wood",
		"#D6BE6E",
		"wood",
		"Wood",
		"Every hollow cane is full of trickling sand.",
		{
			specialty = "control",
			effects = {
				fx("revive", 2, { keep = 0.917 }),
				fx("wideWindow", 0.276),
			},
			effectName = "Last Grain",
		}
	),
	m(
		"clockspringbrass",
		"Clockspring Brass",
		35700000,
		"metal",
		"#D0A040",
		"metal",
		"Metal",
		"Keep it wound, or the whole universe stops ticking.",
		{
			specialty = "power",
			effects = {
				fx("doubleFind", 0.548),
				fx("doubleTap", 1, { every = 4 }),
			},
			effectName = "Wind Up",
		}
	),
	m(
		"primevalmoss",
		"Primeval Moss",
		36000000,
		"organic",
		"#5A8A44",
		"wood",
		"LeafyGrass",
		"The first green thing that ever grew. Be gentle.",
		{
			specialty = "power",
			effects = {
				fx("wideWindow", 0.42),
				fx("revive", 2, { keep = 0.926 }),
			},
			effectName = "Slow and Steady",
		}
	),
	m(
		"strataofages",
		"Strata of Ages",
		36500000,
		"stone",
		"#C0784A",
		"stone",
		"Sandstone",
		"Every age of the world, stacked up in neat layers.",
		{
			specialty = "ability",
			effects = {
				fx("ironWill", 0.802),
				fx("wideWindow", 0.228),
			},
			effectName = "Every Era",
		}
	),
	m(
		"endlesstide",
		"Endless Tide",
		37000000,
		"elemental",
		"#2A8AA6",
		"crystal",
		"Glass",
		"The tide came in once and simply never went out.",
		{
			accent = "#8AF0FF",
			specialty = "luck",
			effects = {
				fx("frenzy", 2.842, { every = 19, duration = 14 }),
				fx("doubleTap", 1, { every = 4 }),
			},
			effectName = "High Tide",
		}
	),
	m(
		"fourfoldtimber",
		"Fourfold Timber",
		37400000,
		"wood",
		"#9A7AB8",
		"wood",
		"WoodPlanks",
		"Its grain runs four ways at once. Carpenters weep.",
		{
			specialty = "ability",
			effects = {
				fx("revive", 2, { keep = 0.922 }),
				fx("wideWindow", 0.277),
			},
			effectName = "Four Ways",
		}
	),
	m(
		"paradoxiron",
		"Paradox Iron",
		38000000,
		"metal",
		"#6A5A8A",
		"metal",
		"Metal",
		"Forged before it was ever mined. Don't ask how.",
		{
			specialty = "control",
			effects = {
				fx("doubleFind", 0.551),
				fx("doubleTap", 1, { every = 4 }),
			},
			effectName = "Cause and Effect",
		}
	),
	m(
		"multiversefoam",
		"Multiverse Foam",
		38300000,
		"cosmic",
		"#7AB8D8",
		"crystal",
		"Glass",
		"Every bubble is a whole universe. Try not to pop one.",
		{
			accent = "#E8F8FF",
			specialty = "control",
			effects = {
				fx("frenzy", 2.847, { every = 19, duration = 14 }),
				fx("doubleFind", 0.461),
			},
			effectName = "Bubble Universe",
		}
	),
	m(
		"ouroborosscale",
		"Ouroboros Scale",
		38800000,
		"organic",
		"#3E8A52",
		"stone",
		"Slate",
		"From a snake biting its own tail. It's been at it forever.",
		{
			specialty = "control",
			effects = {
				fx("wideWindow", 0.423),
				fx("revive", 2, { keep = 0.931 }),
			},
			effectName = "Full Circle",
		}
	),
	m(
		"paradoxpine",
		"Paradox Pine",
		39000000,
		"wood",
		"#3E7A4E",
		"wood",
		"Wood",
		"Grew from its own seed. Try not to think about it.",
		{
			specialty = "luck",
			effects = {
				fx("revive", 2, { keep = 0.925 }),
				fx("wideWindow", 0.278),
			},
			effectName = "Self Seeded",
		}
	),
	m(
		"echogranite",
		"Echo Granite",
		39700000,
		"stone",
		"#7E7A8A",
		"stone",
		"Granite",
		"Hit it once and you'll hear it a thousand times.",
		{
			accent = "#A8E0FF",
			specialty = "luck",
			effects = {
				fx("ironWill", 0.806),
				fx("wideWindow", 0.23),
			},
			effectName = "Echo Chamber",
		}
	),
	m(
		"mobiussteel",
		"Mobius Steel",
		40000000,
		"metal",
		"#7EA2C0",
		"metal",
		"Metal",
		"A loop of steel with only one side. Go on, check.",
		{
			specialty = "ability",
			effects = {
				fx("doubleFind", 0.554),
				fx("doubleTap", 1, { every = 4 }),
			},
			effectName = "One Side Only",
		}
	),
	m(
		"hourglasstopaz",
		"Hourglass Topaz",
		40700000,
		"gem",
		"#EE9E2E",
		"crystal",
		"Glass",
		"There's a tiny hourglass inside, and the sand runs uphill.",
		{
			accent = "#FFE8A8",
			specialty = "power",
			effects = {
				fx("doubleFind", 0.512),
				fx("wideWindow", 0.374),
			},
			effectName = "Sands of Time",
		}
	),
	m(
		"firstwind",
		"Firstwind",
		41000000,
		"elemental",
		"#A8E4D2",
		"crystal",
		"Glass",
		"The very first breeze that ever blew. Still going.",
		{
			accent = "#F0FFFA",
			specialty = "control",
			effects = {
				fx("frenzy", 2.858, { every = 19, duration = 14 }),
				fx("doubleTap", 1, { every = 4 }),
			},
			effectName = "First Breath",
		}
	),
	m(
		"primordialsoup",
		"Primordial Soup",
		41600000,
		"organic",
		"#8AB044",
		"crystal",
		"Glass",
		"Everything alive started here. It smells a bit funny.",
		{
			accent = "#E0FF8A",
			specialty = "ability",
			effects = {
				fx("wideWindow", 0.425),
				fx("revive", 2, { keep = 0.937 }),
			},
			effectName = "Spark of Life",
		}
	),
	m(
		"wormholestone",
		"Wormhole Stone",
		42000000,
		"cosmic",
		"#2E3E70",
		"stone",
		"Basalt",
		"Step in here and step out three galaxies over.",
		{
			accent = "#8AE8FF",
			specialty = "luck",
			effects = {
				fx("frenzy", 2.862, { every = 19, duration = 14 }),
				fx("doubleFind", 0.465),
			},
			effectName = "Shortcut",
		}
	),
	m(
		"timelessnautilus",
		"Timeless Nautilus",
		42600000,
		"organic",
		"#E6B48A",
		"crystal",
		"Marble",
		"Its spiral goes round and round and never ends.",
		{
			specialty = "luck",
			effects = {
				fx("wideWindow", 0.425),
				fx("revive", 2, { keep = 0.938 }),
			},
			effectName = "Golden Spiral",
		}
	),
	m(
		"lastsundial",
		"Last Sundial",
		43000000,
		"stone",
		"#C89A4A",
		"stone",
		"Sandstone",
		"Its shadow points straight at the end of time.",
		{
			accent = "#FFD86A",
			specialty = "power",
			effects = {
				fx("ironWill", 0.81),
				fx("wideWindow", 0.232),
			},
			effectName = "Long Shadow",
		}
	),
	m(
		"zeropointalloy",
		"Zero Point Alloy",
		43700000,
		"metal",
		"#5A8C9C",
		"metal",
		"Metal",
		"Metal so still that not one atom dares to wiggle.",
		{
			accent = "#C8F8FF",
			specialty = "power",
			effects = {
				fx("doubleFind", 0.558),
				fx("doubleTap", 1, { every = 3 }),
			},
			effectName = "Zero Point",
		}
	),
	m(
		"multiversemaple",
		"Multiverse Maple",
		44000000,
		"wood",
		"#C8582A",
		"wood",
		"Wood",
		"Every leaf on it fell in a different universe.",
		{
			specialty = "control",
			effects = {
				fx("revive", 2, { keep = 0.935 }),
				fx("wideWindow", 0.281),
			},
			effectName = "Every Autumn",
		}
	),
	m(
		"possibilityopal",
		"Possibility Opal",
		44700000,
		"gem",
		"#A6D8C8",
		"crystal",
		"Glass",
		"Tilt it and watch every future that could happen.",
		{
			accent = "#FFC8F0",
			specialty = "luck",
			effects = {
				fx("doubleFind", 0.516),
				fx("wideWindow", 0.377),
			},
			effectName = "Many Futures",
		}
	),
	m(
		"primalspark",
		"Primal Spark",
		45000000,
		"elemental",
		"#F0C43A",
		"stone",
		"Rock",
		"The very first spark, still fizzing after all this time.",
		{
			accent = "#FFF8A0",
			specialty = "ability",
			effects = {
				fx("frenzy", 2.873, { every = 19, duration = 14 }),
				fx("doubleTap", 1, { every = 3 }),
			},
			effectName = "Ignition",
		}
	),
	m(
		"worldcornerstone",
		"World Cornerstone",
		46000000,
		"stone",
		"#A8A098",
		"stone",
		"Cobblestone",
		"Pull this one out and everything falls down.",
		{
			specialty = "control",
			effects = {
				fx("ironWill", 0.813),
				fx("wideWindow", 0.233),
			},
			effectName = "Load Bearing",
		}
	),
	m(
		"chronomothwing",
		"Chronomoth Wing",
		46400000,
		"organic",
		"#A8D88A",
		"wood",
		"Fabric",
		"Each eyespot on its wings is a tiny ticking clock.",
		{
			accent = "#FFE8A0",
			specialty = "control",
			effects = {
				fx("wideWindow", 0.428),
				fx("revive", 2, { keep = 0.944 }),
			},
			effectName = "Time Flies",
		}
	),
	m(
		"infinitychain",
		"Infinity Chain",
		47000000,
		"metal",
		"#6A7AA0",
		"metal",
		"Metal",
		"Start counting the links. You'll never, ever finish.",
		{
			accent = "#A8E8FF",
			specialty = "luck",
			effects = {
				fx("doubleFind", 0.562),
				fx("doubleTap", 1, { every = 3 }),
			},
			effectName = "Endless Links",
		}
	),
	m(
		"hypercubegem",
		"Hypercube Gem",
		47500000,
		"gem",
		"#3AA8B8",
		"crystal",
		"Glass",
		"A cube with one more corner than it should have.",
		{
			accent = "#A8FFF8",
			specialty = "control",
			effects = {
				fx("doubleFind", 0.519),
				fx("wideWindow", 0.378),
			},
			effectName = "Fold Space",
		}
	),
	m(
		"missingtexture",
		"Missing Texture",
		48000000,
		"cosmic",
		"#C43AC4",
		"stone",
		"SmoothPlastic",
		"Reality forgot to load this one. Hit it anyway!",
		{
			accent = "#FF7AFF",
			specialty = "ability",
			effects = {
				fx("frenzy", 2.883, { every = 19, duration = 14 }),
				fx("doubleFind", 0.47),
			},
			effectName = "Not Found",
		}
	),
	m(
		"memorywood",
		"Memorywood",
		48600000,
		"wood",
		"#B07A8A",
		"wood",
		"Wood",
		"It remembers every nail that was ever driven into it.",
		{
			accent = "#FFC8E0",
			specialty = "power",
			effects = {
				fx("revive", 2, { keep = 0.943 }),
				fx("wideWindow", 0.283),
			},
			effectName = "Total Recall",
		}
	),
	m(
		"silencestone",
		"Silence Stone",
		49000000,
		"stone",
		"#6A8A9C",
		"stone",
		"Slate",
		"Hit it as hard as you like. You won't hear a thing.",
		{
			accent = "#D8ECFF",
			specialty = "power",
			effects = {
				fx("ironWill", 0.816),
				fx("wideWindow", 0.235),
			},
			effectName = "Hush",
		}
	),
	m(
		"stillfire",
		"Stillfire",
		50000000,
		"elemental",
		"#E8702A",
		"crystal",
		"Glass",
		"A fire that stopped flickering. It's still very hot.",
		{
			accent = "#FFC86A",
			specialty = "power",
			effects = {
				fx("frenzy", 2.89, { every = 19, duration = 14 }),
				fx("doubleTap", 1, { every = 3 }),
			},
			effectName = "Paused Blaze",
		}
	),
	m(
		"constantalloy",
		"Constant Alloy",
		50400000,
		"metal",
		"#B4B2C4",
		"metal",
		"Metal",
		"Like gravity and light speed, it simply never changes.",
		{
			specialty = "power",
			effects = {
				fx("doubleFind", 0.565),
				fx("doubleTap", 1, { every = 3 }),
			},
			effectName = "Fixed Point",
		}
	),
	m(
		"memorycoral",
		"Memory Coral",
		51000000,
		"organic",
		"#E8806A",
		"stone",
		"Pebble",
		"A reef that grew from old memories. Some are yours.",
		{
			specialty = "power",
			effects = {
				fx("wideWindow", 0.431),
				fx("revive", 2, { keep = 0.951 }),
			},
			effectName = "Fond Memory",
		}
	),
	m(
		"eternitysapphire",
		"Eternity Sapphire",
		51600000,
		"gem",
		"#2D4ACB",
		"crystal",
		"Glass",
		"Blue now, blue then, and blue forever after.",
		{
			accent = "#C8D8FF",
			specialty = "luck",
			effects = {
				fx("doubleFind", 0.522),
				fx("wideWindow", 0.381),
			},
			effectName = "Forever Blue",
		}
	),
	m(
		"eyeofthestorm",
		"Eye of the Storm",
		52000000,
		"elemental",
		"#5A6A8C",
		"stone",
		"Slate",
		"Dead calm in the middle, and every storm ever around it.",
		{
			accent = "#D0D8FF",
			specialty = "ability",
			effects = {
				fx("frenzy", 2.896, { every = 19, duration = 15 }),
				fx("doubleTap", 1, { every = 3 }),
			},
			effectName = "Calm Centre",
		}
	),
	m(
		"firsttick",
		"First Tick",
		53000000,
		"cosmic",
		"#E8D49A",
		"crystal",
		"Glass",
		"The very first tick of the very first clock.",
		{
			accent = "#FFF8E0",
			specialty = "power",
			effects = {
				fx("frenzy", 2.899, { every = 19, duration = 15 }),
				fx("doubleFind", 0.474),
			},
			effectName = "Countdown",
		}
	),
	m(
		"evermoreash",
		"Evermore Ash",
		53500000,
		"wood",
		"#CBB89B",
		"wood",
		"Wood",
		"Its leaves never fall, not even at the end of time.",
		{
			accent = "#FFE8A0",
			specialty = "control",
			effects = {
				fx("revive", 2, { keep = 0.95 }),
				fx("wideWindow", 0.286),
			},
			effectName = "Evermore",
		}
	),
	m(
		"fortuneemerald",
		"Fortune Emerald",
		54000000,
		"gem",
		"#2AB86A",
		"crystal",
		"Glass",
		"Rolled at odds so low that the dice gave up.",
		{
			accent = "#B8FFC8",
			specialty = "ability",
			effects = {
				fx("doubleFind", 0.524),
				fx("wideWindow", 0.382),
			},
			effectName = "Odds Defied",
		}
	),
	m(
		"truthstone",
		"Truthstone",
		55000000,
		"stone",
		"#CDE2EA",
		"stone",
		"Marble",
		"Nobody can tell a lie while holding it. Go on, try.",
		{
			accent = "#FFF0A8",
			specialty = "ability",
			effects = {
				fx("ironWill", 0.821),
				fx("wideWindow", 0.237),
			},
			effectName = "Honest Strike",
		}
	),
	m(
		"bottledlightning",
		"Bottled Lightning",
		55400000,
		"elemental",
		"#6070E8",
		"crystal",
		"Glass",
		"Lightning in a bottle. Whatever you do, don't shake it.",
		{
			accent = "#FFF39A",
			specialty = "luck",
			effects = {
				fx("frenzy", 2.906, { every = 19, duration = 15 }),
				fx("doubleTap", 1, { every = 3 }),
			},
			effectName = "Strike Twice",
		}
	),
	m(
		"multiversealloy",
		"Multiverse Alloy",
		56000000,
		"metal",
		"#B87A8A",
		"metal",
		"Metal",
		"Every metal from every world, poured into one bar.",
		{
			accent = "#FFB0E0",
			specialty = "control",
			effects = {
				fx("doubleFind", 0.571),
				fx("doubleTap", 1, { every = 3 }),
			},
			effectName = "All Metals",
		}
	),
	m(
		"everspore",
		"Everspore",
		57000000,
		"organic",
		"#7A5AA0",
		"wood",
		"Wood",
		"One big mushroom network that links every universe.",
		{
			accent = "#8AFFE0",
			specialty = "control",
			effects = {
				fx("wideWindow", 0.434),
				fx("revive", 2, { keep = 0.959 }),
			},
			effectName = "Network",
		}
	),
	m(
		"dimensionprism",
		"Dimension Prism",
		57400000,
		"gem",
		"#B8C8F0",
		"crystal",
		"Glass",
		"Shine a light through it and get one beam per world.",
		{
			accent = "#FFE0A8",
			specialty = "power",
			effects = {
				fx("doubleFind", 0.527),
				fx("wideWindow", 0.384),
			},
			effectName = "Split Worlds",
		}
	),
	m(
		"seedofseeds",
		"Seed of Seeds",
		58000000,
		"wood",
		"#6A8A3A",
		"wood",
		"Wood",
		"Every tree that ever grew started from this seed.",
		{
			accent = "#C8FF8A",
			specialty = "ability",
			effects = {
				fx("revive", 2, { keep = 0.957 }),
				fx("wideWindow", 0.287),
			},
			effectName = "First Sprout",
		}
	),
	m(
		"primordialclay",
		"Primordial Clay",
		59000000,
		"elemental",
		"#B8704A",
		"stone",
		"Ground",
		"Every world was first shaped out of this clay.",
		{
			specialty = "control",
			effects = {
				fx("frenzy", 2.916, { every = 19, duration = 15 }),
				fx("doubleTap", 1, { every = 3 }),
			},
			effectName = "Shape Anything",
		}
	),
	m(
		"clockheartgold",
		"Clockheart Gold",
		59500000,
		"metal",
		"#DAA840",
		"metal",
		"Foil",
		"The golden gear at the heart of time. Tick, tock.",
		{
			accent = "#FFF0A0",
			specialty = "ability",
			effects = {
				fx("doubleFind", 0.574),
				fx("doubleTap", 1, { every = 3 }),
			},
			effectName = "Clockwork Heart",
		}
	),
	m(
		"monolithofages",
		"Monolith of Ages",
		60000000,
		"stone",
		"#3D344B",
		"stone",
		"Basalt",
		"It turns up whenever something big is about to happen.",
		{
			accent = "#FFE8A0",
			specialty = "luck",
			effects = {
				fx("ironWill", 0.826),
				fx("wideWindow", 0.239),
			},
			effectName = "Dawn of Ages",
		}
	),
	m(
		"pocketuniverse",
		"Pocket Universe",
		61000000,
		"cosmic",
		"#3D2A7D",
		"crystal",
		"Glass",
		"A whole universe that fits in your pocket. Snugly.",
		{
			accent = "#FFC8F0",
			specialty = "luck",
			effects = {
				fx("frenzy", 2.921, { every = 19, duration = 15 }),
				fx("doubleFind", 0.48),
			},
			effectName = "Pocket Sized",
		}
	),
	m(
		"eyeofages",
		"Eye of Ages",
		62000000,
		"organic",
		"#3A8A8A",
		"stone",
		"Slate",
		"It has watched every moment ever, and isn't bored yet.",
		{
			accent = "#FFE070",
			specialty = "ability",
			effects = {
				fx("wideWindow", 0.436),
				fx("revive", 2, { keep = 0.965 }),
			},
			effectName = "Seen It All",
		}
	),
	m(
		"timestream",
		"Timestream",
		62400000,
		"elemental",
		"#48C8A0",
		"crystal",
		"Glass",
		"Dip your hand in and pull out last Thursday.",
		{
			accent = "#C8FFE8",
			specialty = "ability",
			effects = {
				fx("frenzy", 2.925, { every = 18, duration = 15 }),
				fx("doubleTap", 1, { every = 3 }),
			},
			effectName = "Go With the Flow",
		}
	),
	m(
		"wishingdiamond",
		"Wishing Diamond",
		63000000,
		"gem",
		"#F8D4E4",
		"crystal",
		"Glass",
		"Every wish ever made ended up in here somewhere.",
		{
			accent = "#FFF0F8",
			specialty = "luck",
			effects = {
				fx("doubleFind", 0.531),
				fx("wideWindow", 0.387),
			},
			effectName = "Make a Wish",
		}
	),
	m(
		"quantumcopper",
		"Quantum Copper",
		64000000,
		"metal",
		"#CB6841",
		"metal",
		"Metal",
		"Is it here or is it over there? Somehow, yes.",
		{
			accent = "#7AFFE8",
			specialty = "power",
			effects = {
				fx("doubleFind", 0.577),
				fx("doubleTap", 1, { every = 3 }),
			},
			effectName = "Superposition",
		}
	),
	m(
		"aeonsequoia",
		"Aeon Sequoia",
		65000000,
		"wood",
		"#A0482A",
		"wood",
		"Wood",
		"Older than the stars it first grew up under.",
		{
			accent = "#FFD86A",
			specialty = "luck",
			effects = {
				fx("revive", 2, { keep = 0.966 }),
				fx("wideWindow", 0.29),
			},
			effectName = "Deep Time",
		}
	),
	m(
		"spacetimefabric",
		"Spacetime Fabric",
		65500000,
		"cosmic",
		"#2A3A7A",
		"crystal",
		"Fabric",
		"Stretch it, fold it, poke a hole in it. Just don't rip it.",
		{
			accent = "#E8F0FF",
			specialty = "control",
			effects = {
				fx("frenzy", 2.933, { every = 18, duration = 15 }),
				fx("doubleFind", 0.483),
			},
			effectName = "Bend Spacetime",
		}
	),
	m(
		"undyingflame",
		"Undying Flame",
		66000000,
		"elemental",
		"#FF6A3A",
		"crystal",
		"CrackedLava",
		"Blow it out and it simply lights itself again.",
		{
			accent = "#FFD070",
			specialty = "power",
			effects = {
				fx("frenzy", 2.934, { every = 18, duration = 15 }),
				fx("doubleTap", 1, { every = 3 }),
			},
			effectName = "Rekindle",
		}
	),
	m(
		"aeonheart",
		"Aeon Heart",
		67000000,
		"organic",
		"#A83A4A",
		"wood",
		"Leather",
		"It beats once every thousand years. Wait for it...",
		{
			accent = "#FF7A9A",
			specialty = "luck",
			effects = {
				fx("wideWindow", 0.438),
				fx("revive", 2, { keep = 0.971 }),
			},
			effectName = "Heartbeat",
		}
	),
	m(
		"mirrorworldgem",
		"Mirrorworld Gem",
		68000000,
		"gem",
		"#A8B8C8",
		"crystal",
		"Glass",
		"Look closely: your reflection waves back a bit late.",
		{
			accent = "#E8F8FF",
			specialty = "control",
			effects = {
				fx("doubleFind", 0.534),
				fx("wideWindow", 0.389),
			},
			effectName = "Through the Glass",
		}
	),
	m(
		"nowsilver",
		"Nowsilver",
		69000000,
		"metal",
		"#C2CCD6",
		"metal",
		"Foil",
		"Liquid metal that only ever exists in the present.",
		{
			accent = "#E8F8FF",
			specialty = "luck",
			effects = {
				fx("doubleFind", 0.581),
				fx("doubleTap", 1, { every = 3 }),
			},
			effectName = "Right Now",
		}
	),
	m(
		"destinymarble",
		"Destiny Marble",
		69500000,
		"stone",
		"#E6C2CE",
		"stone",
		"Marble",
		"Its swirls spell out your future, if you squint.",
		{
			accent = "#FF8AAE",
			specialty = "power",
			effects = {
				fx("ironWill", 0.833),
				fx("wideWindow", 0.242),
			},
			effectName = "Foretold",
		}
	),
	m(
		"dawnscarab",
		"Dawn Scarab",
		70000000,
		"organic",
		"#2D8A6D",
		"stone",
		"Slate",
		"Rolls the sun up into the sky every single morning.",
		{
			specialty = "control",
			effects = {
				fx("wideWindow", 0.44),
				fx("revive", 2, { keep = 0.974 }),
			},
			effectName = "Roll the Sun",
		}
	),
	m(
		"twinworldstone",
		"Twinworld Stone",
		71000000,
		"cosmic",
		"#4AA8A8",
		"stone",
		"Slate",
		"It's in two places at once, and both of them are heavy.",
		{
			accent = "#E0FFF8",
			specialty = "luck",
			effects = {
				fx("frenzy", 2.945, { every = 18, duration = 15 }),
				fx("doubleFind", 0.486),
			},
			effectName = "Both Places",
		}
	),
	m(
		"everbranch",
		"Everbranch",
		72000000,
		"wood",
		"#6AA84A",
		"wood",
		"Wood",
		"One branch from every tree that could ever grow.",
		{
			accent = "#9AFFD0",
			specialty = "control",
			effects = {
				fx("revive", 2, { keep = 0.974 }),
				fx("wideWindow", 0.292),
			},
			effectName = "All Branches",
		}
	),
	m(
		"absolutezero",
		"Absolute Zero",
		73000000,
		"elemental",
		"#A8D8F0",
		"crystal",
		"Ice",
		"So cold even the atoms stopped for a little rest.",
		{
			accent = "#F0FCFF",
			specialty = "ability",
			effects = {
				fx("frenzy", 2.95, { every = 18, duration = 15 }),
				fx("doubleTap", 1, { every = 3 }),
			},
			effectName = "Total Stillness",
		}
	),
	m(
		"purethought",
		"Pure Thought",
		74000000,
		"gem",
		"#F0A8C8",
		"crystal",
		"Glass",
		"A thought so clear it set solid into crystal.",
		{
			accent = "#FFE0F0",
			specialty = "luck",
			effects = {
				fx("doubleFind", 0.537),
				fx("wideWindow", 0.391),
			},
			effectName = "Big Idea",
		}
	),
	m(
		"worldturtleshell",
		"Worldturtle Shell",
		75000000,
		"organic",
		"#6A8A5A",
		"stone",
		"Slate",
		"Carries a whole world on its back without complaining.",
		{
			specialty = "power",
			effects = {
				fx("wideWindow", 0.442),
				fx("revive", 2, { keep = 0.979 }),
			},
			effectName = "Carry the World",
		}
	),
	m(
		"fourthwall",
		"Fourth Wall",
		76000000,
		"stone",
		"#CABCA8",
		"stone",
		"Plaster",
		"Wait. Is it looking at you through the screen?",
		{
			accent = "#8AE8FF",
			specialty = "control",
			effects = {
				fx("ironWill", 0.837),
				fx("wideWindow", 0.244),
			},
			effectName = "Breaking Through",
		}
	),
	m(
		"timelineknot",
		"Timeline Knot",
		76500000,
		"cosmic",
		"#8A5AC8",
		"crystal",
		"Glass",
		"Every timeline, tied up in one big knot. Good luck.",
		{
			accent = "#FFE0C0",
			specialty = "ability",
			effects = {
				fx("frenzy", 2.957, { every = 18, duration = 15 }),
				fx("doubleFind", 0.489),
			},
			effectName = "Tangled Times",
		}
	),
	m(
		"crossroadsoak",
		"Crossroads Oak",
		77000000,
		"wood",
		"#906A50",
		"wood",
		"Wood",
		"Each branch splits off at a choice you almost made.",
		{
			accent = "#A8E8FF",
			specialty = "power",
			effects = {
				fx("revive", 2, { keep = 0.979 }),
				fx("wideWindow", 0.294),
			},
			effectName = "Other Path",
		}
	),
	m(
		"worldcoremagma",
		"Worldcore Magma",
		78000000,
		"elemental",
		"#E8501A",
		"stone",
		"CrackedLava",
		"The molten heart of every world, all at once.",
		{
			accent = "#FFA040",
			specialty = "luck",
			effects = {
				fx("frenzy", 2.96, { every = 18, duration = 15 }),
				fx("doubleTap", 1, { every = 3 }),
			},
			effectName = "Core Meltdown",
		}
	),
	m(
		"kaleidoscopegem",
		"Kaleidoscope Gem",
		79000000,
		"gem",
		"#9A4AE0",
		"crystal",
		"Glass",
		"Turn it once and the whole world rearranges.",
		{
			accent = "#FFD8A0",
			specialty = "ability",
			effects = {
				fx("doubleFind", 0.54),
				fx("wideWindow", 0.393),
			},
			effectName = "Turn the Dial",
		}
	),
	m(
		"paradoxgeode",
		"Paradox Geode",
		80000000,
		"stone",
		"#6D5A7D",
		"stone",
		"Rock",
		"Somehow it holds far more inside than outside.",
		{
			accent = "#FF9AE0",
			specialty = "power",
			effects = {
				fx("ironWill", 0.839),
				fx("wideWindow", 0.245),
			},
			effectName = "Bigger Inside",
		}
	),
	m(
		"hyperspaceglass",
		"Hyperspace Glass",
		81000000,
		"cosmic",
		"#4A7AE8",
		"crystal",
		"Glass",
		"Look through it and the stars rush right past you.",
		{
			accent = "#E0F4FF",
			specialty = "power",
			effects = {
				fx("frenzy", 2.966, { every = 18, duration = 15 }),
				fx("doubleFind", 0.491),
			},
			effectName = "Light Speed",
		}
	),
	m(
		"omnigem",
		"Omnigem",
		82000000,
		"gem",
		"#E83A8A",
		"crystal",
		"Glass",
		"Every gemstone ever, squeezed into one stubborn rock.",
		{
			accent = "#FFB0E8",
			specialty = "power",
			effects = {
				fx("doubleFind", 0.542),
				fx("wideWindow", 0.394),
			},
			effectName = "All at Once",
		}
	),
	m(
		"infinitebanyan",
		"Infinite Banyan",
		83000000,
		"wood",
		"#7D5A3D",
		"wood",
		"Wood",
		"Its roots go down forever. Someone checked.",
		{
			accent = "#FFD86A",
			specialty = "control",
			effects = {
				fx("revive", 2, { keep = 0.985 }),
				fx("wideWindow", 0.296),
			},
			effectName = "Bottomless Roots",
		}
	),
	m(
		"singularityseed",
		"Singularity Seed",
		84000000,
		"cosmic",
		"#4A1E4A",
		"crystal",
		"Basalt",
		"Everything that will ever exist, squeezed into a seed.",
		{
			accent = "#FFB0E0",
			specialty = "luck",
			effects = {
				fx("frenzy", 2.972, { every = 18, duration = 15 }),
				fx("doubleFind", 0.493),
			},
			effectName = "Unfold",
		}
	),
	m(
		"primordialruby",
		"Primordial Ruby",
		85000000,
		"gem",
		"#E03050",
		"crystal",
		"Glass",
		"Before this, nothing in the whole universe was red.",
		{
			accent = "#FFA080",
			specialty = "luck",
			effects = {
				fx("doubleFind", 0.543),
				fx("wideWindow", 0.395),
			},
			effectName = "First Colour",
		}
	),
	m(
		"worldsedge",
		"World's Edge",
		86000000,
		"cosmic",
		"#5A7A9A",
		"stone",
		"Slate",
		"The last bit of universe before there isn't any.",
		{
			accent = "#FFE8A0",
			specialty = "control",
			effects = {
				fx("frenzy", 2.976, { every = 18, duration = 15 }),
				fx("doubleFind", 0.494),
			},
			effectName = "Off the Map",
		}
	),
	m(
		"omegaplatinum",
		"Omega Platinum",
		87000000,
		"metal",
		"#D8D0C0",
		"metal",
		"Metal",
		"Forged in the last fire at the end of everything.",
		{
			accent = "#FFC08A",
			specialty = "power",
			effects = {
				fx("doubleFind", 0.593),
				fx("doubleTap", 1, { every = 3 }),
			},
			effectName = "Final Forge",
		}
	),
	m(
		"bigbangember",
		"Big Bang Ember",
		88000000,
		"elemental",
		"#FF8A3A",
		"crystal",
		"CrackedLava",
		"The last little ember of the Big Bang. Still warm.",
		{
			accent = "#FFE0A0",
			specialty = "control",
			effects = {
				fx("frenzy", 2.98, { every = 18, duration = 15 }),
				fx("doubleTap", 1, { every = 3 }),
			},
			effectName = "Expansion",
		}
	),
	m(
		"tabletoflaws",
		"Tablet of Laws",
		89000000,
		"stone",
		"#4A6A6A",
		"stone",
		"Slate",
		"The rules of the universe, carved in stone. No erasing.",
		{
			accent = "#8AF0E8",
			specialty = "ability",
			effects = {
				fx("ironWill", 0.844),
				fx("wideWindow", 0.247),
			},
			effectName = "Laws of Physics",
		}
	),
	m(
		"worldegg",
		"World Egg",
		90000000,
		"organic",
		"#F2C66A",
		"crystal",
		"Marble",
		"The whole universe hatched out of this. Mind the yolk!",
		{
			accent = "#FFF0B0",
			specialty = "control",
			effects = {
				fx("wideWindow", 0.447),
				fx("revive", 2, { keep = 0.992 }),
			},
			effectName = "Hatching",
		}
	),
	m(
		"firstgold",
		"Firstgold",
		91000000,
		"metal",
		"#F0B040",
		"metal",
		"Foil",
		"The very first gold, older than any star.",
		{
			accent = "#FFF0B0",
			specialty = "control",
			effects = {
				fx("doubleFind", 0.595),
				fx("doubleTap", 1, { every = 3 }),
			},
			effectName = "Primordial Gold",
		}
	),
	m(
		"idealdiamond",
		"Ideal Diamond",
		93000000,
		"gem",
		"#D8F0F8",
		"crystal",
		"Glass",
		"The idea of a diamond, from before diamonds existed.",
		{
			accent = "#F0F8FF",
			specialty = "control",
			effects = {
				fx("doubleFind", 0.547),
				fx("wideWindow", 0.398),
			},
			effectName = "Platonic Form",
		}
	),
	m(
		"lasttreeleft",
		"Last Tree Left",
		94000000,
		"wood",
		"#4A7A5A",
		"wood",
		"Wood",
		"The last tree left at the end of time. Still growing.",
		{
			accent = "#FFE88A",
			specialty = "ability",
			effects = {
				fx("revive", 2, { keep = 0.995 }),
				fx("wideWindow", 0.299),
			},
			effectName = "Still Growing",
		}
	),
	m(
		"pureluck",
		"Pure Luck",
		95000000,
		"cosmic",
		"#3ACB6A",
		"crystal",
		"Glass",
		"You didn't roll this one. It rolled you.",
		{
			accent = "#FFE070",
			specialty = "luck",
			effects = {
				fx("frenzy", 2.992, { every = 18, duration = 15 }),
				fx("doubleFind", 0.498),
			},
			effectName = "Jackpot",
		}
	),
	m(
		"everythingstone",
		"Everything Stone",
		96000000,
		"cosmic",
		"#6A5AE0",
		"stone",
		"Slate",
		"A little bit of everything, including this hammer.",
		{
			accent = "#FFD8A8",
			specialty = "ability",
			effects = {
				fx("frenzy", 2.993, { every = 18, duration = 15 }),
				fx("doubleFind", 0.498),
			},
			effectName = "All of It",
		}
	),
	m(
		"infinitum",
		"Infinitum",
		97000000,
		"cosmic",
		"#E8A8E8",
		"crystal",
		"Glass",
		"Every colour there is, and a few that aren't.",
		{
			accent = "#FFF4B0",
			specialty = "power",
			effects = {
				fx("frenzy", 2.995, { every = 18, duration = 15 }),
				fx("doubleFind", 0.499),
			},
			effectName = "Without End",
		}
	),
	m(
		"omniverseheart",
		"Omniverse Heart",
		98000000,
		"cosmic",
		"#E04A7A",
		"crystal",
		"Glass",
		"Every universe there is beats in time with this one.",
		{
			accent = "#FFE0F0",
			specialty = "luck",
			effects = {
				fx("frenzy", 2.997, { every = 18, duration = 15 }),
				fx("doubleFind", 0.499),
			},
			effectName = "All Worlds",
		}
	),
	m(
		"originpoint",
		"Origin Point",
		99000000,
		"cosmic",
		"#F8D890",
		"crystal",
		"Marble",
		"Right here is where everything started. Mind the step.",
		{
			accent = "#FFF8E8",
			specialty = "control",
			effects = {
				fx("frenzy", 2.998, { every = 18, duration = 15 }),
				fx("doubleFind", 0.5),
			},
			effectName = "Big Beginning",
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
				fx("frenzy", 3, { every = 20, duration = 15 }),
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
--   luck       = Config.hammerLuck(chance)          (1 = no bonus)
--   comboGain  = HAMMER_COMBO_GAIN * log10(chance)   (fraction)
---------------------------------------------------------------------------
Config.STARTER_HAMMER = "rusty"
Config.HAMMER_POWER = 10
Config.HAMMER_POWER_EXP = 0.72
-- A hammer's luck is innate, from how rare it is (there's no climb as you
-- break more). Since anything as rare as 1 in X comes up with chance
-- luck / X, a 1-in-X hammer finds a material as rare as itself about every
-- HAMMER_LUCK_NAILS * d ^ HAMMER_LUCK_EXP * HAMMER_LUCK_GROWTH ^ (d - 1)
-- nails, d = log10(X) (at least 1): 8 at 1 in 10, 30 at 1 in 100, 75 at
-- 1,000, 164 at 10,000, 329 at 100,000, 622 at 1,000,000, 1,123 at 10
-- million and 1,957 at 100 million. The rarer the hammer, the longer
-- the climb to the next: ten times rarer than itself takes ten times
-- that many nails. Materials commoner than a hammer's luck stop coming
-- up with it (equip a lesser one for those).
Config.HAMMER_LUCK_NAILS = 8
Config.HAMMER_LUCK_EXP = 1.3
Config.HAMMER_LUCK_GROWTH = 1.5

-- A 1-in-`chance` material's luck (above): 1 for anything commoner than
-- HAMMER_LUCK_NAILS.
function Config.hammerLuck(chance: number): number
	local c = math.max(1, chance)
	local d = math.max(math.log10(c), 1)
	local nails = Config.HAMMER_LUCK_NAILS
		* d ^ Config.HAMMER_LUCK_EXP
		* Config.HAMMER_LUCK_GROWTH ^ (d - 1)
	return math.max(1, c / nails)
end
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
--   metal          Gilded        a 2% + 2% a decade chance a break's material comes twice
--   gem, cosmic    Gilded        a 2% + 1.5% a decade chance a break's material comes twice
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
		return fx("doubleFind", round3(0.02 + 0.02 * d))
	elseif family == "elemental" then
		return fx("doubleTap", 1, { every = math.max(8, math.floor(14 - 2 * d + 0.5)) })
	end
	return fx("doubleFind", round3(0.02 + 0.015 * d))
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
	-- The first 200 take their family's cycle in turn; the ones added after
	-- them (tools/add_materials.py) say theirs, so adding them moved none of
	-- the first 200's.
	local nth = familyCount[spec.family] or 0
	if not spec.specialty then
		nth += 1
		familyCount[spec.family] = nth
	end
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
			luck = math.max(1, round2(Config.hammerLuck(spec.chance))),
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

-- A built hammer's control (its handle's, Logic/Parts) widens the windows
-- by less: a tenth for every tenfold of the power its material would
-- strike with, so a handle as rare as the nail never quite makes up for
-- the nail's own tightening (WINDOW_PER_DECADE), at most CONTROL_MAX with
-- a mutation:
--   control = 1 + CONTROL_SCALE * log10(1 + power / 10)
-- (1 in 100: x1.15, 1 in 10,000: x1.29, 1 in a million: x1.43, 1 in 100
-- million x1.58).
Config.CONTROL_SCALE = 0.1
Config.CONTROL_MAX = 1.6

---------------------------------------------------------------------------
-- Money: every material broken pays coins, rarer ones more:
--   coins = COIN_BASE * chance ^ COIN_EXP, rounded
-- (1 in 2: 13, 1 in 100: 63, 1 in 10,000: 398, 1 in a million: 2,512, 1 in
-- 100 million: 15,849). The 2x Money pass and Midas potions multiply it.
---------------------------------------------------------------------------
Config.COIN_BASE = 10
Config.COIN_EXP = 0.4

---------------------------------------------------------------------------
-- Potions (Logic/Potions). Six tiers, commonest first. A tier's `weight` is
-- how often the market stocks a potion of it, `stock` how many of each
-- such offer one player may buy in a rotation, `price` its coins (times
-- its kind's `cost`).
---------------------------------------------------------------------------
Config.POTION_TIERS = {
	{ id = "Common", order = 1, weight = 40, stock = 10, price = 150, color = "#D9CFC4" },
	{ id = "Uncommon", order = 2, weight = 27, stock = 6, price = 600, color = "#7FDB6A" },
	{ id = "Rare", order = 3, weight = 17, stock = 4, price = 2500, color = "#5FB0FF" },
	{ id = "Epic", order = 4, weight = 10, stock = 2, price = 10000, color = "#C084FF" },
	{ id = "Legendary", order = 5, weight = 4.5, stock = 1, price = 40000, color = "#FFC23D" },
	{ id = "Mythic", order = 6, weight = 1.5, stock = 1, price = 150000, color = "#FF5E7E" },
} :: { Types.PotionTierDef }

-- What each kind of potion does, and at each tier it comes in, how strong
-- ({ strength, minutes }; for Fortune { share, materials }, for Instant
-- Drive { nails }). Timed kinds work for their minutes from when drunk;
-- Fortune and Instant Drive work at once.
--   luck       luck times strength
--   power      the head's power times strength
--   control    the timing windows times strength
--   midas      coins from breaks times strength
--   haste      the hammer sways (and AUTO strikes) strength times as fast
--   mutagen    every mutation strength times as likely
--   twin       a strength chance that each break's material comes twice
--   steady     no nail snaps, however crooked or glancing the hits
--   overdrive  AUTO hammers materials up to strength times as rare
--   sledge     every AUTO strike drives its nail home in one
--   fortune    the next `materials` materials are rarer than your
--              socket's, a `share` of the time (Logic/Potions.fortuneLuck)
--   instant    drives the nail on the bench (and the next ones) home now
Config.POTION_KINDS = {
	{
		id = "luck",
		name = "Luck",
		icon = "clover",
		color = "#5FD16B",
		cost = 1,
		tiers = { { 1.25, 3 }, { 1.5, 4 }, { 2, 5 }, { 3, 6 }, { 5, 8 }, { 8, 10 } },
	},
	{
		id = "power",
		name = "Power",
		icon = "hammer",
		color = "#FF7A45",
		cost = 1,
		tiers = { { 1.25, 3 }, { 1.5, 4 }, { 2, 5 }, { 3, 6 }, { 4, 8 }, { 6, 10 } },
	},
	{
		id = "control",
		name = "Control",
		icon = "crosshair",
		color = "#5AA8FF",
		cost = 1,
		tiers = { { 1.1, 3 }, { 1.15, 4 }, { 1.2, 5 }, { 1.3, 6 }, { 1.4, 8 }, { 1.5, 10 } },
	},
	{
		id = "midas",
		name = "Midas",
		icon = "coin",
		color = "#FFD34D",
		cost = 1.25,
		tiers = { nil, { 1.5, 4 }, { 2, 5 }, { 3, 6 }, { 4, 8 }, { 5, 10 } },
	},
	{
		id = "haste",
		name = "Haste",
		icon = "spark4",
		color = "#7FE8D8",
		cost = 1.25,
		tiers = { nil, nil, { 1.15, 3 }, { 1.25, 4 }, { 1.35, 5 }, { 1.5, 6 } },
	},
	{
		id = "mutagen",
		name = "Mutagen",
		icon = "star",
		color = "#C77DFF",
		cost = 1.25,
		tiers = { nil, nil, { 2, 3 }, { 3, 4 }, { 5, 5 }, { 8, 6 } },
	},
	{
		id = "twin",
		name = "Twin Finds",
		icon = "cubes",
		color = "#FFB347",
		cost = 1.5,
		tiers = { nil, nil, nil, { 0.25, 4 }, { 0.5, 5 }, { 1, 6 } },
	},
	{
		id = "steady",
		name = "Steady Hand",
		icon = "nail",
		color = "#B6A6AA",
		cost = 1.5,
		tiers = { nil, nil, nil, { 1, 2 }, { 1, 3 }, { 1, 5 } },
	},
	{
		id = "overdrive",
		name = "Overdrive",
		icon = "spark4",
		color = "#FF4D6D",
		cost = 1.5,
		tiers = { nil, nil, nil, { 2, 4 }, { 2, 6 }, { 4, 6 } },
	},
	{
		id = "sledge",
		name = "Sledge",
		icon = "hammer",
		color = "#FF8A3A",
		cost = 2,
		tiers = { nil, nil, nil, nil, { 1, 2 }, { 1, 4 } },
	},
	{
		id = "fortune",
		name = "Fortune",
		icon = "clover",
		color = "#FFE27A",
		cost = 2,
		tiers = { nil, nil, nil, nil, { 0.95, 1 }, { 0.97, 3 } },
	},
	{
		id = "instant",
		name = "Instant Drive",
		icon = "nail",
		color = "#FFFFFF",
		cost = 2,
		tiers = { nil, nil, nil, nil, { 1 }, { 3 } },
	},
	-- Only from the Daily Wheel (Config.WHEEL), never in the market or a
	-- pack (`wheelOnly`):
	--   blessing   the final luck (everything else's luck together) times
	--              strength. Its time runs on while you're away too
	--              (`realTime`): a Mythic one is a day's luck.
	--   elixir     luck and power both times strength, over the potions of
	--              those kinds (it stacks with them)
	{
		id = "blessing",
		name = "Blessing",
		icon = "clover",
		color = "#FFE38A",
		cost = 3,
		wheelOnly = true,
		realTime = true,
		tiers = { nil, nil, nil, nil, { 1.1, 120 }, { 1.2, 1440 } },
	},
	{
		id = "elixir",
		name = "Elixir",
		icon = "star",
		color = "#FF8FD8",
		cost = 3,
		wheelOnly = true,
		tiers = { nil, nil, nil, nil, { 2, 15 } },
	},
} :: { Types.PotionKindDef }

-- Every potion, one per kind and tier it comes in: "luck3" is a Rare Luck
-- Potion.
Config.POTIONS = {} :: { Types.PotionDef }
for _, kind in Config.POTION_KINDS do
	for order = 1, #Config.POTION_TIERS do
		local spec = kind.tiers[order]
		if spec then
			local tier = Config.POTION_TIERS[order]
			table.insert(Config.POTIONS, {
				id = `{kind.id}{order}`,
				kind = kind.id,
				tier = order,
				name = `{tier.id} {kind.name} Potion`,
				strength = spec[1],
				minutes = spec[2] or 0,
				price = math.floor(tier.price * kind.cost + 0.5),
			})
		end
	end
end
-- the kinds that work at once rather than for a while
Config.POTION_AT_ONCE = { fortune = true, instant = true } :: { [string]: boolean }
-- a timed potion's time runs up to this many minutes when topped up (or
-- twice its own, for one longer than half of that: a Blessing)
Config.POTION_MAX_MINUTES = 60

---------------------------------------------------------------------------
-- The market (Logic/Market): the same offers in every server, a fresh set
-- every ROTATION seconds, each a potion of a tier drawn by its weight.
---------------------------------------------------------------------------
Config.MARKET = { rotation = 600, slots = 6, seed = 7331 }

---------------------------------------------------------------------------
-- Robux. Every id below is 0 until the product or pass is made on Roblox
-- (Creator Dashboard: Monetization); with 0 the buy buttons say so outside
-- Studio, and in Studio they grant at once for testing (Systems/Shop).
---------------------------------------------------------------------------
-- The group to join to use AUTO (0: no group yet; AUTO is free for all).
Config.GROUP_ID = 0

-- Game passes: bought once, kept for good.
Config.PASSES = {
	{
		id = "money",
		name = "2x Money",
		description = "Every break pays twice the coins.",
		icon = "coin",
		gamePassId = 0,
		robux = 199,
	},
	{
		id = "luck",
		name = "Lucky Forge",
		description = "x1.5 luck on every nail, for good.",
		icon = "clover",
		gamePassId = 0,
		robux = 299,
	},
	{
		id = "brew",
		name = "Long Brews",
		description = "Every potion lasts half as long again.",
		icon = "star",
		gamePassId = 0,
		robux = 149,
	},
	{
		id = "stock",
		name = "Big Market",
		description = "Twice the market's stock of every offer.",
		icon = "cubes",
		gamePassId = 0,
		robux = 249,
	},
	{
		id = "vip",
		name = "VIP",
		description = "Two Daily Wheel spins every day.",
		icon = "crown",
		gamePassId = 0,
		robux = 299,
	},
} :: { Types.PassDef }
Config.PASS_MONEY = 2 -- coins times this with the 2x Money pass
Config.PASS_LUCK = 1.5
Config.PASS_BREW = 1.5 -- potions' minutes times this
Config.PASS_STOCK = 2

-- Potion packs: opened for one potion, its tier drawn by the pack's
-- weights (commonest tier first), its kind evenly among that tier's.
Config.PACKS = {
	{
		id = "basic",
		name = "Basic Potion Pack",
		color = "#B9906A",
		weights = { 60, 25, 10, 4, 0.9, 0.1 },
	},
	{
		id = "greater",
		name = "Greater Potion Pack",
		color = "#5FB0FF",
		weights = { 18, 32, 28, 15, 6, 1 },
	},
	{
		id = "mythic",
		name = "Mythic Potion Pack",
		color = "#FF5E7E",
		weights = { 0, 8, 27, 35, 22, 8 },
	},
} :: { Types.PackDef }

-- Packages of packs, bought with Robux (developer products).
Config.PACK_PRODUCTS = {
	{ id = "basic3", pack = "basic", count = 3, productId = 0, robux = 49 },
	{ id = "basic10", pack = "basic", count = 10, productId = 0, robux = 139 },
	{ id = "greater3", pack = "greater", count = 3, productId = 0, robux = 149 },
	{ id = "greater10", pack = "greater", count = 10, productId = 0, robux = 429 },
	{ id = "mythic3", pack = "mythic", count = 3, productId = 0, robux = 449 },
} :: { Types.PackProductDef }

-- Starter packs: each bought once (developer products; the button goes
-- once it is bought).
Config.STARTER_PACKS = {
	{
		id = "starter",
		name = "Starter Pack",
		productId = 0,
		robux = 99,
		coins = 25000,
		potions = { luck3 = 2, power3 = 2, control3 = 2 },
		packs = { basic = 3 },
	},
	{
		id = "forger",
		name = "Forger's Bundle",
		productId = 0,
		robux = 399,
		coins = 200000,
		potions = { luck4 = 2, overdrive4 = 1, twin4 = 1 },
		packs = { greater = 3 },
	},
} :: { Types.StarterPackDef }

-- Retrying a lost nail: one product per band of its material's rarity
-- (`below`: chances under it). A retry bought is a credit; the lost nail
-- comes back at once if it was lost in the last RETRY_WINDOW seconds,
-- otherwise the credit waits for the next nail lost.
Config.RETRY_PRODUCTS = {
	{ id = "retry1", below = 1000, productId = 0, robux = 9 },
	{ id = "retry2", below = 1000000, productId = 0, robux = 29 },
	{ id = "retry3", below = math.huge, productId = 0, robux = 79 },
} :: { Types.RetryProductDef }
Config.RETRY_WINDOW = 20
-- no retry is offered for materials commoner than 1 in this (the next one
-- comes along soon enough)
Config.RETRY_MIN_CHANCE = 10
-- receipts remembered per profile, newest kept (ProcessReceipt is
-- answered from these if Roblox asks again)
Config.RECEIPTS_KEPT = 200

---------------------------------------------------------------------------
-- The Daily Wheel (Logic/Wheel): spun for potions, mostly strong ones and
-- some found nowhere else. `spins` a day for everyone, `vipSpins` with the
-- VIP pass; the day turns at 00:00 UTC and spins left over don't carry on.
-- Every segment is drawn as big as the others; its `weight` (out of their
-- total, 100 here) is its real chance, written on it. A player's first spin
-- ever lands on `first`'s segment: the 1% Mythic Blessing (x1.2 final luck
-- for a day). Segments go round clockwise from the top.
---------------------------------------------------------------------------
Config.WHEEL = {
	day = 86400,
	spins = 1,
	vipSpins = 2,
	first = "blessing6",
	segments = {
		{ potion = "luck4", count = 1, weight = 13 },
		{ potion = "power3", count = 2, weight = 11 },
		{ potion = "elixir5", count = 1, weight = 10 },
		{ potion = "twin4", count = 1, weight = 9 },
		{ potion = "luck3", count = 2, weight = 13 },
		{ potion = "blessing6", count = 1, weight = 1 },
		{ potion = "overdrive4", count = 1, weight = 8 },
		{ potion = "luck5", count = 1, weight = 8 },
		{ potion = "power4", count = 1, weight = 10 },
		{ potion = "blessing5", count = 1, weight = 6 },
		{ potion = "mutagen5", count = 1, weight = 7 },
		{ potion = "luck6", count = 1, weight = 4 },
	} :: { Types.WheelSegment },
}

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
Config.POTION_TIER_BY_ID = index(Config.POTION_TIERS)
Config.POTION_KIND_BY_ID = index(Config.POTION_KINDS)
Config.POTION_BY_ID = index(Config.POTIONS)
Config.PASS_BY_ID = index(Config.PASSES)
Config.PACK_BY_ID = index(Config.PACKS)
Config.PACK_PRODUCT_BY_ID = index(Config.PACK_PRODUCTS)
Config.STARTER_PACK_BY_ID = index(Config.STARTER_PACKS)
Config.RETRY_PRODUCT_BY_ID = index(Config.RETRY_PRODUCTS)

return deepFreeze(Config)
