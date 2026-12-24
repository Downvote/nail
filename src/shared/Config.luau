--!strict
-- All tunable gameplay numbers and content tables live here.
-- NOTE: replicated to clients. Nothing secret; the server never trusts a
-- client-reported value from this file.

local Types = require(script.Parent.Types)

type MaterialDef = Types.MaterialDef
type RarityDef = Types.RarityDef
type HammerTemplate = Types.HammerTemplate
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
Config.OFF_SNAP = 3 -- off-centre hits on one nail that snap it

-- Every hit that touches the nail adds to the combo, even a glancing one; only
-- a clean miss breaks it (and empties the bar).
Config.COMBO_GAIN = { Perfect = 0.14, Good = 0.06, Off = 0.03, Miss = -1 }
Config.COMBO_BONUS = 2.0 -- strength = 1 + fill * COMBO_BONUS
-- There's no timer: the bar holds until a miss (or a lost nail) empties it,
-- and an AUTO strike leaves it as it is.
-- Each hit in a row speeds the sway up by this much, up to the cap
-- (1.5x at a 5-hit streak). Back to normal speed after a miss.
-- Every hammer sways at the same speed: no stat changes it.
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
-- what the hammer finds lies below (Run.autoCap). Lowered from 0.9
-- (request: "make it 80% of finds instead").
Config.AUTO_SHARE = 0.8
Config.RESUME_DELAY = 1 -- seconds after un-pausing before it swings again
Config.NAIL_TRANSITION = 1.6 -- pause between nails
Config.SNAP_BREATHER = 1.2 -- after a nail is lost, extra seconds before the next one comes
-- Without the Anvil (a workshop upgrade, Config.UPGRADES) no one blow
-- drives more than this share of a nail, so even the commonest slab takes
-- two (request: "reduce the previous buff such that it takes 2 hits to
-- break common slabs before this upgrade"). A Sledge's AUTO strike still
-- drives its nail home.
Config.HALF_BLOW = 0.5
-- With the Slab Chute, a slab AUTO breaks is swept off and the next one is
-- swinging after this many seconds instead of NAIL_TRANSITION (request:
-- "auto break slabs instantly and switch to the next without needing to
-- wait for the slab animation to fall").
Config.QUICK_SWAP = 0.35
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
Config.PROFILE_VERSION = 25
Config.AUTOSAVE_INTERVAL = 60

---------------------------------------------------------------------------
-- Building hammers (Logic/Parts, Logic/Build). Breaking a material puts it
-- in your stash; a hammer is built from three of them, one per slot:
--   head    Power   (depth per hit, and the rarity it strikes like)
--   handle  Control (the sweet spot's size: the timing windows)
--   socket  Luck
-- Any material goes in any slot. Each specialises in one (Config.MATERIALS'
-- `specialty`) and is at its best there; elsewhere it gives PART_OFF of
-- what it would (of the bonus over nothing, for control and luck). The
-- boss materials are good everywhere ("all").
---------------------------------------------------------------------------
Config.PART_OFF = 0.5
-- A new player's hammer: the commonest power material for its head, the
-- commonest control one for its handle and the commonest luck one for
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
-- more and commoner ones in fewer (down to one: ONE_HIT_DECADES).
---------------------------------------------------------------------------
Config.NAIL = { swayPeriod = 2.6, windowMult = 1, bendFactor = 0.7 }

-- Timing windows (perfect and good): a rarer material's are tighter,
-- WINDOW_PER_DECADE for each decade of its rarity (1 in 10: x0.88, 1 in
-- 1,000: x0.68, 1 in a million: x0.46). A hammer's power (or its
-- handle's control) widens them as before.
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
-- How the courtyard round the bench is lit (Client.Controllers.
-- CourtyardMesh, Server.Systems.CourtyardAsset):
--   "future": the place's own light (Technology Future in
--     default.project.json: the sun and its shadows, the sky, the
--     Atmosphere) on the courtyard uploaded without its bake
--     (Shared.CourtyardAsset.plainAssetId), the forge and the eight
--     lanterns as real, shadowed lights;
--   "baked": the courtyard with its light baked into its colours, under an
--     even light a stop brighter (Config.BENCH_TONE dims the bench to match).
-- "future" falls back to "baked" while the unbaked model isn't uploaded.
---------------------------------------------------------------------------
Config.COURTYARD_LIGHT = "future" :: "future" | "baked"

---------------------------------------------------------------------------
-- The look of the highest graphics at lower ones (request: "Could you try
-- baking in the look of future shading at max graphics, so that lower
-- graphic settings look similar to max graphics?"). With COURTYARD_LIGHT
-- "future", the server also loads a copy of the courtyard with Future's
-- light at the highest graphics baked into its corner colours: the sun and
-- its shadows, the ambients, the sky, the forge and the lanterns
-- (tools/courtyard/future.py, Shared.CourtyardAsset.future). A client whose
-- graphics slider is set by hand below Config.LOW_GRAPHICS.none shows that
-- copy in an even light instead of the live one, and so does every device
-- on Automatic (Config.LOW_GRAPHICS.bakeOnAutomatic,
-- Shared.Logic.LowGraphics.bakedLook); at Config.LOW_GRAPHICS.none and up
-- set by hand, the live light stays. Off (false), every graphics level gets
-- the live light, dimmed by Config.LOW_GRAPHICS below `none`.
---------------------------------------------------------------------------
Config.COURTYARD_LOW_BAKE = true

---------------------------------------------------------------------------
-- Lower graphics (Client.Controllers.LowGraphics, Shared.Logic.LowGraphics;
-- requests: "at lower graphic settings, everything looks too bright",
-- "starting at this graphic quality [6], it seems like everything becomes
-- too bright", "level 3 looks like this, too bright too").
-- Below a graphics level Roblox stops drawing Future lighting: no shadows,
-- no post effects, and lamps lit the coarse way, which reaches much
-- further and brighter. The courtyard under its roofs then gets the whole
-- sun and outdoor ambient, as if it stood in the open, and its lanterns,
-- forge and the bench's key light wash everything warm. When the player's
-- graphics slider is set by hand to `full` or lower, the sun
-- (Lighting.Brightness), the outdoor ambient and those lamps are scaled by
-- `sun`, `outdoor` and `lamps`; between `full` and `none` by a share of
-- that, and from `none` up not at all. The player saw it too bright from 6
-- down and right at 7, so it switches between 6 and 7. "Automatic" isn't
-- dimmed: a LocalScript can't read the level Roblox picks then.
-- `bakeOnAutomatic`: on Automatic, every device shows the courtyard with
-- the highest graphics' light baked in (true), or only touch-only ones
-- (false). *Call* (request: "the slab nail and hammer are too bright in
-- lower graphics still"): Roblox doesn't say which level Automatic picks,
-- and where it picks a low one the live light shows undimmed, too bright;
-- the baked copy looks like the highest graphics at every level. A player
-- who sets the slider to `none` or up by hand gets the live light.
-- The scales are estimates made outside Studio: raise them if low graphics
-- now look too dark, lower them if still too bright. With
-- COURTYARD_LOW_BAKE on, the courtyard at those levels is the copy with the
-- highest graphics' light baked in, in an even light, so the sun and
-- ambient scales apply only out in the plaza (the lamps' to the bench's
-- key light as well).
---------------------------------------------------------------------------
Config.LOW_GRAPHICS = {
	full = 6,
	none = 7,
	sun = 0.45,
	outdoor = 0.6,
	lamps = 0.4,
	bakeOnAutomatic = true,
}

---------------------------------------------------------------------------
-- The bench under the baked courtyard (Client.Controllers.CourtyardMesh).
-- Its even light gives every face of the bench the same light, where the
-- highest graphics light a face by the way it turns. The sun stands ahead
-- of the bench camera, so the faces turned to the camera (the tray's front,
-- the slab's sides, the nail, most of the hammer) get only the sky and the
-- ambients there: `facing`, as a share of white, by the bake's light model
-- (tools/courtyard/future.py) in the open. The tops get the paving's light
-- (Shared.CourtyardAsset.future.bench, 0.92). The bench is lit at the two's
-- mean, weighted by `facingShare`, how much of the bench the camera sees
-- is turned to it (Shared.Logic.LowGraphics.benchLight): about 0.5 of
-- white, half the paving's.
-- Call: facingShare 0.7, from the level 3 screenshot (the tray's front and
-- the nail against the slab's and the tray's tops), after "the slab nail
-- and hammer are too bright in lower graphics still". Lower graphics can't
-- light the faces apart: the courtyard's light is baked, so the sun is off.
---------------------------------------------------------------------------
Config.BAKED_BENCH = {
	facing = 0.32,
	facingShare = 0.7,
}

---------------------------------------------------------------------------
-- Luck. Every nail's material is rolled: material X (1 in X) or anything
-- rarer comes up with chance luck / X. The luck is the equipped hammer's
-- own (its luck stat) on every nail, times the potions working; it doesn't
-- climb as more are broken.
---------------------------------------------------------------------------

---------------------------------------------------------------------------
-- A hammer against nails commoner than its power (1 in chance < its rank):
-- the commoner the nail, the deeper each hit drives it (Logic/Run.ease).
-- The perfect hits it takes with no combo fall evenly in log terms from
-- those a nail of the power's own rarity takes (about 12) to one at
-- ONE_HIT_DECADES decades commoner (about 32 times), and stay at one
-- beyond: a quarter of a decade commoner takes about 9, half 6, one 3,
-- one and a quarter 2. Nails as rare as the power or rarer are untouched.
-- Was: never fewer than 8 hits with no combo, however common (request:
-- "buff power's effectiveness, but only scaling based on how common the
-- slab is compared to the player's power, such that common slabs get
-- broken in one hit").
---------------------------------------------------------------------------
Config.ONE_HIT_DECADES = 1.5

---------------------------------------------------------------------------
-- Rarities, by chance: a material is the first rarity whose `below` its
-- chance is under. A hammer has its material's rarity. Each rarity up to
-- Mythic spans a decade (request: "make more materials and rarities, up to
-- 100 million"). Above a million the materials are spread evenly up to 1
-- in 400 million (request: "could you spread out the materials more in
-- terms of rarity? so that you get up to 1 in 400m"), and the four
-- rarities above Mythic moved with them so every material kept its own:
-- Cosmic to 3.75 million, Ethereal to 16.3 million, Divine to 77 million,
-- Transcendent past that (they were 3, 10 and 30 million).
--
-- 200 more materials then run on to 1 in 3 billion (requests: "make more
-- materials", "make more rarities in between the materials, make it 200
-- new slabs instead", "make it go for 1 to 3b instead";
-- tools/add_materials3.py), and the rarities past Mythic were split so
-- each holds 40 to 51 materials: Cosmic, Ethereal, Divine and Transcendent
-- each split in two (Astral, Celestial, Exalted and Eternal their rarer
-- halves), and four new ones over the 200, 50 each: Primordial, Infinite,
-- Absolute, Omnipotent. A limit lies halfway (in log) between the last
-- material of one rarity and the first of the next. 18 in all.
---------------------------------------------------------------------------
Config.RARITIES = {
	{ id = "Common", order = 1, color = "#B6A6AA", below = 10 },
	{ id = "Uncommon", order = 2, color = "#86CC5E", below = 100 },
	{ id = "Rare", order = 3, color = "#5AA8FF", below = 1000 },
	{ id = "Epic", order = 4, color = "#C77DFF", below = 10000 },
	{ id = "Legendary", order = 5, color = "#FFB347", below = 100000 },
	{ id = "Mythic", order = 6, color = "#FF4D6D", below = 1000000 },
	{ id = "Cosmic", order = 7, color = "#A66BFF", below = 1940000 },
	{ id = "Astral", order = 8, color = "#7C8CFF", below = 3750000 },
	{ id = "Ethereal", order = 9, color = "#7FE8D8", below = 7800000 },
	{ id = "Celestial", order = 10, color = "#8FD8FF", below = 16300000 },
	{ id = "Divine", order = 11, color = "#FFE27A", below = 35000000 },
	{ id = "Exalted", order = 12, color = "#FF9466", below = 77000000 },
	{ id = "Transcendent", order = 13, color = "#FFB8F4", below = 175000000 },
	{ id = "Eternal", order = 14, color = "#F3E9C6", below = 402000000 },
	{ id = "Primordial", order = 15, color = "#5EE08A", below = 665000000 },
	{ id = "Infinite", order = 16, color = "#FF6FD8", below = 1100000000 },
	{ id = "Absolute", order = 17, color = "#C6FF4F", below = 1820000000 },
	{ id = "Omnipotent", order = 18, color = "#FFFFFF", below = 3010000000 },
	{ id = "Sovereign", order = 19, color = "#FF5A36", below = 5000000000 },
	{ id = "Ineffable", order = 20, color = "#36E0FF", below = 8200000000 },
	{ id = "Boundless", order = 21, color = "#FFC21A", below = 13500000000 },
	{ id = "Paradox", order = 22, color = "#B8A6FF", below = 22400000000 },
	{ id = "Unwritten", order = 23, color = "#3D6BFF", below = 37000000000 },
	{ id = "Singular", order = 24, color = "#FF3D9A", below = 61000000000 },
	{ id = "Beyond", order = 25, color = "#33FF66", below = 100500000000 },
	{ id = "Unbound", order = 26, color = "#77FF00", below = 165000000000 },
	{ id = "Timeless", order = 27, color = "#BF9960", below = 270000000000 },
	{ id = "Skyborne", order = 28, color = "#7FA8D9", below = 440000000000 },
	{ id = "Abyssal", order = 29, color = "#1F3BBF", below = 720000000000 },
	{ id = "Colossal", order = 30, color = "#BF6600", below = 1180000000000 },
	{ id = "Radiant", order = 31, color = "#FFF200", below = 1940000000000 },
	{ id = "Mirrored", order = 32, color = "#C9D4E3", below = 3180000000000 },
	{ id = "Elder", order = 33, color = "#8FA61C", below = 5200000000000 },
	{ id = "Genesis", order = 34, color = "#FFA6A6", below = 8500000000000 },
	{ id = "Worldforged", order = 35, color = "#FF2A00", below = 14000000000000 },
	{ id = "Starforged", order = 36, color = "#A033FF", below = 22900000000000 },
	{ id = "Eclipse", order = 37, color = "#BF00B3", below = 37500000000000 },
	{ id = "Apex", order = 38, color = "#00FFD0", below = 61400000000000 },
	{ id = "Ultimate", order = 39, color = "#FF1A40", below = 100400000000000 },
	{ id = "Encore", order = 40, color = "#D4AF37", below = 160000000000000 },
	{ id = "Afterglow", order = 41, color = "#6A4C93", below = 252000000000000 },
	{ id = "Epilogue", order = 42, color = "#0077B6", below = 400000000000000 },
	{ id = "Evermore", order = 43, color = "#1B998B", below = 634000000000000 },
	{ id = "Omega", order = 44, color = "#CDB4DB", below = math.huge },
} :: { RarityDef }

local function rarityOf(chance: number): string
	for _, rarity in Config.RARITIES do
		if chance < rarity.below then
			return rarity.id
		end
	end
	return Config.RARITIES[#Config.RARITIES].id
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
			specialty = "power",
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
		"hailstone",
		"Hailstone",
		51,
		"elemental",
		"#C4DCEB",
		"crystal",
		"Ice",
		"Packed hail from a summer storm. Still rattling.",
		{
			specialty = "control",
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
			specialty = "luck",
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
			specialty = "control",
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
			specialty = "control",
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
			specialty = "luck",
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
			specialty = "luck",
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
			specialty = "power",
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
		"Golden gem that brings fortune."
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
			specialty = "power",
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
		"chimeraplate",
		"Chimera Plate",
		3200,
		"organic",
		"#C8B89A",
		"stone",
		"Slate",
		"Part lion, part goat, all armour."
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
			specialty = "control",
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
			specialty = "luck",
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
			specialty = "luck",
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
		"Light as silk, strong as dragonbone."
	),
	m(
		"moonrock",
		"Moonrock",
		7700,
		"cosmic",
		"#B8B8C0",
		"stone",
		"Rock",
		"Brought back from the moon. Don't ask how."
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
			specialty = "power",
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
		"Every colour at once, shifting as you look."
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
			specialty = "control",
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
			specialty = "luck",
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
			specialty = "control",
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
			specialty = "power",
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
		"The lost city's red-gold metal."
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
			specialty = "control",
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
			specialty = "luck",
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
			specialty = "power",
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
			specialty = "luck",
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
			specialty = "control",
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
			specialty = "luck",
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
			specialty = "control",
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
			specialty = "power",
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
			specialty = "luck",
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
			specialty = "power",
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
			specialty = "luck",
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
			specialty = "control",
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
			specialty = "control",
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
		}
	),
	m(
		"moondust",
		"Moon Dust",
		1020000,
		"cosmic",
		"#B4B0AA",
		"stone",
		"Sand",
		"Fine grey powder from the moon, packed tight and still clingy.",
		{
			specialty = "power",
		}
	),
	m(
		"regolith",
		"Regolith",
		1030000,
		"stone",
		"#8A7A68",
		"stone",
		"Pebble",
		"Moon soil, pressed flat by a few billion years of quiet.",
		{
			specialty = "control",
		}
	),
	m(
		"craterwood",
		"Craterwood",
		1050000,
		"wood",
		"#A49A90",
		"wood",
		"Wood",
		"Ashen wood from a tree that grew inside a crater.",
		{
			specialty = "luck",
		}
	),
	m(
		"meteornickel",
		"Meteor Nickel",
		1070000,
		"metal",
		"#8C9098",
		"metal",
		"Metal",
		"Space iron etched with a crosshatch no forge can copy.",
		{
			specialty = "luck",
		}
	),
	m(
		"comaice",
		"Coma Ice",
		1090000,
		"elemental",
		"#B8D4E2",
		"crystal",
		"Ice",
		"A dirty snowball from the far edge of the sky.",
		{
			specialty = "control",
		}
	),
	m(
		"tardigrade",
		"Tardigrade Hide",
		1100000,
		"organic",
		"#C4A484",
		"wood",
		"Leather",
		"Tough enough to take a stroll outside the airlock.",
		{
			specialty = "power",
		}
	),
	m(
		"celestite",
		"Celestite",
		1120000,
		"gem",
		"#8EC4EA",
		"crystal",
		"Glass",
		"Sky-blue crystals, as if somebody bottled a clear day.",
		{
			specialty = "luck",
		}
	),
	m(
		"marebasalt",
		"Mare Basalt",
		1140000,
		"stone",
		"#3E3C46",
		"stone",
		"Basalt",
		"Dark lava from the moon's seas, which never held a drop of water.",
		{
			specialty = "luck",
		}
	),
	m(
		"asteroidrubble",
		"Asteroid Rubble",
		1160000,
		"cosmic",
		"#6E5E50",
		"stone",
		"Rock",
		"Loose space rocks that agreed to stick together. Mostly.",
		{
			specialty = "luck",
		}
	),
	m(
		"orbitalfoil",
		"Orbital Foil",
		1180000,
		"metal",
		"#D8A838",
		"metal",
		"Foil",
		"Crinkly gold foil that kept a space probe snug for decades.",
		{
			specialty = "power",
		}
	),
	m(
		"sunspotmaple",
		"Sunspot Maple",
		1200000,
		"wood",
		"#C04A28",
		"wood",
		"Wood",
		"Fiery red maple freckled with dark sunspots.",
		{
			specialty = "control",
		}
	),
	m(
		"redplanetrock",
		"Red Planet Rock",
		1220000,
		"stone",
		"#B5532E",
		"stone",
		"Sandstone",
		"Red dust from a cold, dry world next door.",
		{
			specialty = "power",
		}
	),
	m(
		"nitrogenice",
		"Nitrogen Ice",
		1240000,
		"elemental",
		"#E4BEC6",
		"crystal",
		"Glacier",
		"Pink ice from a world so cold its air froze solid.",
		{
			specialty = "power",
		}
	),
	m(
		"asteroidreef",
		"Asteroid Reef",
		1260000,
		"organic",
		"#3AA89A",
		"stone",
		"Pebble",
		"Coral that grew on a drifting asteroid. Nobody knows how.",
		{
			specialty = "luck",
		}
	),
	m(
		"jovianagate",
		"Jovian Agate",
		1280000,
		"gem",
		"#D0905A",
		"crystal",
		"Marble",
		"Banded like a gas giant, right down to the storm spot.",
		{
			specialty = "control",
		}
	),
	m(
		"moonlet",
		"Moonlet",
		1300000,
		"cosmic",
		"#C2B8AA",
		"stone",
		"Rock",
		"Too small to be a moon, too proud to be a rock.",
		{
			specialty = "control",
		}
	),
	m(
		"icemoonfir",
		"Icemoon Fir",
		1320000,
		"wood",
		"#8EAAB8",
		"wood",
		"Wood",
		"A frosty fir from a moon where winter never ends.",
		{
			specialty = "power",
		}
	),
	m(
		"impactbreccia",
		"Impact Breccia",
		1340000,
		"stone",
		"#7E6A5E",
		"stone",
		"Granite",
		"Rock smashed to bits by a meteor and welded back together.",
		{
			specialty = "control",
		}
	),
	m(
		"impactglass",
		"Impact Glass",
		1360000,
		"stone",
		"#33452E",
		"crystal",
		"Glass",
		"Sky-glass splashed out by a meteor strike, dark and dimpled.",
		{
			specialty = "power",
		}
	),
	m(
		"starshiphull",
		"Starship Hull",
		1390000,
		"metal",
		"#8C96A4",
		"metal",
		"DiamondPlate",
		"Riveted hull plate, still warm from coming back down.",
		{
			specialty = "luck",
		}
	),
	m(
		"gravitystone",
		"Gravity Stone",
		1410000,
		"stone",
		"#9A7E50",
		"stone",
		"Slate",
		"Little pebbles circle it like moons and refuse to land.",
		{
			specialty = "control",
		}
	),
	m(
		"olivinemeteor",
		"Olivine Meteor",
		1430000,
		"metal",
		"#6E6862",
		"metal",
		"Metal",
		"Space iron packed with green gems, like a stained-glass window.",
		{
			accent = "#B8F06A",
			specialty = "power",
		}
	),
	m(
		"lunargeode",
		"Lunar Geode",
		1460000,
		"stone",
		"#9AA2B4",
		"stone",
		"Rock",
		"A dull moon pebble hiding a cave of pale blue crystal.",
		{
			accent = "#BFE6FF",
			specialty = "luck",
		}
	),
	m(
		"comettail",
		"Comet Tail",
		1480000,
		"cosmic",
		"#9AD4F0",
		"crystal",
		"Ice",
		"A sliver of comet tail, always pointing away from the sun.",
		{
			accent = "#E8FBFF",
			specialty = "luck",
		}
	),
	m(
		"moonmoth",
		"Moon Moth",
		1510000,
		"organic",
		"#B4D89A",
		"wood",
		"Fabric",
		"Powdery green wings with two big eyespots that watch you.",
		{
			accent = "#F0FFD8",
			specialty = "control",
		}
	),
	m(
		"cometperidot",
		"Comet Peridot",
		1530000,
		"gem",
		"#7CC83A",
		"crystal",
		"Glass",
		"Bright green gems that hitched a ride on a comet.",
		{
			accent = "#D8FF8A",
			specialty = "luck",
		}
	),
	m(
		"starfallcedar",
		"Starfall Cedar",
		1560000,
		"wood",
		"#6E3E2A",
		"wood",
		"Wood",
		"Fallen stars got caught in its branches and stayed.",
		{
			accent = "#FFE07A",
			specialty = "control",
		}
	),
	m(
		"sulfurlava",
		"Sulfur Lava",
		1580000,
		"elemental",
		"#E2C02A",
		"stone",
		"CrackedLava",
		"Yellow lava from a moon that just won't stop erupting.",
		{
			accent = "#FFF27A",
			specialty = "luck",
		}
	),
	m(
		"bluemoon",
		"Blue Moon",
		1610000,
		"cosmic",
		"#5A8AE0",
		"stone",
		"Marble",
		"You only find one once in a blue moon. Obviously.",
		{
			accent = "#E0F0FF",
			specialty = "control",
		}
	),
	m(
		"moonsilver",
		"Moonsilver",
		1630000,
		"metal",
		"#C4CCDA",
		"metal",
		"Metal",
		"Silver that shines its brightest at midnight.",
		{
			accent = "#F2F6FF",
			specialty = "control",
		}
	),
	m(
		"starjelly",
		"Starjelly",
		1660000,
		"organic",
		"#7A6AE8",
		"crystal",
		"Glass",
		"A jellyfish that swims between the stars. Do not hug.",
		{
			accent = "#E8B0FF",
			specialty = "power",
		}
	),
	m(
		"starsapphire",
		"Star Sapphire",
		1690000,
		"gem",
		"#2A48B8",
		"crystal",
		"Glass",
		"A deep blue sapphire with a six-pointed star floating inside.",
		{
			accent = "#EAF2FF",
			specialty = "power",
		}
	),
	m(
		"crescentmarble",
		"Crescent Marble",
		1720000,
		"stone",
		"#DEDAE6",
		"stone",
		"Marble",
		"White marble carved with every phase of the moon.",
		{
			accent = "#FFF6D8",
			specialty = "power",
		}
	),
	m(
		"methanelake",
		"Methane Lake",
		1740000,
		"elemental",
		"#C88432",
		"crystal",
		"Glass",
		"A lake from a cold orange moon, where the rain is gas.",
		{
			accent = "#FFD08A",
			specialty = "luck",
		}
	),
	m(
		"moonvine",
		"Moonvine",
		1770000,
		"wood",
		"#6E8C82",
		"wood",
		"Wood",
		"Silver-green vines that bloom only under a full moon.",
		{
			accent = "#E8F4FF",
			specialty = "luck",
		}
	),
	m(
		"bloodmoon",
		"Blood Moon",
		1800000,
		"cosmic",
		"#8E1E2A",
		"stone",
		"Rock",
		"The moon in our shadow, red as a cooling ember.",
		{
			accent = "#FF8A6A",
			specialty = "power",
		}
	),
	m(
		"starcoreiron",
		"Starcore Iron",
		1830000,
		"metal",
		"#7D3A2D",
		"metal",
		"Metal",
		"Iron from the heart of a star, the last thing it ever made.",
		{
			accent = "#FFB060",
			specialty = "luck",
		}
	),
	m(
		"shootingstarfish",
		"Shooting Starfish",
		1860000,
		"organic",
		"#F07E3A",
		"stone",
		"Pebble",
		"It fell from the sky into a rock pool and kept twinkling.",
		{
			accent = "#FFE68A",
			specialty = "control",
		}
	),
	m(
		"starruby",
		"Star Ruby",
		1890000,
		"gem",
		"#C42040",
		"crystal",
		"Glass",
		"A red gem with a little star that follows the light.",
		{
			accent = "#FFE0E8",
			specialty = "power",
		}
	),
	m(
		"protostar",
		"Protostar",
		1920000,
		"cosmic",
		"#B8664A",
		"crystal",
		"Glass",
		"A baby star, still wrapped up in its dusty blanket.",
		{
			accent = "#FFD8A8",
			specialty = "luck",
		}
	),
	m(
		"pulsarpine",
		"Pulsar Pine",
		1960000,
		"wood",
		"#2E4A5E",
		"wood",
		"Wood",
		"Its knots blink on and off, steady as a heartbeat.",
		{
			accent = "#7AE8FF",
			specialty = "luck",
		}
	),
	m(
		"glassrain",
		"Glass Rain",
		1990000,
		"elemental",
		"#2A70C0",
		"crystal",
		"Glass",
		"A deep blue storm where it rains glass, sideways.",
		{
			accent = "#C8E8FF",
			specialty = "control",
		}
	),
	m(
		"wishstone",
		"Wishstone",
		2020000,
		"stone",
		"#3E4E8A",
		"stone",
		"Slate",
		"Catch a falling star and this is what it cools into.",
		{
			accent = "#FFE8A0",
			specialty = "control",
		}
	),
	m(
		"starlingplume",
		"Starling Plume",
		2060000,
		"organic",
		"#2C3048",
		"wood",
		"Fabric",
		"Speckled with real stars, not just the painted kind.",
		{
			accent = "#FFF0B0",
			specialty = "power",
		}
	),
	m(
		"moonopal",
		"Moon Opal",
		2090000,
		"gem",
		"#DCE2F2",
		"crystal",
		"Glass",
		"Milky opal that holds a quiet little pool of moonlight.",
		{
			accent = "#C8FFF0",
			specialty = "luck",
		}
	),
	m(
		"redgiant",
		"Red Giant",
		2120000,
		"cosmic",
		"#E0502A",
		"crystal",
		"Glass",
		"A swollen old star, warm and very, very large.",
		{
			accent = "#FFA060",
			specialty = "control",
		}
	),
	m(
		"orrerybrass",
		"Orrery Brass",
		2160000,
		"metal",
		"#C8963A",
		"metal",
		"Metal",
		"Brass arms swing tiny planets around a tiny sun.",
		{
			accent = "#FFE6A0",
			specialty = "power",
		}
	),
	m(
		"ionstorm",
		"Ion Storm",
		2190000,
		"elemental",
		"#4A4AB0",
		"stone",
		"Slate",
		"Storm clouds full of ball lightning. Mind your hair.",
		{
			accent = "#A8F0FF",
			specialty = "control",
		}
	),
	m(
		"meteormangrove",
		"Meteor Mangrove",
		2230000,
		"wood",
		"#5A4632",
		"wood",
		"Wood",
		"Roots that grew around hot meteor pebbles and hugged them tight.",
		{
			accent = "#FF9A4A",
			specialty = "control",
		}
	),
	m(
		"starwhalehide",
		"Starwhale Hide",
		2270000,
		"organic",
		"#2A3A6A",
		"wood",
		"Leather",
		"Hide of a whale that swims the dark between the stars.",
		{
			accent = "#CFE8FF",
			specialty = "luck",
		}
	),
	m(
		"signalquartz",
		"Signal Quartz",
		2300000,
		"gem",
		"#B8A0F0",
		"crystal",
		"Glass",
		"Hums with radio chatter from a star far, far away.",
		{
			accent = "#E8DDFF",
			specialty = "control",
		}
	),
	m(
		"whitedwarf",
		"White Dwarf",
		2340000,
		"cosmic",
		"#E4EAF4",
		"crystal",
		"Glass",
		"A dead star's last ember, the size of a pebble.",
		{
			accent = "#FFFFFF",
			specialty = "luck",
		}
	),
	m(
		"starspidersilk",
		"Star Spider Silk",
		2380000,
		"organic",
		"#D8D0E8",
		"wood",
		"Fabric",
		"Spun between two planets, with stars caught in it like dew.",
		{
			accent = "#FFF8D8",
			specialty = "control",
		}
	),
	m(
		"neutronium",
		"Neutronium",
		2420000,
		"metal",
		"#5A6A8E",
		"metal",
		"Metal",
		"A spoonful weighs as much as a mountain. Lift with your knees.",
		{
			accent = "#CFE8FF",
			specialty = "luck",
		}
	),
	m(
		"prominence",
		"Prominence",
		2460000,
		"elemental",
		"#E8601A",
		"crystal",
		"Neon",
		"A loop of sun-fire that leapt off the surface and froze.",
		{
			accent = "#FFC04A",
			specialty = "power",
		}
	),
	m(
		"eclipseebony",
		"Eclipse Ebony",
		2500000,
		"wood",
		"#2E2226",
		"wood",
		"Wood",
		"Black wood with a ring of gold round every knot.",
		{
			accent = "#FFC24A",
			specialty = "power",
		}
	),
	m(
		"rosenebula",
		"Rose Nebula",
		2540000,
		"cosmic",
		"#E05A8A",
		"crystal",
		"Glass",
		"A pink cloud of gas that blooms like a rose.",
		{
			accent = "#FFD0E8",
			specialty = "control",
		}
	),
	m(
		"starlitspinel",
		"Starlit Spinel",
		2580000,
		"gem",
		"#C83AB0",
		"crystal",
		"Glass",
		"A pink-violet gem that twinkles even in the dark.",
		{
			accent = "#FFC8F0",
			specialty = "luck",
		}
	),
	m(
		"alienalloy",
		"Alien Alloy",
		2630000,
		"metal",
		"#2E9A5E",
		"metal",
		"Metal",
		"Nobody on Earth made this. The bolts are the wrong shape.",
		{
			accent = "#9AFFB0",
			specialty = "power",
		}
	),
	m(
		"binarystar",
		"Binary Star",
		2670000,
		"cosmic",
		"#F0C84A",
		"crystal",
		"Glass",
		"Two stars locked in a dance, round and round forever.",
		{
			accent = "#FFF4C8",
			specialty = "power",
		}
	),
	m(
		"cometeel",
		"Comet Eel",
		2710000,
		"organic",
		"#24506E",
		"stone",
		"Slate",
		"A long eel that rides comet tails, crackling as it goes.",
		{
			accent = "#8AFFF0",
			specialty = "power",
		}
	),
	m(
		"starsignstone",
		"Starsign Stone",
		2760000,
		"stone",
		"#22305E",
		"stone",
		"Slate",
		"Twelve carved signs circle a sky of tiny gold stars.",
		{
			accent = "#FFD27A",
			specialty = "power",
		}
	),
	m(
		"solarwind",
		"Solar Wind",
		2800000,
		"elemental",
		"#F2D27A",
		"crystal",
		"ForceField",
		"A gust straight off the sun, caught and pressed solid.",
		{
			accent = "#FFF6C8",
			specialty = "luck",
		}
	),
	m(
		"nebulawillow",
		"Nebula Willow",
		2850000,
		"wood",
		"#8E4AA0",
		"wood",
		"Wood",
		"Its drooping fronds drip with tiny pink newborn stars.",
		{
			accent = "#FF9AE0",
			specialty = "control",
		}
	),
	m(
		"pulsar",
		"Pulsar",
		2900000,
		"cosmic",
		"#3A5AD8",
		"crystal",
		"Glass",
		"A spinning dead star that blinks like a lighthouse.",
		{
			accent = "#BFF0FF",
			specialty = "luck",
		}
	),
	m(
		"icegiantzircon",
		"Ice Giant Zircon",
		2950000,
		"gem",
		"#2AB0C4",
		"crystal",
		"Glass",
		"A cold blue world squeezed down into one bright gem.",
		{
			accent = "#C8FFFF",
			specialty = "power",
		}
	),
	m(
		"starplasma",
		"Star Plasma",
		2990000,
		"elemental",
		"#D83A9A",
		"crystal",
		"Neon",
		"Hotter than fire, and much pinker than you'd think.",
		{
			accent = "#FFB0E8",
			specialty = "luck",
		}
	),
	m(
		"golemstone",
		"Golem Stone",
		3000000,
		"stone",
		"#8A8A94",
		"stone",
		"Slate",
		"Rune-bound stone from the Stone Golem.",
		{
			accent = "#FFB84A",
			boss = "golem",
		}
	),
	m(
		"catseyenebula",
		"Cat's Eye Nebula",
		3040000,
		"cosmic",
		"#2E9A80",
		"crystal",
		"Glass",
		"A dying star staring back at you, green and unblinking.",
		{
			accent = "#9AFFD8",
			specialty = "control",
		}
	),
	m(
		"darknebula",
		"Dark Nebula",
		3090000,
		"cosmic",
		"#3E2C2A",
		"crystal",
		"Glass",
		"A cloud of dust so thick the stars behind it go dim.",
		{
			accent = "#FFB8A0",
			specialty = "luck",
		}
	),
	m(
		"galaxybonsai",
		"Galaxy Bonsai",
		3150000,
		"wood",
		"#3A2E5E",
		"wood",
		"Wood",
		"A tiny tree, patiently pruned into a spiral galaxy.",
		{
			accent = "#E8D0FF",
			specialty = "luck",
		}
	),
	m(
		"magnetar",
		"Magnetar",
		3200000,
		"cosmic",
		"#6A3AD8",
		"crystal",
		"Glass",
		"A star so magnetic it would pull the nails from your pocket.",
		{
			accent = "#E0A8FF",
			specialty = "control",
		}
	),
	m(
		"cosmiceggshell",
		"Cosmic Eggshell",
		3250000,
		"organic",
		"#E8D8B0",
		"crystal",
		"Marble",
		"Something enormous hatched from this. It's out there now.",
		{
			accent = "#FFE8FF",
			specialty = "control",
		}
	),
	m(
		"kilonovagold",
		"Kilonova Gold",
		3300000,
		"metal",
		"#F0B42A",
		"metal",
		"Foil",
		"Gold from two dead stars crashing together. Every ring has some.",
		{
			accent = "#FFE88A",
			specialty = "control",
		}
	),
	m(
		"diamondplanet",
		"Diamond Planet",
		3360000,
		"gem",
		"#D4ECFA",
		"crystal",
		"Glass",
		"A whole world made of diamond, shrunk down to a slab.",
		{
			accent = "#FFFFFF",
			specialty = "power",
		}
	),
	m(
		"bluegiantflame",
		"Blue Giant Flame",
		3410000,
		"elemental",
		"#3A7AFF",
		"crystal",
		"Neon",
		"The hottest stars burn blue. This one's still going.",
		{
			accent = "#BFE4FF",
			specialty = "control",
		}
	),
	m(
		"darkmatter",
		"Dark Matter",
		3470000,
		"cosmic",
		"#2A2A40",
		"stone",
		"Basalt",
		"You can't see it, but you can definitely stub your toe on it.",
		{
			accent = "#8A7AFF",
			specialty = "power",
		}
	),
	m(
		"cosmicweb",
		"Cosmic Web",
		3530000,
		"cosmic",
		"#24365E",
		"stone",
		"Slate",
		"Threads of galaxies strung right across all of space.",
		{
			accent = "#C8E8FF",
			specialty = "luck",
		}
	),
	m(
		"wormhole",
		"Wormhole",
		3590000,
		"cosmic",
		"#3A1A6A",
		"crystal",
		"Glass",
		"Go in one side, come out the other. Hopefully.",
		{
			accent = "#8AF0FF",
			specialty = "control",
		}
	),
	m(
		"quasar",
		"Quasar",
		3640000,
		"cosmic",
		"#F8D070",
		"crystal",
		"Neon",
		"The brightest thing in the sky, a billion light years off.",
		{
			accent = "#FFFFFF",
			specialty = "luck",
		}
	),
	m(
		"galacticcore",
		"Galactic Core",
		3700000,
		"cosmic",
		"#F0B86A",
		"crystal",
		"Glass",
		"The crowded golden heart of a galaxy, packed with old stars.",
		{
			accent = "#FFF0C8",
			specialty = "control",
		}
	),
	-- Ethereal
	m(
		"ghostbirch",
		"Ghost Birch",
		3770000,
		"wood",
		"#D6DCE4",
		"wood",
		"Wood",
		"Pale and papery, and a little see-through after dark.",
		{
			specialty = "luck",
		}
	),
	m(
		"mistslate",
		"Mistslate",
		3830000,
		"stone",
		"#5E6878",
		"stone",
		"Slate",
		"Cold slate that breathes out a thin morning fog.",
		{
			specialty = "control",
		}
	),
	m(
		"ghostiron",
		"Ghost Iron",
		3890000,
		"metal",
		"#9AA2AE",
		"metal",
		"Metal",
		"Iron so faded your hand nearly slips right through it.",
		{
			specialty = "luck",
		}
	),
	m(
		"wraithbone",
		"Wraithbone",
		3960000,
		"organic",
		"#D2CFC0",
		"stone",
		"Limestone",
		"Old bones that rattle a little when nobody's around.",
		{
			specialty = "power",
		}
	),
	m(
		"mistfrost",
		"Mistfrost",
		4020000,
		"elemental",
		"#B0C8D8",
		"crystal",
		"Ice",
		"Frost that grows out of thin fog overnight.",
		{
			specialty = "control",
		}
	),
	m(
		"ghostquartz",
		"Ghost Quartz",
		4090000,
		"gem",
		"#E2E6F0",
		"crystal",
		"Glass",
		"Milky crystal with a fainter crystal hiding inside.",
		{
			specialty = "luck",
		}
	),
	m(
		"limbodust",
		"Limbo Dust",
		4150000,
		"cosmic",
		"#8A8098",
		"stone",
		"Sand",
		"Grey dust swept up from the place between places.",
		{
			specialty = "power",
		}
	),
	m(
		"mistwillow",
		"Mistwillow",
		4220000,
		"wood",
		"#8E9E88",
		"wood",
		"Wood",
		"It weeps a little fog onto the floor every dawn.",
		{
			specialty = "control",
		}
	),
	m(
		"mistsilver",
		"Mistsilver",
		4290000,
		"metal",
		"#B8C6D0",
		"metal",
		"Metal",
		"Soft silver that fogs over if you breathe on it.",
		{
			specialty = "power",
		}
	),
	m(
		"ghostmarble",
		"Ghostmarble",
		4360000,
		"stone",
		"#C8D4CC",
		"stone",
		"Marble",
		"Grave-cold marble. You can feel it across the room.",
		{
			specialty = "luck",
		}
	),
	m(
		"ghostmothwing",
		"Ghostmoth Wing",
		4440000,
		"organic",
		"#B8A898",
		"wood",
		"Fabric",
		"Dusty wings that flutter toward any light they see.",
		{
			specialty = "luck",
		}
	),
	m(
		"fogbank",
		"Fogbank",
		4510000,
		"elemental",
		"#9CA4AC",
		"stone",
		"Slate",
		"A chunk of fog so thick you can nail it down.",
		{
			specialty = "power",
		}
	),
	m(
		"phantomberyl",
		"Phantom Beryl",
		4580000,
		"gem",
		"#8AD0C0",
		"crystal",
		"Glass",
		"So clear that ghosts use it as a window.",
		{
			specialty = "control",
		}
	),
	m(
		"hushstone",
		"Hushstone",
		4660000,
		"stone",
		"#A8B8AE",
		"stone",
		"Slate",
		"Every hit lands without a sound. Spooky, right?",
		{
			specialty = "power",
		}
	),
	m(
		"phantompewter",
		"Phantom Pewter",
		4740000,
		"metal",
		"#8A9A92",
		"metal",
		"Metal",
		"Pewter from a haunted tavern. Cheers still echo off it.",
		{
			specialty = "luck",
		}
	),
	m(
		"cloudcedar",
		"Cloud Cedar",
		4810000,
		"wood",
		"#B98A6A",
		"wood",
		"Wood",
		"Grows so tall its top is always lost in cloud.",
		{
			specialty = "power",
		}
	),
	m(
		"gossamer",
		"Gossamer",
		4890000,
		"organic",
		"#DCE2EE",
		"wood",
		"Fabric",
		"Spider silk so fine it's mostly made of morning.",
		{
			specialty = "control",
		}
	),
	m(
		"hollowecho",
		"Hollow Echo",
		4970000,
		"stone",
		"#A89C84",
		"stone",
		"Cobblestone",
		"Hit it once and it answers twice. Then twice more.",
		{
			specialty = "control",
		}
	),
	m(
		"rattlechain",
		"Rattlechain",
		5060000,
		"metal",
		"#7A6458",
		"metal",
		"CorrodedMetal",
		"Old ghost chains that rattle by themselves at midnight.",
		{
			specialty = "power",
		}
	),
	m(
		"dreamchalk",
		"Dreamchalk",
		5140000,
		"stone",
		"#EACCE0",
		"stone",
		"Limestone",
		"Soft pastel chalk that draws what you were dreaming.",
		{
			specialty = "power",
		}
	),
	m(
		"ghostcoral",
		"Ghostcoral",
		5220000,
		"organic",
		"#E8C8C4",
		"stone",
		"Pebble",
		"Reef coral from a sea that isn't there anymore.",
		{
			specialty = "power",
		}
	),
	m(
		"wraithsteel",
		"Wraithsteel",
		5310000,
		"metal",
		"#5A6470",
		"metal",
		"Metal",
		"Folded steel with a cold breath in every ripple.",
		{
			specialty = "control",
		}
	),
	m(
		"soulmaple",
		"Soul Maple",
		5400000,
		"wood",
		"#C8503A",
		"wood",
		"Wood",
		"Its leaves fall upward, then drift back when you look.",
		{
			specialty = "control",
		}
	),
	m(
		"spiritcairn",
		"Spirit Cairn",
		5490000,
		"stone",
		"#6E8A6A",
		"stone",
		"Slate",
		"Stack them up and lost spirits find their way home.",
		{
			specialty = "control",
		}
	),
	m(
		"dreamfleece",
		"Dreamfleece",
		5580000,
		"organic",
		"#F0D0C8",
		"wood",
		"Fabric",
		"Sheared from the sheep you count at night.",
		{
			specialty = "control",
		}
	),
	m(
		"whispersteel",
		"Whispersteel",
		5670000,
		"metal",
		"#4E6A6E",
		"metal",
		"Metal",
		"Put your ear to it and it tells you secrets.",
		{
			specialty = "luck",
		}
	),
	m(
		"dewlight",
		"Dewlight",
		5760000,
		"elemental",
		"#9CD88A",
		"crystal",
		"Glass",
		"Morning dew that caught the sunrise and kept it.",
		{
			accent = "#E8FFF4",
			specialty = "luck",
		}
	),
	m(
		"mistopal",
		"Mist Opal",
		5860000,
		"gem",
		"#C8E0D0",
		"crystal",
		"Glass",
		"Clouds of soft colour drift slowly across its face.",
		{
			accent = "#E8FFF8",
			specialty = "luck",
		}
	),
	m(
		"wispwood",
		"Wispwood",
		5960000,
		"wood",
		"#3A5A3A",
		"wood",
		"Wood",
		"Little lights bob around it. Best not to follow them.",
		{
			accent = "#9CFFD0",
			specialty = "luck",
		}
	),
	m(
		"etherglass",
		"Etherglass",
		6050000,
		"cosmic",
		"#A8D0F0",
		"crystal",
		"Glass",
		"Glass blown from the air above the highest sky.",
		{
			accent = "#F0FAFF",
			specialty = "luck",
		}
	),
	m(
		"wispcap",
		"Wispcap",
		6150000,
		"organic",
		"#6A5A48",
		"wood",
		"Ground",
		"Mushrooms that light the way for lost spirits.",
		{
			accent = "#8AE8FF",
			specialty = "power",
		}
	),
	m(
		"ghostflame",
		"Ghostflame",
		6260000,
		"elemental",
		"#3AA8A0",
		"crystal",
		"Glass",
		"A fire that burns cold and never asks for wood.",
		{
			accent = "#A8FFF0",
			specialty = "luck",
		}
	),
	m(
		"ghosttear",
		"Ghost Tear",
		6360000,
		"gem",
		"#A8E0F0",
		"crystal",
		"Glass",
		"Shed by a ghost who finally got to say goodbye.",
		{
			accent = "#E8FAFF",
			specialty = "power",
		}
	),
	m(
		"wispstone",
		"Wispstone",
		6460000,
		"stone",
		"#5A7A60",
		"stone",
		"Slate",
		"A friendly wisp lives inside and wanders out at night.",
		{
			accent = "#A8FFE8",
			specialty = "luck",
		}
	),
	m(
		"wispcopper",
		"Wispcopper",
		6570000,
		"metal",
		"#D07A4A",
		"metal",
		"Metal",
		"Copper that sprouts little green wisps instead of rust.",
		{
			accent = "#A8FFD8",
			specialty = "power",
		}
	),
	m(
		"wisplantern",
		"Wisplantern Wood",
		6680000,
		"wood",
		"#8A4E2A",
		"wood",
		"Wood",
		"Seed pods hang from it like little paper lanterns.",
		{
			accent = "#FFB45A",
			specialty = "luck",
		}
	),
	m(
		"fireflyamber",
		"Firefly Amber",
		6790000,
		"organic",
		"#D87A20",
		"crystal",
		"Glass",
		"A whole summer evening of fireflies, set in amber.",
		{
			accent = "#FFF08A",
			specialty = "luck",
		}
	),
	m(
		"candlestone",
		"Candlestone",
		6900000,
		"stone",
		"#E8D0A0",
		"stone",
		"Marble",
		"Old wax drips down it, and the wicks never burn out.",
		{
			accent = "#FFC860",
			specialty = "power",
		}
	),
	m(
		"guardianiron",
		"Guardian Iron",
		6980000,
		"metal",
		"#5A5560",
		"metal",
		"Metal",
		"Plate torn from the Iron Guardian.",
		{
			accent = "#FF7A2A",
			boss = "guardian",
		}
	),
	m(
		"lanternbrass",
		"Lanternbrass",
		7010000,
		"metal",
		"#C89A3A",
		"metal",
		"Foil",
		"Lantern brass with a flame that never needs oil.",
		{
			accent = "#FFD27A",
			specialty = "luck",
		}
	),
	m(
		"bansheegale",
		"Banshee Gale",
		7130000,
		"elemental",
		"#6A7890",
		"stone",
		"Slate",
		"Wind that howls even when it's shut in a box.",
		{
			accent = "#D8F0FF",
			specialty = "control",
		}
	),
	m(
		"ghostjelly",
		"Ghostjelly",
		7250000,
		"organic",
		"#C0B8F0",
		"crystal",
		"Glass",
		"A see-through jellyfish that swims through the air.",
		{
			accent = "#EEE8FF",
			specialty = "control",
		}
	),
	m(
		"ghostroot",
		"Ghostroot",
		7370000,
		"wood",
		"#B6B2C6",
		"wood",
		"Wood",
		"Its roots go down further than the ground does.",
		{
			accent = "#CFF2FF",
			specialty = "control",
		}
	),
	m(
		"ghostnebula",
		"Ghost Nebula",
		7490000,
		"cosmic",
		"#5A9A80",
		"crystal",
		"Glass",
		"A nebula shaped just like a ghost. It even says boo.",
		{
			accent = "#D8F4FF",
			specialty = "control",
		}
	),
	m(
		"hauntwood",
		"Hauntwood",
		7610000,
		"wood",
		"#4A3E52",
		"wood",
		"Wood",
		"The knots blink whenever you look away.",
		{
			accent = "#FFE06A",
			specialty = "power",
		}
	),
	m(
		"mastfire",
		"Mastfire",
		7740000,
		"elemental",
		"#3A4A8A",
		"metal",
		"Metal",
		"Blue fire that dances on ship masts before a storm.",
		{
			accent = "#A8D8FF",
			specialty = "control",
		}
	),
	m(
		"soulgarnet",
		"Soul Garnet",
		7870000,
		"gem",
		"#8A2038",
		"crystal",
		"Glass",
		"Deep red and warm, with a slow heartbeat inside.",
		{
			accent = "#FF8AA8",
			specialty = "power",
		}
	),
	m(
		"gloamstone",
		"Gloamstone",
		8000000,
		"stone",
		"#3E3458",
		"stone",
		"Slate",
		"Cut at dusk, and it's stayed dusk inside ever since.",
		{
			accent = "#FFB86A",
			specialty = "control",
		}
	),
	m(
		"gloamsteel",
		"Gloamsteel",
		8130000,
		"metal",
		"#4A4A7A",
		"metal",
		"Metal",
		"Steel the colour of the sky just after sunset.",
		{
			accent = "#FFC8E8",
			specialty = "power",
		}
	),
	m(
		"slumberwood",
		"Slumberwood",
		8260000,
		"wood",
		"#9C88C0",
		"wood",
		"Wood",
		"Smells of lavender. Try not to yawn mid-swing.",
		{
			accent = "#EAD6FF",
			specialty = "control",
		}
	),
	m(
		"slumberhoney",
		"Slumber Honey",
		8400000,
		"organic",
		"#F0C060",
		"crystal",
		"Glass",
		"One spoonful and you'll sleep like a bear in winter.",
		{
			accent = "#FFF0C0",
			specialty = "power",
		}
	),
	m(
		"slumbersapphire",
		"Slumber Sapphire",
		8540000,
		"gem",
		"#3A4AB8",
		"crystal",
		"Glass",
		"Blue as the hour when everyone is fast asleep.",
		{
			accent = "#B8C8FF",
			specialty = "luck",
		}
	),
	m(
		"lullabystone",
		"Lullaby Stone",
		8680000,
		"stone",
		"#C8A8C8",
		"stone",
		"Slate",
		"Hums so softly that the nails fall asleep first.",
		{
			accent = "#FFF0C8",
			specialty = "power",
		}
	),
	m(
		"dreamsnow",
		"Dreamsnow",
		8820000,
		"elemental",
		"#F0D0E0",
		"crystal",
		"Snow",
		"Pink snow that only falls in dreams. Still cold, though.",
		{
			accent = "#FFF0FA",
			specialty = "power",
		}
	),
	m(
		"astralmist",
		"Astral Mist",
		8970000,
		"cosmic",
		"#6A4AB0",
		"crystal",
		"Glass",
		"The fog your spirit wanders through at night. Bring a scarf.",
		{
			accent = "#D8C8FF",
			specialty = "luck",
		}
	),
	m(
		"glowwormoak",
		"Glowworm Oak",
		9120000,
		"wood",
		"#4A3A2C",
		"wood",
		"Wood",
		"Thousands of tiny glowworms call this old log home.",
		{
			accent = "#7AFFE0",
			specialty = "luck",
		}
	),
	m(
		"ghostowlplume",
		"Ghost Owl Plume",
		9270000,
		"organic",
		"#D8B890",
		"wood",
		"Fabric",
		"Owls bring it back from the other side, one feather at a time.",
		{
			accent = "#FFE8B0",
			specialty = "control",
		}
	),
	m(
		"spiritspark",
		"Spirit Spark",
		9420000,
		"elemental",
		"#6A5AC8",
		"crystal",
		"Glass",
		"A round little bolt of lightning that floats about, bored.",
		{
			accent = "#FFF0A0",
			specialty = "luck",
		}
	),
	m(
		"dawnwood",
		"Dawnwood",
		9570000,
		"wood",
		"#E8A890",
		"wood",
		"Wood",
		"Blushes pink every morning, right on time.",
		{
			accent = "#FFE2B8",
			specialty = "luck",
		}
	),
	m(
		"dawnspinel",
		"Dawn Spinel",
		9730000,
		"gem",
		"#F06A7A",
		"crystal",
		"Glass",
		"Rosy red, like the sky right before the sun shows up.",
		{
			accent = "#FFD8B0",
			specialty = "control",
		}
	),
	m(
		"dawnsilver",
		"Dawnsilver",
		9890000,
		"metal",
		"#E8C8C0",
		"metal",
		"Metal",
		"Silver that catches the first light of day and keeps it.",
		{
			accent = "#FFE0C0",
			specialty = "control",
		}
	),
	m(
		"sunshower",
		"Sunshower",
		10100000,
		"elemental",
		"#F0D878",
		"crystal",
		"Glass",
		"Rain falls from it while the sun shines through. Lucky!",
		{
			accent = "#FFF8D8",
			specialty = "luck",
		}
	),
	m(
		"sunbeamtopaz",
		"Sunbeam Topaz",
		10200000,
		"gem",
		"#F8C040",
		"crystal",
		"Glass",
		"A sunbeam got stuck inside and decided to stay.",
		{
			accent = "#FFF4C0",
			specialty = "luck",
		}
	),
	m(
		"cradlemoon",
		"Cradle Moon",
		10400000,
		"cosmic",
		"#E8E0C0",
		"crystal",
		"Glass",
		"A sleepy crescent moon, rocking gently in its sleep.",
		{
			accent = "#FFF8E0",
			specialty = "control",
		}
	),
	m(
		"musicboxgold",
		"Music Box Gold",
		10600000,
		"metal",
		"#E0B050",
		"metal",
		"Foil",
		"Wind it up and it plays the tune you fell asleep to.",
		{
			accent = "#FFF0B8",
			specialty = "luck",
		}
	),
	m(
		"nightmarehide",
		"Nightmare Hide",
		10700000,
		"organic",
		"#4A2A4A",
		"wood",
		"Leather",
		"Skin of the thing under the bed. It wants it back.",
		{
			accent = "#FF5A6A",
			specialty = "power",
		}
	),
	m(
		"veilscry",
		"Veilscry Stone",
		10900000,
		"stone",
		"#2D4A5D",
		"stone",
		"Slate",
		"Polished for seeing things that haven't happened yet.",
		{
			accent = "#9AF8FF",
			specialty = "control",
		}
	),
	m(
		"oracleopal",
		"Oracle Opal",
		11100000,
		"gem",
		"#6A4A9A",
		"crystal",
		"Glass",
		"It shows you tomorrow, but only the boring bits.",
		{
			accent = "#FFE8A0",
			specialty = "power",
		}
	),
	m(
		"dreamcomet",
		"Dreamcomet",
		11300000,
		"cosmic",
		"#E89AC0",
		"crystal",
		"Glass",
		"A comet that only flies past while you're asleep.",
		{
			accent = "#FFE0F0",
			specialty = "power",
		}
	),
	m(
		"thresholdstone",
		"Threshold Stone",
		11500000,
		"stone",
		"#C8A890",
		"stone",
		"Marble",
		"Step over it and you're not quite anywhere.",
		{
			accent = "#8AF0FF",
			specialty = "luck",
		}
	),
	m(
		"veilwood",
		"Veilwood",
		11700000,
		"wood",
		"#B0C8B8",
		"wood",
		"Wood",
		"Thin as a curtain between here and somewhere else.",
		{
			accent = "#E8FAFF",
			specialty = "control",
		}
	),
	m(
		"twilighttide",
		"Twilight Tide",
		11800000,
		"elemental",
		"#2A6A8A",
		"crystal",
		"Glass",
		"Sea water scooped up at sunset, still warm and gold.",
		{
			accent = "#FFB878",
			specialty = "control",
		}
	),
	m(
		"borealbronze",
		"Boreal Bronze",
		12000000,
		"metal",
		"#9A7A4A",
		"metal",
		"Metal",
		"Bronze that shimmers green whenever the north wind blows.",
		{
			accent = "#7AFFB8",
			specialty = "power",
		}
	),
	m(
		"auroraice",
		"Aurora Ice",
		12200000,
		"elemental",
		"#9AE8E0",
		"crystal",
		"Ice",
		"Ice that froze while the northern lights were out.",
		{
			accent = "#E0A8FF",
			specialty = "control",
		}
	),
	m(
		"borealite",
		"Borealite",
		12400000,
		"gem",
		"#C84A7A",
		"crystal",
		"Glass",
		"Pink and green lights ripple across it like a polar sky.",
		{
			accent = "#8AFFC0",
			specialty = "power",
		}
	),
	m(
		"foxspiritfur",
		"Foxspirit Fur",
		12600000,
		"organic",
		"#E07A3A",
		"wood",
		"Fabric",
		"A fox spirit's tail fur, flickering with blue foxfire.",
		{
			accent = "#9AE8FF",
			specialty = "luck",
		}
	),
	m(
		"pixieglass",
		"Pixie Glass",
		12900000,
		"gem",
		"#B8F0D0",
		"crystal",
		"Glass",
		"Fairies make windows out of it. Very small windows.",
		{
			accent = "#FFD8F8",
			specialty = "luck",
		}
	),
	m(
		"skywhalehide",
		"Skywhale Hide",
		13100000,
		"organic",
		"#6A8AB8",
		"stone",
		"Slate",
		"Hide of a whale that swims through the clouds, singing.",
		{
			accent = "#E8F8FF",
			specialty = "control",
		}
	),
	m(
		"moonbow",
		"Moonbow",
		13300000,
		"elemental",
		"#D8C8F0",
		"crystal",
		"Glass",
		"A rainbow made of moonlight, pale and a little shy.",
		{
			accent = "#FFF8E8",
			specialty = "power",
		}
	),
	m(
		"emberwisp",
		"Ember Wisp",
		13500000,
		"elemental",
		"#A83A20",
		"stone",
		"CrackedLava",
		"Tiny fire spirits nest in it and nibble on the edges.",
		{
			accent = "#FFC060",
			specialty = "luck",
		}
	),
	m(
		"soulfireopal",
		"Soulfire Opal",
		13700000,
		"gem",
		"#2D3A6D",
		"crystal",
		"Glass",
		"Blue flames dance inside, but it's cold to the touch.",
		{
			accent = "#7AE8FF",
			specialty = "control",
		}
	),
	m(
		"wishlight",
		"Wishlight",
		14000000,
		"cosmic",
		"#F0D060",
		"crystal",
		"Glass",
		"Fell out of the sky right after somebody made a wish.",
		{
			accent = "#FFF8D0",
			specialty = "luck",
		}
	),
	m(
		"dreamgatestone",
		"Dreamgate Stone",
		14200000,
		"stone",
		"#A85A88",
		"stone",
		"Marble",
		"Half of an archway that only opens while you sleep.",
		{
			accent = "#FFD8F8",
			specialty = "power",
		}
	),
	m(
		"luciddiamond",
		"Lucid Diamond",
		14400000,
		"gem",
		"#C8D8FF",
		"crystal",
		"Glass",
		"Look into it and you know you're dreaming.",
		{
			accent = "#F8F8FF",
			specialty = "luck",
		}
	),
	m(
		"pocketmoon",
		"Pocket Moon",
		14700000,
		"cosmic",
		"#7AA0E8",
		"stone",
		"Slate",
		"A whole blue moon, small enough to fit in your pocket.",
		{
			accent = "#E8F0FF",
			specialty = "control",
		}
	),
	m(
		"starwell",
		"Starwell",
		14900000,
		"cosmic",
		"#1E3A6A",
		"stone",
		"Slate",
		"Drop a coin in and a star climbs back out.",
		{
			accent = "#FFE8A8",
			specialty = "luck",
		}
	),
	m(
		"twilightrift",
		"Twilight Rift",
		15100000,
		"cosmic",
		"#6A3A8A",
		"crystal",
		"Glass",
		"A gap between day and night you could almost squeeze through.",
		{
			accent = "#FFB86A",
			specialty = "control",
		}
	),
	m(
		"afterglow",
		"Afterglow",
		15400000,
		"cosmic",
		"#F08A5A",
		"crystal",
		"Glass",
		"The warm light a star leaves behind when it's gone.",
		{
			accent = "#FFE0A8",
			specialty = "power",
		}
	),
	m(
		"auroraveil",
		"Aurora Veil",
		15600000,
		"cosmic",
		"#1E5A50",
		"crystal",
		"Glass",
		"The northern lights, folded up like a silk scarf.",
		{
			accent = "#8AFFB0",
			specialty = "luck",
		}
	),
	m(
		"worldseam",
		"Worldseam",
		15900000,
		"cosmic",
		"#2A2A5A",
		"stone",
		"Slate",
		"Where two worlds were stitched together, a bit crooked.",
		{
			accent = "#8AE8FF",
			specialty = "control",
		}
	),
	m(
		"worldtree",
		"Worldtree Bark",
		16200000,
		"wood",
		"#7A5A34",
		"wood",
		"Wood",
		"Its branches hold up the worlds, and its leaves are pure gold.",
		{
			accent = "#FFD86A",
			specialty = "power",
		}
	),
	-- Divine
	m(
		"serpentcrystal",
		"Serpent Crystal",
		16300000,
		"gem",
		"#8A7AFF",
		"crystal",
		"Glass",
		"Scales of the Crystal Serpent.",
		{
			accent = "#E0D8FF",
			boss = "serpent",
		}
	),
	m(
		"templecedar",
		"Temple Cedar",
		16400000,
		"wood",
		"#A8603E",
		"wood",
		"Wood",
		"Fragrant beams that once held up a temple roof.",
		{
			specialty = "control",
		}
	),
	m(
		"altargranite",
		"Altar Granite",
		16700000,
		"stone",
		"#8C7C84",
		"stone",
		"Granite",
		"Worn smooth by a thousand years of offerings.",
		{
			specialty = "control",
		}
	),
	m(
		"bellbronze",
		"Bellbronze",
		17000000,
		"metal",
		"#B07A3E",
		"metal",
		"Metal",
		"Cast for a bell that rings above the clouds.",
		{
			specialty = "luck",
		}
	),
	m(
		"dovedown",
		"Dove Down",
		17300000,
		"organic",
		"#D4D0DC",
		"wood",
		"Fabric",
		"Soft grey down from the temple doves. Coo.",
		{
			specialty = "power",
		}
	),
	m(
		"sacredolive",
		"Sacred Olive",
		17500000,
		"wood",
		"#7A8A44",
		"wood",
		"Wood",
		"Cut from the grove where the gods made peace.",
		{
			accent = "#B8E070",
			specialty = "luck",
		}
	),
	m(
		"templepillar",
		"Temple Pillar",
		17800000,
		"stone",
		"#E2D6BE",
		"stone",
		"Limestone",
		"A fluted column chipped from a temple in the sky.",
		{
			specialty = "power",
		}
	),
	m(
		"censerbrass",
		"Censer Brass",
		18100000,
		"metal",
		"#A88038",
		"metal",
		"Metal",
		"Swing it on its chains and the room smells holy.",
		{
			specialty = "power",
		}
	),
	m(
		"relicbone",
		"Relic Bone",
		18400000,
		"organic",
		"#E0CCA0",
		"stone",
		"Limestone",
		"An old saint's knucklebone. Knock politely.",
		{
			specialty = "control",
		}
	),
	m(
		"nimbusstone",
		"Nimbus Stone",
		18700000,
		"elemental",
		"#BBC4DB",
		"stone",
		"Slate",
		"A rain cloud that decided to get serious.",
		{
			accent = "#F0F4FF",
			specialty = "luck",
		}
	),
	m(
		"cherubquartz",
		"Cherub Quartz",
		19000000,
		"gem",
		"#F4C4D0",
		"crystal",
		"Glass",
		"Rosy and round-cheeked, like a sleepy cherub.",
		{
			specialty = "power",
		}
	),
	m(
		"skypine",
		"Skypine",
		19400000,
		"wood",
		"#6AA898",
		"wood",
		"Wood",
		"A pine so tall its top pokes through heaven's floor.",
		{
			specialty = "luck",
		}
	),
	m(
		"covenantslate",
		"Covenant Slate",
		19700000,
		"stone",
		"#3E6A6A",
		"stone",
		"Slate",
		"Rules carved by a very large, very patient finger.",
		{
			specialty = "control",
		}
	),
	m(
		"domecopper",
		"Dome Copper",
		20000000,
		"metal",
		"#4FAE96",
		"metal",
		"CorrodedMetal",
		"Green copper from the dome of a sky cathedral.",
		{
			specialty = "control",
		}
	),
	m(
		"heraldconch",
		"Herald Conch",
		20300000,
		"organic",
		"#F0A4B4",
		"crystal",
		"Marble",
		"Blow into it and the sea gods come to listen.",
		{
			specialty = "power",
		}
	),
	m(
		"zephyrstone",
		"Zephyr Stone",
		20700000,
		"elemental",
		"#A8DCCC",
		"stone",
		"Slate",
		"The gentle west wind, carved into a curl of stone.",
		{
			specialty = "control",
		}
	),
	m(
		"vesperamethyst",
		"Vesper Amethyst",
		21000000,
		"gem",
		"#7A4AB8",
		"crystal",
		"Glass",
		"Purple as the sky when the evening bells ring.",
		{
			accent = "#FFE8C0",
			specialty = "power",
		}
	),
	m(
		"mannabark",
		"Manna Bark",
		21400000,
		"wood",
		"#C2AE84",
		"wood",
		"Wood",
		"Sweet white flakes fall out whenever you knock it.",
		{
			specialty = "control",
		}
	),
	m(
		"shrinealabaster",
		"Shrine Alabaster",
		21700000,
		"stone",
		"#EADCC6",
		"stone",
		"Marble",
		"Soft, milky stone that sculptors save for angels.",
		{
			specialty = "luck",
		}
	),
	m(
		"trumpetbrass",
		"Trumpet Brass",
		22100000,
		"metal",
		"#E0B03A",
		"metal",
		"Metal",
		"Hammered from the trumpets that announce the gods.",
		{
			specialty = "luck",
		}
	),
	m(
		"skysteedhide",
		"Skysteed Hide",
		22400000,
		"organic",
		"#C8CCD8",
		"wood",
		"Leather",
		"From a flying horse that sheds a lot in spring.",
		{
			specialty = "luck",
		}
	),
	m(
		"holysnow",
		"Holy Snow",
		22800000,
		"elemental",
		"#EEF0F6",
		"crystal",
		"Snow",
		"Snow from heaven. It falls upward if you let it.",
		{
			specialty = "control",
		}
	),
	m(
		"edenjade",
		"Eden Jade",
		23200000,
		"gem",
		"#319A61",
		"crystal",
		"Glass",
		"Green as the lawns of paradise, and just as cool.",
		{
			specialty = "luck",
		}
	),
	m(
		"oasispalm",
		"Oasis Palm",
		23600000,
		"wood",
		"#C89858",
		"wood",
		"Wood",
		"Shade from a beach where the sun never sets.",
		{
			specialty = "power",
		}
	),
	m(
		"skystairslate",
		"Skystair Slate",
		23900000,
		"stone",
		"#6E7C98",
		"stone",
		"Slate",
		"One step from the staircase that climbs to heaven.",
		{
			specialty = "power",
		}
	),
	m(
		"angelsilver",
		"Angelsilver",
		24300000,
		"metal",
		"#C8D2E4",
		"metal",
		"Metal",
		"Silver so pure it rings like an angel laughing.",
		{
			specialty = "power",
		}
	),
	m(
		"sunwheelbeetle",
		"Sunwheel Beetle",
		24700000,
		"organic",
		"#7A9A30",
		"stone",
		"Slate",
		"Shell of the beetle that rolls the sun across the sky.",
		{
			specialty = "control",
		}
	),
	m(
		"heavenhail",
		"Heaven Hail",
		25200000,
		"elemental",
		"#9CC0E4",
		"crystal",
		"Ice",
		"Hail the size of fists, thrown by a cross sky.",
		{
			accent = "#E8F6FF",
			specialty = "power",
		}
	),
	m(
		"wingwood",
		"Wingwood",
		25600000,
		"wood",
		"#E0D4BC",
		"wood",
		"Wood",
		"Pale wood with a grain like folded feathers.",
		{
			specialty = "control",
		}
	),
	m(
		"cloudmarble",
		"Cloudmarble",
		26000000,
		"stone",
		"#DFE2F1",
		"stone",
		"Marble",
		"Marble so soft-looking you want to nap on it.",
		{
			accent = "#F4F8FF",
			specialty = "control",
		}
	),
	m(
		"aegisplate",
		"Aegis Plate",
		26400000,
		"metal",
		"#7A92C0",
		"metal",
		"Metal",
		"A shield so shiny that monsters trip on the glare.",
		{
			specialty = "luck",
		}
	),
	m(
		"goldenfleece",
		"Golden Fleece",
		26900000,
		"organic",
		"#E4AE3E",
		"wood",
		"Fabric",
		"Heroes sailed across the world for this rug.",
		{
			specialty = "power",
		}
	),
	m(
		"starriversilt",
		"Star River Silt",
		27300000,
		"cosmic",
		"#3E4A9A",
		"stone",
		"Sand",
		"Silt from the river of stars that crosses the sky.",
		{
			accent = "#F0F0FF",
			specialty = "luck",
		}
	),
	m(
		"lotuswood",
		"Lotuswood",
		27700000,
		"wood",
		"#F0C0CC",
		"wood",
		"Wood",
		"Floats on still water and blooms when you strike it.",
		{
			accent = "#FFE8A0",
			specialty = "luck",
		}
	),
	m(
		"votivestone",
		"Votive Stone",
		28200000,
		"stone",
		"#6A5A50",
		"stone",
		"Slate",
		"Dotted with little candle flames that never blow out.",
		{
			accent = "#FFC060",
			specialty = "power",
		}
	),
	m(
		"templeelectrum",
		"Temple Electrum",
		28700000,
		"metal",
		"#CEC27A",
		"metal",
		"Foil",
		"Half gold, half silver, minted for temple coins.",
		{
			accent = "#FFF6C0",
			specialty = "power",
		}
	),
	m(
		"angeltear",
		"Angel Tear",
		29100000,
		"gem",
		"#A4D4F0",
		"crystal",
		"Glass",
		"Shed by an angel at a very happy wedding.",
		{
			accent = "#E8F8FF",
			specialty = "control",
		}
	),
	m(
		"edenloam",
		"Eden Loam",
		29600000,
		"elemental",
		"#6A4A2E",
		"stone",
		"Ground",
		"Garden soil from paradise. Plant a nail, get a tree.",
		{
			accent = "#FFE07A",
			specialty = "luck",
		}
	),
	m(
		"whitehartantler",
		"Whitehart Antler",
		30100000,
		"organic",
		"#EDE0C8",
		"stone",
		"Limestone",
		"Dropped by the white stag that leads heroes home.",
		{
			specialty = "control",
		}
	),
	m(
		"omencomet",
		"Omen Comet",
		30600000,
		"cosmic",
		"#4AB0D0",
		"crystal",
		"Glass",
		"A comet the gods send when something big is coming.",
		{
			accent = "#E0FFFF",
			specialty = "control",
		}
	),
	m(
		"lyrewood",
		"Lyrewood",
		31100000,
		"wood",
		"#8A78B4",
		"wood",
		"Wood",
		"Hum near it and it hums right back, in tune.",
		{
			accent = "#FFE8A0",
			specialty = "luck",
		}
	),
	m(
		"pearlgate",
		"Pearlgate",
		31600000,
		"stone",
		"#EEE2E8",
		"stone",
		"Marble",
		"Chipped off the pearly gate. Nobody noticed. Probably.",
		{
			accent = "#FFF4FA",
			specialty = "control",
		}
	),
	m(
		"angelplume",
		"Angel Plume",
		32200000,
		"organic",
		"#F2EADC",
		"wood",
		"Fabric",
		"One feather from an angel's wing. They grow back.",
		{
			accent = "#FFF0B8",
			specialty = "power",
		}
	),
	m(
		"blessedice",
		"Blessed Ice",
		32700000,
		"elemental",
		"#B4E2F6",
		"crystal",
		"Ice",
		"Holy water, frozen solid and twice as blessed.",
		{
			accent = "#F0FCFF",
			specialty = "luck",
		}
	),
	m(
		"cherubrosegold",
		"Cherub Rose Gold",
		33200000,
		"metal",
		"#E4A08E",
		"metal",
		"Foil",
		"Soft pink gold, warm as a cherub's cheek.",
		{
			accent = "#FFD0D8",
			specialty = "control",
		}
	),
	m(
		"psalmopal",
		"Psalm Opal",
		33800000,
		"gem",
		"#8ED8C8",
		"crystal",
		"Glass",
		"Every colour in it sings a different verse.",
		{
			accent = "#C8FFF0",
			specialty = "luck",
		}
	),
	m(
		"elysiumdust",
		"Elysium Dust",
		34300000,
		"cosmic",
		"#B8D890",
		"stone",
		"Sand",
		"Dust from the fields where heroes rest forever.",
		{
			accent = "#FFF8C0",
			specialty = "power",
		}
	),
	m(
		"nectarwood",
		"Nectarwood",
		34900000,
		"wood",
		"#DC9636",
		"wood",
		"Wood",
		"Drips the nectar the gods drink at breakfast.",
		{
			accent = "#FFD070",
			specialty = "control",
		}
	),
	m(
		"prophetstone",
		"Prophet Stone",
		35500000,
		"stone",
		"#4E5C7C",
		"stone",
		"Slate",
		"It already knows where your nail will land.",
		{
			accent = "#FFE08A",
			specialty = "luck",
		}
	),
	m(
		"angelhair",
		"Angel Hair",
		36100000,
		"organic",
		"#F0DA9A",
		"wood",
		"Fabric",
		"Not the pasta. Fine golden curls from an angel.",
		{
			specialty = "luck",
		}
	),
	m(
		"skyriver",
		"Skyriver",
		36700000,
		"elemental",
		"#3A96DC",
		"crystal",
		"Glass",
		"Water from the river that flows across the sky.",
		{
			accent = "#C0F0FF",
			specialty = "control",
		}
	),
	m(
		"seraphsteel",
		"Seraph Steel",
		37300000,
		"metal",
		"#B4C0D6",
		"metal",
		"Metal",
		"Forged for the swords that guard the garden gate.",
		{
			accent = "#FFD080",
			specialty = "luck",
		}
	),
	m(
		"fountainberyl",
		"Fountain Beryl",
		37900000,
		"gem",
		"#38C4BA",
		"crystal",
		"Glass",
		"Fished from the fountain that keeps the gods young.",
		{
			accent = "#C0FFF8",
			specialty = "power",
		}
	),
	m(
		"rosemoon",
		"Rose Moon",
		38500000,
		"cosmic",
		"#F0C0D4",
		"crystal",
		"Glass",
		"A pink moon that only rises over paradise.",
		{
			accent = "#FFF0F8",
			specialty = "luck",
		}
	),
	m(
		"haloash",
		"Halo Ash",
		39100000,
		"wood",
		"#D8C8A6",
		"wood",
		"Wood",
		"Every knot in its grain wears a tiny halo.",
		{
			accent = "#FFF0B0",
			specialty = "power",
		}
	),
	m(
		"sanctumstone",
		"Sanctum Stone",
		39800000,
		"stone",
		"#D6C49C",
		"stone",
		"Marble",
		"Nothing bad can happen while you stand on it.",
		{
			accent = "#FFE8A0",
			specialty = "power",
		}
	),
	m(
		"ambrosiacomb",
		"Ambrosia Comb",
		40400000,
		"organic",
		"#EEA42E",
		"crystal",
		"Glass",
		"Honey of the gods. One taste and you live forever.",
		{
			accent = "#FFE080",
			specialty = "control",
		}
	),
	m(
		"rainbowspan",
		"Rainbow Span",
		41100000,
		"elemental",
		"#B48AE0",
		"crystal",
		"Glass",
		"A slice of the bridge the gods walk home on.",
		{
			accent = "#FFE0F8",
			specialty = "control",
		}
	),
	m(
		"halogold",
		"Halo Gold",
		41800000,
		"metal",
		"#F0C03E",
		"metal",
		"Foil",
		"Melted down from halos that slipped off in the rain.",
		{
			accent = "#FFF4B0",
			specialty = "power",
		}
	),
	m(
		"hymnalquartz",
		"Hymnal Quartz",
		42500000,
		"gem",
		"#C8B8EE",
		"crystal",
		"Glass",
		"Tap it and a hundred tiny voices sing along.",
		{
			accent = "#F0E8FF",
			specialty = "power",
		}
	),
	m(
		"seventhheaven",
		"Seventh Heaven",
		43200000,
		"cosmic",
		"#8AA6EE",
		"stone",
		"Slate",
		"Seven skies up, and the view is worth the climb.",
		{
			accent = "#FFF0C0",
			specialty = "control",
		}
	),
	m(
		"seraphmarble",
		"Seraph Marble",
		43900000,
		"stone",
		"#F0EAE0",
		"stone",
		"Marble",
		"White marble laced with gold, with tiny wings carved in.",
		{
			specialty = "control",
		}
	),
	m(
		"paradisesilk",
		"Paradise Silk",
		44600000,
		"organic",
		"#E88CB8",
		"wood",
		"Fabric",
		"Spun by silkworms that only eat paradise leaves.",
		{
			specialty = "power",
		}
	),
	m(
		"glorycloud",
		"Glory Cloud",
		45300000,
		"elemental",
		"#F2C88E",
		"stone",
		"SmoothPlastic",
		"A sunset cloud that came down for a closer look.",
		{
			accent = "#FFF0C0",
			specialty = "power",
		}
	),
	m(
		"heavensapphire",
		"Heaven Sapphire",
		46100000,
		"gem",
		"#3A76E6",
		"crystal",
		"Glass",
		"Cut from the very blue of the noon sky.",
		{
			accent = "#B8E0FF",
			specialty = "luck",
		}
	),
	m(
		"dawnstar",
		"Dawnstar",
		46900000,
		"cosmic",
		"#E8B4D4",
		"crystal",
		"Glass",
		"The morning star, always the last to leave the party.",
		{
			accent = "#FFF8E0",
			specialty = "luck",
		}
	),
	m(
		"gloryroot",
		"Gloryroot",
		47600000,
		"wood",
		"#7A5636",
		"wood",
		"Wood",
		"Roots that grow up toward heaven instead of down.",
		{
			accent = "#FFE07A",
			specialty = "control",
		}
	),
	m(
		"reliquarystone",
		"Reliquary Stone",
		48400000,
		"stone",
		"#8A3044",
		"stone",
		"Slate",
		"Something very holy and very small sleeps inside.",
		{
			accent = "#FFB0C0",
			specialty = "power",
		}
	),
	m(
		"godseyeagate",
		"Godseye Agate",
		49200000,
		"gem",
		"#2E7A8A",
		"crystal",
		"Glass",
		"An agate with an eye in it. It never blinks.",
		{
			accent = "#FFD060",
			specialty = "control",
		}
	),
	m(
		"grailgold",
		"Grail Gold",
		50000000,
		"metal",
		"#E2A43A",
		"metal",
		"Foil",
		"Beaten from a cup that never runs dry.",
		{
			accent = "#FF6A7A",
			specialty = "luck",
		}
	),
	m(
		"heavenpearl",
		"Heaven Pearl",
		50800000,
		"organic",
		"#F0E6F2",
		"crystal",
		"Marble",
		"Big as an egg and bright as a full moon.",
		{
			accent = "#FFF0FF",
			specialty = "control",
		}
	),
	m(
		"zenithglass",
		"Zenith Glass",
		51700000,
		"cosmic",
		"#86CCEE",
		"crystal",
		"Glass",
		"From the very highest point of the sky.",
		{
			accent = "#FFFFFF",
			specialty = "control",
		}
	),
	m(
		"miraclediamond",
		"Miracle Diamond",
		52500000,
		"gem",
		"#E2EEFA",
		"crystal",
		"Glass",
		"Flawless, of course. It has been blessed twice.",
		{
			accent = "#FFFFFF",
			specialty = "luck",
		}
	),
	m(
		"wrathcloud",
		"Wrathcloud",
		53400000,
		"elemental",
		"#5A4E9A",
		"stone",
		"Slate",
		"A storm cloud with a very short temper.",
		{
			accent = "#FFF0A0",
			specialty = "luck",
		}
	),
	m(
		"edenwood",
		"Edenwood",
		54300000,
		"wood",
		"#6E9244",
		"wood",
		"Wood",
		"From the very first garden, and still growing.",
		{
			accent = "#FF8AA0",
			specialty = "luck",
		}
	),
	m(
		"sunshrinestone",
		"Sunshrine Stone",
		55200000,
		"stone",
		"#E8B860",
		"stone",
		"Sandstone",
		"Warm as noon, every hour of the day.",
		{
			accent = "#FFF0A0",
			specialty = "control",
		}
	),
	m(
		"daybreaktopaz",
		"Daybreak Topaz",
		56100000,
		"gem",
		"#F49A50",
		"crystal",
		"Glass",
		"Catches the first ray of every morning and keeps it.",
		{
			accent = "#FFE0A0",
			specialty = "power",
		}
	),
	m(
		"boltforgediron",
		"Boltforged Iron",
		57000000,
		"metal",
		"#4A5A8E",
		"metal",
		"Metal",
		"Forged from thunderbolts thrown down in a huff.",
		{
			accent = "#FFF080",
			specialty = "power",
		}
	),
	m(
		"paradiseplume",
		"Paradise Plume",
		58000000,
		"organic",
		"#E84A7A",
		"wood",
		"Fabric",
		"Tail feather of a bird that only lives in paradise.",
		{
			accent = "#FFD060",
			specialty = "power",
		}
	),
	m(
		"halonebula",
		"Halo Nebula",
		58900000,
		"cosmic",
		"#DE78AE",
		"crystal",
		"Glass",
		"A nebula that curled itself into a perfect halo.",
		{
			accent = "#FFE0F0",
			specialty = "power",
		}
	),
	m(
		"dragonscale",
		"Dragonscale",
		59600000,
		"organic",
		"#B8303A",
		"stone",
		"Slate",
		"Scales of the Scale Dragon, harder than steel.",
		{
			accent = "#FFB040",
			boss = "dragon",
		}
	),
	m(
		"solidsunbeam",
		"Solid Sunbeam",
		59900000,
		"elemental",
		"#FFE07A",
		"crystal",
		"Neon",
		"A ray of sunshine, caught and left to set.",
		{
			accent = "#FFFDE0",
			specialty = "luck",
		}
	),
	m(
		"goldenbough",
		"Golden Bough",
		60900000,
		"wood",
		"#C48A2C",
		"wood",
		"Wood",
		"One branch, golden apples, and very jealous gods.",
		{
			accent = "#FFE8A0",
			specialty = "luck",
		}
	),
	m(
		"thronestone",
		"Thronestone",
		61900000,
		"stone",
		"#5A3C80",
		"stone",
		"Slate",
		"Chipped from the seat of the king of the gods.",
		{
			accent = "#FFD86A",
			specialty = "luck",
		}
	),
	m(
		"crownemerald",
		"Crown Emerald",
		62900000,
		"gem",
		"#22A862",
		"crystal",
		"Glass",
		"The big green one, right at the front of the crown.",
		{
			accent = "#A0FFC0",
			specialty = "power",
		}
	),
	m(
		"chariotgold",
		"Chariot Gold",
		63900000,
		"metal",
		"#E2782E",
		"metal",
		"Foil",
		"Pried off the chariot that drags the sun around.",
		{
			accent = "#FFE070",
			specialty = "control",
		}
	),
	m(
		"spheresong",
		"Spheresong",
		65000000,
		"cosmic",
		"#4A3C9E",
		"stone",
		"Slate",
		"Every little planet in it hums a different note.",
		{
			accent = "#FFD8A0",
			specialty = "luck",
		}
	),
	m(
		"seraphflame",
		"Seraph Flame",
		66100000,
		"elemental",
		"#F0582A",
		"stone",
		"CrackedLava",
		"The fire that dances around the highest angels.",
		{
			accent = "#FFD060",
			specialty = "control",
		}
	),
	m(
		"throneruby",
		"Throne Ruby",
		67200000,
		"gem",
		"#C61E3A",
		"crystal",
		"Glass",
		"Prised from the armrest of the highest throne.",
		{
			accent = "#FF8A90",
			specialty = "luck",
		}
	),
	m(
		"godforgeiron",
		"Godforge Iron",
		68300000,
		"metal",
		"#5E5050",
		"metal",
		"Metal",
		"Fresh off the anvil of the smith of the gods.",
		{
			accent = "#FF8A3A",
			specialty = "luck",
		}
	),
	m(
		"starcrown",
		"Starcrown",
		69400000,
		"cosmic",
		"#2A3A80",
		"stone",
		"Slate",
		"Twelve stars in a ring, fit for the queen of heaven.",
		{
			accent = "#FFE880",
			specialty = "control",
		}
	),
	m(
		"godhearth",
		"Godhearth",
		70500000,
		"elemental",
		"#C4462A",
		"stone",
		"CrackedLava",
		"The gods' own hearth fire. It has never gone out.",
		{
			accent = "#FFB040",
			specialty = "control",
		}
	),
	m(
		"ardentspinel",
		"Ardent Spinel",
		71700000,
		"gem",
		"#EE5A7C",
		"crystal",
		"Glass",
		"Burns pink-hot, like a seraph's blush.",
		{
			accent = "#FFB8C8",
			specialty = "control",
		}
	),
	m(
		"empyreanore",
		"Empyrean Ore",
		72900000,
		"cosmic",
		"#D24A9A",
		"metal",
		"Metal",
		"Mined from heaven's top floor, where it is all fire.",
		{
			accent = "#FFE0A0",
			specialty = "luck",
		}
	),
	m(
		"firmamentstone",
		"Firmament Stone",
		74100000,
		"cosmic",
		"#2C50A8",
		"stone",
		"Slate",
		"A chip off the blue dome that holds the stars up.",
		{
			accent = "#FFF4C8",
			specialty = "control",
		}
	),
	m(
		"suncrown",
		"Suncrown",
		75300000,
		"cosmic",
		"#F89430",
		"crystal",
		"Foil",
		"The crown the sun wears to very formal occasions.",
		{
			accent = "#FFF0A0",
			specialty = "power",
		}
	),
	m(
		"choirnebula",
		"Choir Nebula",
		76600000,
		"cosmic",
		"#7448D4",
		"crystal",
		"Glass",
		"A whole choir of angels, singing in a star cloud.",
		{
			accent = "#FFD8F8",
			specialty = "luck",
		}
	),
	-- Transcendent
	m(
		"bedrockzero",
		"Bedrock Zero",
		77800000,
		"stone",
		"#5C5650",
		"stone",
		"Basalt",
		"The bottom layer of everything. There's nothing under it.",
		{
			specialty = "power",
		}
	),
	m(
		"clockringoak",
		"Clockring Oak",
		79100000,
		"wood",
		"#A0683C",
		"wood",
		"Wood",
		"Its growth rings tick, very quietly, like a clock.",
		{
			specialty = "control",
		}
	),
	m(
		"neverruststeel",
		"Neverrust Steel",
		80400000,
		"metal",
		"#9EA6B2",
		"metal",
		"DiamondPlate",
		"Left out in the rain for a billion years. Still shiny.",
		{
			specialty = "power",
		}
	),
	m(
		"axiomstone",
		"Axiom Stone",
		81700000,
		"stone",
		"#DBD0EB",
		"stone",
		"Limestone",
		"It's true because it is. Try arguing with it.",
		{
			specialty = "control",
		}
	),
	m(
		"chickenoregg",
		"Chicken or Egg",
		83100000,
		"organic",
		"#EAD9B5",
		"wood",
		"Fabric",
		"Which came first? Honestly, this hammer did.",
		{
			specialty = "luck",
		}
	),
	m(
		"pausedrain",
		"Paused Rain",
		84500000,
		"elemental",
		"#5E94C8",
		"crystal",
		"Glass",
		"Rain that stopped mid-fall and never got going again.",
		{
			accent = "#D0F2FF",
			specialty = "power",
		}
	),
	m(
		"hindsightquartz",
		"Hindsight Quartz",
		85900000,
		"gem",
		"#C8B0E0",
		"crystal",
		"Glass",
		"Crystal clear, but only once you look back at it.",
		{
			specialty = "luck",
		}
	),
	m(
		"pendulumbronze",
		"Pendulum Bronze",
		87300000,
		"metal",
		"#A86A32",
		"metal",
		"Metal",
		"Swings back and forth forever, and is never once late.",
		{
			specialty = "luck",
		}
	),
	m(
		"foreverwood",
		"Foreverwood",
		88700000,
		"wood",
		"#B5A68C",
		"wood",
		"Wood",
		"Always looks exactly like it did yesterday.",
		{
			specialty = "power",
		}
	),
	m(
		"fateweaversilk",
		"Fateweaver Silk",
		90200000,
		"organic",
		"#D88AA0",
		"wood",
		"Fabric",
		"Silk spun by the ones who weave everybody's fate.",
		{
			specialty = "control",
		}
	),
	m(
		"entropyash",
		"Entropy Ash",
		91700000,
		"elemental",
		"#8C8890",
		"stone",
		"Ground",
		"The very last ash from the very last fire there will be.",
		{
			specialty = "luck",
		}
	),
	m(
		"momentgarnet",
		"Moment Garnet",
		93200000,
		"gem",
		"#A82A40",
		"crystal",
		"Glass",
		"One single second, pressed into a deep red stone.",
		{
			specialty = "power",
		}
	),
	m(
		"blankslate",
		"Blank Slate",
		94700000,
		"stone",
		"#5E6E80",
		"stone",
		"Slate",
		"Wipe it clean and start the whole universe over.",
		{
			specialty = "power",
		}
	),
	m(
		"hourglassbamboo",
		"Hourglass Bamboo",
		96300000,
		"wood",
		"#D6BE6E",
		"wood",
		"Wood",
		"Every hollow cane is full of trickling sand.",
		{
			specialty = "control",
		}
	),
	m(
		"clockspringbrass",
		"Clockspring Brass",
		97900000,
		"metal",
		"#D0A040",
		"metal",
		"Metal",
		"Keep it wound, or the whole universe stops ticking.",
		{
			specialty = "power",
		}
	),
	m(
		"primevalmoss",
		"Primeval Moss",
		99500000,
		"organic",
		"#5A8A44",
		"wood",
		"LeafyGrass",
		"The first green thing that ever grew. Be gentle.",
		{
			specialty = "power",
		}
	),
	m(
		"strataofages",
		"Strata of Ages",
		101000000,
		"stone",
		"#C0784A",
		"stone",
		"Sandstone",
		"Every age of the world, stacked up in neat layers.",
		{
			specialty = "control",
		}
	),
	m(
		"endlesstide",
		"Endless Tide",
		103000000,
		"elemental",
		"#2A8AA6",
		"crystal",
		"Glass",
		"The tide came in once and simply never went out.",
		{
			accent = "#8AF0FF",
			specialty = "luck",
		}
	),
	m(
		"fourfoldtimber",
		"Fourfold Timber",
		104000000,
		"wood",
		"#9A7AB8",
		"wood",
		"WoodPlanks",
		"Its grain runs four ways at once. Carpenters weep.",
		{
			specialty = "luck",
		}
	),
	m(
		"paradoxiron",
		"Paradox Iron",
		106000000,
		"metal",
		"#6A5A8A",
		"metal",
		"Metal",
		"Forged before it was ever mined. Don't ask how.",
		{
			specialty = "control",
		}
	),
	m(
		"multiversefoam",
		"Multiverse Foam",
		108000000,
		"cosmic",
		"#7AB8D8",
		"crystal",
		"Glass",
		"Every bubble is a whole universe. Try not to pop one.",
		{
			accent = "#E8F8FF",
			specialty = "control",
		}
	),
	m(
		"ouroborosscale",
		"Ouroboros Scale",
		110000000,
		"organic",
		"#3E8A52",
		"stone",
		"Slate",
		"From a snake biting its own tail. It's been at it forever.",
		{
			specialty = "control",
		}
	),
	m(
		"paradoxpine",
		"Paradox Pine",
		112000000,
		"wood",
		"#3E7A4E",
		"wood",
		"Wood",
		"Grew from its own seed. Try not to think about it.",
		{
			specialty = "luck",
		}
	),
	m(
		"echogranite",
		"Echo Granite",
		113000000,
		"stone",
		"#7E7A8A",
		"stone",
		"Granite",
		"Hit it once and you'll hear it a thousand times.",
		{
			accent = "#A8E0FF",
			specialty = "luck",
		}
	),
	m(
		"mobiussteel",
		"Mobius Steel",
		115000000,
		"metal",
		"#7EA2C0",
		"metal",
		"Metal",
		"A loop of steel with only one side. Go on, check.",
		{
			specialty = "luck",
		}
	),
	m(
		"hourglasstopaz",
		"Hourglass Topaz",
		117000000,
		"gem",
		"#EE9E2E",
		"crystal",
		"Glass",
		"There's a tiny hourglass inside, and the sand runs uphill.",
		{
			accent = "#FFE8A8",
			specialty = "power",
		}
	),
	m(
		"firstwind",
		"Firstwind",
		119000000,
		"elemental",
		"#A8E4D2",
		"crystal",
		"Glass",
		"The very first breeze that ever blew. Still going.",
		{
			accent = "#F0FFFA",
			specialty = "control",
		}
	),
	m(
		"primordialsoup",
		"Primordial Soup",
		121000000,
		"organic",
		"#8AB044",
		"crystal",
		"Glass",
		"Everything alive started here. It smells a bit funny.",
		{
			accent = "#E0FF8A",
			specialty = "power",
		}
	),
	m(
		"wormholestone",
		"Wormhole Stone",
		123000000,
		"cosmic",
		"#2E3E70",
		"stone",
		"Basalt",
		"Step in here and step out three galaxies over.",
		{
			accent = "#8AE8FF",
			specialty = "luck",
		}
	),
	m(
		"timelessnautilus",
		"Timeless Nautilus",
		125000000,
		"organic",
		"#E6B48A",
		"crystal",
		"Marble",
		"Its spiral goes round and round and never ends.",
		{
			specialty = "luck",
		}
	),
	m(
		"lastsundial",
		"Last Sundial",
		127000000,
		"stone",
		"#C89A4A",
		"stone",
		"Sandstone",
		"Its shadow points straight at the end of time.",
		{
			accent = "#FFD86A",
			specialty = "power",
		}
	),
	m(
		"zeropointalloy",
		"Zero Point Alloy",
		129000000,
		"metal",
		"#5A8C9C",
		"metal",
		"Metal",
		"Metal so still that not one atom dares to wiggle.",
		{
			accent = "#C8F8FF",
			specialty = "power",
		}
	),
	m(
		"multiversemaple",
		"Multiverse Maple",
		131000000,
		"wood",
		"#C8582A",
		"wood",
		"Wood",
		"Every leaf on it fell in a different universe.",
		{
			specialty = "control",
		}
	),
	m(
		"possibilityopal",
		"Possibility Opal",
		134000000,
		"gem",
		"#A6D8C8",
		"crystal",
		"Glass",
		"Tilt it and watch every future that could happen.",
		{
			accent = "#FFC8F0",
			specialty = "luck",
		}
	),
	m(
		"primalspark",
		"Primal Spark",
		136000000,
		"elemental",
		"#F0C43A",
		"stone",
		"Rock",
		"The very first spark, still fizzing after all this time.",
		{
			accent = "#FFF8A0",
			specialty = "control",
		}
	),
	m(
		"worldcornerstone",
		"World Cornerstone",
		138000000,
		"stone",
		"#A8A098",
		"stone",
		"Cobblestone",
		"Pull this one out and everything falls down.",
		{
			specialty = "control",
		}
	),
	m(
		"chronomothwing",
		"Chronomoth Wing",
		140000000,
		"organic",
		"#A8D88A",
		"wood",
		"Fabric",
		"Each eyespot on its wings is a tiny ticking clock.",
		{
			accent = "#FFE8A0",
			specialty = "control",
		}
	),
	m(
		"infinitychain",
		"Infinity Chain",
		143000000,
		"metal",
		"#6A7AA0",
		"metal",
		"Metal",
		"Start counting the links. You'll never, ever finish.",
		{
			accent = "#A8E8FF",
			specialty = "luck",
		}
	),
	m(
		"hypercubegem",
		"Hypercube Gem",
		145000000,
		"gem",
		"#3AA8B8",
		"crystal",
		"Glass",
		"A cube with one more corner than it should have.",
		{
			accent = "#A8FFF8",
			specialty = "control",
		}
	),
	m(
		"missingtexture",
		"Missing Texture",
		147000000,
		"cosmic",
		"#C43AC4",
		"stone",
		"SmoothPlastic",
		"Reality forgot to load this one. Hit it anyway!",
		{
			accent = "#FF7AFF",
			specialty = "control",
		}
	),
	m(
		"memorywood",
		"Memorywood",
		150000000,
		"wood",
		"#B07A8A",
		"wood",
		"Wood",
		"It remembers every nail that was ever driven into it.",
		{
			accent = "#FFC8E0",
			specialty = "power",
		}
	),
	m(
		"silencestone",
		"Silence Stone",
		152000000,
		"stone",
		"#6A8A9C",
		"stone",
		"Slate",
		"Hit it as hard as you like. You won't hear a thing.",
		{
			accent = "#D8ECFF",
			specialty = "power",
		}
	),
	m(
		"stillfire",
		"Stillfire",
		155000000,
		"elemental",
		"#E8702A",
		"crystal",
		"Glass",
		"A fire that stopped flickering. It's still very hot.",
		{
			accent = "#FFC86A",
			specialty = "power",
		}
	),
	m(
		"constantalloy",
		"Constant Alloy",
		157000000,
		"metal",
		"#B4B2C4",
		"metal",
		"Metal",
		"Like gravity and light speed, it simply never changes.",
		{
			specialty = "power",
		}
	),
	m(
		"memorycoral",
		"Memory Coral",
		160000000,
		"organic",
		"#E8806A",
		"stone",
		"Pebble",
		"A reef that grew from old memories. Some are yours.",
		{
			specialty = "power",
		}
	),
	m(
		"eternitysapphire",
		"Eternity Sapphire",
		163000000,
		"gem",
		"#2D4ACB",
		"crystal",
		"Glass",
		"Blue now, blue then, and blue forever after.",
		{
			accent = "#C8D8FF",
			specialty = "luck",
		}
	),
	m(
		"eyeofthestorm",
		"Eye of the Storm",
		165000000,
		"elemental",
		"#5A6A8C",
		"stone",
		"Slate",
		"Dead calm in the middle, and every storm ever around it.",
		{
			accent = "#D0D8FF",
			specialty = "luck",
		}
	),
	m(
		"firsttick",
		"First Tick",
		168000000,
		"cosmic",
		"#E8D49A",
		"crystal",
		"Glass",
		"The very first tick of the very first clock.",
		{
			accent = "#FFF8E0",
			specialty = "power",
		}
	),
	m(
		"evermoreash",
		"Evermore Ash",
		171000000,
		"wood",
		"#CBB89B",
		"wood",
		"Wood",
		"Its leaves never fall, not even at the end of time.",
		{
			accent = "#FFE8A0",
			specialty = "control",
		}
	),
	m(
		"fortuneemerald",
		"Fortune Emerald",
		174000000,
		"gem",
		"#2AB86A",
		"crystal",
		"Glass",
		"Rolled at odds so low that the dice gave up.",
		{
			accent = "#B8FFC8",
			specialty = "power",
		}
	),
	m(
		"truthstone",
		"Truthstone",
		176000000,
		"stone",
		"#CDE2EA",
		"stone",
		"Marble",
		"Nobody can tell a lie while holding it. Go on, try.",
		{
			accent = "#FFF0A8",
			specialty = "control",
		}
	),
	m(
		"bottledlightning",
		"Bottled Lightning",
		179000000,
		"elemental",
		"#6070E8",
		"crystal",
		"Glass",
		"Lightning in a bottle. Whatever you do, don't shake it.",
		{
			accent = "#FFF39A",
			specialty = "luck",
		}
	),
	m(
		"multiversealloy",
		"Multiverse Alloy",
		182000000,
		"metal",
		"#B87A8A",
		"metal",
		"Metal",
		"Every metal from every world, poured into one bar.",
		{
			accent = "#FFB0E0",
			specialty = "control",
		}
	),
	m(
		"everspore",
		"Everspore",
		185000000,
		"organic",
		"#7A5AA0",
		"wood",
		"Wood",
		"One big mushroom network that links every universe.",
		{
			accent = "#8AFFE0",
			specialty = "control",
		}
	),
	m(
		"dimensionprism",
		"Dimension Prism",
		188000000,
		"gem",
		"#B8C8F0",
		"crystal",
		"Glass",
		"Shine a light through it and get one beam per world.",
		{
			accent = "#FFE0A8",
			specialty = "power",
		}
	),
	m(
		"seedofseeds",
		"Seed of Seeds",
		191000000,
		"wood",
		"#6A8A3A",
		"wood",
		"Wood",
		"Every tree that ever grew started from this seed.",
		{
			accent = "#C8FF8A",
			specialty = "luck",
		}
	),
	m(
		"primordialclay",
		"Primordial Clay",
		195000000,
		"elemental",
		"#B8704A",
		"stone",
		"Ground",
		"Every world was first shaped out of this clay.",
		{
			specialty = "control",
		}
	),
	m(
		"clockheartgold",
		"Clockheart Gold",
		198000000,
		"metal",
		"#DAA840",
		"metal",
		"Foil",
		"The golden gear at the heart of time. Tick, tock.",
		{
			accent = "#FFF0A0",
			specialty = "luck",
		}
	),
	m(
		"monolithofages",
		"Monolith of Ages",
		201000000,
		"stone",
		"#3D344B",
		"stone",
		"Basalt",
		"It turns up whenever something big is about to happen.",
		{
			accent = "#FFE8A0",
			specialty = "luck",
		}
	),
	m(
		"pocketuniverse",
		"Pocket Universe",
		204000000,
		"cosmic",
		"#3D2A7D",
		"crystal",
		"Glass",
		"A whole universe that fits in your pocket. Snugly.",
		{
			accent = "#FFC8F0",
			specialty = "luck",
		}
	),
	m(
		"eyeofages",
		"Eye of Ages",
		208000000,
		"organic",
		"#3A8A8A",
		"stone",
		"Slate",
		"It has watched every moment ever, and isn't bored yet.",
		{
			accent = "#FFE070",
			specialty = "power",
		}
	),
	m(
		"timestream",
		"Timestream",
		211000000,
		"elemental",
		"#48C8A0",
		"crystal",
		"Glass",
		"Dip your hand in and pull out last Thursday.",
		{
			accent = "#C8FFE8",
			specialty = "control",
		}
	),
	m(
		"wishingdiamond",
		"Wishing Diamond",
		215000000,
		"gem",
		"#F8D4E4",
		"crystal",
		"Glass",
		"Every wish ever made ended up in here somewhere.",
		{
			accent = "#FFF0F8",
			specialty = "luck",
		}
	),
	m(
		"quantumcopper",
		"Quantum Copper",
		218000000,
		"metal",
		"#CB6841",
		"metal",
		"Metal",
		"Is it here or is it over there? Somehow, yes.",
		{
			accent = "#7AFFE8",
			specialty = "power",
		}
	),
	m(
		"aeonsequoia",
		"Aeon Sequoia",
		222000000,
		"wood",
		"#A0482A",
		"wood",
		"Wood",
		"Older than the stars it first grew up under.",
		{
			accent = "#FFD86A",
			specialty = "luck",
		}
	),
	m(
		"spacetimefabric",
		"Spacetime Fabric",
		226000000,
		"cosmic",
		"#2A3A7A",
		"crystal",
		"Fabric",
		"Stretch it, fold it, poke a hole in it. Just don't rip it.",
		{
			accent = "#E8F0FF",
			specialty = "control",
		}
	),
	m(
		"undyingflame",
		"Undying Flame",
		229000000,
		"elemental",
		"#FF6A3A",
		"crystal",
		"CrackedLava",
		"Blow it out and it simply lights itself again.",
		{
			accent = "#FFD070",
			specialty = "power",
		}
	),
	m(
		"aeonheart",
		"Aeon Heart",
		233000000,
		"organic",
		"#A83A4A",
		"wood",
		"Leather",
		"It beats once every thousand years. Wait for it...",
		{
			accent = "#FF7A9A",
			specialty = "luck",
		}
	),
	m(
		"mirrorworldgem",
		"Mirrorworld Gem",
		237000000,
		"gem",
		"#A8B8C8",
		"crystal",
		"Glass",
		"Look closely: your reflection waves back a bit late.",
		{
			accent = "#E8F8FF",
			specialty = "control",
		}
	),
	m(
		"nowsilver",
		"Nowsilver",
		241000000,
		"metal",
		"#C2CCD6",
		"metal",
		"Foil",
		"Liquid metal that only ever exists in the present.",
		{
			accent = "#E8F8FF",
			specialty = "luck",
		}
	),
	m(
		"destinymarble",
		"Destiny Marble",
		245000000,
		"stone",
		"#E6C2CE",
		"stone",
		"Marble",
		"Its swirls spell out your future, if you squint.",
		{
			accent = "#FF8AAE",
			specialty = "power",
		}
	),
	m(
		"dawnscarab",
		"Dawn Scarab",
		249000000,
		"organic",
		"#2D8A6D",
		"stone",
		"Slate",
		"Rolls the sun up into the sky every single morning.",
		{
			specialty = "control",
		}
	),
	m(
		"twinworldstone",
		"Twinworld Stone",
		253000000,
		"cosmic",
		"#4AA8A8",
		"stone",
		"Slate",
		"It's in two places at once, and both of them are heavy.",
		{
			accent = "#E0FFF8",
			specialty = "luck",
		}
	),
	m(
		"everbranch",
		"Everbranch",
		257000000,
		"wood",
		"#6AA84A",
		"wood",
		"Wood",
		"One branch from every tree that could ever grow.",
		{
			accent = "#9AFFD0",
			specialty = "control",
		}
	),
	m(
		"absolutezero",
		"Absolute Zero",
		261000000,
		"elemental",
		"#A8D8F0",
		"crystal",
		"Ice",
		"So cold even the atoms stopped for a little rest.",
		{
			accent = "#F0FCFF",
			specialty = "luck",
		}
	),
	m(
		"purethought",
		"Pure Thought",
		266000000,
		"gem",
		"#F0A8C8",
		"crystal",
		"Glass",
		"A thought so clear it set solid into crystal.",
		{
			accent = "#FFE0F0",
			specialty = "luck",
		}
	),
	m(
		"worldturtleshell",
		"Worldturtle Shell",
		270000000,
		"organic",
		"#6A8A5A",
		"stone",
		"Slate",
		"Carries a whole world on its back without complaining.",
		{
			specialty = "power",
		}
	),
	m(
		"fourthwall",
		"Fourth Wall",
		275000000,
		"stone",
		"#CABCA8",
		"stone",
		"Plaster",
		"Wait. Is it looking at you through the screen?",
		{
			accent = "#8AE8FF",
			specialty = "control",
		}
	),
	m(
		"timelineknot",
		"Timeline Knot",
		279000000,
		"cosmic",
		"#8A5AC8",
		"crystal",
		"Glass",
		"Every timeline, tied up in one big knot. Good luck.",
		{
			accent = "#FFE0C0",
			specialty = "control",
		}
	),
	m(
		"crossroadsoak",
		"Crossroads Oak",
		284000000,
		"wood",
		"#906A50",
		"wood",
		"Wood",
		"Each branch splits off at a choice you almost made.",
		{
			accent = "#A8E8FF",
			specialty = "power",
		}
	),
	m(
		"worldcoremagma",
		"Worldcore Magma",
		288000000,
		"elemental",
		"#E8501A",
		"stone",
		"CrackedLava",
		"The molten heart of every world, all at once.",
		{
			accent = "#FFA040",
			specialty = "luck",
		}
	),
	m(
		"kaleidoscopegem",
		"Kaleidoscope Gem",
		293000000,
		"gem",
		"#9A4AE0",
		"crystal",
		"Glass",
		"Turn it once and the whole world rearranges.",
		{
			accent = "#FFD8A0",
			specialty = "power",
		}
	),
	m(
		"paradoxgeode",
		"Paradox Geode",
		298000000,
		"stone",
		"#6D5A7D",
		"stone",
		"Rock",
		"Somehow it holds far more inside than outside.",
		{
			accent = "#FF9AE0",
			specialty = "power",
		}
	),
	m(
		"hyperspaceglass",
		"Hyperspace Glass",
		303000000,
		"cosmic",
		"#4A7AE8",
		"crystal",
		"Glass",
		"Look through it and the stars rush right past you.",
		{
			accent = "#E0F4FF",
			specialty = "power",
		}
	),
	m(
		"omnigem",
		"Omnigem",
		308000000,
		"gem",
		"#E83A8A",
		"crystal",
		"Glass",
		"Every gemstone ever, squeezed into one stubborn rock.",
		{
			accent = "#FFB0E8",
			specialty = "power",
		}
	),
	m(
		"infinitebanyan",
		"Infinite Banyan",
		313000000,
		"wood",
		"#7D5A3D",
		"wood",
		"Wood",
		"Its roots go down forever. Someone checked.",
		{
			accent = "#FFD86A",
			specialty = "control",
		}
	),
	m(
		"singularityseed",
		"Singularity Seed",
		318000000,
		"cosmic",
		"#4A1E4A",
		"crystal",
		"Basalt",
		"Everything that will ever exist, squeezed into a seed.",
		{
			accent = "#FFB0E0",
			specialty = "luck",
		}
	),
	m(
		"primordialruby",
		"Primordial Ruby",
		323000000,
		"gem",
		"#E03050",
		"crystal",
		"Glass",
		"Before this, nothing in the whole universe was red.",
		{
			accent = "#FFA080",
			specialty = "luck",
		}
	),
	m(
		"worldsedge",
		"World's Edge",
		329000000,
		"cosmic",
		"#5A7A9A",
		"stone",
		"Slate",
		"The last bit of universe before there isn't any.",
		{
			accent = "#FFE8A0",
			specialty = "control",
		}
	),
	m(
		"omegaplatinum",
		"Omega Platinum",
		334000000,
		"metal",
		"#D8D0C0",
		"metal",
		"Metal",
		"Forged in the last fire at the end of everything.",
		{
			accent = "#FFC08A",
			specialty = "power",
		}
	),
	m(
		"bigbangember",
		"Big Bang Ember",
		340000000,
		"elemental",
		"#FF8A3A",
		"crystal",
		"CrackedLava",
		"The last little ember of the Big Bang. Still warm.",
		{
			accent = "#FFE0A0",
			specialty = "control",
		}
	),
	m(
		"tabletoflaws",
		"Tablet of Laws",
		345000000,
		"stone",
		"#4A6A6A",
		"stone",
		"Slate",
		"The rules of the universe, carved in stone. No erasing.",
		{
			accent = "#8AF0E8",
			specialty = "control",
		}
	),
	m(
		"worldegg",
		"World Egg",
		351000000,
		"organic",
		"#F2C66A",
		"crystal",
		"Marble",
		"The whole universe hatched out of this. Mind the yolk!",
		{
			accent = "#FFF0B0",
			specialty = "control",
		}
	),
	m(
		"firstgold",
		"Firstgold",
		357000000,
		"metal",
		"#F0B040",
		"metal",
		"Foil",
		"The very first gold, older than any star.",
		{
			accent = "#FFF0B0",
			specialty = "control",
		}
	),
	m(
		"idealdiamond",
		"Ideal Diamond",
		363000000,
		"gem",
		"#D8F0F8",
		"crystal",
		"Glass",
		"The idea of a diamond, from before diamonds existed.",
		{
			accent = "#F0F8FF",
			specialty = "control",
		}
	),
	m(
		"lasttreeleft",
		"Last Tree Left",
		369000000,
		"wood",
		"#4A7A5A",
		"wood",
		"Wood",
		"The last tree left at the end of time. Still growing.",
		{
			accent = "#FFE88A",
			specialty = "luck",
		}
	),
	m(
		"pureluck",
		"Pure Luck",
		375000000,
		"cosmic",
		"#3ACB6A",
		"crystal",
		"Glass",
		"You didn't roll this one. It rolled you.",
		{
			accent = "#FFE070",
			specialty = "luck",
		}
	),
	m(
		"everythingstone",
		"Everything Stone",
		381000000,
		"cosmic",
		"#6A5AE0",
		"stone",
		"Slate",
		"A little bit of everything, including this hammer.",
		{
			accent = "#FFD8A8",
			specialty = "control",
		}
	),
	m(
		"infinitum",
		"Infinitum",
		387000000,
		"cosmic",
		"#E8A8E8",
		"crystal",
		"Glass",
		"Every colour there is, and a few that aren't.",
		{
			accent = "#FFF4B0",
			specialty = "power",
		}
	),
	m(
		"omniverseheart",
		"Omniverse Heart",
		394000000,
		"cosmic",
		"#E04A7A",
		"crystal",
		"Glass",
		"Every universe there is beats in time with this one.",
		{
			accent = "#FFE0F0",
			specialty = "luck",
		}
	),
	m(
		"originpoint",
		"Origin Point",
		400000000,
		"cosmic",
		"#F8D890",
		"crystal",
		"Marble",
		"Right here is where everything started. Mind the step.",
		{
			accent = "#FFF8E8",
			specialty = "control",
		}
	),
	m(
		"whisperwall",
		"Whisperwall",
		404000000,
		"stone",
		"#B8B0A0",
		"stone",
		"Plaster",
		"Lean in close. It has secrets, mostly about other walls.",
		{
			accent = "#DFDBD4",
			specialty = "luck",
		}
	),
	m(
		"treehousetimber",
		"Treehouse Timber",
		408000000,
		"wood",
		"#A07850",
		"wood",
		"WoodPlanks",
		"Every great plan was made in a treehouse built of this.",
		{
			accent = "#D4C2B0",
			specialty = "power",
		}
	),
	m(
		"paladinplate",
		"Paladin Plate",
		412000000,
		"metal",
		"#B8C0C8",
		"metal",
		"DiamondPlate",
		"Polished every morning, dented every afternoon.",
		{
			accent = "#DFE3E6",
			specialty = "control",
		}
	),
	m(
		"owleyetopaz",
		"Owl Eye Topaz",
		416000000,
		"gem",
		"#E8B040",
		"crystal",
		"Glass",
		"Sees perfectly in the dark. Judges you a bit.",
		{
			accent = "#F5DBA9",
			specialty = "control",
		}
	),
	m(
		"mermaidscale",
		"Mermaid Scale",
		421000000,
		"organic",
		"#48B8A8",
		"crystal",
		"Glass",
		"Shimmers green and blue, and hums when it's wet.",
		{
			accent = "#ADDFD8",
			specialty = "power",
		}
	),
	m(
		"waterfallglass",
		"Waterfall Glass",
		425000000,
		"elemental",
		"#6AB8E0",
		"crystal",
		"Glass",
		"A slice of waterfall, still falling very slowly.",
		{
			accent = "#BCDFF1",
			specialty = "luck",
		}
	),
	m(
		"saturnringice",
		"Saturn Ring Ice",
		429000000,
		"cosmic",
		"#D8C8A8",
		"crystal",
		"Ice",
		"One rock from the rings. The rest won't miss it.",
		{
			accent = "#EDE6D8",
			specialty = "control",
		}
	),
	m(
		"afterstone",
		"Afterstone",
		434000000,
		"stone",
		"#8C867A",
		"stone",
		"Basalt",
		"What's left once everything has happened. Sturdy, though.",
		{
			accent = "#D8C8A8",
			specialty = "power",
		}
	),
	m(
		"nextworldoak",
		"Next World Oak",
		438000000,
		"wood",
		"#8A6A48",
		"wood",
		"Wood",
		"An acorn from the next universe, already grown up.",
		{
			accent = "#B8E8A0",
			specialty = "power",
		}
	),
	m(
		"everbronze",
		"Everbronze",
		442000000,
		"metal",
		"#B07A40",
		"metal",
		"Metal",
		"Bronze that never got the memo about getting old.",
		{
			accent = "#E8D0A0",
			specialty = "control",
		}
	),
	m(
		"wanderopal",
		"Wander Opal",
		447000000,
		"gem",
		"#C8D8E8",
		"crystal",
		"Glass",
		"Stare into it and you'll forget where you were going.",
		{
			accent = "#FFB8E8",
			specialty = "luck",
		}
	),
	m(
		"moonrabbitfur",
		"Moon Rabbit Fur",
		451000000,
		"organic",
		"#E8E8F0",
		"wood",
		"Fabric",
		"The softest thing on the moon. The moon checked.",
		{
			accent = "#FFD8E8",
			specialty = "control",
		}
	),
	m(
		"veilofmist",
		"Veil of Mist",
		456000000,
		"elemental",
		"#C0C8D8",
		"crystal",
		"Glass",
		"You can see right through it. Well, mostly.",
		{
			accent = "#F0F4FF",
			specialty = "control",
		}
	),
	m(
		"hollowmoonstone",
		"Hollow Moon Stone",
		461000000,
		"cosmic",
		"#8A8A90",
		"stone",
		"Basalt",
		"The moon was hollow after all. This is the lid.",
		{
			accent = "#E8E8D0",
			specialty = "power",
		}
	),
	m(
		"lighthousestone",
		"Lighthouse Stone",
		465000000,
		"stone",
		"#DAD2C2",
		"stone",
		"Granite",
		"Built into every lighthouse that ever saved a ship.",
		{
			accent = "#EDEAE3",
			specialty = "power",
		}
	),
	m(
		"crowsnestpine",
		"Crow's Nest Pine",
		470000000,
		"wood",
		"#8A7050",
		"wood",
		"Wood",
		"Cut from the tallest mast on the tallest ship.",
		{
			accent = "#CABFB0",
			specialty = "control",
		}
	),
	m(
		"treasuremapbrass",
		"Treasure Map Brass",
		475000000,
		"metal",
		"#B89048",
		"metal",
		"Metal",
		"X marks the spot, and the spot is this.",
		{
			accent = "#DFCDAD",
			specialty = "power",
		}
	),
	m(
		"rosediamond",
		"Rose Diamond",
		480000000,
		"gem",
		"#F0B8C8",
		"crystal",
		"Glass",
		"Smells faintly of roses. Nobody knows why.",
		{
			accent = "#F8DFE6",
			specialty = "luck",
		}
	),
	m(
		"seadragonscale",
		"Sea Dragon Scale",
		484000000,
		"organic",
		"#3A8A78",
		"stone",
		"Slate",
		"From a dragon who much preferred swimming.",
		{
			accent = "#A6CAC2",
			specialty = "control",
		}
	),
	m(
		"geyserstone",
		"Geyser Stone",
		489000000,
		"elemental",
		"#B8A890",
		"stone",
		"Rock",
		"Goes off every hour, right on time.",
		{
			accent = "#DFD8CD",
			specialty = "control",
		}
	),
	m(
		"meteorshowerglass",
		"Meteor Shower Glass",
		494000000,
		"cosmic",
		"#8AA8E8",
		"crystal",
		"Glass",
		"A hundred shooting stars, melted together.",
		{
			accent = "#CAD8F5",
			specialty = "luck",
		}
	),
	m(
		"sleepinggiant",
		"Sleeping Giant",
		499000000,
		"stone",
		"#9A9078",
		"stone",
		"Limestone",
		"Don't wake it. It's had a very long eon.",
		{
			accent = "#C8D8A0",
			specialty = "control",
		}
	),
	m(
		"songbirdash",
		"Songbird Ash",
		504000000,
		"wood",
		"#BAAA92",
		"wood",
		"Wood",
		"Every bird in the world learned its tune in these branches.",
		{
			accent = "#A8E0FF",
			specialty = "control",
		}
	),
	m(
		"truecopper",
		"True Copper",
		509000000,
		"metal",
		"#C87048",
		"metal",
		"Metal",
		"The copper all the other copper is copied from.",
		{
			accent = "#FFC8A0",
			specialty = "luck",
		}
	),
	m(
		"tomorrowtopaz",
		"Tomorrow Topaz",
		515000000,
		"gem",
		"#F0A848",
		"crystal",
		"Glass",
		"Shows you what you'll look like tomorrow. Get some sleep.",
		{
			accent = "#FFF0C8",
			specialty = "luck",
		}
	),
	m(
		"fourwindsstone",
		"Four Winds Stone",
		520000000,
		"elemental",
		"#A8C0C0",
		"stone",
		"Rock",
		"All four winds blow out of it at once. Hold on to your hat.",
		{
			accent = "#F0FFF8",
			specialty = "control",
		}
	),
	m(
		"eldercoral",
		"Elder Coral",
		525000000,
		"organic",
		"#E87868",
		"stone",
		"Pebble",
		"The reef the very first fish grew up on.",
		{
			accent = "#FFE0D0",
			specialty = "control",
		}
	),
	m(
		"starchartslate",
		"Star Chart Slate",
		530000000,
		"cosmic",
		"#1E2A48",
		"stone",
		"Slate",
		"Every star there is, labelled in very small handwriting.",
		{
			accent = "#FFE8A8",
			specialty = "control",
		}
	),
	m(
		"moonquarrymarble",
		"Moonquarry Marble",
		536000000,
		"stone",
		"#D0D0D8",
		"stone",
		"Marble",
		"Cut from the far side of the moon, where nobody watches.",
		{
			accent = "#EAEAED",
			specialty = "control",
		}
	),
	m(
		"clocktoweriron",
		"Clocktower Iron",
		541000000,
		"metal",
		"#4A4A50",
		"metal",
		"Metal",
		"Has kept time for a city for a thousand years.",
		{
			accent = "#AEAEB0",
			specialty = "luck",
		}
	),
	m(
		"wandwood",
		"Wandwood",
		547000000,
		"wood",
		"#6A4A38",
		"wood",
		"Wood",
		"Every wand that ever worked was cut from this.",
		{
			accent = "#BCAEA5",
			specialty = "power",
		}
	),
	m(
		"oceanopal",
		"Ocean Opal",
		552000000,
		"gem",
		"#4AA8C8",
		"crystal",
		"Glass",
		"Has a small, polite wave going on inside.",
		{
			accent = "#AED8E6",
			specialty = "control",
		}
	),
	m(
		"sandstormglass",
		"Sandstorm Glass",
		558000000,
		"elemental",
		"#D8B080",
		"crystal",
		"Glass",
		"A whole sandstorm, melted into one pane.",
		{
			accent = "#EDDBC6",
			specialty = "power",
		}
	),
	m(
		"owlfeather",
		"Owl Feather",
		563000000,
		"organic",
		"#B8A080",
		"wood",
		"Fabric",
		"Silent as falling snow. Very good at hide and seek.",
		{
			accent = "#DFD4C6",
			specialty = "power",
		}
	),
	m(
		"kuiperice",
		"Kuiper Ice",
		569000000,
		"cosmic",
		"#A8C0D8",
		"crystal",
		"Ice",
		"From the cold edge where the planets stop.",
		{
			accent = "#D8E3ED",
			specialty = "control",
		}
	),
	m(
		"hourlesssandstone",
		"Hourless Sandstone",
		575000000,
		"stone",
		"#D8B078",
		"stone",
		"Sandstone",
		"Sand that fell out of an hourglass and decided to stay out.",
		{
			accent = "#FFF0C0",
			specialty = "luck",
		}
	),
	m(
		"nevernickel",
		"Nevernickel",
		581000000,
		"metal",
		"#9AA098",
		"metal",
		"Metal",
		"Never tarnishes, never bends, never answers the door.",
		{
			accent = "#E0E8E0",
			specialty = "control",
		}
	),
	m(
		"agelessdriftwood",
		"Ageless Driftwood",
		587000000,
		"wood",
		"#C8C0B0",
		"wood",
		"Wood",
		"It has washed up on every shore at once.",
		{
			accent = "#A8D0D8",
			specialty = "control",
		}
	),
	m(
		"seaheartaquamarine",
		"Seaheart Aquamarine",
		593000000,
		"gem",
		"#58C0D8",
		"crystal",
		"Glass",
		"The whole sea, folded up very small.",
		{
			accent = "#E8FFFF",
			specialty = "control",
		}
	),
	m(
		"firstrainglass",
		"First Rain Glass",
		599000000,
		"elemental",
		"#8AB8D8",
		"crystal",
		"Glass",
		"Made from the first raindrop ever to fall. It took its time.",
		{
			accent = "#E8F8FF",
			specialty = "control",
		}
	),
	m(
		"dinoamber",
		"Dino Amber",
		605000000,
		"organic",
		"#D88A20",
		"crystal",
		"Glass",
		"There's a tiny dinosaur inside, and it's waving.",
		{
			accent = "#FFE0A0",
			specialty = "luck",
		}
	),
	m(
		"cometheart",
		"Comet Heart",
		611000000,
		"cosmic",
		"#70C8F0",
		"crystal",
		"Glass",
		"It has a long way to go and it's in a hurry.",
		{
			accent = "#FFFFFF",
			specialty = "power",
		}
	),
	m(
		"kingsroadcobble",
		"Kingsroad Cobble",
		617000000,
		"stone",
		"#8A8070",
		"stone",
		"Cobblestone",
		"Paved the road every hero has walked down.",
		{
			accent = "#CAC6BF",
			specialty = "luck",
		}
	),
	m(
		"silverlight",
		"Silverlight",
		623000000,
		"metal",
		"#D8E0F0",
		"metal",
		"Foil",
		"Moonlight, hammered thin and left to cool.",
		{
			accent = "#EDF1F8",
			specialty = "control",
		}
	),
	m(
		"silkbarksycamore",
		"Silkbark Sycamore",
		629000000,
		"wood",
		"#CABA9A",
		"wood",
		"Wood",
		"Smooth as silk, and it knows it.",
		{
			accent = "#E6DFD1",
			specialty = "luck",
		}
	),
	m(
		"midsummercitrine",
		"Midsummer Citrine",
		636000000,
		"gem",
		"#F0C838",
		"crystal",
		"Glass",
		"Bottled sunshine from the longest day.",
		{
			accent = "#F8E6A5",
			specialty = "power",
		}
	),
	m(
		"hearthfire",
		"Hearthfire",
		642000000,
		"elemental",
		"#E86A20",
		"stone",
		"CrackedLava",
		"The fire every home was gathered round.",
		{
			accent = "#F5BC9B",
			specialty = "luck",
		}
	),
	m(
		"butterflywing",
		"Butterfly Wing",
		649000000,
		"organic",
		"#F0A0C8",
		"wood",
		"Fabric",
		"One flap of it started a very gentle breeze.",
		{
			accent = "#F8D4E6",
			specialty = "luck",
		}
	),
	m(
		"gammaburst",
		"Gamma Burst",
		655000000,
		"cosmic",
		"#F0F0A0",
		"crystal",
		"Glass",
		"The brightest flash there is. Don't look straight at it.",
		{
			accent = "#F8F8D4",
			specialty = "power",
		}
	),
	m(
		"cradlerock",
		"Cradle Rock",
		662000000,
		"stone",
		"#B8A8C8",
		"stone",
		"Rock",
		"The next universe gets rocked to sleep on this.",
		{
			accent = "#FFE0F0",
			specialty = "control",
		}
	),
	m(
		"tailfireiron",
		"Tailfire Iron",
		669000000,
		"metal",
		"#4A4858",
		"metal",
		"Metal",
		"Scraped off the tail of a comet, very quickly.",
		{
			accent = "#A8D8FF",
			specialty = "control",
		}
	),
	m(
		"legendbirch",
		"Legend Birch",
		675000000,
		"wood",
		"#E8E0D0",
		"wood",
		"Wood",
		"Every legend was carved into this bark first.",
		{
			accent = "#C8A060",
			specialty = "control",
		}
	),
	m(
		"dreamtourmaline",
		"Dream Tourmaline",
		682000000,
		"gem",
		"#D85A9A",
		"crystal",
		"Glass",
		"Dreams sort themselves by colour inside it.",
		{
			accent = "#8AE8A0",
			specialty = "control",
		}
	),
	m(
		"neverthawsnow",
		"Neverthaw Snow",
		689000000,
		"elemental",
		"#F0F4FA",
		"crystal",
		"Ice",
		"Take it to the desert. It'll be fine.",
		{
			accent = "#A8D0FF",
			specialty = "luck",
		}
	),
	m(
		"doublesunset",
		"Double Sunset",
		696000000,
		"cosmic",
		"#F07850",
		"crystal",
		"Glass",
		"Casts two shadows. Both of them are yours.",
		{
			accent = "#FFD070",
			specialty = "luck",
		}
	),
	m(
		"royalhoneycomb",
		"Royal Honeycomb",
		703000000,
		"organic",
		"#EAAA32",
		"wood",
		"SmoothPlastic",
		"The bees here only take orders from the queen of queens.",
		{
			accent = "#FFF0B0",
			specialty = "luck",
		}
	),
	m(
		"thunderbronze",
		"Thunder Bronze",
		710000000,
		"metal",
		"#A06A38",
		"metal",
		"Metal",
		"Rings like thunder when you strike it. Earplugs advised.",
		{
			accent = "#D4BCA5",
			specialty = "power",
		}
	),
	m(
		"gargoylegranite",
		"Gargoyle Granite",
		718000000,
		"stone",
		"#6A6A70",
		"stone",
		"Granite",
		"It moves when you're not looking. Don't look away.",
		{
			accent = "#BCBCBF",
			specialty = "power",
		}
	),
	m(
		"dragonjade",
		"Dragon Jade",
		725000000,
		"gem",
		"#3A9A68",
		"crystal",
		"Glass",
		"A dragon carved itself out of it and left.",
		{
			accent = "#A6D2BB",
			specialty = "luck",
		}
	),
	m(
		"riverbendwillow",
		"Riverbend Willow",
		732000000,
		"wood",
		"#7A9A70",
		"wood",
		"Wood",
		"Leans over the river to listen.",
		{
			accent = "#C3D2BF",
			specialty = "control",
		}
	),
	m(
		"icebergheart",
		"Iceberg Heart",
		740000000,
		"elemental",
		"#AADAF2",
		"crystal",
		"Ice",
		"Only the tip of it is showing.",
		{
			accent = "#D8EDF8",
			specialty = "control",
		}
	),
	m(
		"eventhorizon",
		"Event Horizon",
		747000000,
		"cosmic",
		"#1C1C2C",
		"stone",
		"Slate",
		"Step past it and you're not coming back. Neither is the nail.",
		{
			accent = "#98989F",
			specialty = "luck",
		}
	),
	m(
		"hermitcrabshell",
		"Hermit Crab Shell",
		755000000,
		"organic",
		"#D89870",
		"crystal",
		"Marble",
		"Its owner moved somewhere bigger. This is the old house.",
		{
			accent = "#EDD1BF",
			specialty = "control",
		}
	),
	m(
		"promisesilver",
		"Promise Silver",
		762000000,
		"metal",
		"#D0D4E0",
		"metal",
		"Foil",
		"Keeps every promise you make. Every single one.",
		{
			accent = "#FFFFFF",
			specialty = "luck",
		}
	),
	m(
		"echolessbasalt",
		"Echoless Basalt",
		770000000,
		"stone",
		"#2E2C34",
		"stone",
		"Basalt",
		"Shout at it. Nothing. Not even a rude reply.",
		{
			accent = "#7A7890",
			specialty = "power",
		}
	),
	m(
		"lastlightquartz",
		"Last Light Quartz",
		778000000,
		"gem",
		"#F0B8A0",
		"crystal",
		"Glass",
		"Holds the very last sunset, for safe keeping.",
		{
			accent = "#FFE8D0",
			specialty = "control",
		}
	),
	m(
		"sunsetspruce",
		"Sunset Spruce",
		786000000,
		"wood",
		"#A0603A",
		"wood",
		"Wood",
		"It's always golden hour around this tree.",
		{
			accent = "#FFB070",
			specialty = "control",
		}
	),
	m(
		"tidecore",
		"Tidecore",
		794000000,
		"elemental",
		"#2C6C9C",
		"crystal",
		"Glass",
		"Pulls the oceans in and out, like breathing.",
		{
			accent = "#A8F0FF",
			specialty = "control",
		}
	),
	m(
		"dreamnebula",
		"Dream Nebula",
		802000000,
		"cosmic",
		"#A060C8",
		"crystal",
		"Glass",
		"A cloud of everything anyone has ever imagined.",
		{
			accent = "#80E0F0",
			specialty = "control",
		}
	),
	m(
		"truthwriterquill",
		"Truthwriter Quill",
		810000000,
		"organic",
		"#F0E8D8",
		"wood",
		"Fabric",
		"Writes only true things. Very awkward at parties.",
		{
			accent = "#3A3050",
			specialty = "control",
		}
	),
	m(
		"noonsteel",
		"Noonsteel",
		818000000,
		"metal",
		"#E8C878",
		"metal",
		"Metal",
		"Forged at noon on the longest day of the year.",
		{
			accent = "#F5E6C2",
			specialty = "luck",
		}
	),
	m(
		"riddlestone",
		"Riddlestone",
		826000000,
		"stone",
		"#CAAA7A",
		"stone",
		"Sandstone",
		"Answer its riddle and it lets you hit it.",
		{
			accent = "#E6D8C2",
			specialty = "control",
		}
	),
	m(
		"blackdiamond",
		"Black Diamond",
		835000000,
		"gem",
		"#2A2A34",
		"crystal",
		"Glass",
		"Darker than midnight, sharper than a pun.",
		{
			accent = "#9F9FA4",
			specialty = "control",
		}
	),
	m(
		"owlperchoak",
		"Owlperch Oak",
		843000000,
		"wood",
		"#6A5038",
		"wood",
		"Wood",
		"Wise owls only sit on this one.",
		{
			accent = "#BCB0A5",
			specialty = "power",
		}
	),
	m(
		"moonlightdew",
		"Moonlight Dew",
		852000000,
		"elemental",
		"#D0E0F0",
		"crystal",
		"Glass",
		"Gathered off the grass at midnight, one drop at a time.",
		{
			accent = "#EAF1F8",
			specialty = "power",
		}
	),
	m(
		"starquakecrust",
		"Starquake Crust",
		860000000,
		"cosmic",
		"#6A6A80",
		"stone",
		"Basalt",
		"A neutron star shrugged and this fell off.",
		{
			accent = "#BCBCC6",
			specialty = "control",
		}
	),
	m(
		"mammothwool",
		"Mammoth Wool",
		869000000,
		"organic",
		"#8A6A50",
		"wood",
		"Fabric",
		"Kept a mammoth warm through three ice ages.",
		{
			accent = "#CABCB0",
			specialty = "power",
		}
	),
	m(
		"selfsamechrome",
		"Selfsame Chrome",
		878000000,
		"metal",
		"#E0E4EC",
		"metal",
		"Foil",
		"Look into it and you look back, only smugger.",
		{
			accent = "#FFFFFF",
			specialty = "control",
		}
	),
	m(
		"fountainfloor",
		"Fountain Floor",
		887000000,
		"stone",
		"#7A9088",
		"stone",
		"Cobblestone",
		"Every coin ever thrown in a fountain sank to rest on this.",
		{
			accent = "#FFD870",
			specialty = "luck",
		}
	),
	m(
		"auroraheart",
		"Aurora Heart",
		896000000,
		"gem",
		"#48C8A8",
		"crystal",
		"Glass",
		"The northern lights go home to this at the end of the night.",
		{
			accent = "#C8A8FF",
			specialty = "control",
		}
	),
	m(
		"nightlightwood",
		"Nightlight Wood",
		905000000,
		"wood",
		"#3A4A6A",
		"wood",
		"Wood",
		"Grows its own light so it can read in bed.",
		{
			accent = "#FFE890",
			specialty = "luck",
		}
	),
	m(
		"worldquakerock",
		"Worldquake Rock",
		914000000,
		"elemental",
		"#6A5040",
		"stone",
		"Ground",
		"Tap it once and the ground starts thinking about moving.",
		{
			accent = "#E8A060",
			specialty = "power",
		}
	),
	m(
		"starcradle",
		"Star Cradle",
		923000000,
		"cosmic",
		"#F2D2E2",
		"crystal",
		"Marble",
		"Newborn stars nap here between shines.",
		{
			accent = "#FFF8D8",
			specialty = "luck",
		}
	),
	m(
		"boneofthedeep",
		"Bone of the Deep",
		932000000,
		"organic",
		"#D8D0B8",
		"stone",
		"Limestone",
		"From something so big it got mistaken for an island.",
		{
			accent = "#6AA8B8",
			specialty = "power",
		}
	),
	m(
		"winterforgesteel",
		"Winterforge Steel",
		942000000,
		"metal",
		"#AABACA",
		"metal",
		"Metal",
		"Quenched in snow from the top of the world.",
		{
			accent = "#D8DFE6",
			specialty = "control",
		}
	),
	m(
		"snowopal",
		"Snow Opal",
		951000000,
		"gem",
		"#E8F0F8",
		"crystal",
		"Glass",
		"Every snowflake that ever fell, in one stone.",
		{
			accent = "#F5F8FC",
			specialty = "power",
		}
	),
	m(
		"lostcitybrick",
		"Lost City Brick",
		961000000,
		"stone",
		"#B07858",
		"stone",
		"Brick",
		"From a city that misplaced itself.",
		{
			accent = "#DBC2B4",
			specialty = "luck",
		}
	),
	m(
		"campfirestorywood",
		"Campfire Story Wood",
		971000000,
		"wood",
		"#8C4C2C",
		"wood",
		"Wood",
		"Burns slowly so the stories last longer.",
		{
			accent = "#CAAE9F",
			specialty = "luck",
		}
	),
	m(
		"whirlwindshard",
		"Whirlwind Shard",
		981000000,
		"elemental",
		"#C0D8D0",
		"crystal",
		"Glass",
		"Spins on its own. Hold it with both hands.",
		{
			accent = "#E3EDEA",
			specialty = "luck",
		}
	),
	m(
		"orbitpearl",
		"Orbit Pearl",
		990000000,
		"cosmic",
		"#E0D8F0",
		"crystal",
		"Marble",
		"Goes round a little moon of its own.",
		{
			accent = "#F1EDF8",
			specialty = "power",
		}
	),
	m(
		"goldengooseegg",
		"Golden Goose Egg",
		1000000000,
		"organic",
		"#F0C850",
		"crystal",
		"Marble",
		"Laid by a goose with very expensive taste.",
		{
			accent = "#F8E6B0",
			specialty = "luck",
		}
	),
	m(
		"orbitplatinum",
		"Orbit Platinum",
		1011000000,
		"metal",
		"#D8D8E0",
		"metal",
		"Metal",
		"Goes round and round and never gets dizzy.",
		{
			accent = "#B8D8FF",
			specialty = "luck",
		}
	),
	m(
		"endlessamethyst",
		"Endless Amethyst",
		1021000000,
		"gem",
		"#8A4AC8",
		"crystal",
		"Glass",
		"Facets all the way down.",
		{
			accent = "#E8C8FF",
			specialty = "power",
		}
	),
	m(
		"firstwall",
		"First Wall",
		1031000000,
		"stone",
		"#A0604A",
		"stone",
		"Brick",
		"Built before there was anything to keep out.",
		{
			accent = "#E8C8A0",
			specialty = "power",
		}
	),
	m(
		"lastleafmaple",
		"Last Leaf Maple",
		1042000000,
		"wood",
		"#B05A30",
		"wood",
		"Wood",
		"It's been holding on to that last leaf for ages.",
		{
			accent = "#FFB040",
			specialty = "luck",
		}
	),
	m(
		"longestwinter",
		"Longest Winter",
		1052000000,
		"elemental",
		"#B8D8F0",
		"crystal",
		"Ice",
		"It's been snowing in here since before snow.",
		{
			accent = "#FFFFFF",
			specialty = "control",
		}
	),
	m(
		"planetforgeslag",
		"Planetforge Slag",
		1063000000,
		"cosmic",
		"#5A3A30",
		"stone",
		"Basalt",
		"The bits left over from making planets. Still impressive.",
		{
			accent = "#FFA040",
			specialty = "power",
		}
	),
	m(
		"nightingalesilk",
		"Nightingale Silk",
		1074000000,
		"organic",
		"#2A2A48",
		"wood",
		"Fabric",
		"Spun by spiders who only work while you sleep.",
		{
			accent = "#C8C8FF",
			specialty = "control",
		}
	),
	m(
		"coppersmithspride",
		"Coppersmith's Pride",
		1084000000,
		"metal",
		"#D07848",
		"metal",
		"Metal",
		"The best thing any coppersmith ever made. They still talk about it.",
		{
			accent = "#EAC2AD",
			specialty = "power",
		}
	),
	m(
		"spectrolite",
		"Spectrolite",
		1095000000,
		"gem",
		"#4A5A6A",
		"crystal",
		"Glass",
		"Tilt it and it shows a different sunset.",
		{
			accent = "#AEB5BC",
			specialty = "luck",
		}
	),
	m(
		"pactstone",
		"Pact Stone",
		1107000000,
		"stone",
		"#4A5048",
		"stone",
		"Slate",
		"Swear on it and you'd better mean it.",
		{
			accent = "#AEB0AD",
			specialty = "power",
		}
	),
	m(
		"cuckooclockwalnut",
		"Cuckoo Clock Walnut",
		1118000000,
		"wood",
		"#5C3C2A",
		"wood",
		"Wood",
		"Says hello on the hour, every hour.",
		{
			accent = "#B5A69E",
			specialty = "control",
		}
	),
	m(
		"thunderclaprock",
		"Thunderclap Rock",
		1129000000,
		"elemental",
		"#5A5868",
		"stone",
		"Slate",
		"Hit it and the sky claps back.",
		{
			accent = "#B5B4BB",
			specialty = "control",
		}
	),
	m(
		"nebulaember",
		"Nebula Ember",
		1140000000,
		"cosmic",
		"#C05A8A",
		"crystal",
		"Glass",
		"A glowing coal from where stars are born.",
		{
			accent = "#E3B5CA",
			specialty = "luck",
		}
	),
	m(
		"spiderqueensilk",
		"Spider Queen Silk",
		1152000000,
		"organic",
		"#EAEAF2",
		"wood",
		"Fabric",
		"Stronger than steel, and she wants it back.",
		{
			accent = "#F5F5F8",
			specialty = "control",
		}
	),
	m(
		"gravitylead",
		"Gravity Lead",
		1164000000,
		"metal",
		"#3A3E48",
		"metal",
		"Metal",
		"So heavy that other things fall towards it, politely.",
		{
			accent = "#8A70D8",
			specialty = "power",
		}
	),
	m(
		"evergreenemerald",
		"Evergreen Emerald",
		1175000000,
		"gem",
		"#20A058",
		"crystal",
		"Glass",
		"Greener than the greenest thing, forever.",
		{
			accent = "#B8FFD0",
			specialty = "power",
		}
	),
	m(
		"horizonmarble",
		"Horizon Marble",
		1187000000,
		"stone",
		"#EADACA",
		"stone",
		"Marble",
		"Wherever you stand, it's always just over there.",
		{
			accent = "#FFB8A0",
			specialty = "control",
		}
	),
	m(
		"dreamingwillow",
		"Dreaming Willow",
		1199000000,
		"wood",
		"#8AA890",
		"wood",
		"Wood",
		"Its branches sway even when there's no wind. It's dreaming.",
		{
			accent = "#E0D8FF",
			specialty = "control",
		}
	),
	m(
		"lightningroot",
		"Lightning Root",
		1212000000,
		"elemental",
		"#5A4A80",
		"crystal",
		"Glass",
		"Where lightning strikes the ground, it puts down roots.",
		{
			accent = "#FFF8A0",
			specialty = "power",
		}
	),
	m(
		"galaxyseed",
		"Galaxy Seed",
		1224000000,
		"cosmic",
		"#4C3C8C",
		"crystal",
		"Glass",
		"Plant it somewhere dark and wait a billion years.",
		{
			accent = "#FFD8A0",
			specialty = "luck",
		}
	),
	m(
		"kirinantler",
		"Kirin Antler",
		1236000000,
		"organic",
		"#E8D8B8",
		"stone",
		"Limestone",
		"From a beast that walks on grass without bending a blade.",
		{
			accent = "#A8E8D0",
			specialty = "control",
		}
	),
	m(
		"wishingbellbrass",
		"Wishing Bell Brass",
		1249000000,
		"metal",
		"#C8A050",
		"metal",
		"Metal",
		"Ring it once and something nice happens.",
		{
			accent = "#E6D4B0",
			specialty = "luck",
		}
	),
	m(
		"embergarnet",
		"Ember Garnet",
		1261000000,
		"gem",
		"#B02A20",
		"crystal",
		"Glass",
		"Glows like a coal that isn't finished with you yet.",
		{
			accent = "#DB9F9B",
			specialty = "control",
		}
	),
	m(
		"pebbleofplenty",
		"Pebble of Plenty",
		1274000000,
		"stone",
		"#9AA0A0",
		"stone",
		"Pebble",
		"Skip it across a lake and it comes back with friends.",
		{
			accent = "#D2D4D4",
			specialty = "control",
		}
	),
	m(
		"lavapearl",
		"Lava Pearl",
		1287000000,
		"elemental",
		"#C04818",
		"crystal",
		"Glass",
		"A drop of lava that cooled into a perfect ball.",
		{
			accent = "#E3AD97",
			specialty = "power",
		}
	),
	m(
		"starlitacacia",
		"Starlit Acacia",
		1300000000,
		"wood",
		"#A08048",
		"wood",
		"Wood",
		"Its flat top makes a perfect table for stars.",
		{
			accent = "#D4C6AD",
			specialty = "power",
		}
	),
	m(
		"starnurserydust",
		"Star Nursery Dust",
		1313000000,
		"cosmic",
		"#E8C8E0",
		"stone",
		"Sandstone",
		"Where baby stars learn to shine.",
		{
			accent = "#F5E6F1",
			specialty = "control",
		}
	),
	m(
		"moonmoss",
		"Moon Moss",
		1327000000,
		"organic",
		"#8AA878",
		"wood",
		"LeafyGrass",
		"Grows only in moonlight, on very quiet stones.",
		{
			accent = "#CAD8C2",
			specialty = "power",
		}
	),
	m(
		"legendalloy",
		"Legend Alloy",
		1340000000,
		"metal",
		"#7A6A9A",
		"metal",
		"Metal",
		"Three parts myth, one part metal, a dash of bragging.",
		{
			accent = "#E0C8FF",
			specialty = "luck",
		}
	),
	m(
		"crownfiregarnet",
		"Crownfire Garnet",
		1354000000,
		"gem",
		"#9A1A38",
		"crystal",
		"Glass",
		"It sat in every crown in every kingdom at once.",
		{
			accent = "#FFB060",
			specialty = "power",
		}
	),
	m(
		"endlessstair",
		"Endless Stair",
		1367000000,
		"stone",
		"#5A6A80",
		"stone",
		"Slate",
		"Climbs forever. There's a landing every million steps.",
		{
			accent = "#D8E8FF",
			specialty = "control",
		}
	),
	m(
		"prismfall",
		"Prismfall",
		1381000000,
		"elemental",
		"#E8E0F8",
		"crystal",
		"Glass",
		"Where a rainbow touches the ground, this is what it leaves.",
		{
			accent = "#FFB8D8",
			specialty = "luck",
		}
	),
	m(
		"wishbonewood",
		"Wishbone Wood",
		1395000000,
		"wood",
		"#D8C0A0",
		"wood",
		"Wood",
		"Snap it in two and both halves win.",
		{
			accent = "#FFD8E8",
			specialty = "luck",
		}
	),
	m(
		"finalstar",
		"Final Star",
		1409000000,
		"cosmic",
		"#F8F0E0",
		"crystal",
		"Glass",
		"The very last star to go out. It's in no hurry.",
		{
			accent = "#FFD8A0",
			specialty = "control",
		}
	),
	m(
		"krakenshell",
		"Kraken Shell",
		1423000000,
		"organic",
		"#604E80",
		"stone",
		"Slate",
		"The kraken moved out and took the furniture.",
		{
			accent = "#E070A0",
			specialty = "power",
		}
	),
	m(
		"rockettitanium",
		"Rocket Titanium",
		1438000000,
		"metal",
		"#9AA0A8",
		"metal",
		"Metal",
		"Built for going up. Very reluctant to come down.",
		{
			accent = "#D2D4D8",
			specialty = "control",
		}
	),
	m(
		"fairyquartz",
		"Fairy Quartz",
		1452000000,
		"gem",
		"#E8D0F0",
		"crystal",
		"Glass",
		"Tiny wings, tiny lights, tiny attitude.",
		{
			accent = "#F5EAF8",
			specialty = "power",
		}
	),
	m(
		"atlasshoulderstone",
		"Atlas Shoulderstone",
		1467000000,
		"stone",
		"#8A8E98",
		"stone",
		"Granite",
		"Holds up the sky on its days off.",
		{
			accent = "#CACCD1",
			specialty = "luck",
		}
	),
	m(
		"blizzardcore",
		"Blizzard Core",
		1482000000,
		"elemental",
		"#D8E8F8",
		"crystal",
		"Ice",
		"Every blizzard is wound up from in here.",
		{
			accent = "#EDF5FC",
			specialty = "luck",
		}
	),
	m(
		"redwoodgiant",
		"Redwood Giant",
		1497000000,
		"wood",
		"#8A3A28",
		"wood",
		"Wood",
		"Its top is in a different weather forecast.",
		{
			accent = "#CAA69E",
			specialty = "luck",
		}
	),
	m(
		"darkstarshard",
		"Dark Star Shard",
		1512000000,
		"cosmic",
		"#2A2040",
		"crystal",
		"Glass",
		"A star that shines backwards. Rude.",
		{
			accent = "#9F9BA9",
			specialty = "power",
		}
	),
	m(
		"whalesongivory",
		"Whalesong Ivory",
		1527000000,
		"organic",
		"#EAE2D2",
		"stone",
		"Limestone",
		"Hold it to your ear and you can hear the deep.",
		{
			accent = "#F5F1EA",
			specialty = "luck",
		}
	),
	m(
		"starforgesteel",
		"Starforge Steel",
		1543000000,
		"metal",
		"#6A7090",
		"metal",
		"Metal",
		"Smelted in the heart of a star and cooled in a comet.",
		{
			accent = "#FFE8B8",
			specialty = "power",
		}
	),
	m(
		"thousandfacet",
		"Thousandfacet",
		1559000000,
		"gem",
		"#E0E8F8",
		"crystal",
		"Glass",
		"Exactly one thousand faces. It counted.",
		{
			accent = "#FFD0F0",
			specialty = "power",
		}
	),
	m(
		"summitstone",
		"Summitstone",
		1574000000,
		"stone",
		"#A8B0B8",
		"stone",
		"Granite",
		"The top of the tallest mountain there will ever be.",
		{
			accent = "#FFFFFF",
			specialty = "power",
		}
	),
	m(
		"thunderheadcore",
		"Thunderhead Core",
		1590000000,
		"elemental",
		"#4A5068",
		"stone",
		"Slate",
		"Every storm starts with a rumble from in here.",
		{
			accent = "#FFF090",
			specialty = "power",
		}
	),
	m(
		"starrootcedar",
		"Starroot Cedar",
		1606000000,
		"wood",
		"#6A4A5A",
		"wood",
		"Wood",
		"Roots in the ground, roots in the sky.",
		{
			accent = "#FFE8A8",
			specialty = "luck",
		}
	),
	m(
		"edgeofforever",
		"Edge of Forever",
		1623000000,
		"cosmic",
		"#2C1C4C",
		"stone",
		"Slate",
		"Don't lean too far over.",
		{
			accent = "#FFB8F0",
			specialty = "control",
		}
	),
	m(
		"gyroscopegold",
		"Gyroscope Gold",
		1639000000,
		"metal",
		"#D8B050",
		"metal",
		"Metal",
		"Always knows which way is up.",
		{
			accent = "#EDDBB0",
			specialty = "power",
		}
	),
	m(
		"bloomofages",
		"Bloom of Ages",
		1656000000,
		"organic",
		"#E8A0C0",
		"wood",
		"LeafyGrass",
		"Flowers once a millennium and makes a big fuss about it.",
		{
			accent = "#FFF0A0",
			specialty = "luck",
		}
	),
	m(
		"kingfisherturquoise",
		"Kingfisher Turquoise",
		1672000000,
		"gem",
		"#30B8C0",
		"crystal",
		"Glass",
		"Blue as the flash of a kingfisher's dive.",
		{
			accent = "#A2DFE3",
			specialty = "luck",
		}
	),
	m(
		"drizzlestone",
		"Drizzle Stone",
		1689000000,
		"elemental",
		"#8A98A8",
		"stone",
		"Slate",
		"Always slightly damp, never quite raining.",
		{
			accent = "#CAD1D8",
			specialty = "control",
		}
	),
	m(
		"dragonsleeprock",
		"Dragonsleep Rock",
		1706000000,
		"stone",
		"#7A5A50",
		"stone",
		"Rock",
		"A dragon slept on it for a thousand years. Still warm.",
		{
			accent = "#C3B5B0",
			specialty = "power",
		}
	),
	m(
		"galaxyspiral",
		"Galaxy Spiral",
		1724000000,
		"cosmic",
		"#5A4AA8",
		"crystal",
		"Glass",
		"One arm of a galaxy, coiled up neatly.",
		{
			accent = "#B5AED8",
			specialty = "luck",
		}
	),
	m(
		"rainforestmahogany",
		"Rainforest Mahogany",
		1741000000,
		"wood",
		"#6A2A20",
		"wood",
		"Wood",
		"Grew up in the rain and never once complained.",
		{
			accent = "#BC9F9B",
			specialty = "control",
		}
	),
	m(
		"crownsteel",
		"Crown Steel",
		1759000000,
		"metal",
		"#A8B0C0",
		"metal",
		"Metal",
		"Every crown there ever was, melted into one bar.",
		{
			accent = "#FFD870",
			specialty = "power",
		}
	),
	m(
		"acornofages",
		"Acorn of Ages",
		1777000000,
		"organic",
		"#A07040",
		"wood",
		"Wood",
		"One day this will be the biggest tree there is.",
		{
			accent = "#D4BFA9",
			specialty = "control",
		}
	),
	m(
		"phoenixeye",
		"Phoenix Eye",
		1795000000,
		"gem",
		"#E8602A",
		"crystal",
		"Glass",
		"It blinks, very slowly, once a century.",
		{
			accent = "#FFD040",
			specialty = "luck",
		}
	),
	m(
		"northernfire",
		"Northern Fire",
		1813000000,
		"elemental",
		"#48D8A0",
		"crystal",
		"Glass",
		"Burns in every colour of the northern lights.",
		{
			accent = "#C870FF",
			specialty = "luck",
		}
	),
	m(
		"lastwordslate",
		"Last Word Slate",
		1831000000,
		"stone",
		"#3E4654",
		"stone",
		"Slate",
		"Whoever carved the final sentence pressed very hard.",
		{
			accent = "#A8C8FF",
			specialty = "control",
		}
	),
	m(
		"spareuniverse",
		"Spare Universe",
		1850000000,
		"cosmic",
		"#3C2C6C",
		"crystal",
		"Glass",
		"In case the first one breaks. Keep somewhere dry.",
		{
			accent = "#F0B8FF",
			specialty = "luck",
		}
	),
	m(
		"millenniumyew",
		"Millennium Yew",
		1868000000,
		"wood",
		"#7A3A30",
		"wood",
		"Wood",
		"It was already old when old things were young.",
		{
			accent = "#E0A080",
			specialty = "power",
		}
	),
	m(
		"mirrorshieldsteel",
		"Mirrorshield Steel",
		1887000000,
		"metal",
		"#C8D0D8",
		"metal",
		"Foil",
		"Bounces back everything, compliments included.",
		{
			accent = "#E6EAED",
			specialty = "luck",
		}
	),
	m(
		"thunderbirdtalon",
		"Thunderbird Talon",
		1906000000,
		"organic",
		"#3A4058",
		"stone",
		"Slate",
		"Still crackles if you rub it the wrong way.",
		{
			accent = "#FFE870",
			specialty = "power",
		}
	),
	m(
		"stormsapphire",
		"Storm Sapphire",
		1926000000,
		"gem",
		"#3C4C8C",
		"crystal",
		"Glass",
		"A thunderstorm, cut into facets.",
		{
			accent = "#A6AECA",
			specialty = "control",
		}
	),
	m(
		"solarflareglass",
		"Solar Flare Glass",
		1945000000,
		"elemental",
		"#F8A030",
		"crystal",
		"Glass",
		"A flare off the sun, caught in the act.",
		{
			accent = "#FCD4A2",
			specialty = "power",
		}
	),
	m(
		"craterrimstone",
		"Crater Rim Stone",
		1965000000,
		"stone",
		"#5A5A60",
		"stone",
		"Basalt",
		"From the edge of the biggest crater on the moon.",
		{
			accent = "#B5B5B7",
			specialty = "control",
		}
	),
	m(
		"quasarlens",
		"Quasar Lens",
		1985000000,
		"cosmic",
		"#A8E0FF",
		"crystal",
		"Glass",
		"Brings the edge of the universe into focus.",
		{
			accent = "#D8F1FF",
			specialty = "control",
		}
	),
	m(
		"whistlingbamboo",
		"Whistling Bamboo",
		2005000000,
		"wood",
		"#A8B868",
		"wood",
		"Wood",
		"Hums in the breeze. Mostly sea shanties.",
		{
			accent = "#D8DFBB",
			specialty = "power",
		}
	),
	m(
		"firsthammeriron",
		"Firsthammer Iron",
		2025000000,
		"metal",
		"#5A5450",
		"metal",
		"Metal",
		"The very first hammer was made from this. So was the second.",
		{
			accent = "#FFB060",
			specialty = "power",
		}
	),
	m(
		"blackpearl",
		"Black Pearl",
		2046000000,
		"organic",
		"#2A2A3A",
		"crystal",
		"Marble",
		"Pirates fought over it for centuries. It doesn't care.",
		{
			accent = "#9F9FA6",
			specialty = "power",
		}
	),
	m(
		"wishfallsapphire",
		"Wishfall Sapphire",
		2066000000,
		"gem",
		"#2C4CCA",
		"crystal",
		"Glass",
		"Every wish ever made sank to the bottom of it.",
		{
			accent = "#A8C8FF",
			specialty = "luck",
		}
	),
	m(
		"volcanocrown",
		"Volcano Crown",
		2087000000,
		"elemental",
		"#3C2222",
		"stone",
		"CrackedLava",
		"The tip of the tallest volcano that will ever erupt.",
		{
			accent = "#FF6020",
			specialty = "power",
		}
	),
	m(
		"foreverfloor",
		"Forever Floor",
		2109000000,
		"stone",
		"#6E6A78",
		"stone",
		"Cobblestone",
		"You can't fall any further than this. People have tried.",
		{
			accent = "#C8C0FF",
			specialty = "luck",
		}
	),
	m(
		"nextbang",
		"Next Big Bang",
		2130000000,
		"cosmic",
		"#F8C860",
		"crystal",
		"Glass",
		"Booked for later. Please keep the date free.",
		{
			accent = "#FFFFFF",
			specialty = "power",
		}
	),
	m(
		"infinityelm",
		"Infinity Elm",
		2151000000,
		"wood",
		"#9A7A58",
		"wood",
		"Wood",
		"Start counting its rings. You'll be there a while.",
		{
			accent = "#F0D8A8",
			specialty = "luck",
		}
	),
	m(
		"deepseairon",
		"Deepsea Iron",
		2173000000,
		"metal",
		"#3A4850",
		"metal",
		"Metal",
		"Raised from a wreck at the bottom of the deepest trench.",
		{
			accent = "#A6ADB0",
			specialty = "control",
		}
	),
	m(
		"velvetruby",
		"Velvet Ruby",
		2195000000,
		"gem",
		"#8A1A30",
		"crystal",
		"Glass",
		"Soft to look at, very hard to hit.",
		{
			accent = "#CA98A2",
			specialty = "power",
		}
	),
	m(
		"leviathanpearl",
		"Leviathan Pearl",
		2217000000,
		"organic",
		"#E8E0F0",
		"crystal",
		"Marble",
		"From a clam the size of an island.",
		{
			accent = "#A8D8E8",
			specialty = "luck",
		}
	),
	m(
		"tidalwaveglass",
		"Tidal Wave Glass",
		2240000000,
		"elemental",
		"#2C7CBA",
		"crystal",
		"Glass",
		"One big wave, stopped just before the splash.",
		{
			accent = "#9FC3DF",
			specialty = "luck",
		}
	),
	m(
		"reddwarfember",
		"Red Dwarf Ember",
		2263000000,
		"cosmic",
		"#D84A2A",
		"stone",
		"CrackedLava",
		"A small star with a big temper.",
		{
			accent = "#EDAE9F",
			specialty = "power",
		}
	),
	m(
		"runeofending",
		"Rune of Ending",
		2286000000,
		"stone",
		"#3C364A",
		"stone",
		"Slate",
		"The last rune in the alphabet. Nobody says it out loud.",
		{
			accent = "#A6A4AD",
			specialty = "luck",
		}
	),
	m(
		"honeylocust",
		"Honeylocust",
		2309000000,
		"wood",
		"#C89A50",
		"wood",
		"Wood",
		"Sweet pods, sharp thorns, mixed messages.",
		{
			accent = "#E6D2B0",
			specialty = "luck",
		}
	),
	m(
		"ransomgold",
		"Ransom Gold",
		2332000000,
		"metal",
		"#E8B848",
		"metal",
		"Metal",
		"Enough to buy back a kingdom, with change.",
		{
			accent = "#FFF0B0",
			specialty = "luck",
		}
	),
	m(
		"firstlightdiamond",
		"Firstlight Diamond",
		2356000000,
		"gem",
		"#F0F4FF",
		"crystal",
		"Glass",
		"It caught the very first sunrise and won't give it back.",
		{
			accent = "#FFE8B0",
			specialty = "power",
		}
	),
	m(
		"sunpetal",
		"Sunpetal",
		2380000000,
		"organic",
		"#F0C030",
		"wood",
		"Fabric",
		"A petal off a flower the size of a house.",
		{
			accent = "#F8E3A2",
			specialty = "luck",
		}
	),
	m(
		"sunforgeember",
		"Sunforge Ember",
		2404000000,
		"elemental",
		"#F08020",
		"stone",
		"CrackedLava",
		"A coal from the sun's own forge. Bring oven gloves.",
		{
			accent = "#FFF0A0",
			specialty = "power",
		}
	),
	m(
		"everafter",
		"Ever After",
		2428000000,
		"cosmic",
		"#F8E0E8",
		"crystal",
		"Marble",
		"And they all lived happily. This is the ever.",
		{
			accent = "#FFF8C8",
			specialty = "luck",
		}
	),
	m(
		"milezero",
		"Mile Zero",
		2453000000,
		"stone",
		"#CAC2B2",
		"stone",
		"Limestone",
		"Every road in every world is measured from here.",
		{
			accent = "#E0B050",
			specialty = "luck",
		}
	),
	m(
		"grovecrownwood",
		"Grovecrown Wood",
		2477000000,
		"wood",
		"#5A6A3A",
		"wood",
		"Wood",
		"The crown of the oldest grove, passed down from tree to tree.",
		{
			accent = "#D8F0A0",
			specialty = "power",
		}
	),
	m(
		"emperorplatinum",
		"Emperor Platinum",
		2502000000,
		"metal",
		"#E0E0E8",
		"metal",
		"Metal",
		"Only emperors may hold it. You'll do.",
		{
			accent = "#F1F1F5",
			specialty = "power",
		}
	),
	m(
		"twilightalexandrite",
		"Twilight Alexandrite",
		2528000000,
		"gem",
		"#6A7A58",
		"crystal",
		"Glass",
		"Green by day, red by night, undecided at dusk.",
		{
			accent = "#BCC3B4",
			specialty = "luck",
		}
	),
	m(
		"lifeblossom",
		"Lifeblossom",
		2553000000,
		"organic",
		"#6AA048",
		"wood",
		"Wood",
		"Plant it anywhere and something grows. Even on rock.",
		{
			accent = "#FFE0F0",
			specialty = "luck",
		}
	),
	m(
		"wildfireash",
		"Wildfire Ash",
		2579000000,
		"elemental",
		"#5C5252",
		"stone",
		"Ground",
		"What's left of the fire that cleared the old forest.",
		{
			accent = "#B5B0B0",
			specialty = "control",
		}
	),
	m(
		"moonshadowslate",
		"Moonshadow Slate",
		2605000000,
		"cosmic",
		"#3A3A4A",
		"stone",
		"Slate",
		"The shadow the moon casts, cut into slabs.",
		{
			accent = "#A6A6AE",
			specialty = "luck",
		}
	),
	m(
		"templestep",
		"Temple Step",
		2632000000,
		"stone",
		"#D8CCB0",
		"stone",
		"Limestone",
		"Worn smooth by a billion polite feet.",
		{
			accent = "#EDE8DB",
			specialty = "power",
		}
	),
	m(
		"shipwreckoak",
		"Shipwreck Oak",
		2658000000,
		"wood",
		"#5A5040",
		"wood",
		"WoodPlanks",
		"It has been to the bottom of the sea and back. Twice.",
		{
			accent = "#B5B0A9",
			specialty = "control",
		}
	),
	m(
		"worldanvil",
		"World Anvil",
		2685000000,
		"metal",
		"#3A3A44",
		"metal",
		"DiamondPlate",
		"Where the planets were hammered round. Mind your fingers.",
		{
			accent = "#FF8A3A",
			specialty = "power",
		}
	),
	m(
		"crownjewel",
		"Crown Jewel",
		2712000000,
		"gem",
		"#C02050",
		"crystal",
		"Glass",
		"The one every other jewel wanted to be.",
		{
			accent = "#FFE070",
			specialty = "luck",
		}
	),
	m(
		"dragontooth",
		"Dragon Tooth",
		2740000000,
		"organic",
		"#E8E0C8",
		"stone",
		"Limestone",
		"Lost in a fight with a very tough apple.",
		{
			accent = "#F5F1E6",
			specialty = "control",
		}
	),
	m(
		"lastember",
		"Last Ember",
		2768000000,
		"elemental",
		"#8A2A18",
		"stone",
		"CrackedLava",
		"When everything else has burnt out, this one keeps going.",
		{
			accent = "#FF9A40",
			specialty = "luck",
		}
	),
	m(
		"keystoneofall",
		"Keystone of All",
		2796000000,
		"stone",
		"#C6B696",
		"stone",
		"Granite",
		"Pull this one out and the whole sky comes down.",
		{
			accent = "#FFE8A8",
			specialty = "power",
		}
	),
	m(
		"rootofeverything",
		"Root of Everything",
		2824000000,
		"wood",
		"#5A4030",
		"wood",
		"Wood",
		"Follow any root far enough and you end up here.",
		{
			accent = "#E8C878",
			specialty = "power",
		}
	),
	m(
		"quicksilveringot",
		"Quicksilver Ingot",
		2853000000,
		"metal",
		"#C0C8D0",
		"metal",
		"Foil",
		"Never sits still. It's trying to leave right now.",
		{
			accent = "#E3E6EA",
			specialty = "luck",
		}
	),
	m(
		"heartofgoldberyl",
		"Heart of Gold Beryl",
		2882000000,
		"gem",
		"#E8C050",
		"crystal",
		"Glass",
		"Golden beryl with a heart to match.",
		{
			accent = "#F5E3B0",
			specialty = "control",
		}
	),
	m(
		"rebirthplume",
		"Rebirth Plume",
		2911000000,
		"organic",
		"#E8582A",
		"wood",
		"Fabric",
		"Burns up, grows back, burns up again. Very dramatic.",
		{
			accent = "#FFE070",
			specialty = "power",
		}
	),
	m(
		"dawnbreeze",
		"Dawn Breeze",
		2940000000,
		"elemental",
		"#F0D8C8",
		"crystal",
		"Glass",
		"The first breath of morning, bottled.",
		{
			accent = "#F8EDE6",
			specialty = "power",
		}
	),
	m(
		"celestialcompass",
		"Celestial Compass",
		2970000000,
		"cosmic",
		"#C8A868",
		"crystal",
		"Marble",
		"Always points to the most interesting star.",
		{
			accent = "#E6D8BB",
			specialty = "control",
		}
	),
	m(
		"omegapoint",
		"Omega Point",
		3000000000,
		"cosmic",
		"#EAE2FF",
		"crystal",
		"Marble",
		"Everything was always heading here. You made it.",
		{
			accent = "#FFFFFF",
			specialty = "power",
		}
	),
	m(
		"thronegranite",
		"Throne Granite",
		3030000000,
		"stone",
		"#8A7E86",
		"stone",
		"Granite",
		"Seven kings sat on it. It was not impressed by any of them.",
		{
			accent = "#CAC5C9",
			specialty = "power",
		}
	),
	m(
		"throneoak",
		"Throne Oak",
		3061000000,
		"wood",
		"#7A5232",
		"wood",
		"Wood",
		"Carved into the comfiest throne in all the kingdoms.",
		{
			accent = "#C3B1A3",
			specialty = "control",
		}
	),
	m(
		"crowngold",
		"Crown Gold",
		3092000000,
		"metal",
		"#E8B830",
		"metal",
		"Metal",
		"Melted down from every crown that ever slipped off.",
		{
			accent = "#F5DFA2",
			specialty = "power",
		}
	),
	m(
		"coronationruby",
		"Coronation Ruby",
		3123000000,
		"gem",
		"#C81E3A",
		"crystal",
		"Glass",
		"The big red one in the middle of the crown.",
		{
			accent = "#E69AA6",
			specialty = "luck",
		}
	),
	m(
		"erminemantle",
		"Ermine Mantle",
		3154000000,
		"organic",
		"#F0ECE8",
		"wood",
		"Fabric",
		"The fluffy white trim on every royal cape.",
		{
			accent = "#F8F6F5",
			specialty = "control",
		}
	),
	m(
		"crownfire",
		"Crownfire",
		3186000000,
		"elemental",
		"#F09020",
		"stone",
		"CrackedLava",
		"Burns in a perfect circle, like a little crown.",
		{
			accent = "#F8CD9B",
			specialty = "control",
		}
	),
	m(
		"starthrone",
		"Star Throne",
		3218000000,
		"cosmic",
		"#2A2050",
		"stone",
		"Slate",
		"Where the king of the stars sits. Mind the spikes.",
		{
			accent = "#9F9BB0",
			specialty = "luck",
		}
	),
	m(
		"crownstone",
		"Crownstone",
		3250000000,
		"stone",
		"#A89470",
		"stone",
		"Limestone",
		"Every crown was set on this to see if it fit.",
		{
			accent = "#D8CFBF",
			specialty = "control",
		}
	),
	m(
		"sceptreash",
		"Sceptre Ash",
		3283000000,
		"wood",
		"#C8A87A",
		"wood",
		"Wood",
		"Taps the floor and everyone stops talking.",
		{
			accent = "#E6D8C3",
			specialty = "power",
		}
	),
	m(
		"sceptresilver",
		"Sceptre Silver",
		3316000000,
		"metal",
		"#C9CDD9",
		"metal",
		"Metal",
		"Points at things importantly.",
		{
			accent = "#E7E8EE",
			specialty = "luck",
		}
	),
	m(
		"sceptresapphire",
		"Sceptre Sapphire",
		3350000000,
		"gem",
		"#2850B8",
		"crystal",
		"Glass",
		"Tops a sceptre. Ends a lot of arguments.",
		{
			accent = "#9EB0DF",
			specialty = "control",
		}
	),
	m(
		"royaljelly",
		"Royal Jelly",
		3383000000,
		"organic",
		"#F0E0A0",
		"wood",
		"SmoothPlastic",
		"Turns ordinary bees into queens. Use sparingly.",
		{
			accent = "#F8F1D4",
			specialty = "power",
		}
	),
	m(
		"royalthunder",
		"Royal Thunder",
		3417000000,
		"elemental",
		"#E0D060",
		"crystal",
		"Glass",
		"Only rumbles when the king clears his throat.",
		{
			accent = "#F1EAB7",
			specialty = "power",
		}
	),
	m(
		"galaxycrown",
		"Galaxy Crown",
		3452000000,
		"cosmic",
		"#8A6AD8",
		"crystal",
		"Glass",
		"A whole galaxy, bent into a ring.",
		{
			accent = "#CABCED",
			specialty = "control",
		}
	),
	m(
		"regentmarble",
		"Regent Marble",
		3486000000,
		"stone",
		"#E6DCE4",
		"stone",
		"Marble",
		"Rules the quarry while the real marble is away.",
		{
			accent = "#F4EFF3",
			specialty = "luck",
		}
	),
	m(
		"royalmahogany",
		"Royal Mahogany",
		3522000000,
		"wood",
		"#6A2E22",
		"wood",
		"WoodPlanks",
		"Only polished by footmen in white gloves.",
		{
			accent = "#BCA19C",
			specialty = "luck",
		}
	),
	m(
		"thronebronze",
		"Throne Bronze",
		3557000000,
		"metal",
		"#A8743A",
		"metal",
		"Metal",
		"Cast for a throne so heavy no one could steal it.",
		{
			accent = "#D8C0A6",
			specialty = "control",
		}
	),
	m(
		"throneemerald",
		"Throne Emerald",
		3593000000,
		"gem",
		"#1E9A5A",
		"crystal",
		"Glass",
		"Every throne needs one. Most have a fake.",
		{
			accent = "#9AD2B5",
			specialty = "power",
		}
	),
	m(
		"thronevelvet",
		"Throne Velvet",
		3629000000,
		"organic",
		"#8A1A3A",
		"wood",
		"Fabric",
		"So soft the throne apologised for being hard.",
		{
			accent = "#CA98A6",
			specialty = "luck",
		}
	),
	m(
		"throneice",
		"Throne Ice",
		3666000000,
		"elemental",
		"#C8E8F8",
		"crystal",
		"Ice",
		"A throne carved from a glacier. Chilly, but grand.",
		{
			accent = "#E6F5FC",
			specialty = "luck",
		}
	),
	m(
		"sovereignsun",
		"Sovereign Sun",
		3702000000,
		"cosmic",
		"#F9C141",
		"crystal",
		"Glass",
		"The sun every other sun bows to.",
		{
			accent = "#FCE3AA",
			specialty = "power",
		}
	),
	m(
		"coronationslate",
		"Coronation Slate",
		3740000000,
		"stone",
		"#3E4458",
		"stone",
		"Slate",
		"The steps every new ruler climbs, worn smooth by nerves.",
		{
			accent = "#A8ABB4",
			specialty = "power",
		}
	),
	m(
		"crownedcedar",
		"Crowned Cedar",
		3777000000,
		"wood",
		"#A06A40",
		"wood",
		"Wood",
		"Grows its own little crown of golden needles.",
		{
			accent = "#D4BCA9",
			specialty = "control",
		}
	),
	m(
		"kingsplatinum",
		"Kingsplatinum",
		3815000000,
		"metal",
		"#DCDCE6",
		"metal",
		"Metal",
		"Too valuable for coins. Kings use it as coasters.",
		{
			accent = "#EFEFF4",
			specialty = "power",
		}
	),
	m(
		"royalamethyst",
		"Royal Amethyst",
		3854000000,
		"gem",
		"#7A3AB0",
		"crystal",
		"Glass",
		"Purple was the king's colour. This is why.",
		{
			accent = "#C3A6DB",
			specialty = "luck",
		}
	),
	m(
		"crownpearl",
		"Crown Pearl",
		3893000000,
		"organic",
		"#F0E8E0",
		"wood",
		"SmoothPlastic",
		"Pulled from an oyster with very good manners.",
		{
			accent = "#F8F5F1",
			specialty = "control",
		}
	),
	m(
		"emperorstorm",
		"Emperor Storm",
		3932000000,
		"elemental",
		"#4A5A78",
		"crystal",
		"Glass",
		"A storm so grand it brings its own trumpets.",
		{
			accent = "#AEB5C2",
			specialty = "control",
		}
	),
	m(
		"emperornebula",
		"Emperor Nebula",
		3971000000,
		"cosmic",
		"#6A2A8A",
		"crystal",
		"Glass",
		"Wears a cloak made of baby stars.",
		{
			accent = "#BC9FCA",
			specialty = "luck",
		}
	),
	m(
		"palaceflagstone",
		"Palace Flagstone",
		4011000000,
		"stone",
		"#C9B999",
		"stone",
		"Cobblestone",
		"Polished by a thousand years of very important footsteps.",
		{
			accent = "#E7E0D1",
			specialty = "control",
		}
	),
	m(
		"palacewalnut",
		"Palace Walnut",
		4052000000,
		"wood",
		"#5A3E2C",
		"wood",
		"WoodPlanks",
		"Panels every hallway in the grandest palace.",
		{
			accent = "#B5A8A0",
			specialty = "power",
		}
	),
	m(
		"emperorsteel",
		"Emperor Steel",
		4093000000,
		"metal",
		"#6A6E80",
		"metal",
		"Metal",
		"Armour for an emperor who never once lost a fight.",
		{
			accent = "#BCBEC6",
			specialty = "luck",
		}
	),
	m(
		"empresstopaz",
		"Empress Topaz",
		4134000000,
		"gem",
		"#E8A030",
		"crystal",
		"Glass",
		"Worn only on the day the empress smiles.",
		{
			accent = "#F5D4A2",
			specialty = "control",
		}
	),
	m(
		"peacockregalia",
		"Peacock Regalia",
		4175000000,
		"organic",
		"#2A7A8A",
		"wood",
		"Fabric",
		"A cape of a thousand eyes, all of them proud.",
		{
			accent = "#9FC3CA",
			specialty = "power",
		}
	),
	m(
		"sovereignsea",
		"Sovereign Sea",
		4218000000,
		"elemental",
		"#1A5A88",
		"crystal",
		"Glass",
		"The tide bows when it comes in.",
		{
			accent = "#98B5C9",
			specialty = "power",
		}
	),
	m(
		"royalcomet",
		"Royal Comet",
		4260000000,
		"cosmic",
		"#A8D8F8",
		"crystal",
		"Glass",
		"Visits once a millennium, always fashionably late.",
		{
			accent = "#D8EDFC",
			specialty = "control",
		}
	),
	m(
		"emperorbasalt",
		"Emperor Basalt",
		4303000000,
		"stone",
		"#34303A",
		"stone",
		"Basalt",
		"Black as an emperor's mood at breakfast.",
		{
			accent = "#A4A2A6",
			specialty = "luck",
		}
	),
	m(
		"empresscherry",
		"Empress Cherry",
		4346000000,
		"wood",
		"#A8443A",
		"wood",
		"Wood",
		"Blossoms only when royalty walks by.",
		{
			accent = "#D8ABA6",
			specialty = "luck",
		}
	),
	m(
		"regaliabrass",
		"Regalia Brass",
		4390000000,
		"metal",
		"#C8A04A",
		"metal",
		"Metal",
		"Every royal trinket is polished brass. This is the polish.",
		{
			accent = "#E6D4AE",
			specialty = "control",
		}
	),
	m(
		"imperialdiamond",
		"Imperial Diamond",
		4434000000,
		"gem",
		"#E9F1F9",
		"crystal",
		"Glass",
		"Cut a thousand times and still not done.",
		{
			accent = "#F5F9FC",
			specialty = "power",
		}
	),
	m(
		"lionmanesilk",
		"Lion Mane Silk",
		4479000000,
		"organic",
		"#D8A050",
		"wood",
		"Fabric",
		"Grown by the king of beasts on his best day.",
		{
			accent = "#EDD4B0",
			specialty = "luck",
		}
	),
	m(
		"regalember",
		"Regal Ember",
		4524000000,
		"elemental",
		"#E05A28",
		"stone",
		"CrackedLava",
		"Smoulders with dignity. Never sparks rudely.",
		{
			accent = "#F1B59E",
			specialty = "luck",
		}
	),
	m(
		"crownconstellation",
		"Crown Constellation",
		4569000000,
		"cosmic",
		"#1E2A5A",
		"stone",
		"Slate",
		"Seven stars that form a perfect crown.",
		{
			accent = "#9A9FB5",
			specialty = "power",
		}
	),
	m(
		"heraldrystone",
		"Heraldry Stone",
		4615000000,
		"stone",
		"#7A5A4A",
		"stone",
		"Rock",
		"Carved with every coat of arms. Twice for the vain ones.",
		{
			accent = "#C3B5AE",
			specialty = "power",
		}
	),
	m(
		"standardpine",
		"Standard Pine",
		4662000000,
		"wood",
		"#C09A68",
		"wood",
		"Wood",
		"Flew the flag of a kingdom that never surrendered.",
		{
			accent = "#E3D2BB",
			specialty = "control",
		}
	),
	m(
		"treasurygilt",
		"Treasury Gilt",
		4709000000,
		"metal",
		"#D8A840",
		"metal",
		"Foil",
		"Lines the vault of the richest kingdom there is.",
		{
			accent = "#EDD8A9",
			specialty = "power",
		}
	),
	m(
		"signetgarnet",
		"Signet Garnet",
		4756000000,
		"gem",
		"#8A1E2A",
		"crystal",
		"Glass",
		"Seals every royal letter with a little red bow.",
		{
			accent = "#CA9A9F",
			specialty = "luck",
		}
	),
	m(
		"swanqueendown",
		"Swan Queen Down",
		4804000000,
		"organic",
		"#F8F8F4",
		"wood",
		"Fabric",
		"Plucked gently from a very graceful bird.",
		{
			accent = "#FCFCFA",
			specialty = "control",
		}
	),
	m(
		"fountainglass",
		"Fountainglass",
		4853000000,
		"elemental",
		"#8BC9E9",
		"crystal",
		"Glass",
		"Water from the palace fountain, set in place.",
		{
			accent = "#CBE7F5",
			specialty = "control",
		}
	),
	m(
		"moonthrone",
		"Moon Throne",
		4901000000,
		"cosmic",
		"#C8C8D0",
		"stone",
		"Basalt",
		"The moon's own favourite chair.",
		{
			accent = "#E6E6EA",
			specialty = "luck",
		}
	),
	m(
		"namelessrock",
		"Nameless Rock",
		4951000000,
		"stone",
		"#8E8C86",
		"stone",
		"Rock",
		"Nobody could agree on a name, so it stayed quiet.",
		{
			accent = "#CCCBC9",
			specialty = "control",
		}
	),
	m(
		"mumblewood",
		"Mumblewood",
		5001000000,
		"wood",
		"#8A7A6A",
		"wood",
		"Wood",
		"Mutters to itself. Nobody can make out a word.",
		{
			accent = "#CAC3BC",
			specialty = "power",
		}
	),
	m(
		"hushedpewter",
		"Hushed Pewter",
		5051000000,
		"metal",
		"#8A8E94",
		"metal",
		"Metal",
		"Clinks so quietly you only think you heard it.",
		{
			accent = "#CACCCF",
			specialty = "luck",
		}
	),
	m(
		"unseenspinel",
		"Unseen Spinel",
		5102000000,
		"gem",
		"#D84A7A",
		"crystal",
		"Glass",
		"A colour your eyes are only just learning.",
		{
			accent = "#EDAEC3",
			specialty = "control",
		}
	),
	m(
		"hushowlplume",
		"Hush Owl Plume",
		5153000000,
		"organic",
		"#8B7B69",
		"wood",
		"Fabric",
		"Flies without a sound. Hammers with one.",
		{
			accent = "#CBC4BC",
			specialty = "power",
		}
	),
	m(
		"whisperwind",
		"Whisperwind",
		5205000000,
		"elemental",
		"#D0E0E0",
		"crystal",
		"Glass",
		"A breeze that carries secrets between towers.",
		{
			accent = "#EAF1F1",
			specialty = "power",
		}
	),
	m(
		"unseenstar",
		"Unseen Star",
		5258000000,
		"cosmic",
		"#3A3A50",
		"crystal",
		"Glass",
		"Shines a colour no telescope can see.",
		{
			accent = "#A6A6B0",
			specialty = "control",
		}
	),
	m(
		"unspokenslate",
		"Unspoken Slate",
		5310000000,
		"stone",
		"#4A5060",
		"stone",
		"Slate",
		"Something important is written on it, but it won't say.",
		{
			accent = "#AEB0B7",
			specialty = "luck",
		}
	),
	m(
		"secretgroveelm",
		"Secret Grove Elm",
		5364000000,
		"wood",
		"#6A6A48",
		"wood",
		"Wood",
		"From a grove that only shows up if you aren't looking.",
		{
			accent = "#BCBCAD",
			specialty = "luck",
		}
	),
	m(
		"unspeakableiron",
		"Unspeakable Iron",
		5418000000,
		"metal",
		"#3E3A44",
		"metal",
		"Metal",
		"Too heavy to describe. Words bend around it.",
		{
			accent = "#A8A6AB",
			specialty = "control",
		}
	),
	m(
		"whisperopal",
		"Whisper Opal",
		5473000000,
		"gem",
		"#D7CFE7",
		"crystal",
		"Glass",
		"Tells you secrets in shimmers.",
		{
			accent = "#EDE9F4",
			specialty = "power",
		}
	),
	m(
		"hiddenwing",
		"Hiddenwing",
		5528000000,
		"organic",
		"#9A9080",
		"wood",
		"Fabric",
		"Patterned like whatever it lands on.",
		{
			accent = "#D2CDC6",
			specialty = "luck",
		}
	),
	m(
		"silentthunder",
		"Silent Thunder",
		5583000000,
		"elemental",
		"#6A6A90",
		"crystal",
		"Glass",
		"Lightning with the sound turned off.",
		{
			accent = "#BCBCCD",
			specialty = "luck",
		}
	),
	m(
		"whispernebula",
		"Whisper Nebula",
		5639000000,
		"cosmic",
		"#A890C8",
		"crystal",
		"Glass",
		"A nebula murmuring old star stories.",
		{
			accent = "#D8CDE6",
			specialty = "power",
		}
	),
	m(
		"secretsandstone",
		"Secret Sandstone",
		5696000000,
		"stone",
		"#D0A880",
		"stone",
		"Sandstone",
		"Keeps a secret in every grain. Not telling.",
		{
			accent = "#EAD8C6",
			specialty = "power",
		}
	),
	m(
		"unnamedwillow",
		"Unnamed Willow",
		5754000000,
		"wood",
		"#A0A878",
		"wood",
		"Wood",
		"Too pretty to name. People tried.",
		{
			accent = "#D4D8C2",
			specialty = "control",
		}
	),
	m(
		"secretalloy",
		"Secret Alloy",
		5812000000,
		"metal",
		"#7A8A88",
		"metal",
		"Metal",
		"The recipe is a secret. So is the alloy, really.",
		{
			accent = "#C3CAC9",
			specialty = "power",
		}
	),
	m(
		"namelessberyl",
		"Nameless Beryl",
		5870000000,
		"gem",
		"#9AD8C8",
		"crystal",
		"Glass",
		"Every gem expert has a different name for it.",
		{
			accent = "#D2EDE6",
			specialty = "luck",
		}
	),
	m(
		"secretshell",
		"Secret Shell",
		5929000000,
		"organic",
		"#E8C8B8",
		"stone",
		"Pebble",
		"Put it to your ear. It whispers a password.",
		{
			accent = "#F5E6DF",
			specialty = "control",
		}
	),
	m(
		"unnamedflame",
		"Unnamed Flame",
		5989000000,
		"elemental",
		"#F07840",
		"stone",
		"CrackedLava",
		"A fire colour nobody has a word for.",
		{
			accent = "#F8C2A9",
			specialty = "control",
		}
	),
	m(
		"namelessmoon",
		"Nameless Moon",
		6049000000,
		"cosmic",
		"#A8A8B0",
		"stone",
		"Basalt",
		"Every planet thinks it's someone else's.",
		{
			accent = "#D8D8DB",
			specialty = "luck",
		}
	),
	m(
		"sphinxriddlerock",
		"Sphinx Riddle Rock",
		6110000000,
		"stone",
		"#9A8AA8",
		"stone",
		"Rock",
		"Answer its riddle and it lets you hit it. Fair.",
		{
			accent = "#D2CAD8",
			specialty = "control",
		}
	),
	m(
		"riddlebark",
		"Riddle Bark",
		6172000000,
		"wood",
		"#8A6E52",
		"wood",
		"Wood",
		"Its rings spell out a riddle. Count carefully.",
		{
			accent = "#CABEB1",
			specialty = "power",
		}
	),
	m(
		"murmurtin",
		"Murmur Tin",
		6234000000,
		"metal",
		"#B8BCC0",
		"metal",
		"Metal",
		"Hum along. It knows all the words.",
		{
			accent = "#DFE1E3",
			specialty = "luck",
		}
	),
	m(
		"hiddenjasper",
		"Hidden Jasper",
		6297000000,
		"gem",
		"#A84A3A",
		"stone",
		"Marble",
		"Was hiding in a pebble. Very good at it.",
		{
			accent = "#D8AEA6",
			specialty = "control",
		}
	),
	m(
		"dreamsilk",
		"Dream Silk",
		6360000000,
		"organic",
		"#D9C9F1",
		"wood",
		"Fabric",
		"Spun by caterpillars while they sleep.",
		{
			accent = "#EEE7F9",
			specialty = "power",
		}
	),
	m(
		"dreamrain",
		"Dream Rain",
		6424000000,
		"elemental",
		"#A0B0E0",
		"crystal",
		"Glass",
		"Falls only in dreams. Leaves real puddles.",
		{
			accent = "#D4DBF1",
			specialty = "power",
		}
	),
	m(
		"darkmatterslab",
		"Dark Matter Slab",
		6489000000,
		"cosmic",
		"#201C2A",
		"stone",
		"Basalt",
		"Makes up most of the universe. Very shy about it.",
		{
			accent = "#9B999F",
			specialty = "control",
		}
	),
	m(
		"dreamquarrystone",
		"Dreamquarry Stone",
		6554000000,
		"stone",
		"#B8B0D8",
		"stone",
		"Limestone",
		"Mined from inside a dream about a quarry.",
		{
			accent = "#DFDBED",
			specialty = "luck",
		}
	),
	m(
		"murmurbirch",
		"Murmur Birch",
		6620000000,
		"wood",
		"#E1D9C9",
		"wood",
		"Wood",
		"Its leaves whisper things about you. Kind things, mostly.",
		{
			accent = "#F2EEE7",
			specialty = "luck",
		}
	),
	m(
		"dreamforgedsteel",
		"Dreamforged Steel",
		6687000000,
		"metal",
		"#8890B8",
		"metal",
		"Metal",
		"Hammered out in a dream. Woke up sharp.",
		{
			accent = "#C9CDDF",
			specialty = "control",
		}
	),
	m(
		"dreamiolite",
		"Dream Iolite",
		6754000000,
		"gem",
		"#6A68C8",
		"crystal",
		"Glass",
		"Changes colour when you think about it.",
		{
			accent = "#BCBBE6",
			specialty = "power",
		}
	),
	m(
		"namelesscoral",
		"Nameless Coral",
		6822000000,
		"organic",
		"#E8907A",
		"stone",
		"Pebble",
		"Grew on a reef nobody has charted.",
		{
			accent = "#F5CDC3",
			specialty = "luck",
		}
	),
	m(
		"hiddenspring",
		"Hidden Spring",
		6891000000,
		"elemental",
		"#70C0C0",
		"crystal",
		"Glass",
		"Bubbles up only for people who need it.",
		{
			accent = "#BFE3E3",
			specialty = "luck",
		}
	),
	m(
		"dreamgalaxy",
		"Dream Galaxy",
		6960000000,
		"cosmic",
		"#9A6AC8",
		"crystal",
		"Glass",
		"A galaxy you see only with your eyes shut.",
		{
			accent = "#D2BCE6",
			specialty = "power",
		}
	),
	m(
		"whispergranite",
		"Whisper Granite",
		7030000000,
		"stone",
		"#A8A0A0",
		"stone",
		"Granite",
		"Put your ear to it. It's gossiping about the mountains.",
		{
			accent = "#D8D4D4",
			specialty = "power",
		}
	),
	m(
		"dreamtoak",
		"Dreamt Oak",
		7101000000,
		"wood",
		"#9A8AB0",
		"wood",
		"Wood",
		"Someone dreamt of a tree and woke up holding this.",
		{
			accent = "#D2CADB",
			specialty = "control",
		}
	),
	m(
		"riddlebronze",
		"Riddle Bronze",
		7172000000,
		"metal",
		"#9A6A40",
		"metal",
		"Metal",
		"Has two faces. Both are smiling. Suspicious.",
		{
			accent = "#D2BCA9",
			specialty = "power",
		}
	),
	m(
		"riddleprism",
		"Riddle Prism",
		7245000000,
		"gem",
		"#C8E0F0",
		"crystal",
		"Glass",
		"Splits light into colours and won't say which.",
		{
			accent = "#E6F1F8",
			specialty = "luck",
		}
	),
	m(
		"sphinxpelt",
		"Sphinx Pelt",
		7318000000,
		"organic",
		"#C8A070",
		"wood",
		"Leather",
		"Answer correctly or it keeps talking.",
		{
			accent = "#E6D4BF",
			specialty = "control",
		}
	),
	m(
		"riddlefog",
		"Riddle Fog",
		7391000000,
		"elemental",
		"#B0B0C0",
		"crystal",
		"Glass",
		"Ask it a question. It goes all vague.",
		{
			accent = "#DBDBE3",
			specialty = "control",
		}
	),
	m(
		"secretplanet",
		"Secret Planet",
		7466000000,
		"cosmic",
		"#6A8A70",
		"stone",
		"Rock",
		"Hides behind the sun. Waves sometimes.",
		{
			accent = "#BCCABF",
			specialty = "luck",
		}
	),
	m(
		"wordlessobelisk",
		"Wordless Obelisk",
		7541000000,
		"stone",
		"#5C5A66",
		"stone",
		"Basalt",
		"Stands there meaningfully. Refuses to explain.",
		{
			accent = "#B6B5BA",
			specialty = "control",
		}
	),
	m(
		"silentsequoia",
		"Silent Sequoia",
		7617000000,
		"wood",
		"#8A4A34",
		"wood",
		"Wood",
		"Taller than sound can climb.",
		{
			accent = "#CAAEA4",
			specialty = "power",
		}
	),
	m(
		"unseengold",
		"Unseen Gold",
		7693000000,
		"metal",
		"#C8A860",
		"metal",
		"Metal",
		"Nobody has seen it. Those who did went quiet.",
		{
			accent = "#E6D8B7",
			specialty = "luck",
		}
	),
	m(
		"secretcitrine",
		"Secret Citrine",
		7771000000,
		"gem",
		"#E8C040",
		"crystal",
		"Glass",
		"Kept in a locket nobody ever opened.",
		{
			accent = "#F5E3A9",
			specialty = "control",
		}
	),
	m(
		"mimichide",
		"Mimic Hide",
		7849000000,
		"organic",
		"#8A8870",
		"wood",
		"Leather",
		"Looks like a treasure chest. Bites like one too.",
		{
			accent = "#CAC9BF",
			specialty = "power",
		}
	),
	m(
		"hushfallsnow",
		"Hushfall Snow",
		7928000000,
		"elemental",
		"#F0F0F8",
		"stone",
		"Snow",
		"Falls so quietly the world forgets to listen.",
		{
			accent = "#F8F8FC",
			specialty = "power",
		}
	),
	m(
		"hushcomet",
		"Hush Comet",
		8008000000,
		"cosmic",
		"#C0D0E0",
		"crystal",
		"Glass",
		"Glides past without a sound. Stealthy rock.",
		{
			accent = "#E3EAF1",
			specialty = "control",
		}
	),
	m(
		"horizonstone",
		"Horizon Stone",
		8089000000,
		"stone",
		"#C8B8A0",
		"stone",
		"Sandstone",
		"Always a bit further away than it looks.",
		{
			accent = "#E6DFD4",
			specialty = "luck",
		}
	),
	m(
		"horizonteak",
		"Horizon Teak",
		8170000000,
		"wood",
		"#B07A48",
		"wood",
		"Wood",
		"Grown on the line where the sky meets the land.",
		{
			accent = "#DBC3AD",
			specialty = "luck",
		}
	),
	m(
		"horizoncopper",
		"Horizon Copper",
		8252000000,
		"metal",
		"#D88A58",
		"metal",
		"Metal",
		"Glows orange like a sunrise that never ends.",
		{
			accent = "#EDCAB4",
			specialty = "control",
		}
	),
	m(
		"horizonaquamarine",
		"Horizon Aquamarine",
		8335000000,
		"gem",
		"#78C8D8",
		"crystal",
		"Glass",
		"Where the sea and the sky are the same blue.",
		{
			accent = "#C2E6ED",
			specialty = "power",
		}
	),
	m(
		"endlesseelskin",
		"Endless Eel Skin",
		8419000000,
		"organic",
		"#3A5A5A",
		"wood",
		"Leather",
		"From an eel so long it's still swimming past.",
		{
			accent = "#A6B5B5",
			specialty = "luck",
		}
	),
	m(
		"horizonfire",
		"Horizon Fire",
		8504000000,
		"elemental",
		"#F88040",
		"stone",
		"CrackedLava",
		"The sunset, caught before it could leave.",
		{
			accent = "#FCC6A9",
			specialty = "luck",
		}
	),
	m(
		"horizongalaxy",
		"Horizon Galaxy",
		8590000000,
		"cosmic",
		"#6A5AA8",
		"crystal",
		"Glass",
		"A galaxy seen side on, stretching the whole sky.",
		{
			accent = "#BCB5D8",
			specialty = "power",
		}
	),
	m(
		"endlessshale",
		"Endless Shale",
		8676000000,
		"stone",
		"#6A6E74",
		"stone",
		"Slate",
		"Layer after layer after layer. Bring a snack.",
		{
			accent = "#BCBEC0",
			specialty = "power",
		}
	),
	m(
		"everlongbamboo",
		"Everlong Bamboo",
		8764000000,
		"wood",
		"#A8B860",
		"wood",
		"Wood",
		"Keeps growing while you watch. And while you don't.",
		{
			accent = "#D8DFB7",
			specialty = "control",
		}
	),
	m(
		"endlesswire",
		"Endless Wire",
		8852000000,
		"metal",
		"#A9A199",
		"metal",
		"Metal",
		"Pull one end. Keep pulling. Keep pulling.",
		{
			accent = "#D8D5D1",
			specialty = "power",
		}
	),
	m(
		"countlessfacet",
		"Countless Facet",
		8941000000,
		"gem",
		"#D8E8F0",
		"crystal",
		"Glass",
		"Count its faces. Then count them again.",
		{
			accent = "#EDF5F8",
			specialty = "luck",
		}
	),
	m(
		"migrationfeather",
		"Migration Feather",
		9031000000,
		"organic",
		"#A87A50",
		"wood",
		"Fabric",
		"Flew round the whole world and came back to tell you.",
		{
			accent = "#D8C3B0",
			specialty = "control",
		}
	),
	m(
		"endlessrain",
		"Endless Rain",
		9122000000,
		"elemental",
		"#6A8AB0",
		"crystal",
		"Glass",
		"Has been raining since the first cloud. Still going.",
		{
			accent = "#BCCADB",
			specialty = "control",
		}
	),
	m(
		"endlessorbit",
		"Endless Orbit",
		9214000000,
		"cosmic",
		"#8A90A8",
		"stone",
		"Basalt",
		"Going round and round since the start.",
		{
			accent = "#CACDD8",
			specialty = "luck",
		}
	),
	m(
		"farthestcairn",
		"Farthest Cairn",
		9307000000,
		"stone",
		"#8B8579",
		"stone",
		"Cobblestone",
		"Built by the last traveller at the very end of the road.",
		{
			accent = "#CBC8C3",
			specialty = "control",
		}
	),
	m(
		"widecanopyfig",
		"Wide Canopy Fig",
		9400000000,
		"wood",
		"#6A7A40",
		"wood",
		"Wood",
		"Its shade covers three countries.",
		{
			accent = "#BCC3A9",
			specialty = "power",
		}
	),
	m(
		"farreachiron",
		"Farreach Iron",
		9495000000,
		"metal",
		"#5A5E68",
		"metal",
		"Metal",
		"Forged at one end of the sky, cooled at the other.",
		{
			accent = "#B5B7BB",
			specialty = "luck",
		}
	),
	m(
		"wideseasapphire",
		"Wide Sea Sapphire",
		9591000000,
		"gem",
		"#1A6098",
		"crystal",
		"Glass",
		"A whole ocean, polished to a point.",
		{
			accent = "#98B7D1",
			specialty = "control",
		}
	),
	m(
		"wideseapearl",
		"Wide Sea Pearl",
		9687000000,
		"organic",
		"#E0E8E8",
		"wood",
		"SmoothPlastic",
		"Big as a melon, round as the horizon.",
		{
			accent = "#F1F5F5",
			specialty = "power",
		}
	),
	m(
		"tradewindglass",
		"Tradewind Glass",
		9785000000,
		"elemental",
		"#A8D0D8",
		"crystal",
		"Glass",
		"Pushes ships across every ocean at once.",
		{
			accent = "#D8EAED",
			specialty = "power",
		}
	),
	m(
		"widenebula",
		"Wide Nebula",
		9883000000,
		"cosmic",
		"#C080B0",
		"crystal",
		"Glass",
		"Big enough to hold a thousand solar systems.",
		{
			accent = "#E3C6DB",
			specialty = "control",
		}
	),
	m(
		"everywherepebble",
		"Everywhere Pebble",
		9983000000,
		"stone",
		"#A0988C",
		"stone",
		"Pebble",
		"Found on every beach at the same time.",
		{
			accent = "#D4D1CB",
			specialty = "luck",
		}
	),
	m(
		"wanderroot",
		"Wanderroot",
		10080000000,
		"wood",
		"#7A5A3E",
		"wood",
		"Wood",
		"Its roots go everywhere. Literally everywhere.",
		{
			accent = "#C3B5A8",
			specialty = "luck",
		}
	),
	m(
		"seabednickel",
		"Seabed Nickel",
		10180000000,
		"metal",
		"#707A78",
		"metal",
		"Metal",
		"Covers the whole bottom of the endless sea.",
		{
			accent = "#BFC3C2",
			specialty = "control",
		}
	),
	m(
		"farlighttopaz",
		"Farlight Topaz",
		10290000000,
		"gem",
		"#F0C870",
		"crystal",
		"Glass",
		"Catches light from very, very far away.",
		{
			accent = "#F8E6BF",
			specialty = "power",
		}
	),
	m(
		"thousandmilesilk",
		"Thousand Mile Silk",
		10390000000,
		"organic",
		"#F0E0C8",
		"wood",
		"Fabric",
		"Spun by a spider that never ran out.",
		{
			accent = "#F8F1E6",
			specialty = "luck",
		}
	),
	m(
		"oceanofoceans",
		"Ocean of Oceans",
		10500000000,
		"elemental",
		"#145070",
		"crystal",
		"Glass",
		"Every sea there is, poured into one.",
		{
			accent = "#95B0BF",
			specialty = "luck",
		}
	),
	m(
		"lightyearstone",
		"Lightyear Stone",
		10600000000,
		"cosmic",
		"#4A4A68",
		"stone",
		"Basalt",
		"Took a whole year of light to get here.",
		{
			accent = "#AEAEBB",
			specialty = "power",
		}
	),
	m(
		"wideskychalk",
		"Wide Sky Chalk",
		10710000000,
		"stone",
		"#E8ECF0",
		"stone",
		"Limestone",
		"Draw the sky with it. It goes on and on.",
		{
			accent = "#F5F6F8",
			specialty = "power",
		}
	),
	m(
		"farshoreplank",
		"Farshore Plank",
		10820000000,
		"wood",
		"#B8AC98",
		"wood",
		"WoodPlanks",
		"Washed up from a sea with no other side.",
		{
			accent = "#DFDAD1",
			specialty = "control",
		}
	),
	m(
		"wideworldsteel",
		"Wideworld Steel",
		10920000000,
		"metal",
		"#8A929C",
		"metal",
		"Metal",
		"Rails across every continent were cast from it.",
		{
			accent = "#CACED2",
			specialty = "power",
		}
	),
	m(
		"skyspanopal",
		"Skyspan Opal",
		11030000000,
		"gem",
		"#B9D9F1",
		"crystal",
		"Glass",
		"A rainbow that goes all the way around.",
		{
			accent = "#E0EEF9",
			specialty = "luck",
		}
	),
	m(
		"horizonshell",
		"Horizon Shell",
		11150000000,
		"organic",
		"#7A6A40",
		"stone",
		"Pebble",
		"Carried a sea on its back for a thousand years.",
		{
			accent = "#C3BCA9",
			specialty = "control",
		}
	),
	m(
		"worldwidesnow",
		"Worldwide Snow",
		11260000000,
		"elemental",
		"#E7EFF7",
		"stone",
		"Snow",
		"Snowing everywhere, all at once. Bring mittens.",
		{
			accent = "#F4F8FB",
			specialty = "control",
		}
	),
	m(
		"superclustershard",
		"Supercluster Shard",
		11370000000,
		"cosmic",
		"#5B4B8B",
		"crystal",
		"Glass",
		"A piece of the biggest thing there is.",
		{
			accent = "#B5AECB",
			specialty = "luck",
		}
	),
	m(
		"continentroot",
		"Continent Root",
		11490000000,
		"stone",
		"#5A5048",
		"stone",
		"Rock",
		"Every continent is standing on this. Gently.",
		{
			accent = "#B5B0AD",
			specialty = "control",
		}
	),
	m(
		"thousandmilepine",
		"Thousand Mile Pine",
		11600000000,
		"wood",
		"#4A6040",
		"wood",
		"Wood",
		"A single pine forest that never ends.",
		{
			accent = "#AEB7A9",
			specialty = "power",
		}
	),
	m(
		"skyspanalloy",
		"Skyspan Alloy",
		11720000000,
		"metal",
		"#C8D4E0",
		"metal",
		"Metal",
		"The bridge from one horizon to the other.",
		{
			accent = "#E6ECF1",
			specialty = "luck",
		}
	),
	m(
		"allcolourtourmaline",
		"Allcolour Tourmaline",
		11840000000,
		"gem",
		"#A0C870",
		"crystal",
		"Glass",
		"Every colour, in order, nicely.",
		{
			accent = "#D4E6BF",
			specialty = "control",
		}
	),
	m(
		"albatrossplume",
		"Albatross Plume",
		11960000000,
		"organic",
		"#F0F0E8",
		"wood",
		"Fabric",
		"Hasn't landed in years. Not going to start now.",
		{
			accent = "#F8F8F5",
			specialty = "power",
		}
	),
	m(
		"wildfireglass",
		"Wildfire Glass",
		12080000000,
		"elemental",
		"#E04A20",
		"crystal",
		"Glass",
		"Spread across a continent, then cooled into one pane.",
		{
			accent = "#F1AE9B",
			specialty = "power",
		}
	),
	m(
		"spiralarmstone",
		"Spiralarm Stone",
		12200000000,
		"cosmic",
		"#7A6AA0",
		"stone",
		"Slate",
		"Cut from the arm of a spinning galaxy.",
		{
			accent = "#C3BCD4",
			specialty = "control",
		}
	),
	m(
		"allroadscobble",
		"Allroads Cobble",
		12320000000,
		"stone",
		"#8C8070",
		"stone",
		"Cobblestone",
		"Every road leads here eventually.",
		{
			accent = "#CBC6BF",
			specialty = "luck",
		}
	),
	m(
		"allseasonmaple",
		"Allseason Maple",
		12440000000,
		"wood",
		"#C06030",
		"wood",
		"Wood",
		"Spring, summer, autumn and winter, all on one branch.",
		{
			accent = "#E3B7A2",
			specialty = "luck",
		}
	),
	m(
		"allmetal",
		"Allmetal",
		12570000000,
		"metal",
		"#9A9AA4",
		"metal",
		"Metal",
		"A pinch of every metal there is. Even the rude ones.",
		{
			accent = "#D2D2D6",
			specialty = "control",
		}
	),
	m(
		"wanderergarnet",
		"Wanderer Garnet",
		12700000000,
		"gem",
		"#9A2A3A",
		"crystal",
		"Glass",
		"Has been in every pocket in the world.",
		{
			accent = "#D29FA6",
			specialty = "power",
		}
	),
	m(
		"worldmoss",
		"Worldmoss",
		12820000000,
		"organic",
		"#6A8A40",
		"wood",
		"LeafyGrass",
		"Covers every rock on every world, very slowly.",
		{
			accent = "#BCCAA9",
			specialty = "luck",
		}
	),
	m(
		"overheadriver",
		"Overhead River",
		12950000000,
		"elemental",
		"#78A8E0",
		"crystal",
		"Glass",
		"A river that flows across the whole sky.",
		{
			accent = "#C2D8F1",
			specialty = "luck",
		}
	),
	m(
		"cosmichorizon",
		"Cosmic Horizon",
		13080000000,
		"cosmic",
		"#2B2B49",
		"crystal",
		"Glass",
		"The farthest anything can be seen. Squint.",
		{
			accent = "#A0A0AD",
			specialty = "power",
		}
	),
	m(
		"floatinggranite",
		"Floating Granite",
		13220000000,
		"stone",
		"#B4AEB8",
		"stone",
		"Granite",
		"Heavier than a mountain and floats like a feather.",
		{
			accent = "#DDDBDF",
			specialty = "power",
		}
	),
	m(
		"fireproofkindling",
		"Fireproof Kindling",
		13350000000,
		"wood",
		"#C88A4A",
		"wood",
		"Wood",
		"Built for burning. Refuses to.",
		{
			accent = "#E6CAAE",
			specialty = "control",
		}
	),
	m(
		"featherlead",
		"Feather Lead",
		13480000000,
		"metal",
		"#6A6A72",
		"metal",
		"Metal",
		"Lead so light it floats off if you sneeze.",
		{
			accent = "#BCBCC0",
			specialty = "power",
		}
	),
	m(
		"darklightdiamond",
		"Darklight Diamond",
		13620000000,
		"gem",
		"#3A3A48",
		"crystal",
		"Glass",
		"Shines black. Very fashionable.",
		{
			accent = "#A6A6AD",
			specialty = "luck",
		}
	),
	m(
		"dryjellyfish",
		"Dry Jellyfish",
		13760000000,
		"organic",
		"#C9E1F1",
		"wood",
		"SmoothPlastic",
		"A jellyfish that hates water. Very crunchy.",
		{
			accent = "#E7F2F9",
			specialty = "control",
		}
	),
	m(
		"coldfire",
		"Cold Fire",
		13890000000,
		"elemental",
		"#80C8F0",
		"crystal",
		"Glass",
		"Burns blue and freezing. Toast comes out frozen.",
		{
			accent = "#C6E6F8",
			specialty = "control",
		}
	),
	m(
		"whitehole",
		"White Hole",
		14030000000,
		"cosmic",
		"#F8F8FF",
		"crystal",
		"Glass",
		"Everything comes out, nothing goes in. Very generous.",
		{
			accent = "#FCFCFF",
			specialty = "luck",
		}
	),
	m(
		"featherweightbasalt",
		"Featherweight Basalt",
		14180000000,
		"stone",
		"#3A3840",
		"stone",
		"Basalt",
		"Weighs nothing. Breaks everything.",
		{
			accent = "#A6A5A9",
			specialty = "control",
		}
	),
	m(
		"sinkwood",
		"Sinkwood",
		14320000000,
		"wood",
		"#4B3B2B",
		"wood",
		"Wood",
		"The only wood that sinks. It likes it down there.",
		{
			accent = "#AEA7A0",
			specialty = "power",
		}
	),
	m(
		"coldforgeiron",
		"Cold Forge Iron",
		14460000000,
		"metal",
		"#7A8CA0",
		"metal",
		"Metal",
		"Forged in ice. The anvil caught a cold.",
		{
			accent = "#C3CBD4",
			specialty = "luck",
		}
	),
	m(
		"softsapphire",
		"Soft Sapphire",
		14610000000,
		"gem",
		"#7090D0",
		"crystal",
		"Glass",
		"Squishy. Still somehow scratches glass.",
		{
			accent = "#BFCDEA",
			specialty = "control",
		}
	),
	m(
		"flightlesswing",
		"Flightless Wing",
		14760000000,
		"organic",
		"#B9A991",
		"wood",
		"Fabric",
		"Big, beautiful, and completely decorative.",
		{
			accent = "#E0D8CE",
			specialty = "power",
		}
	),
	m(
		"drywater",
		"Dry Water",
		14900000000,
		"elemental",
		"#A8C8E0",
		"crystal",
		"Glass",
		"Wet to look at, dry to touch. Very confusing for ducks.",
		{
			accent = "#D8E6F1",
			specialty = "power",
		}
	),
	m(
		"frozenstar",
		"Frozen Star",
		15050000000,
		"cosmic",
		"#A9D9F1",
		"crystal",
		"Ice",
		"A star that went cold and kept shining anyway.",
		{
			accent = "#D8EEF9",
			specialty = "control",
		}
	),
	m(
		"liquidmarble",
		"Liquid Marble",
		15210000000,
		"stone",
		"#D9D1E9",
		"stone",
		"Marble",
		"Pours like syrup, sets like stone, can't decide.",
		{
			accent = "#EEEAF5",
			specialty = "luck",
		}
	),
	m(
		"skyroot",
		"Skyroot",
		15360000000,
		"wood",
		"#8A9AB0",
		"wood",
		"Wood",
		"Roots in the clouds, leaves in the ground.",
		{
			accent = "#CAD2DB",
			specialty = "luck",
		}
	),
	m(
		"pillowsteel",
		"Pillow Steel",
		15510000000,
		"metal",
		"#B8B8C8",
		"metal",
		"Metal",
		"Hard as steel, soft as a pillow. Comfy armour.",
		{
			accent = "#DFDFE6",
			specialty = "control",
		}
	),
	m(
		"meltingemerald",
		"Melting Emerald",
		15670000000,
		"gem",
		"#3AB070",
		"crystal",
		"Glass",
		"Drips forever, never gets smaller.",
		{
			accent = "#A6DBBF",
			specialty = "power",
		}
	),
	m(
		"steelrosepetal",
		"Steel Rose Petal",
		15830000000,
		"organic",
		"#C05A6A",
		"wood",
		"Leather",
		"Soft as a rose, tough as a shield.",
		{
			accent = "#E3B5BC",
			specialty = "luck",
		}
	),
	m(
		"burningice",
		"Burning Ice",
		15990000000,
		"elemental",
		"#F1B9A1",
		"crystal",
		"Ice",
		"Ice on fire. It's coping.",
		{
			accent = "#F9E0D5",
			specialty = "luck",
		}
	),
	m(
		"brightdarkness",
		"Bright Darkness",
		16150000000,
		"cosmic",
		"#181828",
		"crystal",
		"Glass",
		"So dark it glows. Physics is sulking.",
		{
			accent = "#97979E",
			specialty = "power",
		}
	),
	m(
		"invertedpeak",
		"Inverted Peak",
		16310000000,
		"stone",
		"#9098A8",
		"stone",
		"Rock",
		"Its summit points down. It's fine with it.",
		{
			accent = "#CDD1D8",
			specialty = "power",
		}
	),
	m(
		"backwardsbirch",
		"Backwards Birch",
		16470000000,
		"wood",
		"#2E2A26",
		"wood",
		"Wood",
		"Black bark, white rings. Grows down.",
		{
			accent = "#A19F9D",
			specialty = "control",
		}
	),
	m(
		"rustlessrust",
		"Rustless Rust",
		16640000000,
		"metal",
		"#B15B31",
		"metal",
		"CorrodedMetal",
		"Completely rusted. Never gets any worse.",
		{
			accent = "#DCB5A2",
			specialty = "power",
		}
	),
	m(
		"bottomlessruby",
		"Bottomless Ruby",
		16810000000,
		"gem",
		"#A01020",
		"crystal",
		"Glass",
		"Look inside. Keep looking. Still going.",
		{
			accent = "#D4939B",
			specialty = "luck",
		}
	),
	m(
		"frozenfirefly",
		"Frozen Firefly",
		16980000000,
		"organic",
		"#F0E890",
		"wood",
		"SmoothPlastic",
		"Glows cold. Flies hot.",
		{
			accent = "#F8F5CD",
			specialty = "control",
		}
	),
	m(
		"stillwind",
		"Still Wind",
		17150000000,
		"elemental",
		"#C8D8D0",
		"crystal",
		"Glass",
		"A gust of wind standing perfectly still.",
		{
			accent = "#E6EDEA",
			specialty = "control",
		}
	),
	m(
		"backwardcomet",
		"Backward Comet",
		17320000000,
		"cosmic",
		"#E0B890",
		"crystal",
		"Glass",
		"Its tail points the way it's going.",
		{
			accent = "#F1DFCD",
			specialty = "luck",
		}
	),
	m(
		"roaringhush",
		"Roaring Hush",
		17490000000,
		"stone",
		"#7A7888",
		"stone",
		"Slate",
		"So quiet it's deafening. Earplugs useless.",
		{
			accent = "#C3C2C9",
			specialty = "control",
		}
	),
	m(
		"ironleafwillow",
		"Ironleaf Willow",
		17670000000,
		"wood",
		"#6A7478",
		"wood",
		"Wood",
		"Its leaves clang in the wind.",
		{
			accent = "#BCC0C2",
			specialty = "power",
		}
	),
	m(
		"stillquicksilver",
		"Still Quicksilver",
		17850000000,
		"metal",
		"#C8CCD4",
		"metal",
		"Foil",
		"Quicksilver that decided to take a break.",
		{
			accent = "#E6E8EC",
			specialty = "luck",
		}
	),
	m(
		"insideoutgeode",
		"Inside Out Geode",
		18030000000,
		"gem",
		"#8A6AB0",
		"crystal",
		"Glass",
		"Crystals on the outside, rock in the middle.",
		{
			accent = "#CABCDB",
			specialty = "control",
		}
	),
	m(
		"bonefeather",
		"Bone Feather",
		18210000000,
		"organic",
		"#E9E1D1",
		"wood",
		"Fabric",
		"Light as air, hard as a skeleton.",
		{
			accent = "#F5F2EA",
			specialty = "power",
		}
	),
	m(
		"upwardrain",
		"Upward Rain",
		18390000000,
		"elemental",
		"#90B8E0",
		"crystal",
		"Glass",
		"Falls up. Umbrellas go on your shoes.",
		{
			accent = "#CDDFF1",
			specialty = "power",
		}
	),
	m(
		"squareplanet",
		"Square Planet",
		18580000000,
		"cosmic",
		"#8A9A6A",
		"stone",
		"Rock",
		"Perfectly cubed. The other planets stare.",
		{
			accent = "#CAD2BC",
			specialty = "control",
		}
	),
	m(
		"yesterdaygravel",
		"Yesterday Gravel",
		18770000000,
		"stone",
		"#A89C8C",
		"stone",
		"Pebble",
		"Arrived before it was mined.",
		{
			accent = "#D8D2CB",
			specialty = "luck",
		}
	),
	m(
		"rockbarkoak",
		"Rockbark Oak",
		18950000000,
		"wood",
		"#898377",
		"wood",
		"Wood",
		"So hard it's basically a rock that grew.",
		{
			accent = "#CAC7C2",
			specialty = "luck",
		}
	),
	m(
		"shymagnet",
		"Shy Magnet",
		19150000000,
		"metal",
		"#8A4A4A",
		"metal",
		"Metal",
		"Pushes away whatever it likes most.",
		{
			accent = "#CAAEAE",
			specialty = "control",
		}
	),
	m(
		"clearjet",
		"Clear Jet",
		19340000000,
		"gem",
		"#D8DCE0",
		"crystal",
		"Glass",
		"Jet black, completely see-through.",
		{
			accent = "#EDEFF1",
			specialty = "power",
		}
	),
	m(
		"pitlesspeachstone",
		"Pitless Peach Stone",
		19530000000,
		"organic",
		"#E89A70",
		"stone",
		"Pebble",
		"The stone of a peach that never had a stone.",
		{
			accent = "#F5D2BF",
			specialty = "luck",
		}
	),
	m(
		"darklightning",
		"Dark Lightning",
		19730000000,
		"elemental",
		"#3A2A5A",
		"crystal",
		"Glass",
		"Strikes in black. Sounds like a whisper.",
		{
			accent = "#A69FB5",
			specialty = "luck",
		}
	),
	m(
		"heavylight",
		"Heavy Light",
		19930000000,
		"cosmic",
		"#F8E8B0",
		"crystal",
		"Glass",
		"Light so heavy it falls to the floor.",
		{
			accent = "#FCF5DB",
			specialty = "power",
		}
	),
	m(
		"roundsquare",
		"Round Square",
		20130000000,
		"stone",
		"#C0B49C",
		"stone",
		"Limestone",
		"Perfectly round. Also perfectly square. Don't ask.",
		{
			accent = "#E3DDD2",
			specialty = "power",
		}
	),
	m(
		"evergreenautumn",
		"Evergreen Autumn",
		20330000000,
		"wood",
		"#D08A38",
		"wood",
		"Wood",
		"Always orange, never drops a leaf.",
		{
			accent = "#EACAA5",
			specialty = "control",
		}
	),
	m(
		"clocklessbrass",
		"Clockless Brass",
		20540000000,
		"metal",
		"#C09A50",
		"metal",
		"Metal",
		"A watch that tells every time except the time.",
		{
			accent = "#E3D2B0",
			specialty = "power",
		}
	),
	m(
		"silentchimecrystal",
		"Silent Chime Crystal",
		20740000000,
		"gem",
		"#B8D0E8",
		"crystal",
		"Glass",
		"Rings when nobody touches it.",
		{
			accent = "#DFEAF5",
			specialty = "luck",
		}
	),
	m(
		"flyingfishfin",
		"Flying Fish Fin",
		20950000000,
		"organic",
		"#7AA0B0",
		"wood",
		"Leather",
		"Swims through air, flies through water.",
		{
			accent = "#C3D4DB",
			specialty = "control",
		}
	),
	m(
		"heavysmoke",
		"Heavy Smoke",
		21160000000,
		"elemental",
		"#6A6670",
		"stone",
		"Rock",
		"Smoke so heavy you could build a wall with it.",
		{
			accent = "#BCBABF",
			specialty = "control",
		}
	),
	m(
		"fullvacuum",
		"Full Vacuum",
		21380000000,
		"cosmic",
		"#303040",
		"crystal",
		"Glass",
		"Completely empty, and somehow packed.",
		{
			accent = "#A2A2A9",
			specialty = "luck",
		}
	),
	m(
		"unwrittentablet",
		"Unwritten Tablet",
		21590000000,
		"stone",
		"#E0D8C8",
		"stone",
		"Limestone",
		"Waiting for the first word. No pressure.",
		{
			accent = "#F1EDE6",
			specialty = "control",
		}
	),
	m(
		"storybookoak",
		"Storybook Oak",
		21810000000,
		"wood",
		"#8A6440",
		"wood",
		"Wood",
		"Every story starts under this tree.",
		{
			accent = "#CAB9A9",
			specialty = "power",
		}
	),
	m(
		"inkwelliron",
		"Inkwell Iron",
		22030000000,
		"metal",
		"#2E3040",
		"metal",
		"Metal",
		"Holds the ink for every story not yet told.",
		{
			accent = "#A1A2A9",
			specialty = "luck",
		}
	),
	m(
		"inkdroponyx",
		"Inkdrop Onyx",
		22250000000,
		"gem",
		"#1C1C28",
		"crystal",
		"Glass",
		"A drop of ink that set before it found a page.",
		{
			accent = "#99999E",
			specialty = "control",
		}
	),
	m(
		"storyegg",
		"Storyegg",
		22470000000,
		"organic",
		"#E8D8C0",
		"wood",
		"SmoothPlastic",
		"Whatever hatches will be a legend. Wait and see.",
		{
			accent = "#F5EDE3",
			specialty = "power",
		}
	),
	m(
		"tomorrowstorm",
		"Tomorrow Storm",
		22700000000,
		"elemental",
		"#5A6A90",
		"crystal",
		"Glass",
		"Forecast for tomorrow. It arrived early.",
		{
			accent = "#B5BCCD",
			specialty = "power",
		}
	),
	m(
		"unnamedconstellation",
		"Unnamed Constellation",
		22930000000,
		"cosmic",
		"#283058",
		"stone",
		"Slate",
		"Stars waiting for someone to draw the lines.",
		{
			accent = "#9EA2B4",
			specialty = "control",
		}
	),
	m(
		"prophecystone",
		"Prophecy Stone",
		23160000000,
		"stone",
		"#6A5A80",
		"stone",
		"Slate",
		"Predicted this exact hammer blow. Smugly.",
		{
			accent = "#BCB5C6",
			specialty = "luck",
		}
	),
	m(
		"blankpagebirch",
		"Blank Page Birch",
		23390000000,
		"wood",
		"#F0ECE4",
		"wood",
		"Wood",
		"Peel the bark and write your own ending.",
		{
			accent = "#F8F6F3",
			specialty = "luck",
		}
	),
	m(
		"nibgold",
		"Nibgold",
		23630000000,
		"metal",
		"#E1B151",
		"metal",
		"Metal",
		"Every great story was scratched with a nib of this.",
		{
			accent = "#F2DCB1",
			specialty = "control",
		}
	),
	m(
		"seerssphere",
		"Seer's Sphere",
		23870000000,
		"gem",
		"#8AA0D8",
		"crystal",
		"Glass",
		"Shows your future. It's mostly hammering.",
		{
			accent = "#CAD4ED",
			specialty = "power",
		}
	),
	m(
		"bookwormsilk",
		"Bookworm Silk",
		24110000000,
		"organic",
		"#D9C9A9",
		"wood",
		"Fabric",
		"Spun by worms who ate only great books.",
		{
			accent = "#EEE7D8",
			specialty = "luck",
		}
	),
	m(
		"inkrain",
		"Inkrain",
		24350000000,
		"elemental",
		"#2B2B41",
		"crystal",
		"Glass",
		"Rain that writes on whatever it lands on.",
		{
			accent = "#A0A0AA",
			specialty = "luck",
		}
	),
	m(
		"starmapshard",
		"Star Map Shard",
		24600000000,
		"cosmic",
		"#1E2850",
		"stone",
		"Slate",
		"Charts stars nobody has seen yet.",
		{
			accent = "#9A9EB0",
			specialty = "power",
		}
	),
	m(
		"fateflint",
		"Fate Flint",
		24840000000,
		"stone",
		"#4E4A48",
		"stone",
		"Rock",
		"Strike it once and your future catches fire.",
		{
			accent = "#AFAEAD",
			specialty = "power",
		}
	),
	m(
		"fatewood",
		"Fatewood",
		25090000000,
		"wood",
		"#6A4A3A",
		"wood",
		"Wood",
		"Burns along whichever path you choose.",
		{
			accent = "#BCAEA6",
			specialty = "control",
		}
	),
	m(
		"fatebellmetal",
		"Fatebell Metal",
		25350000000,
		"metal",
		"#A8804A",
		"metal",
		"Metal",
		"Rings once for every choice you make.",
		{
			accent = "#D8C6AE",
			specialty = "power",
		}
	),
	m(
		"fateopal",
		"Fate Opal",
		25600000000,
		"gem",
		"#E0B8D0",
		"crystal",
		"Glass",
		"Every flash is a choice you haven't made.",
		{
			accent = "#F1DFEA",
			specialty = "luck",
		}
	),
	m(
		"vellumhide",
		"Vellum Hide",
		25860000000,
		"organic",
		"#E8DCC0",
		"wood",
		"Leather",
		"Fresh vellum for a story nobody has started.",
		{
			accent = "#F5EFE3",
			specialty = "control",
		}
	),
	m(
		"fateflame",
		"Fateflame",
		26120000000,
		"elemental",
		"#E87030",
		"stone",
		"CrackedLava",
		"Flickers toward whatever happens next.",
		{
			accent = "#F5BFA2",
			specialty = "control",
		}
	),
	m(
		"destinystar",
		"Destiny Star",
		26380000000,
		"cosmic",
		"#F8D870",
		"crystal",
		"Glass",
		"Wish on it and it writes your future down.",
		{
			accent = "#FCEDBF",
			specialty = "luck",
		}
	),
	m(
		"sagasandstone",
		"Saga Sandstone",
		26650000000,
		"stone",
		"#C89A6A",
		"stone",
		"Sandstone",
		"Layers of a story too long for any book.",
		{
			accent = "#E6D2BC",
			specialty = "control",
		}
	),
	m(
		"quillwood",
		"Quillwood",
		26920000000,
		"wood",
		"#C8B490",
		"wood",
		"Wood",
		"Every pen that ever wrote a legend came from here.",
		{
			accent = "#E6DDCD",
			specialty = "power",
		}
	),
	m(
		"destinysteel",
		"Destiny Steel",
		27190000000,
		"metal",
		"#7088A8",
		"metal",
		"Metal",
		"Cuts along a line someone drew long ago.",
		{
			accent = "#BFC9D8",
			specialty = "luck",
		}
	),
	m(
		"taletellerjade",
		"Taleteller Jade",
		27460000000,
		"gem",
		"#4A9A70",
		"crystal",
		"Glass",
		"Clears its throat before every sparkle.",
		{
			accent = "#AED2BF",
			specialty = "control",
		}
	),
	m(
		"destinycocoon",
		"Destiny Cocoon",
		27740000000,
		"organic",
		"#C0B0D8",
		"wood",
		"Fabric",
		"What comes out depends on what you do next.",
		{
			accent = "#E3DBED",
			specialty = "power",
		}
	),
	m(
		"prophecywind",
		"Prophecy Wind",
		28020000000,
		"elemental",
		"#B0C0D8",
		"crystal",
		"Glass",
		"Blows the pages of books that aren't written yet.",
		{
			accent = "#DBE3ED",
			specialty = "power",
		}
	),
	m(
		"futuregalaxy",
		"Future Galaxy",
		28300000000,
		"cosmic",
		"#8A7AE0",
		"crystal",
		"Glass",
		"Hasn't formed yet. It's practising.",
		{
			accent = "#CAC3F1",
			specialty = "control",
		}
	),
	m(
		"chapterstone",
		"Chapter Stone",
		28580000000,
		"stone",
		"#988878",
		"stone",
		"Cobblestone",
		"Every chapter starts with someone hitting this.",
		{
			accent = "#D1C9C2",
			specialty = "luck",
		}
	),
	m(
		"prophecypine",
		"Prophecy Pine",
		28870000000,
		"wood",
		"#3E5048",
		"wood",
		"Wood",
		"Its pine cones fall exactly where they said they would.",
		{
			accent = "#A8B0AD",
			specialty = "luck",
		}
	),
	m(
		"futuresilver",
		"Futuresilver",
		29160000000,
		"metal",
		"#D0D8E8",
		"metal",
		"Metal",
		"Silver from next year. Already tarnish-proof.",
		{
			accent = "#EAEDF5",
			specialty = "control",
		}
	),
	m(
		"unwrittenemerald",
		"Unwritten Emerald",
		29460000000,
		"gem",
		"#2AA070",
		"crystal",
		"Glass",
		"Saves its shine for a story yet to come.",
		{
			accent = "#9FD4BF",
			specialty = "power",
		}
	),
	m(
		"prophetravenfeather",
		"Prophet Raven Feather",
		29750000000,
		"organic",
		"#1E1E2A",
		"wood",
		"Fabric",
		"The raven knew. The raven always knew.",
		{
			accent = "#9A9A9F",
			specialty = "luck",
		}
	),
	m(
		"unwrittentide",
		"Unwritten Tide",
		30050000000,
		"elemental",
		"#3A7AA0",
		"crystal",
		"Glass",
		"Leaves a blank beach every time it goes out.",
		{
			accent = "#A6C3D4",
			specialty = "luck",
		}
	),
	m(
		"prophecymoon",
		"Prophecy Moon",
		30350000000,
		"cosmic",
		"#D0C8E0",
		"stone",
		"Basalt",
		"Full every night it means something.",
		{
			accent = "#EAE6F1",
			specialty = "power",
		}
	),
	m(
		"epiloguegranite",
		"Epilogue Granite",
		30660000000,
		"stone",
		"#A0A4AC",
		"stone",
		"Granite",
		"Says what happened to everyone afterwards.",
		{
			accent = "#D4D6DA",
			specialty = "power",
		}
	),
	m(
		"bookshelfwalnut",
		"Bookshelf Walnut",
		30970000000,
		"wood",
		"#6A4630",
		"wood",
		"WoodPlanks",
		"Holds every book nobody has written yet.",
		{
			accent = "#BCACA2",
			specialty = "control",
		}
	),
	m(
		"typesetlead",
		"Typeset Lead",
		31280000000,
		"metal",
		"#545460",
		"metal",
		"Metal",
		"Every letter in every book not yet printed.",
		{
			accent = "#B2B2B7",
			specialty = "power",
		}
	),
	m(
		"prophecyamethyst",
		"Prophecy Amethyst",
		31600000000,
		"gem",
		"#8B4BC9",
		"crystal",
		"Glass",
		"Saw you coming. Literally.",
		{
			accent = "#CBAEE7",
			specialty = "luck",
		}
	),
	m(
		"futureseed",
		"Futureseed",
		31910000000,
		"organic",
		"#8AA050",
		"wood",
		"LeafyGrass",
		"Plant it today, it flowered yesterday.",
		{
			accent = "#CAD4B0",
			specialty = "control",
		}
	),
	m(
		"omenfrost",
		"Omenfrost",
		32240000000,
		"elemental",
		"#C0D8F0",
		"crystal",
		"Ice",
		"Patterns on the window that tell your fortune.",
		{
			accent = "#E3EDF8",
			specialty = "control",
		}
	),
	m(
		"unchartedplanet",
		"Uncharted Planet",
		32560000000,
		"cosmic",
		"#5A7A8A",
		"stone",
		"Rock",
		"No map, no name, no idea it's being looked at.",
		{
			accent = "#B5C3CA",
			specialty = "luck",
		}
	),
	m(
		"maplessrock",
		"Mapless Rock",
		32890000000,
		"stone",
		"#8A7860",
		"stone",
		"Rock",
		"Comes from a place no map has drawn yet.",
		{
			accent = "#CAC2B7",
			specialty = "control",
		}
	),
	m(
		"plottwisttimber",
		"Plot Twist Timber",
		33220000000,
		"wood",
		"#9A5A6A",
		"wood",
		"WoodPlanks",
		"Looks like oak. It wasn't oak all along.",
		{
			accent = "#D2B5BC",
			specialty = "power",
		}
	),
	m(
		"bookclaspbrass",
		"Bookclasp Brass",
		33550000000,
		"metal",
		"#B88A40",
		"metal",
		"Metal",
		"Locks a book nobody is allowed to read yet.",
		{
			accent = "#DFCAA9",
			specialty = "luck",
		}
	),
	m(
		"blankdiamond",
		"Blank Diamond",
		33890000000,
		"gem",
		"#F4F4F8",
		"crystal",
		"Glass",
		"Perfectly clear. Waiting for something to reflect.",
		{
			accent = "#FAFAFC",
			specialty = "control",
		}
	),
	m(
		"fablefur",
		"Fable Fur",
		34230000000,
		"organic",
		"#D87A40",
		"wood",
		"Fabric",
		"From the clever fox in every fable.",
		{
			accent = "#EDC3A9",
			specialty = "power",
		}
	),
	m(
		"storyember",
		"Story Ember",
		34580000000,
		"elemental",
		"#D86030",
		"stone",
		"CrackedLava",
		"The campfire every story is told around.",
		{
			accent = "#EDB7A2",
			specialty = "power",
		}
	),
	m(
		"storystar",
		"Story Star",
		34920000000,
		"cosmic",
		"#F1E1A1",
		"crystal",
		"Glass",
		"Every bedtime story was first told under this.",
		{
			accent = "#F9F2D5",
			specialty = "control",
		}
	),
	m(
		"theonlypebble",
		"The Only Pebble",
		35280000000,
		"stone",
		"#B0A8A0",
		"stone",
		"Pebble",
		"There is exactly one of these. You're holding it.",
		{
			accent = "#DBD8D4",
			specialty = "luck",
		}
	),
	m(
		"lonelybaobab",
		"Lonely Baobab",
		35630000000,
		"wood",
		"#A08870",
		"wood",
		"Wood",
		"The only tree on its own planet. It waters itself.",
		{
			accent = "#D4C9BF",
			specialty = "luck",
		}
	),
	m(
		"loneingot",
		"Lone Ingot",
		35990000000,
		"metal",
		"#C8B070",
		"metal",
		"Metal",
		"The only ingot. Every mint wants it.",
		{
			accent = "#E6DBBF",
			specialty = "control",
		}
	),
	m(
		"lonestarsapphire",
		"Lone Star Sapphire",
		36350000000,
		"gem",
		"#3050A0",
		"crystal",
		"Glass",
		"The only star sapphire with a real star in it.",
		{
			accent = "#A2B0D4",
			specialty = "power",
		}
	),
	m(
		"lastdodofeather",
		"Last Dodo Feather",
		36720000000,
		"organic",
		"#8B8171",
		"wood",
		"Fabric",
		"The very last one. It would like it back.",
		{
			accent = "#CBC6BF",
			specialty = "luck",
		}
	),
	m(
		"firstfire",
		"Firstfire",
		37090000000,
		"elemental",
		"#F06A20",
		"stone",
		"CrackedLava",
		"The first fire ever lit. Still on its first log.",
		{
			accent = "#F8BC9B",
			specialty = "luck",
		}
	),
	m(
		"lonelystar",
		"Lonely Star",
		37460000000,
		"cosmic",
		"#F8F0C0",
		"crystal",
		"Glass",
		"The only star in its sky. Talks to itself.",
		{
			accent = "#FCF8E3",
			specialty = "power",
		}
	),
	m(
		"firststone",
		"First Stone",
		37840000000,
		"stone",
		"#8C8478",
		"stone",
		"Rock",
		"The first stone ever thrown. Bad aim, great story.",
		{
			accent = "#CBC8C2",
			specialty = "power",
		}
	),
	m(
		"firstsapling",
		"First Sapling",
		38220000000,
		"wood",
		"#9AC070",
		"wood",
		"Wood",
		"The very first tree. It's still a bit small.",
		{
			accent = "#D2E3BF",
			specialty = "control",
		}
	),
	m(
		"primeiron",
		"Prime Iron",
		38610000000,
		"metal",
		"#4A4A54",
		"metal",
		"Metal",
		"Iron number one. The others are fan copies.",
		{
			accent = "#AEAEB2",
			specialty = "power",
		}
	),
	m(
		"firstgem",
		"Firstgem",
		38990000000,
		"gem",
		"#E85A8A",
		"crystal",
		"Glass",
		"The first sparkle in the world. Still showing off.",
		{
			accent = "#F5B5CA",
			specialty = "luck",
		}
	),
	m(
		"firstbloompetal",
		"Firstbloom Petal",
		39390000000,
		"organic",
		"#F0A0C0",
		"wood",
		"Fabric",
		"From the first flower that ever opened.",
		{
			accent = "#F8D4E3",
			specialty = "control",
		}
	),
	m(
		"lonesnowflake",
		"Lone Snowflake",
		39780000000,
		"elemental",
		"#F8FCFF",
		"crystal",
		"Ice",
		"No two are alike. This one has no other.",
		{
			accent = "#FCFEFF",
			specialty = "control",
		}
	),
	m(
		"firstgalaxy",
		"First Galaxy",
		40180000000,
		"cosmic",
		"#7A5AC0",
		"crystal",
		"Glass",
		"The first galaxy ever. Still a bit wobbly.",
		{
			accent = "#C3B5E3",
			specialty = "luck",
		}
	),
	m(
		"keystoneofworlds",
		"Keystone of Worlds",
		40590000000,
		"stone",
		"#9C9488",
		"stone",
		"Granite",
		"Pull it out and everything falls down. Please don't.",
		{
			accent = "#D2CFC9",
			specialty = "control",
		}
	),
	m(
		"motheroak",
		"Mother Oak",
		41000000000,
		"wood",
		"#7B5B3B",
		"wood",
		"Wood",
		"Every acorn calls it mum.",
		{
			accent = "#C4B5A7",
			specialty = "power",
		}
	),
	m(
		"unmixedmetal",
		"Unmixed Metal",
		41410000000,
		"metal",
		"#B0B4BC",
		"metal",
		"Metal",
		"Nothing mixed in. Nothing at all. Not even dust.",
		{
			accent = "#DBDDE1",
			specialty = "luck",
		}
	),
	m(
		"heartofhearts",
		"Heart of Hearts",
		41830000000,
		"gem",
		"#D02A4A",
		"crystal",
		"Glass",
		"Every heart-shaped gem is a copy of this.",
		{
			accent = "#EA9FAE",
			specialty = "control",
		}
	),
	m(
		"narwhalprimetusk",
		"Narwhal Prime Tusk",
		42250000000,
		"organic",
		"#F0ECE0",
		"wood",
		"SmoothPlastic",
		"The tusk every narwhal dreams of having.",
		{
			accent = "#F8F6F1",
			specialty = "power",
		}
	),
	m(
		"singleraindrop",
		"Single Raindrop",
		42670000000,
		"elemental",
		"#90C0F0",
		"crystal",
		"Glass",
		"One drop that made the first sea.",
		{
			accent = "#CDE3F8",
			specialty = "power",
		}
	),
	m(
		"primeplanet",
		"Prime Planet",
		43100000000,
		"cosmic",
		"#4A8AA8",
		"stone",
		"Rock",
		"The planet every planet copies.",
		{
			accent = "#AECAD8",
			specialty = "control",
		}
	),
	m(
		"lonepeakgranite",
		"Lone Peak Granite",
		43540000000,
		"stone",
		"#A8A8B4",
		"stone",
		"Granite",
		"The only mountain on a very flat planet.",
		{
			accent = "#D8D8DD",
			specialty = "luck",
		}
	),
	m(
		"unrepeatedelm",
		"Unrepeated Elm",
		43980000000,
		"wood",
		"#8A7A5A",
		"wood",
		"Wood",
		"No two trees are alike. This one is like nothing at all.",
		{
			accent = "#CAC3B5",
			specialty = "luck",
		}
	),
	m(
		"firstcoincopper",
		"Firstcoin Copper",
		44420000000,
		"metal",
		"#C07040",
		"metal",
		"Metal",
		"The first coin ever minted. Still buys a lot.",
		{
			accent = "#E3BFA9",
			specialty = "control",
		}
	),
	m(
		"onlyopal",
		"Only Opal",
		44870000000,
		"gem",
		"#C8E0E0",
		"crystal",
		"Glass",
		"There's one opal. The rest are rumours.",
		{
			accent = "#E6F1F1",
			specialty = "power",
		}
	),
	m(
		"firstpearl",
		"Firstpearl",
		45320000000,
		"organic",
		"#F0E8F0",
		"wood",
		"SmoothPlastic",
		"The pearl every oyster is trying to copy.",
		{
			accent = "#F8F5F8",
			specialty = "luck",
		}
	),
	m(
		"motherstorm",
		"Mother Storm",
		45770000000,
		"elemental",
		"#4B4B6B",
		"crystal",
		"Glass",
		"Every thunderstorm is one of her children.",
		{
			accent = "#AEAEBC",
			specialty = "luck",
		}
	),
	m(
		"onlymoon",
		"Only Moon",
		46230000000,
		"cosmic",
		"#D9D9E1",
		"stone",
		"Basalt",
		"There's one moon. The others are reflections.",
		{
			accent = "#EEEEF2",
			specialty = "power",
		}
	),
	m(
		"originalmarble",
		"Original Marble",
		46700000000,
		"stone",
		"#F1EBE1",
		"stone",
		"Marble",
		"All other marble is a copy of this. Signed, too.",
		{
			accent = "#F9F6F2",
			specialty = "power",
		}
	),
	m(
		"heartwoodprime",
		"Heartwood Prime",
		47170000000,
		"wood",
		"#8A3A2A",
		"wood",
		"Wood",
		"The heart at the centre of all heartwood.",
		{
			accent = "#CAA69F",
			specialty = "control",
		}
	),
	m(
		"masterkeysteel",
		"Masterkey Steel",
		47650000000,
		"metal",
		"#8B8F99",
		"metal",
		"Metal",
		"Opens every lock. Will not be lent out.",
		{
			accent = "#CBCDD1",
			specialty = "power",
		}
	),
	m(
		"singlefacet",
		"Single Facet",
		48130000000,
		"gem",
		"#A8C8E8",
		"crystal",
		"Glass",
		"One perfect face. No need for more.",
		{
			accent = "#D8E6F5",
			specialty = "luck",
		}
	),
	m(
		"lastflameplume",
		"Lastflame Plume",
		48610000000,
		"organic",
		"#E86030",
		"wood",
		"Fabric",
		"From a bird that only ever burns once.",
		{
			accent = "#F5B7A2",
			specialty = "control",
		}
	),
	m(
		"heartspring",
		"Heart Spring",
		49100000000,
		"elemental",
		"#50B0C0",
		"crystal",
		"Glass",
		"Every river in the world starts as a trickle from here.",
		{
			accent = "#B0DBE3",
			specialty = "control",
		}
	),
	m(
		"heartstar",
		"Heart Star",
		49590000000,
		"cosmic",
		"#F05A7A",
		"crystal",
		"Glass",
		"Beats once every billion years.",
		{
			accent = "#F8B5C3",
			specialty = "luck",
		}
	),
	m(
		"soleobsidian",
		"Sole Obsidian",
		50090000000,
		"stone",
		"#1C1A24",
		"stone",
		"Basalt",
		"The one obsidian the volcano was proud of.",
		{
			accent = "#99989C",
			specialty = "control",
		}
	),
	m(
		"soloredwood",
		"Solo Redwood",
		50600000000,
		"wood",
		"#9A4A30",
		"wood",
		"Wood",
		"Taller than its whole forest, which is just it.",
		{
			accent = "#D2AEA2",
			specialty = "power",
		}
	),
	m(
		"mainspringsilver",
		"Mainspring Silver",
		51110000000,
		"metal",
		"#D9DDE5",
		"metal",
		"Metal",
		"The one spring that winds up the world.",
		{
			accent = "#EEF0F3",
			specialty = "luck",
		}
	),
	m(
		"mothercrystal",
		"Mother Crystal",
		51620000000,
		"gem",
		"#C0A8E0",
		"crystal",
		"Glass",
		"Every crystal grew from a chip of this.",
		{
			accent = "#E3D8F1",
			specialty = "control",
		}
	),
	m(
		"oneheartcoral",
		"One Heart Coral",
		52140000000,
		"organic",
		"#D84060",
		"stone",
		"Pebble",
		"The reef has one heart. This is it.",
		{
			accent = "#EDA9B7",
			specialty = "power",
		}
	),
	m(
		"firstmagma",
		"Firstmagma",
		52670000000,
		"elemental",
		"#C93B1B",
		"stone",
		"CrackedLava",
		"The first lava. It invented hot.",
		{
			accent = "#E7A798",
			specialty = "power",
		}
	),
	m(
		"seedstar",
		"Seed Star",
		53200000000,
		"cosmic",
		"#F8E890",
		"crystal",
		"Glass",
		"Plant it in the dark and a sky grows.",
		{
			accent = "#FCF5CD",
			specialty = "control",
		}
	),
	m(
		"lonelygeode",
		"Lonely Geode",
		53730000000,
		"stone",
		"#7A6898",
		"stone",
		"Rock",
		"Hollow inside, and wishes it had friends.",
		{
			accent = "#C3BBD1",
			specialty = "luck",
		}
	),
	m(
		"originaltimber",
		"Original Timber",
		54270000000,
		"wood",
		"#B08A60",
		"wood",
		"WoodPlanks",
		"The plank all other planks were measured against.",
		{
			accent = "#DBCAB7",
			specialty = "luck",
		}
	),
	m(
		"soleanviliron",
		"Sole Anvil Iron",
		54820000000,
		"metal",
		"#3A3C44",
		"metal",
		"Metal",
		"The only anvil hard enough to forge this game.",
		{
			accent = "#A6A7AB",
			specialty = "control",
		}
	),
	m(
		"peerlessdiamond",
		"Peerless Diamond",
		55370000000,
		"gem",
		"#E0F0FF",
		"crystal",
		"Glass",
		"No peers. No equals. No chill.",
		{
			accent = "#F1F8FF",
			specialty = "power",
		}
	),
	m(
		"firstbeetleshell",
		"Firstbeetle Shell",
		55930000000,
		"organic",
		"#2A6A4A",
		"stone",
		"Pebble",
		"Every beetle wears a copy of this.",
		{
			accent = "#9FBCAE",
			specialty = "luck",
		}
	),
	m(
		"onewind",
		"One Wind",
		56490000000,
		"elemental",
		"#E0ECF0",
		"crystal",
		"Glass",
		"All the winds were once this one breeze.",
		{
			accent = "#F1F6F8",
			specialty = "luck",
		}
	),
	m(
		"oneskystone",
		"One Sky Stone",
		57060000000,
		"cosmic",
		"#3B4B7B",
		"stone",
		"Slate",
		"The whole night sky, folded into one stone.",
		{
			accent = "#A7AEC4",
			specialty = "power",
		}
	),
	m(
		"outerstone",
		"Outerstone",
		57640000000,
		"stone",
		"#7C7A90",
		"stone",
		"Slate",
		"Picked up just outside everything.",
		{
			accent = "#C4C3CD",
			specialty = "power",
		}
	),
	m(
		"outwood",
		"Outwood",
		58220000000,
		"wood",
		"#5A5A7A",
		"wood",
		"Wood",
		"Grows outside the universe, where it's quieter.",
		{
			accent = "#B5B5C3",
			specialty = "control",
		}
	),
	m(
		"outergold",
		"Outer Gold",
		58800000000,
		"metal",
		"#E8C860",
		"metal",
		"Metal",
		"Panned from rivers past the edge of the map.",
		{
			accent = "#F5E6B7",
			specialty = "power",
		}
	),
	m(
		"outerlightdiamond",
		"Outerlight Diamond",
		59390000000,
		"gem",
		"#F0F0FF",
		"crystal",
		"Glass",
		"Lit by a sun outside the sky.",
		{
			accent = "#F8F8FF",
			specialty = "luck",
		}
	),
	m(
		"voidwhalebone",
		"Voidwhale Bone",
		59990000000,
		"organic",
		"#D8D4E0",
		"stone",
		"Pebble",
		"From a whale that swam past the last star.",
		{
			accent = "#EDECF1",
			specialty = "control",
		}
	),
	m(
		"outerflame",
		"Outer Flame",
		60600000000,
		"elemental",
		"#A0A0FF",
		"crystal",
		"Glass",
		"Burns outside space, where there's nothing to burn.",
		{
			accent = "#D4D4FF",
			specialty = "control",
		}
	),
	m(
		"outeruniverse",
		"Outer Universe",
		61210000000,
		"cosmic",
		"#4A3A6A",
		"crystal",
		"Glass",
		"The universe next door. Knock first.",
		{
			accent = "#AEA6BC",
			specialty = "luck",
		}
	),
	m(
		"endsfarrock",
		"Endsfar Rock",
		61820000000,
		"stone",
		"#5A5870",
		"stone",
		"Rock",
		"Found on the far side of the last page.",
		{
			accent = "#B5B4BF",
			specialty = "control",
		}
	),
	m(
		"farsidewillow",
		"Farside Willow",
		62450000000,
		"wood",
		"#8A9AC0",
		"wood",
		"Wood",
		"Weeps stardust on the far side of the sky.",
		{
			accent = "#CAD2E3",
			specialty = "power",
		}
	),
	m(
		"farsidesteel",
		"Farside Steel",
		63070000000,
		"metal",
		"#8A90B0",
		"metal",
		"Metal",
		"Cooled on the far side of nowhere.",
		{
			accent = "#CACDDB",
			specialty = "luck",
		}
	),
	m(
		"farsideemerald",
		"Farside Emerald",
		63710000000,
		"gem",
		"#2A8A7A",
		"crystal",
		"Glass",
		"Green as a planet nobody has visited yet.",
		{
			accent = "#9FCAC3",
			specialty = "control",
		}
	),
	m(
		"outermothwing",
		"Outer Moth Wing",
		64350000000,
		"organic",
		"#6B6B9B",
		"wood",
		"Fabric",
		"Drawn to a light beyond the universe.",
		{
			accent = "#BCBCD2",
			specialty = "power",
		}
	),
	m(
		"farsidefrost",
		"Farside Frost",
		65000000000,
		"elemental",
		"#B8C8F8",
		"crystal",
		"Ice",
		"Frost from the cold behind the stars.",
		{
			accent = "#DFE6FC",
			specialty = "power",
		}
	),
	m(
		"farsidegalaxy",
		"Farside Galaxy",
		65650000000,
		"cosmic",
		"#6A4AA0",
		"crystal",
		"Glass",
		"Seen only from the back of the sky.",
		{
			accent = "#BCAED4",
			specialty = "control",
		}
	),
	m(
		"farsidemarble",
		"Farside Marble",
		66310000000,
		"stone",
		"#DCD4F0",
		"stone",
		"Marble",
		"Polished on the far side of the universe. Still shiny.",
		{
			accent = "#EFECF8",
			specialty = "luck",
		}
	),
	m(
		"starrootoak",
		"Starroot Oak",
		66980000000,
		"wood",
		"#3A3A5A",
		"wood",
		"Wood",
		"Its roots reach past the stars to see what's there.",
		{
			accent = "#A6A6B5",
			specialty = "luck",
		}
	),
	m(
		"starlessiron",
		"Starless Iron",
		67660000000,
		"metal",
		"#24242C",
		"metal",
		"Metal",
		"From where the stars ran out.",
		{
			accent = "#9C9CA0",
			specialty = "control",
		}
	),
	m(
		"starlesssapphire",
		"Starless Sapphire",
		68340000000,
		"gem",
		"#142048",
		"crystal",
		"Glass",
		"From the dark between the last stars.",
		{
			accent = "#959BAD",
			specialty = "power",
		}
	),
	m(
		"farsidefern",
		"Farside Fern",
		69030000000,
		"organic",
		"#4A6A7A",
		"wood",
		"LeafyGrass",
		"Uncurls in a sky with no sun at all.",
		{
			accent = "#AEBCC3",
			specialty = "luck",
		}
	),
	m(
		"beyondstorm",
		"Beyond Storm",
		69720000000,
		"elemental",
		"#2E3060",
		"crystal",
		"Glass",
		"A storm so far away its thunder hasn't arrived.",
		{
			accent = "#A1A2B7",
			specialty = "luck",
		}
	),
	m(
		"beyondstar",
		"Beyond Star",
		70420000000,
		"cosmic",
		"#F8F8E0",
		"crystal",
		"Glass",
		"Shines from past the last star there is.",
		{
			accent = "#FCFCF1",
			specialty = "power",
		}
	),
	m(
		"mapedgestone",
		"Mapedge Stone",
		71130000000,
		"stone",
		"#C8B488",
		"stone",
		"Sandstone",
		"Here be dragons. Also, this rock.",
		{
			accent = "#E6DDC9",
			specialty = "power",
		}
	),
	m(
		"afterforestpine",
		"Afterforest Pine",
		71850000000,
		"wood",
		"#2E4A4A",
		"wood",
		"Wood",
		"The forest that grows after every forest is gone.",
		{
			accent = "#A1AEAE",
			specialty = "control",
		}
	),
	m(
		"beyondbrass",
		"Beyond Brass",
		72570000000,
		"metal",
		"#D0A860",
		"metal",
		"Metal",
		"Shines with light from somewhere else.",
		{
			accent = "#EAD8B7",
			specialty = "power",
		}
	),
	m(
		"beyondruby",
		"Beyond Ruby",
		73300000000,
		"gem",
		"#E02040",
		"crystal",
		"Glass",
		"Red past red. Your eyes will catch up.",
		{
			accent = "#F19BA9",
			specialty = "luck",
		}
	),
	m(
		"driftspore",
		"Driftspore",
		74040000000,
		"organic",
		"#8A9A70",
		"wood",
		"LeafyGrass",
		"Floated here from the next universe.",
		{
			accent = "#CAD2BF",
			specialty = "control",
		}
	),
	m(
		"edgetide",
		"Edge Tide",
		74790000000,
		"elemental",
		"#2A5A8A",
		"crystal",
		"Glass",
		"The wave that laps at the edge of everything.",
		{
			accent = "#9FB5CA",
			specialty = "control",
		}
	),
	m(
		"edgeofeverything",
		"Edge of Everything",
		75540000000,
		"cosmic",
		"#1A1828",
		"stone",
		"Basalt",
		"Step carefully. That's the edge.",
		{
			accent = "#98979E",
			specialty = "luck",
		}
	),
	m(
		"beyondbasalt",
		"Beyond Basalt",
		76300000000,
		"stone",
		"#262438",
		"stone",
		"Basalt",
		"Cooled from lava that never had a volcano.",
		{
			accent = "#9D9CA5",
			specialty = "control",
		}
	),
	m(
		"edgewood",
		"Edgewood",
		77070000000,
		"wood",
		"#6B5B81",
		"wood",
		"Wood",
		"The last tree before the edge of everything.",
		{
			accent = "#BCB5C6",
			specialty = "power",
		}
	),
	m(
		"afterendalloy",
		"Afterend Alloy",
		77840000000,
		"metal",
		"#A0A0C8",
		"metal",
		"Metal",
		"Forged after the end, just in case.",
		{
			accent = "#D4D4E6",
			specialty = "luck",
		}
	),
	m(
		"edgeprism",
		"Edge Prism",
		78630000000,
		"gem",
		"#D8C8F8",
		"crystal",
		"Glass",
		"Bends light round the edge of the universe.",
		{
			accent = "#EDE6FC",
			specialty = "control",
		}
	),
	m(
		"afterbloomlily",
		"Afterbloom Lily",
		79420000000,
		"organic",
		"#F1F1FF",
		"wood",
		"Fabric",
		"Blooms only after everything else has finished.",
		{
			accent = "#F9F9FF",
			specialty = "power",
		}
	),
	m(
		"afterburnember",
		"Afterburn Ember",
		80220000000,
		"elemental",
		"#D04A60",
		"stone",
		"CrackedLava",
		"Still glowing long after the end.",
		{
			accent = "#EAAEB7",
			specialty = "power",
		}
	),
	m(
		"afterverseshard",
		"Afterverse Shard",
		81030000000,
		"cosmic",
		"#8A70C0",
		"crystal",
		"Glass",
		"From the universe that comes after this one.",
		{
			accent = "#CABFE3",
			specialty = "control",
		}
	),
	m(
		"unreachablesummit",
		"Unreachable Summit",
		81840000000,
		"stone",
		"#B8C0D0",
		"stone",
		"Granite",
		"Nobody has climbed it. It climbed itself.",
		{
			accent = "#DFE3EA",
			specialty = "luck",
		}
	),
	m(
		"abysssequoia",
		"Abyss Sequoia",
		82670000000,
		"wood",
		"#2A2438",
		"wood",
		"Wood",
		"Its top is in tomorrow, its roots in the void.",
		{
			accent = "#9F9CA5",
			specialty = "luck",
		}
	),
	m(
		"edgeforgediron",
		"Edgeforged Iron",
		83500000000,
		"metal",
		"#5A5A78",
		"metal",
		"Metal",
		"Hammered on the very edge of everything.",
		{
			accent = "#B5B5C2",
			specialty = "control",
		}
	),
	m(
		"elsewheretopaz",
		"Elsewhere Topaz",
		84340000000,
		"gem",
		"#F9D991",
		"crystal",
		"Glass",
		"Golden light from a different afternoon.",
		{
			accent = "#FCEECE",
			specialty = "power",
		}
	),
	m(
		"edgewormsilk",
		"Edgeworm Silk",
		85190000000,
		"organic",
		"#C8C0E0",
		"wood",
		"Fabric",
		"Spun by a worm that tunnels through the edge of space.",
		{
			accent = "#E6E3F1",
			specialty = "luck",
		}
	),
	m(
		"elsewherewind",
		"Elsewhere Wind",
		86050000000,
		"elemental",
		"#D0D8F8",
		"crystal",
		"Glass",
		"Blows in from a place with no map.",
		{
			accent = "#EAEDFC",
			specialty = "luck",
		}
	),
	m(
		"elsewheremoon",
		"Elsewhere Moon",
		86910000000,
		"cosmic",
		"#B8B8D8",
		"stone",
		"Basalt",
		"Orbits a planet that is somewhere else.",
		{
			accent = "#DFDFED",
			specialty = "power",
		}
	),
	m(
		"underworldfloor",
		"Underworld Floor",
		87790000000,
		"stone",
		"#444050",
		"stone",
		"Rock",
		"What the bottom of the world stands on.",
		{
			accent = "#ABA9B0",
			specialty = "power",
		}
	),
	m(
		"elsewhereelm",
		"Elsewhere Elm",
		88670000000,
		"wood",
		"#8A7AA8",
		"wood",
		"Wood",
		"It's always somewhere else. Lucky you caught it.",
		{
			accent = "#CAC3D8",
			specialty = "control",
		}
	),
	m(
		"elsewheresilver",
		"Elsewhere Silver",
		89560000000,
		"metal",
		"#C9D1F1",
		"metal",
		"Foil",
		"Shows reflections from a different room.",
		{
			accent = "#E7EAF9",
			specialty = "power",
		}
	),
	m(
		"nowheregarnet",
		"Nowhere Garnet",
		90470000000,
		"gem",
		"#6A1A3A",
		"crystal",
		"Glass",
		"Mined from nowhere. Nowhere wants it back.",
		{
			accent = "#BC98A6",
			specialty = "luck",
		}
	),
	m(
		"beyondbloom",
		"Beyond Bloom",
		91380000000,
		"organic",
		"#B080D0",
		"wood",
		"Fabric",
		"A flower so far out it hasn't been named.",
		{
			accent = "#DBC6EA",
			specialty = "control",
		}
	),
	m(
		"starlessrain",
		"Starless Rain",
		92300000000,
		"elemental",
		"#303050",
		"crystal",
		"Glass",
		"Falls where no star has ever shone.",
		{
			accent = "#A2A2B0",
			specialty = "control",
		}
	),
	m(
		"outsidesky",
		"Outside Sky",
		93230000000,
		"cosmic",
		"#6A8AD8",
		"crystal",
		"Glass",
		"The sky as seen from outside the sky.",
		{
			accent = "#BCCAED",
			specialty = "luck",
		}
	),
	m(
		"thelastquarry",
		"The Last Quarry",
		94170000000,
		"stone",
		"#8E8678",
		"stone",
		"Limestone",
		"Every stone there is came from here. This was the last.",
		{
			accent = "#CCC9C2",
			specialty = "control",
		}
	),
	m(
		"thenexttree",
		"The Next Tree",
		95110000000,
		"wood",
		"#A8C890",
		"wood",
		"Wood",
		"Seed of the forest in the next universe over.",
		{
			accent = "#D8E6CD",
			specialty = "power",
		}
	),
	m(
		"finalfacet",
		"Final Facet",
		96070000000,
		"gem",
		"#F8F0FF",
		"crystal",
		"Glass",
		"The last cut on the last gem. Perfect.",
		{
			accent = "#FCF8FF",
			specialty = "control",
		}
	),
	m(
		"nextseed",
		"Next Seed",
		97040000000,
		"organic",
		"#9AC080",
		"wood",
		"LeafyGrass",
		"Plant it to grow the next universe. Water weekly.",
		{
			accent = "#D2E3C6",
			specialty = "power",
		}
	),
	m(
		"finalwind",
		"Final Wind",
		98020000000,
		"elemental",
		"#F1F5FF",
		"crystal",
		"Glass",
		"The last breeze of the last day. Make a wish.",
		{
			accent = "#F9FBFF",
			specialty = "power",
		}
	),
	m(
		"laststarstanding",
		"Last Star Standing",
		99000000000,
		"cosmic",
		"#FFFFF0",
		"crystal",
		"Glass",
		"Turns off last. Please leave it on.",
		{
			accent = "#FFFFF8",
			specialty = "control",
		}
	),
	m(
		"thelastnail",
		"The Last Nail",
		100000000000,
		"metal",
		"#8B8B95",
		"metal",
		"Metal",
		"Holds the whole universe together. Please aim carefully.",
		{
			accent = "#CBCBCF",
			specialty = "luck",
		}
	),
	m(
		"chainbreakgranite",
		"Chainbreak Granite",
		101000000000,
		"stone",
		"#857A82",
		"stone",
		"Granite",
		"Broke its chains and kept going.",
		{
			accent = "#C8C3C7",
			specialty = "power",
		}
	),
	m(
		"keyholeoak",
		"Keyhole Oak",
		102000000000,
		"wood",
		"#4D3522",
		"wood",
		"Wood",
		"No lock has ever held it twice.",
		{
			accent = "#AFA49C",
			specialty = "control",
		}
	),
	m(
		"brokenchainiron",
		"Broken Chain Iron",
		103000000000,
		"metal",
		"#6F8197",
		"metal",
		"CorrodedMetal",
		"Wanders off when nobody is looking.",
		{
			accent = "#BEC6D0",
			specialty = "power",
		}
	),
	m(
		"unlockedsapphire",
		"Unlocked Sapphire",
		104000000000,
		"gem",
		"#414DB3",
		"crystal",
		"Glass",
		"Found the key and never looked back.",
		{
			accent = "#AAAFDD",
			specialty = "luck",
		}
	),
	m(
		"freefalconfeather",
		"Free Falcon Feather",
		105100000000,
		"organic",
		"#968A93",
		"wood",
		"Fabric",
		"Will not be tied down. Has tried.",
		{
			accent = "#D0CACE",
			specialty = "control",
		}
	),
	m(
		"unchainedlightning",
		"Unchained Lightning",
		106100000000,
		"elemental",
		"#FFF069",
		"crystal",
		"Neon",
		"Broke its chains and kept going.",
		{
			accent = "#FFF8BC",
			specialty = "control",
		}
	),
	m(
		"untetheredmoon",
		"Untethered Moon",
		107200000000,
		"cosmic",
		"#D5D7E5",
		"stone",
		"Basalt",
		"No lock has ever held it twice.",
		{
			accent = "#ECEDF3",
			specialty = "luck",
		}
	),
	m(
		"unlockedslate",
		"Unlocked Slate",
		108200000000,
		"stone",
		"#444B54",
		"stone",
		"Slate",
		"Wanders off when nobody is looking.",
		{
			accent = "#ABAEB2",
			specialty = "control",
		}
	),
	m(
		"untiedwillow",
		"Untied Willow",
		109300000000,
		"wood",
		"#667838",
		"wood",
		"Wood",
		"Found the key and never looked back.",
		{
			accent = "#BAC2A5",
			specialty = "power",
		}
	),
	m(
		"skeletonkeybrass",
		"Skeleton Key Brass",
		110400000000,
		"metal",
		"#BE912F",
		"metal",
		"Metal",
		"Will not be tied down. Has tried.",
		{
			accent = "#E2CEA1",
			specialty = "luck",
		}
	),
	m(
		"freedemerald",
		"Freed Emerald",
		111500000000,
		"gem",
		"#00995A",
		"crystal",
		"Glass",
		"Broke its chains and kept going.",
		{
			accent = "#8CD1B5",
			specialty = "control",
		}
	),
	m(
		"unspooledsilk",
		"Unspooled Silk",
		112600000000,
		"organic",
		"#B18BCD",
		"wood",
		"Fabric",
		"No lock has ever held it twice.",
		{
			accent = "#DCCBE8",
			specialty = "power",
		}
	),
	m(
		"runawaywildfire",
		"Runaway Wildfire",
		113700000000,
		"elemental",
		"#F07600",
		"stone",
		"CrackedLava",
		"Wanders off when nobody is looking.",
		{
			accent = "#F8C18C",
			specialty = "power",
		}
	),
	m(
		"rogueplanet",
		"Rogue Planet",
		114800000000,
		"cosmic",
		"#26254F",
		"stone",
		"Rock",
		"Found the key and never looked back.",
		{
			accent = "#9D9DB0",
			specialty = "control",
		}
	),
	m(
		"jailbreakbasalt",
		"Jailbreak Basalt",
		116000000000,
		"stone",
		"#252B38",
		"stone",
		"Basalt",
		"Will not be tied down. Has tried.",
		{
			accent = "#9DA0A5",
			specialty = "luck",
		}
	),
	m(
		"freerangepine",
		"Free Range Pine",
		117100000000,
		"wood",
		"#1C3224",
		"wood",
		"Wood",
		"Broke its chains and kept going.",
		{
			accent = "#99A39C",
			specialty = "luck",
		}
	),
	m(
		"openpadlocksteel",
		"Open Padlock Steel",
		118300000000,
		"metal",
		"#A1A2A8",
		"metal",
		"Metal",
		"No lock has ever held it twice.",
		{
			accent = "#D5D5D8",
			specialty = "control",
		}
	),
	m(
		"cagebreakruby",
		"Cagebreak Ruby",
		119400000000,
		"gem",
		"#DA2E4F",
		"crystal",
		"Glass",
		"Wanders off when nobody is looking.",
		{
			accent = "#EEA1B0",
			specialty = "power",
		}
	),
	m(
		"kiteflightlinen",
		"Kiteflight Linen",
		120600000000,
		"organic",
		"#61B4E8",
		"wood",
		"Fabric",
		"Found the key and never looked back.",
		{
			accent = "#B8DDF5",
			specialty = "luck",
		}
	),
	m(
		"freewind",
		"Free Wind",
		121800000000,
		"elemental",
		"#C6CFDF",
		"crystal",
		"Glass",
		"Will not be tied down. Has tried.",
		{
			accent = "#E5E9F1",
			specialty = "luck",
		}
	),
	m(
		"freecomet",
		"Free Comet",
		123000000000,
		"cosmic",
		"#A8BFFF",
		"crystal",
		"Ice",
		"Broke its chains and kept going.",
		{
			accent = "#D8E2FF",
			specialty = "power",
		}
	),
	m(
		"looseboulder",
		"Loose Boulder",
		124200000000,
		"stone",
		"#899DA1",
		"stone",
		"Rock",
		"No lock has ever held it twice.",
		{
			accent = "#CAD3D5",
			specialty = "power",
		}
	),
	m(
		"unfencedelm",
		"Unfenced Elm",
		125500000000,
		"wood",
		"#422921",
		"wood",
		"Wood",
		"Wanders off when nobody is looking.",
		{
			accent = "#AA9F9B",
			specialty = "control",
		}
	),
	m(
		"snappedshackle",
		"Snapped Shackle",
		126700000000,
		"metal",
		"#2D3B44",
		"metal",
		"Metal",
		"Found the key and never looked back.",
		{
			accent = "#A0A7AB",
			specialty = "power",
		}
	),
	m(
		"unboundtopaz",
		"Unbound Topaz",
		128000000000,
		"gem",
		"#E09515",
		"crystal",
		"Glass",
		"Will not be tied down. Has tried.",
		{
			accent = "#F1CF96",
			specialty = "luck",
		}
	),
	m(
		"wildmanewool",
		"Wild Mane Wool",
		129200000000,
		"organic",
		"#202225",
		"wood",
		"Fabric",
		"Broke its chains and kept going.",
		{
			accent = "#9B9C9D",
			specialty = "control",
		}
	),
	m(
		"breakawayglacier",
		"Breakaway Glacier",
		130500000000,
		"elemental",
		"#9FD2F7",
		"crystal",
		"Glacier",
		"No lock has ever held it twice.",
		{
			accent = "#D4EBFB",
			specialty = "control",
		}
	),
	m(
		"unboundnebula",
		"Unbound Nebula",
		131800000000,
		"cosmic",
		"#48319B",
		"crystal",
		"Glass",
		"Wanders off when nobody is looking.",
		{
			accent = "#ADA2D2",
			specialty = "luck",
		}
	),
	m(
		"opengatemarble",
		"Open Gate Marble",
		133100000000,
		"stone",
		"#EDEDFB",
		"stone",
		"Marble",
		"Found the key and never looked back.",
		{
			accent = "#F7F7FD",
			specialty = "control",
		}
	),
	m(
		"wanderbranch",
		"Wanderbranch",
		134500000000,
		"wood",
		"#6E722C",
		"wood",
		"Wood",
		"Will not be tied down. Has tried.",
		{
			accent = "#BEC0A0",
			specialty = "power",
		}
	),
	m(
		"looserivetbronze",
		"Loose Rivet Bronze",
		135800000000,
		"metal",
		"#77630F",
		"metal",
		"Metal",
		"Broke its chains and kept going.",
		{
			accent = "#C2B993",
			specialty = "luck",
		}
	),
	m(
		"escapedamethyst",
		"Escaped Amethyst",
		137100000000,
		"gem",
		"#9550C5",
		"crystal",
		"Glass",
		"No lock has ever held it twice.",
		{
			accent = "#CFB0E5",
			specialty = "control",
		}
	),
	m(
		"untetheredkelp",
		"Untethered Kelp",
		138500000000,
		"organic",
		"#48602A",
		"wood",
		"LeafyGrass",
		"Wanders off when nobody is looking.",
		{
			accent = "#ADB79F",
			specialty = "power",
		}
	),
	m(
		"unleashedstorm",
		"Unleashed Storm",
		139900000000,
		"elemental",
		"#687291",
		"stone",
		"Slate",
		"Found the key and never looked back.",
		{
			accent = "#BBC0CE",
			specialty = "power",
		}
	),
	m(
		"driftingstar",
		"Drifting Star",
		141300000000,
		"cosmic",
		"#E3DFFC",
		"crystal",
		"Glass",
		"Will not be tied down. Has tried.",
		{
			accent = "#F2F1FE",
			specialty = "control",
		}
	),
	m(
		"freedflagstone",
		"Freed Flagstone",
		142700000000,
		"stone",
		"#666F8A",
		"stone",
		"Cobblestone",
		"Broke its chains and kept going.",
		{
			accent = "#BABECA",
			specialty = "luck",
		}
	),
	m(
		"escapehatchplanks",
		"Escape Hatch Planks",
		144100000000,
		"wood",
		"#5F311B",
		"wood",
		"WoodPlanks",
		"No lock has ever held it twice.",
		{
			accent = "#B7A298",
			specialty = "luck",
		}
	),
	m(
		"unboltedtin",
		"Unbolted Tin",
		145500000000,
		"metal",
		"#B0B6B7",
		"metal",
		"Foil",
		"Wanders off when nobody is looking.",
		{
			accent = "#DBDEDF",
			specialty = "control",
		}
	),
	m(
		"loosestoneopal",
		"Loosestone Opal",
		146900000000,
		"gem",
		"#00D4CC",
		"crystal",
		"Glass",
		"Found the key and never looked back.",
		{
			accent = "#8CECE8",
			specialty = "power",
		}
	),
	m(
		"roamingmoss",
		"Roaming Moss",
		148400000000,
		"organic",
		"#5F753A",
		"wood",
		"LeafyGrass",
		"Will not be tied down. Has tried.",
		{
			accent = "#B7C1A6",
			specialty = "luck",
		}
	),
	m(
		"escapedember",
		"Escaped Ember",
		149900000000,
		"elemental",
		"#E96C31",
		"stone",
		"CrackedLava",
		"Broke its chains and kept going.",
		{
			accent = "#F5BDA2",
			specialty = "luck",
		}
	),
	m(
		"orbitlessrock",
		"Orbitless Rock",
		151400000000,
		"cosmic",
		"#344560",
		"stone",
		"Rock",
		"No lock has ever held it twice.",
		{
			accent = "#A4ABB7",
			specialty = "power",
		}
	),
	m(
		"unshackledshale",
		"Unshackled Shale",
		152900000000,
		"stone",
		"#546573",
		"stone",
		"Slate",
		"Wanders off when nobody is looking.",
		{
			accent = "#B2BAC0",
			specialty = "power",
		}
	),
	m(
		"wildgrownash",
		"Wildgrown Ash",
		154400000000,
		"wood",
		"#71997C",
		"wood",
		"Wood",
		"Found the key and never looked back.",
		{
			accent = "#BFD1C4",
			specialty = "control",
		}
	),
	m(
		"libertygold",
		"Liberty Gold",
		155900000000,
		"metal",
		"#D8B023",
		"metal",
		"Metal",
		"Will not be tied down. Has tried.",
		{
			accent = "#EDDB9C",
			specialty = "power",
		}
	),
	m(
		"wildcutgarnet",
		"Wildcut Garnet",
		157500000000,
		"gem",
		"#531327",
		"crystal",
		"Glass",
		"Broke its chains and kept going.",
		{
			accent = "#B2959E",
			specialty = "luck",
		}
	),
	m(
		"loosethreadvelvet",
		"Loose Thread Velvet",
		159000000000,
		"organic",
		"#41214F",
		"wood",
		"Fabric",
		"No lock has ever held it twice.",
		{
			accent = "#AA9BB0",
			specialty = "control",
		}
	),
	m(
		"looseavalanche",
		"Loose Avalanche",
		160600000000,
		"elemental",
		"#DBE5F3",
		"stone",
		"Snow",
		"Wanders off when nobody is looking.",
		{
			accent = "#EFF3FA",
			specialty = "control",
		}
	),
	m(
		"runawaygalaxy",
		"Runaway Galaxy",
		162200000000,
		"cosmic",
		"#875AE6",
		"crystal",
		"Glass",
		"Found the key and never looked back.",
		{
			accent = "#C9B5F4",
			specialty = "luck",
		}
	),
	m(
		"runawaypebble",
		"Runaway Pebble",
		163800000000,
		"stone",
		"#839A86",
		"stone",
		"Pebble",
		"Will not be tied down. Has tried.",
		{
			accent = "#C7D2C9",
			specialty = "control",
		}
	),
	m(
		"grandfatherclockoak",
		"Grandfather Clock Oak",
		165400000000,
		"wood",
		"#533B23",
		"wood",
		"Wood",
		"Older than the clock that measures it.",
		{
			accent = "#B2A79C",
			specialty = "power",
		}
	),
	m(
		"gearboxbrass",
		"Gearbox Brass",
		167100000000,
		"metal",
		"#B99932",
		"metal",
		"Metal",
		"Ticks quietly when you are not listening.",
		{
			accent = "#E0D1A3",
			specialty = "luck",
		}
	),
	m(
		"hourglassquartz",
		"Hourglass Quartz",
		168700000000,
		"gem",
		"#E3EDFF",
		"crystal",
		"Glass",
		"Looks the same every century.",
		{
			accent = "#F2F7FF",
			specialty = "control",
		}
	),
	m(
		"timewornleather",
		"Timeworn Leather",
		170400000000,
		"organic",
		"#4F3E34",
		"wood",
		"Leather",
		"Time goes around it, not through it.",
		{
			accent = "#B0A8A4",
			specialty = "power",
		}
	),
	m(
		"frozenmomentice",
		"Frozen Moment Ice",
		172100000000,
		"elemental",
		"#C7EEFB",
		"crystal",
		"Ice",
		"Has never once been late.",
		{
			accent = "#E6F7FD",
			specialty = "power",
		}
	),
	m(
		"pulsarclock",
		"Pulsar Clock",
		173800000000,
		"cosmic",
		"#4BBCCB",
		"crystal",
		"Glass",
		"Older than the clock that measures it.",
		{
			accent = "#AEE1E8",
			specialty = "control",
		}
	),
	m(
		"sundialslate",
		"Sundial Slate",
		175500000000,
		"stone",
		"#565261",
		"stone",
		"Slate",
		"Ticks quietly when you are not listening.",
		{
			accent = "#B3B1B8",
			specialty = "luck",
		}
	),
	m(
		"pendulumwalnut",
		"Pendulum Walnut",
		177200000000,
		"wood",
		"#493322",
		"wood",
		"Wood",
		"Looks the same every century.",
		{
			accent = "#ADA39C",
			specialty = "luck",
		}
	),
	m(
		"gearwheelsteel",
		"Gearwheel Steel",
		179000000000,
		"metal",
		"#637F97",
		"metal",
		"Metal",
		"Time goes around it, not through it.",
		{
			accent = "#B9C5D0",
			specialty = "control",
		}
	),
	m(
		"momentsapphire",
		"Moment Sapphire",
		180800000000,
		"gem",
		"#3D95DF",
		"crystal",
		"Glass",
		"Has never once been late.",
		{
			accent = "#A8CFF1",
			specialty = "power",
		}
	),
	m(
		"fossilfern",
		"Fossil Fern",
		182600000000,
		"organic",
		"#A2B69D",
		"stone",
		"Slate",
		"Older than the clock that measures it.",
		{
			accent = "#D5DED3",
			specialty = "luck",
		}
	),
	m(
		"undyingember",
		"Undying Ember",
		184400000000,
		"elemental",
		"#E15C25",
		"stone",
		"CrackedLava",
		"Ticks quietly when you are not listening.",
		{
			accent = "#F2B69D",
			specialty = "luck",
		}
	),
	m(
		"lightyeardust",
		"Light Year Dust",
		186200000000,
		"cosmic",
		"#E8E6F1",
		"stone",
		"Sand",
		"Looks the same every century.",
		{
			accent = "#F5F4F9",
			specialty = "power",
		}
	),
	m(
		"hourglasssandstone",
		"Hourglass Sandstone",
		188100000000,
		"stone",
		"#997620",
		"stone",
		"Sandstone",
		"Time goes around it, not through it.",
		{
			accent = "#D1C19B",
			specialty = "power",
		}
	),
	m(
		"agelessyew",
		"Ageless Yew",
		189900000000,
		"wood",
		"#2A4C33",
		"wood",
		"Wood",
		"Has never once been late.",
		{
			accent = "#9FAEA3",
			specialty = "control",
		}
	),
	m(
		"pocketwatchgold",
		"Pocketwatch Gold",
		191800000000,
		"metal",
		"#ECBF45",
		"metal",
		"Metal",
		"Older than the clock that measures it.",
		{
			accent = "#F6E2AB",
			specialty = "power",
		}
	),
	m(
		"agelessdiamond",
		"Ageless Diamond",
		193700000000,
		"gem",
		"#BED8F2",
		"crystal",
		"Glass",
		"Ticks quietly when you are not listening.",
		{
			accent = "#E2EDF9",
			specialty = "luck",
		}
	),
	m(
		"mayflywing",
		"Mayfly Wing",
		195600000000,
		"organic",
		"#B8EBF5",
		"crystal",
		"Glass",
		"Looks the same every century.",
		{
			accent = "#DFF6FB",
			specialty = "control",
		}
	),
	m(
		"slowlightning",
		"Slow Lightning",
		197600000000,
		"elemental",
		"#F7EB6F",
		"crystal",
		"Neon",
		"Time goes around it, not through it.",
		{
			accent = "#FBF6BE",
			specialty = "control",
		}
	),
	m(
		"eonmoon",
		"Eon Moon",
		199500000000,
		"cosmic",
		"#E7E9FD",
		"stone",
		"Basalt",
		"Has never once been late.",
		{
			accent = "#F4F5FE",
			specialty = "luck",
		}
	),
	m(
		"agelessgranite",
		"Ageless Granite",
		201500000000,
		"stone",
		"#8CA2B0",
		"stone",
		"Granite",
		"Older than the clock that measures it.",
		{
			accent = "#CBD5DB",
			specialty = "control",
		}
	),
	m(
		"ticktockteak",
		"Tick Tock Teak",
		203500000000,
		"wood",
		"#4F2319",
		"wood",
		"Wood",
		"Ticks quietly when you are not listening.",
		{
			accent = "#B09C98",
			specialty = "power",
		}
	),
	m(
		"mainspringiron",
		"Mainspring Iron",
		205500000000,
		"metal",
		"#282D3B",
		"metal",
		"Metal",
		"Looks the same every century.",
		{
			accent = "#9EA0A7",
			specialty = "luck",
		}
	),
	m(
		"timekeeperjade",
		"Timekeeper Jade",
		207600000000,
		"gem",
		"#31AF7A",
		"crystal",
		"Glass",
		"Time goes around it, not through it.",
		{
			accent = "#A2DBC3",
			specialty = "control",
		}
	),
	m(
		"thousandyearmoss",
		"Thousand Year Moss",
		209600000000,
		"organic",
		"#4E6224",
		"wood",
		"LeafyGrass",
		"Has never once been late.",
		{
			accent = "#AFB89C",
			specialty = "power",
		}
	),
	m(
		"stoppedrain",
		"Stopped Rain",
		211700000000,
		"elemental",
		"#6BE8D0",
		"crystal",
		"Glass",
		"Older than the clock that measures it.",
		{
			accent = "#BCF5EA",
			specialty = "power",
		}
	),
	m(
		"ancientstarlight",
		"Ancient Starlight",
		213800000000,
		"cosmic",
		"#E7DB4D",
		"crystal",
		"Glass",
		"Ticks quietly when you are not listening.",
		{
			accent = "#F4EFAF",
			specialty = "control",
		}
	),
	m(
		"pendulummarble",
		"Pendulum Marble",
		215900000000,
		"stone",
		"#E8EFF0",
		"stone",
		"Marble",
		"Looks the same every century.",
		{
			accent = "#F5F8F8",
			specialty = "luck",
		}
	),
	m(
		"hourhandmaple",
		"Hourhand Maple",
		218100000000,
		"wood",
		"#C11B45",
		"wood",
		"Wood",
		"Time goes around it, not through it.",
		{
			accent = "#E398AB",
			specialty = "luck",
		}
	),
	m(
		"chimebronze",
		"Chime Bronze",
		220200000000,
		"metal",
		"#7B5C23",
		"metal",
		"Metal",
		"Has never once been late.",
		{
			accent = "#C4B69C",
			specialty = "control",
		}
	),
	m(
		"eternityamethyst",
		"Eternity Amethyst",
		222400000000,
		"gem",
		"#7F4CE7",
		"crystal",
		"Glass",
		"Older than the clock that measures it.",
		{
			accent = "#C5AEF4",
			specialty = "power",
		}
	),
	m(
		"hourglasssilk",
		"Hourglass Silk",
		224600000000,
		"organic",
		"#B9ACFF",
		"wood",
		"Fabric",
		"Ticks quietly when you are not listening.",
		{
			accent = "#E0DAFF",
			specialty = "luck",
		}
	),
	m(
		"agelessflame",
		"Ageless Flame",
		226800000000,
		"elemental",
		"#FF8825",
		"stone",
		"CrackedLava",
		"Looks the same every century.",
		{
			accent = "#FFC99D",
			specialty = "luck",
		}
	),
	m(
		"orbithandrock",
		"Orbit Hand Rock",
		229100000000,
		"cosmic",
		"#454E5A",
		"stone",
		"Rock",
		"Time goes around it, not through it.",
		{
			accent = "#ABAFB5",
			specialty = "power",
		}
	),
	m(
		"epochbasalt",
		"Epoch Basalt",
		231400000000,
		"stone",
		"#373936",
		"stone",
		"Basalt",
		"Has never once been late.",
		{
			accent = "#A5A6A5",
			specialty = "power",
		}
	),
	m(
		"evertimeelm",
		"Evertime Elm",
		233700000000,
		"wood",
		"#60682D",
		"wood",
		"Wood",
		"Older than the clock that measures it.",
		{
			accent = "#B7BBA0",
			specialty = "control",
		}
	),
	m(
		"escapementsilver",
		"Escapement Silver",
		236000000000,
		"metal",
		"#B4C0CD",
		"metal",
		"Metal",
		"Ticks quietly when you are not listening.",
		{
			accent = "#DDE3E8",
			specialty = "power",
		}
	),
	m(
		"clockfaceopal",
		"Clockface Opal",
		238300000000,
		"gem",
		"#A2F1C2",
		"crystal",
		"Glass",
		"Looks the same every century.",
		{
			accent = "#D5F9E4",
			specialty = "luck",
		}
	),
	m(
		"ammonitespiral",
		"Ammonite Spiral",
		240700000000,
		"organic",
		"#8A8C8C",
		"stone",
		"Marble",
		"Time goes around it, not through it.",
		{
			accent = "#CACBCB",
			specialty = "control",
		}
	),
	m(
		"becalmedwind",
		"Becalmed Wind",
		243100000000,
		"elemental",
		"#E2E9F6",
		"crystal",
		"Glass",
		"Has never once been late.",
		{
			accent = "#F2F5FB",
			specialty = "control",
		}
	),
	m(
		"calendarcomet",
		"Calendar Comet",
		245500000000,
		"cosmic",
		"#8FB7EB",
		"crystal",
		"Ice",
		"Older than the clock that measures it.",
		{
			accent = "#CDDFF6",
			specialty = "luck",
		}
	),
	m(
		"millenniumlimestone",
		"Millennium Limestone",
		247900000000,
		"stone",
		"#CFD5DA",
		"stone",
		"Limestone",
		"Ticks quietly when you are not listening.",
		{
			accent = "#E9ECEE",
			specialty = "control",
		}
	),
	m(
		"cuckoopine",
		"Cuckoo Pine",
		250400000000,
		"wood",
		"#0D4439",
		"wood",
		"Wood",
		"Looks the same every century.",
		{
			accent = "#92ABA6",
			specialty = "power",
		}
	),
	m(
		"secondhandtin",
		"Second Hand Tin",
		252800000000,
		"metal",
		"#9F9998",
		"metal",
		"Foil",
		"Time goes around it, not through it.",
		{
			accent = "#D4D1D1",
			specialty = "luck",
		}
	),
	m(
		"witchinghourgarnet",
		"Witching Hour Garnet",
		255400000000,
		"gem",
		"#5E1C2F",
		"crystal",
		"Glass",
		"Has never once been late.",
		{
			accent = "#B799A1",
			specialty = "control",
		}
	),
	m(
		"sleepingseed",
		"Sleeping Seed",
		257900000000,
		"organic",
		"#2E5933",
		"stone",
		"Pebble",
		"Older than the clock that measures it.",
		{
			accent = "#A1B4A3",
			specialty = "power",
		}
	),
	m(
		"pausedtide",
		"Paused Tide",
		260400000000,
		"elemental",
		"#14506C",
		"crystal",
		"Glass",
		"Ticks quietly when you are not listening.",
		{
			accent = "#95B0BD",
			specialty = "power",
		}
	),
	m(
		"deeptimevoid",
		"Deep Time Void",
		263000000000,
		"cosmic",
		"#181621",
		"stone",
		"Slate",
		"Looks the same every century.",
		{
			accent = "#97969B",
			specialty = "control",
		}
	),
	m(
		"momentpebble",
		"Moment Pebble",
		265600000000,
		"stone",
		"#808290",
		"stone",
		"Pebble",
		"Time goes around it, not through it.",
		{
			accent = "#C6C7CD",
			specialty = "luck",
		}
	),
	m(
		"centuryringcedar",
		"Century Ring Cedar",
		268300000000,
		"wood",
		"#532C17",
		"wood",
		"Wood",
		"Has never once been late.",
		{
			accent = "#B2A097",
			specialty = "luck",
		}
	),
	m(
		"weathervaneiron",
		"Weathervane Iron",
		270900000000,
		"metal",
		"#3B3647",
		"metal",
		"Metal",
		"Fell up from the ground one stormy night.",
		{
			accent = "#A7A5AC",
			specialty = "control",
		}
	),
	m(
		"skyglasssapphire",
		"Skyglass Sapphire",
		273600000000,
		"gem",
		"#90B2DF",
		"crystal",
		"Glass",
		"Smells faintly of rain and thunder.",
		{
			accent = "#CDDCF1",
			specialty = "power",
		}
	),
	m(
		"stormbirdfeather",
		"Stormbird Feather",
		276300000000,
		"organic",
		"#606771",
		"wood",
		"Fabric",
		"Keep it weighed down or it floats off.",
		{
			accent = "#B7BBBF",
			specialty = "luck",
		}
	),
	m(
		"livingcloud",
		"Living Cloud",
		279100000000,
		"elemental",
		"#D0D7E6",
		"crystal",
		"Glass",
		"Born above the clouds, raised by the wind.",
		{
			accent = "#EAEDF4",
			specialty = "luck",
		}
	),
	m(
		"stratosphereglass",
		"Stratosphere Glass",
		281800000000,
		"cosmic",
		"#0082DB",
		"crystal",
		"Glass",
		"Only lands when it wants to.",
		{
			accent = "#8CC7EF",
			specialty = "power",
		}
	),
	m(
		"cloudtopgranite",
		"Cloudtop Granite",
		284600000000,
		"stone",
		"#BDB5BD",
		"stone",
		"Granite",
		"Fell up from the ground one stormy night.",
		{
			accent = "#E1DEE1",
			specialty = "power",
		}
	),
	m(
		"cloudpine",
		"Cloudpine",
		287500000000,
		"wood",
		"#084132",
		"wood",
		"Wood",
		"Smells faintly of rain and thunder.",
		{
			accent = "#90AAA3",
			specialty = "control",
		}
	),
	m(
		"skyhooksteel",
		"Skyhook Steel",
		290300000000,
		"metal",
		"#797E92",
		"metal",
		"Metal",
		"Keep it weighed down or it floats off.",
		{
			accent = "#C3C5CE",
			specialty = "power",
		}
	),
	m(
		"cloudopal",
		"Cloud Opal",
		293200000000,
		"gem",
		"#DFF1F1",
		"crystal",
		"Glass",
		"Born above the clouds, raised by the wind.",
		{
			accent = "#F1F9F9",
			specialty = "luck",
		}
	),
	m(
		"cloudwool",
		"Cloud Wool",
		296100000000,
		"organic",
		"#CBD4D4",
		"wood",
		"Fabric",
		"Only lands when it wants to.",
		{
			accent = "#E8ECEC",
			specialty = "control",
		}
	),
	m(
		"staticsquall",
		"Static Squall",
		299000000000,
		"elemental",
		"#E6DC68",
		"crystal",
		"Neon",
		"Fell up from the ground one stormy night.",
		{
			accent = "#F4EFBB",
			specialty = "control",
		}
	),
	m(
		"auroracurtain",
		"Aurora Curtain",
		302000000000,
		"cosmic",
		"#60E3A4",
		"crystal",
		"Glass",
		"Smells faintly of rain and thunder.",
		{
			accent = "#B7F2D6",
			specialty = "luck",
		}
	),
	m(
		"skyislandslate",
		"Sky Island Slate",
		305000000000,
		"stone",
		"#57617F",
		"stone",
		"Slate",
		"Keep it weighed down or it floats off.",
		{
			accent = "#B3B8C5",
			specialty = "control",
		}
	),
	m(
		"kitestringbamboo",
		"Kite String Bamboo",
		308000000000,
		"wood",
		"#A4DE5C",
		"wood",
		"Wood",
		"Born above the clouds, raised by the wind.",
		{
			accent = "#D6F0B6",
			specialty = "power",
		}
	),
	m(
		"zeppelinaluminium",
		"Zeppelin Aluminium",
		311100000000,
		"metal",
		"#B6BFC6",
		"metal",
		"Foil",
		"Only lands when it wants to.",
		{
			accent = "#DEE2E5",
			specialty = "luck",
		}
	),
	m(
		"stormtopaz",
		"Storm Topaz",
		314200000000,
		"gem",
		"#D28B0D",
		"crystal",
		"Glass",
		"Fell up from the ground one stormy night.",
		{
			accent = "#EBCB92",
			specialty = "control",
		}
	),
	m(
		"kitesilk",
		"Kite Silk",
		317300000000,
		"organic",
		"#0075C7",
		"wood",
		"Fabric",
		"Smells faintly of rain and thunder.",
		{
			accent = "#8CC1E6",
			specialty = "power",
		}
	),
	m(
		"jetstream",
		"Jetstream",
		320400000000,
		"elemental",
		"#94C6F8",
		"crystal",
		"Glass",
		"Keep it weighed down or it floats off.",
		{
			accent = "#CFE5FC",
			specialty = "power",
		}
	),
	m(
		"meteorshowerrock",
		"Meteor Shower Rock",
		323600000000,
		"cosmic",
		"#232C2A",
		"stone",
		"Rock",
		"Born above the clouds, raised by the wind.",
		{
			accent = "#9CA09F",
			specialty = "control",
		}
	),
	m(
		"floatingislerock",
		"Floating Isle Rock",
		326800000000,
		"stone",
		"#818C87",
		"stone",
		"Rock",
		"Only lands when it wants to.",
		{
			accent = "#C6CBC9",
			specialty = "luck",
		}
	),
	m(
		"skymastoak",
		"Skymast Oak",
		330000000000,
		"wood",
		"#52321A",
		"wood",
		"WoodPlanks",
		"Fell up from the ground one stormy night.",
		{
			accent = "#B1A398",
			specialty = "luck",
		}
	),
	m(
		"lightningrodbronze",
		"Lightning Rod Bronze",
		333300000000,
		"metal",
		"#7D632E",
		"metal",
		"Metal",
		"Smells faintly of rain and thunder.",
		{
			accent = "#C4B9A1",
			specialty = "control",
		}
	),
	m(
		"zenithaquamarine",
		"Zenith Aquamarine",
		336600000000,
		"gem",
		"#4FC6AD",
		"crystal",
		"Glass",
		"Keep it weighed down or it floats off.",
		{
			accent = "#B0E5DA",
			specialty = "power",
		}
	),
	m(
		"albatrossdown",
		"Albatross Down",
		340000000000,
		"organic",
		"#E5DDDE",
		"wood",
		"Fabric",
		"Born above the clouds, raised by the wind.",
		{
			accent = "#F3F0F0",
			specialty = "luck",
		}
	),
	m(
		"skyhail",
		"Skyhail",
		343300000000,
		"elemental",
		"#A3E0EC",
		"crystal",
		"Ice",
		"Only lands when it wants to.",
		{
			accent = "#D6F1F6",
			specialty = "luck",
		}
	),
	m(
		"upperskyice",
		"Upper Sky Ice",
		346700000000,
		"cosmic",
		"#93D8FE",
		"crystal",
		"Ice",
		"Fell up from the ground one stormy night.",
		{
			accent = "#CEEDFF",
			specialty = "power",
		}
	),
	m(
		"thunderheadbasalt",
		"Thunderhead Basalt",
		350200000000,
		"stone",
		"#352F41",
		"stone",
		"Basalt",
		"Smells faintly of rain and thunder.",
		{
			accent = "#A4A1AA",
			specialty = "power",
		}
	),
	m(
		"windmillcedar",
		"Windmill Cedar",
		353600000000,
		"wood",
		"#543918",
		"wood",
		"Wood",
		"Keep it weighed down or it floats off.",
		{
			accent = "#B2A697",
			specialty = "control",
		}
	),
	m(
		"thunderforgedsilver",
		"Thunderforged Silver",
		357200000000,
		"metal",
		"#CFCDDF",
		"metal",
		"Metal",
		"Born above the clouds, raised by the wind.",
		{
			accent = "#E9E8F1",
			specialty = "power",
		}
	),
	m(
		"rainbowprismquartz",
		"Rainbow Prism Quartz",
		360700000000,
		"gem",
		"#00C7D6",
		"crystal",
		"Glass",
		"Only lands when it wants to.",
		{
			accent = "#8CE6ED",
			specialty = "luck",
		}
	),
	m(
		"skyjelly",
		"Skyjelly",
		364300000000,
		"organic",
		"#B1AEF7",
		"crystal",
		"Glass",
		"Fell up from the ground one stormy night.",
		{
			accent = "#DCDBFB",
			specialty = "control",
		}
	),
	m(
		"thunderclap",
		"Thunderclap",
		367900000000,
		"elemental",
		"#313F5F",
		"stone",
		"Slate",
		"Smells faintly of rain and thunder.",
		{
			accent = "#A2A9B7",
			specialty = "control",
		}
	),
	m(
		"highmoonbasalt",
		"Highmoon Basalt",
		371500000000,
		"cosmic",
		"#A4A1AF",
		"stone",
		"Basalt",
		"Keep it weighed down or it floats off.",
		{
			accent = "#D6D5DB",
			specialty = "luck",
		}
	),
	m(
		"windsweptmarble",
		"Windswept Marble",
		375200000000,
		"stone",
		"#E1D3D6",
		"stone",
		"Marble",
		"Born above the clouds, raised by the wind.",
		{
			accent = "#F2EBED",
			specialty = "control",
		}
	),
	m(
		"airshipplanks",
		"Airship Planks",
		378900000000,
		"wood",
		"#4C3824",
		"wood",
		"WoodPlanks",
		"Only lands when it wants to.",
		{
			accent = "#AEA59C",
			specialty = "power",
		}
	),
	m(
		"windchimebrass",
		"Windchime Brass",
		382700000000,
		"metal",
		"#A48B13",
		"metal",
		"Metal",
		"Fell up from the ground one stormy night.",
		{
			accent = "#D6CB95",
			specialty = "luck",
		}
	),
	m(
		"thundertourmaline",
		"Thunder Tourmaline",
		386500000000,
		"gem",
		"#311780",
		"crystal",
		"Glass",
		"Smells faintly of rain and thunder.",
		{
			accent = "#A297C6",
			specialty = "control",
		}
	),
	m(
		"highflyerleather",
		"Highflyer Leather",
		390300000000,
		"organic",
		"#52352F",
		"wood",
		"Leather",
		"Keep it weighed down or it floats off.",
		{
			accent = "#B1A4A1",
			specialty = "power",
		}
	),
	m(
		"rainbowmist",
		"Rainbow Mist",
		394200000000,
		"elemental",
		"#41CD8A",
		"crystal",
		"Glass",
		"Born above the clouds, raised by the wind.",
		{
			accent = "#AAE8CA",
			specialty = "power",
		}
	),
	m(
		"sunwardshard",
		"Sunward Shard",
		398100000000,
		"cosmic",
		"#FFDA56",
		"crystal",
		"Glass",
		"Only lands when it wants to.",
		{
			accent = "#FFEEB3",
			specialty = "control",
		}
	),
	m(
		"stormcrownstone",
		"Stormcrown Stone",
		402100000000,
		"stone",
		"#505771",
		"stone",
		"Rock",
		"Fell up from the ground one stormy night.",
		{
			accent = "#B0B3BF",
			specialty = "luck",
		}
	),
	m(
		"treetopspruce",
		"Treetop Spruce",
		406000000000,
		"wood",
		"#2E4B30",
		"wood",
		"Wood",
		"Smells faintly of rain and thunder.",
		{
			accent = "#A1AEA2",
			specialty = "luck",
		}
	),
	m(
		"cloudsteel",
		"Cloudsteel",
		410100000000,
		"metal",
		"#B3DEF4",
		"metal",
		"Metal",
		"Keep it weighed down or it floats off.",
		{
			accent = "#DDF0FA",
			specialty = "control",
		}
	),
	m(
		"dawnwindperidot",
		"Dawnwind Peridot",
		414100000000,
		"gem",
		"#98D235",
		"crystal",
		"Glass",
		"Born above the clouds, raised by the wind.",
		{
			accent = "#D1EBA4",
			specialty = "power",
		}
	),
	m(
		"windseedfluff",
		"Windseed Fluff",
		418200000000,
		"organic",
		"#98E1BA",
		"wood",
		"Fabric",
		"Only lands when it wants to.",
		{
			accent = "#D1F2E0",
			specialty = "luck",
		}
	),
	m(
		"cycloneeye",
		"Cyclone Eye",
		422400000000,
		"elemental",
		"#546581",
		"crystal",
		"Glass",
		"Fell up from the ground one stormy night.",
		{
			accent = "#B2BAC6",
			specialty = "luck",
		}
	),
	m(
		"ozonecrystal",
		"Ozone Crystal",
		426600000000,
		"cosmic",
		"#4DBAC7",
		"crystal",
		"Glass",
		"Smells faintly of rain and thunder.",
		{
			accent = "#AFE0E6",
			specialty = "power",
		}
	),
	m(
		"highpeaklimestone",
		"Highpeak Limestone",
		430800000000,
		"stone",
		"#C5CFC0",
		"stone",
		"Limestone",
		"Keep it weighed down or it floats off.",
		{
			accent = "#E5E9E3",
			specialty = "power",
		}
	),
	m(
		"breezebarkbirch",
		"Breezebark Birch",
		435100000000,
		"wood",
		"#C8E9F3",
		"wood",
		"Wood",
		"Born above the clouds, raised by the wind.",
		{
			accent = "#E6F5FA",
			specialty = "control",
		}
	),
	m(
		"highwindgold",
		"Highwind Gold",
		439400000000,
		"metal",
		"#D3A019",
		"metal",
		"Metal",
		"Only lands when it wants to.",
		{
			accent = "#EBD498",
			specialty = "power",
		}
	),
	m(
		"abysssapphire",
		"Abyss Sapphire",
		443800000000,
		"gem",
		"#122054",
		"crystal",
		"Glass",
		"Hauled up from the very bottom of the sea.",
		{
			accent = "#949BB2",
			specialty = "luck",
		}
	),
	m(
		"krakenink",
		"Kraken Ink",
		448200000000,
		"organic",
		"#322540",
		"stone",
		"Slate",
		"Glows softly where no light reaches.",
		{
			accent = "#A39DA9",
			specialty = "control",
		}
	),
	m(
		"blacksmokervent",
		"Black Smoker Vent",
		452600000000,
		"elemental",
		"#7A0C00",
		"stone",
		"CrackedLava",
		"Built for pressure. Loves it, really.",
		{
			accent = "#C3928C",
			specialty = "control",
		}
	),
	m(
		"oceanmoon",
		"Ocean Moon",
		457100000000,
		"cosmic",
		"#004F6D",
		"stone",
		"Basalt",
		"Still damp, after all these years.",
		{
			accent = "#8CB0BD",
			specialty = "luck",
		}
	),
	m(
		"trenchbasalt",
		"Trench Basalt",
		461600000000,
		"stone",
		"#001E2A",
		"stone",
		"Basalt",
		"Came up slowly so it wouldn't get the bends.",
		{
			accent = "#8C9A9F",
			specialty = "control",
		}
	),
	m(
		"drownedoak",
		"Drowned Oak",
		466200000000,
		"wood",
		"#1E1010",
		"wood",
		"Wood",
		"Hauled up from the very bottom of the sea.",
		{
			accent = "#9A9393",
			specialty = "power",
		}
	),
	m(
		"sunkengold",
		"Sunken Gold",
		470800000000,
		"metal",
		"#F6C33A",
		"metal",
		"Metal",
		"Glows softly where no light reaches.",
		{
			accent = "#FBE4A6",
			specialty = "luck",
		}
	),
	m(
		"deepwateraquamarine",
		"Deepwater Aquamarine",
		475500000000,
		"gem",
		"#328687",
		"crystal",
		"Glass",
		"Built for pressure. Loves it, really.",
		{
			accent = "#A3C9C9",
			specialty = "control",
		}
	),
	m(
		"glowingjelly",
		"Glowing Jelly",
		480200000000,
		"organic",
		"#54D5D1",
		"crystal",
		"Glass",
		"Still damp, after all these years.",
		{
			accent = "#B2ECEA",
			specialty = "power",
		}
	),
	m(
		"undertow",
		"Undertow",
		485000000000,
		"elemental",
		"#165C7F",
		"crystal",
		"Glass",
		"Came up slowly so it wouldn't get the bends.",
		{
			accent = "#96B6C5",
			specialty = "power",
		}
	),
	m(
		"drownedstar",
		"Drowned Star",
		489800000000,
		"cosmic",
		"#5756C3",
		"crystal",
		"Glass",
		"Hauled up from the very bottom of the sea.",
		{
			accent = "#B3B3E4",
			specialty = "control",
		}
	),
	m(
		"seafloorslate",
		"Seafloor Slate",
		494600000000,
		"stone",
		"#211834",
		"stone",
		"Slate",
		"Glows softly where no light reaches.",
		{
			accent = "#9B97A4",
			specialty = "luck",
		}
	),
	m(
		"shipwrecktimber",
		"Shipwreck Timber",
		499500000000,
		"wood",
		"#4C3A2F",
		"wood",
		"WoodPlanks",
		"Built for pressure. Loves it, really.",
		{
			accent = "#AEA6A1",
			specialty = "luck",
		}
	),
	m(
		"anchoriron",
		"Anchor Iron",
		504500000000,
		"metal",
		"#383130",
		"metal",
		"CorrodedMetal",
		"Still damp, after all these years.",
		{
			accent = "#A5A2A2",
			specialty = "control",
		}
	),
	m(
		"lanternfishopal",
		"Lanternfish Opal",
		509500000000,
		"gem",
		"#68D3DD",
		"crystal",
		"Glass",
		"Came up slowly so it wouldn't get the bends.",
		{
			accent = "#BBEBF0",
			specialty = "power",
		}
	),
	m(
		"abysskelp",
		"Abyss Kelp",
		514600000000,
		"organic",
		"#395B2D",
		"wood",
		"LeafyGrass",
		"Hauled up from the very bottom of the sea.",
		{
			accent = "#A6B5A0",
			specialty = "luck",
		}
	),
	m(
		"deepfrost",
		"Deepfrost",
		519700000000,
		"elemental",
		"#ACD9F7",
		"crystal",
		"Ice",
		"Glows softly where no light reaches.",
		{
			accent = "#DAEEFB",
			specialty = "luck",
		}
	),
	m(
		"tidalcomet",
		"Tidal Comet",
		524800000000,
		"cosmic",
		"#4CDDCC",
		"crystal",
		"Ice",
		"Built for pressure. Loves it, really.",
		{
			accent = "#AEF0E8",
			specialty = "power",
		}
	),
	m(
		"pressuregranite",
		"Pressure Granite",
		530000000000,
		"stone",
		"#13326A",
		"stone",
		"Granite",
		"Still damp, after all these years.",
		{
			accent = "#95A3BC",
			specialty = "power",
		}
	),
	m(
		"kelpwood",
		"Kelpwood",
		535300000000,
		"wood",
		"#3E6536",
		"wood",
		"Wood",
		"Came up slowly so it wouldn't get the bends.",
		{
			accent = "#A8BAA5",
			specialty = "control",
		}
	),
	m(
		"divingbellbrass",
		"Diving Bell Brass",
		540600000000,
		"metal",
		"#CDA539",
		"metal",
		"Metal",
		"Hauled up from the very bottom of the sea.",
		{
			accent = "#E8D6A6",
			specialty = "power",
		}
	),
	m(
		"trenchemerald",
		"Trench Emerald",
		545900000000,
		"gem",
		"#3E684C",
		"crystal",
		"Glass",
		"Glows softly where no light reaches.",
		{
			accent = "#A8BBAE",
			specialty = "luck",
		}
	),
	m(
		"whalesongleather",
		"Whale Song Leather",
		551400000000,
		"organic",
		"#364B60",
		"wood",
		"Leather",
		"Built for pressure. Loves it, really.",
		{
			accent = "#A5AEB7",
			specialty = "control",
		}
	),
	m(
		"glowcurrent",
		"Glowcurrent",
		556800000000,
		"elemental",
		"#57D6F1",
		"crystal",
		"Neon",
		"Still damp, after all these years.",
		{
			accent = "#B3EDF9",
			specialty = "control",
		}
	),
	m(
		"deepnebula",
		"Deep Nebula",
		562300000000,
		"cosmic",
		"#4B389A",
		"crystal",
		"Glass",
		"Came up slowly so it wouldn't get the bends.",
		{
			accent = "#AEA5D2",
			specialty = "luck",
		}
	),
	m(
		"sunkenmarble",
		"Sunken Marble",
		567900000000,
		"stone",
		"#005071",
		"stone",
		"Marble",
		"Hauled up from the very bottom of the sea.",
		{
			accent = "#8CB0BF",
			specialty = "control",
		}
	),
	m(
		"mangroveroot",
		"Mangrove Root",
		573600000000,
		"wood",
		"#2D1E19",
		"wood",
		"Wood",
		"Glows softly where no light reaches.",
		{
			accent = "#A09A98",
			specialty = "power",
		}
	),
	m(
		"submarinesteel",
		"Submarine Steel",
		579200000000,
		"metal",
		"#576475",
		"metal",
		"DiamondPlate",
		"Built for pressure. Loves it, really.",
		{
			accent = "#B3B9C1",
			specialty = "luck",
		}
	),
	m(
		"krakentopaz",
		"Kraken Topaz",
		585000000000,
		"gem",
		"#DA9915",
		"crystal",
		"Glass",
		"Still damp, after all these years.",
		{
			accent = "#EED196",
			specialty = "control",
		}
	),
	m(
		"pressurepearl",
		"Pressure Pearl",
		590800000000,
		"organic",
		"#CDDCE3",
		"stone",
		"Marble",
		"Came up slowly so it wouldn't get the bends.",
		{
			accent = "#E8EFF2",
			specialty = "power",
		}
	),
	m(
		"abyssalbrine",
		"Abyssal Brine",
		596600000000,
		"elemental",
		"#00273B",
		"crystal",
		"Glass",
		"Hauled up from the very bottom of the sea.",
		{
			accent = "#8C9EA7",
			specialty = "power",
		}
	),
	m(
		"sunlessvoid",
		"Sunless Void",
		602600000000,
		"cosmic",
		"#140B17",
		"stone",
		"Slate",
		"Glows softly where no light reaches.",
		{
			accent = "#959197",
			specialty = "control",
		}
	),
	m(
		"brinestone",
		"Brinestone",
		608500000000,
		"stone",
		"#657A94",
		"stone",
		"Rock",
		"Built for pressure. Loves it, really.",
		{
			accent = "#BAC3CF",
			specialty = "luck",
		}
	),
	m(
		"deepdriftwood",
		"Deep Driftwood",
		614600000000,
		"wood",
		"#8D828D",
		"wood",
		"Wood",
		"Still damp, after all these years.",
		{
			accent = "#CCC7CC",
			specialty = "luck",
		}
	),
	m(
		"treasurechestbronze",
		"Treasure Chest Bronze",
		620700000000,
		"metal",
		"#8E691B",
		"metal",
		"Metal",
		"Came up slowly so it wouldn't get the bends.",
		{
			accent = "#CCBC98",
			specialty = "control",
		}
	),
	m(
		"deepdarkpearl",
		"Deepdark Pearl",
		626800000000,
		"gem",
		"#150B14",
		"stone",
		"Marble",
		"Hauled up from the very bottom of the sea.",
		{
			accent = "#969195",
			specialty = "power",
		}
	),
	m(
		"squidinksilk",
		"Squid Ink Silk",
		633000000000,
		"organic",
		"#2E2E61",
		"wood",
		"Fabric",
		"Glows softly where no light reaches.",
		{
			accent = "#A1A1B8",
			specialty = "luck",
		}
	),
	m(
		"pressuresteam",
		"Pressure Steam",
		639300000000,
		"elemental",
		"#7C7C7B",
		"crystal",
		"Glass",
		"Built for pressure. Loves it, really.",
		{
			accent = "#C4C4C4",
			specialty = "luck",
		}
	),
	m(
		"seaofstars",
		"Sea of Stars",
		645700000000,
		"cosmic",
		"#213262",
		"crystal",
		"Glass",
		"Still damp, after all these years.",
		{
			accent = "#9BA3B8",
			specialty = "power",
		}
	),
	m(
		"abyssalshale",
		"Abyssal Shale",
		652100000000,
		"stone",
		"#190625",
		"stone",
		"Slate",
		"Came up slowly so it wouldn't get the bends.",
		{
			accent = "#988F9D",
			specialty = "power",
		}
	),
	m(
		"barnacleplanks",
		"Barnacle Planks",
		658500000000,
		"wood",
		"#4E5763",
		"wood",
		"WoodPlanks",
		"Hauled up from the very bottom of the sea.",
		{
			accent = "#AFB3B9",
			specialty = "control",
		}
	),
	m(
		"pressuretitanium",
		"Pressure Titanium",
		665100000000,
		"metal",
		"#A09B9C",
		"metal",
		"Metal",
		"Glows softly where no light reaches.",
		{
			accent = "#D4D2D2",
			specialty = "power",
		}
	),
	m(
		"glowtidequartz",
		"Glowtide Quartz",
		671600000000,
		"gem",
		"#00CDBE",
		"crystal",
		"Glass",
		"Built for pressure. Loves it, really.",
		{
			accent = "#8CE8E2",
			specialty = "luck",
		}
	),
	m(
		"brinemoss",
		"Brine Moss",
		678300000000,
		"organic",
		"#348581",
		"wood",
		"LeafyGrass",
		"Still damp, after all these years.",
		{
			accent = "#A4C8C6",
			specialty = "control",
		}
	),
	m(
		"riptide",
		"Riptide",
		685000000000,
		"elemental",
		"#5997E4",
		"crystal",
		"Glass",
		"Came up slowly so it wouldn't get the bends.",
		{
			accent = "#B4D0F3",
			specialty = "control",
		}
	),
	m(
		"abyssmeteor",
		"Abyss Meteor",
		691800000000,
		"cosmic",
		"#27222B",
		"stone",
		"Rock",
		"Hauled up from the very bottom of the sea.",
		{
			accent = "#9E9CA0",
			specialty = "luck",
		}
	),
	m(
		"shipwreckcobble",
		"Shipwreck Cobble",
		698700000000,
		"stone",
		"#707946",
		"stone",
		"Cobblestone",
		"Glows softly where no light reaches.",
		{
			accent = "#BFC3AC",
			specialty = "control",
		}
	),
	m(
		"seacedar",
		"Sea Cedar",
		705600000000,
		"wood",
		"#409292",
		"wood",
		"Wood",
		"Built for pressure. Loves it, really.",
		{
			accent = "#A9CECE",
			specialty = "power",
		}
	),
	m(
		"brinesilver",
		"Brine Silver",
		712600000000,
		"metal",
		"#D3C9D5",
		"metal",
		"Metal",
		"Still damp, after all these years.",
		{
			accent = "#EBE7EC",
			specialty = "luck",
		}
	),
	m(
		"undertowtanzanite",
		"Undertow Tanzanite",
		719700000000,
		"gem",
		"#3F3DA0",
		"crystal",
		"Glass",
		"Came up slowly so it wouldn't get the bends.",
		{
			accent = "#A9A8D4",
			specialty = "control",
		}
	),
	m(
		"mastodonwool",
		"Mastodon Wool",
		726800000000,
		"organic",
		"#443B34",
		"wood",
		"Fabric",
		"Far too big to fit in your pocket.",
		{
			accent = "#ABA7A4",
			specialty = "power",
		}
	),
	m(
		"megatornado",
		"Mega Tornado",
		734000000000,
		"elemental",
		"#535B75",
		"crystal",
		"Glass",
		"Giants use it as a pebble.",
		{
			accent = "#B2B5C1",
			specialty = "power",
		}
	),
	m(
		"gasgiantglass",
		"Gas Giant Glass",
		741300000000,
		"cosmic",
		"#9C7A16",
		"crystal",
		"Glass",
		"Took a whole mountain to carry it here.",
		{
			accent = "#D2C396",
			specialty = "control",
		}
	),
	m(
		"giantstepgranite",
		"Giantstep Granite",
		748700000000,
		"stone",
		"#8E9C9E",
		"stone",
		"Granite",
		"Casts a shadow over three villages.",
		{
			accent = "#CCD2D3",
			specialty = "luck",
		}
	),
	m(
		"worldtreeoak",
		"Worldtree Oak",
		756100000000,
		"wood",
		"#563623",
		"wood",
		"Wood",
		"Measured in hills, not inches.",
		{
			accent = "#B3A59C",
			specialty = "luck",
		}
	),
	m(
		"colossusbronze",
		"Colossus Bronze",
		763600000000,
		"metal",
		"#98752B",
		"metal",
		"Metal",
		"Far too big to fit in your pocket.",
		{
			accent = "#D1C1A0",
			specialty = "control",
		}
	),
	m(
		"boulderdiamond",
		"Boulder Diamond",
		771200000000,
		"gem",
		"#D5E8FF",
		"crystal",
		"Glass",
		"Giants use it as a pebble.",
		{
			accent = "#ECF5FF",
			specialty = "power",
		}
	),
	m(
		"giantbeetlecarapace",
		"Giant Beetle Carapace",
		778800000000,
		"organic",
		"#3B9E4E",
		"wood",
		"SmoothPlastic",
		"Took a whole mountain to carry it here.",
		{
			accent = "#A7D3AF",
			specialty = "luck",
		}
	),
	m(
		"titanquakerock",
		"Titan Quake Rock",
		786500000000,
		"elemental",
		"#372314",
		"stone",
		"Rock",
		"Casts a shadow over three villages.",
		{
			accent = "#A59C95",
			specialty = "luck",
		}
	),
	m(
		"supermassiverock",
		"Supermassive Rock",
		794300000000,
		"cosmic",
		"#001A3D",
		"stone",
		"Rock",
		"Measured in hills, not inches.",
		{
			accent = "#8C98A8",
			specialty = "power",
		}
	),
	m(
		"colossusmarble",
		"Colossus Marble",
		802200000000,
		"stone",
		"#C5D5DC",
		"stone",
		"Marble",
		"Far too big to fit in your pocket.",
		{
			accent = "#E5ECEF",
			specialty = "power",
		}
	),
	m(
		"colossalsequoia",
		"Colossal Sequoia",
		810200000000,
		"wood",
		"#59291B",
		"wood",
		"Wood",
		"Giants use it as a pebble.",
		{
			accent = "#B49F98",
			specialty = "control",
		}
	),
	m(
		"titansteel",
		"Titansteel",
		818200000000,
		"metal",
		"#697C8A",
		"metal",
		"Metal",
		"Took a whole mountain to carry it here.",
		{
			accent = "#BCC4CA",
			specialty = "power",
		}
	),
	m(
		"giantemerald",
		"Giant Emerald",
		826300000000,
		"gem",
		"#1C9748",
		"crystal",
		"Glass",
		"Casts a shadow over three villages.",
		{
			accent = "#99D0AD",
			specialty = "luck",
		}
	),
	m(
		"titanmothwing",
		"Titan Moth Wing",
		834500000000,
		"organic",
		"#8B8C8E",
		"wood",
		"Fabric",
		"Measured in hills, not inches.",
		{
			accent = "#CBCBCC",
			specialty = "control",
		}
	),
	m(
		"colossalwave",
		"Colossal Wave",
		842800000000,
		"elemental",
		"#045475",
		"crystal",
		"Glass",
		"Far too big to fit in your pocket.",
		{
			accent = "#8EB2C1",
			specialty = "control",
		}
	),
	m(
		"redgiantember",
		"Red Giant Ember",
		851100000000,
		"cosmic",
		"#D92225",
		"crystal",
		"Glass",
		"Giants use it as a pebble.",
		{
			accent = "#EE9C9D",
			specialty = "luck",
		}
	),
	m(
		"mountainheartbasalt",
		"Mountainheart Basalt",
		859600000000,
		"stone",
		"#39373B",
		"stone",
		"Basalt",
		"Took a whole mountain to carry it here.",
		{
			accent = "#A6A5A7",
			specialty = "control",
		}
	),
	m(
		"titanredwood",
		"Titan Redwood",
		868100000000,
		"wood",
		"#823315",
		"wood",
		"Wood",
		"Casts a shadow over three villages.",
		{
			accent = "#C7A396",
			specialty = "power",
		}
	),
	m(
		"giantanviliron",
		"Giant Anvil Iron",
		876700000000,
		"metal",
		"#332425",
		"metal",
		"Metal",
		"Measured in hills, not inches.",
		{
			accent = "#A39C9D",
			specialty = "luck",
		}
	),
	m(
		"titanruby",
		"Titan Ruby",
		885400000000,
		"gem",
		"#C3153C",
		"crystal",
		"Glass",
		"Far too big to fit in your pocket.",
		{
			accent = "#E496A7",
			specialty = "control",
		}
	),
	m(
		"leviathanleather",
		"Leviathan Leather",
		894200000000,
		"organic",
		"#5E6473",
		"wood",
		"Leather",
		"Giants use it as a pebble.",
		{
			accent = "#B7B9C0",
			specialty = "power",
		}
	),
	m(
		"megafrost",
		"Megafrost",
		903100000000,
		"elemental",
		"#9FE0F9",
		"crystal",
		"Ice",
		"Took a whole mountain to carry it here.",
		{
			accent = "#D4F1FC",
			specialty = "power",
		}
	),
	m(
		"titanmoon",
		"Titan Moon",
		912000000000,
		"cosmic",
		"#8DA4AF",
		"stone",
		"Basalt",
		"Casts a shadow over three villages.",
		{
			accent = "#CCD6DB",
			specialty = "control",
		}
	),
	m(
		"titanicboulder",
		"Titanic Boulder",
		921100000000,
		"stone",
		"#9A979C",
		"stone",
		"Rock",
		"Measured in hills, not inches.",
		{
			accent = "#D2D0D2",
			specialty = "luck",
		}
	),
	m(
		"mammothpine",
		"Mammoth Pine",
		930200000000,
		"wood",
		"#324A44",
		"wood",
		"Wood",
		"Far too big to fit in your pocket.",
		{
			accent = "#A3AEAB",
			specialty = "luck",
		}
	),
	m(
		"juggernautplate",
		"Juggernaut Plate",
		939400000000,
		"metal",
		"#989697",
		"metal",
		"DiamondPlate",
		"Giants use it as a pebble.",
		{
			accent = "#D1D0D0",
			specialty = "control",
		}
	),
	m(
		"colossalsapphire",
		"Colossal Sapphire",
		948700000000,
		"gem",
		"#3E43B2",
		"crystal",
		"Glass",
		"Took a whole mountain to carry it here.",
		{
			accent = "#A8AADC",
			specialty = "power",
		}
	),
	m(
		"giantlilypad",
		"Giant Lily Pad",
		958100000000,
		"organic",
		"#687445",
		"wood",
		"LeafyGrass",
		"Casts a shadow over three villages.",
		{
			accent = "#BBC0AB",
			specialty = "luck",
		}
	),
	m(
		"supervolcano",
		"Supervolcano",
		967600000000,
		"elemental",
		"#C63411",
		"stone",
		"CrackedLava",
		"Measured in hills, not inches.",
		{
			accent = "#E5A494",
			specialty = "luck",
		}
	),
	m(
		"colossalcomet",
		"Colossal Comet",
		977200000000,
		"cosmic",
		"#A9BDEF",
		"crystal",
		"Ice",
		"Far too big to fit in your pocket.",
		{
			accent = "#D8E1F8",
			specialty = "power",
		}
	),
	m(
		"behemothslate",
		"Behemoth Slate",
		986900000000,
		"stone",
		"#5D627B",
		"stone",
		"Slate",
		"Giants use it as a pebble.",
		{
			accent = "#B6B8C4",
			specialty = "power",
		}
	),
	m(
		"bigboughelm",
		"Bigbough Elm",
		996700000000,
		"wood",
		"#687037",
		"wood",
		"Wood",
		"Took a whole mountain to carry it here.",
		{
			accent = "#BBBFA5",
			specialty = "control",
		}
	),
	m(
		"mammothgold",
		"Mammoth Gold",
		1007000000000,
		"metal",
		"#D2AA27",
		"metal",
		"Metal",
		"Casts a shadow over three villages.",
		{
			accent = "#EBD99E",
			specialty = "power",
		}
	),
	m(
		"mountainamethyst",
		"Mountain Amethyst",
		1017000000000,
		"gem",
		"#854FC1",
		"crystal",
		"Glass",
		"Measured in hills, not inches.",
		{
			accent = "#C8B0E3",
			specialty = "luck",
		}
	),
	m(
		"rocfeather",
		"Roc Feather",
		1027000000000,
		"organic",
		"#303C44",
		"wood",
		"Fabric",
		"Far too big to fit in your pocket.",
		{
			accent = "#A2A7AB",
			specialty = "control",
		}
	),
	m(
		"thundergiant",
		"Thunder Giant",
		1037000000000,
		"elemental",
		"#302E46",
		"stone",
		"Slate",
		"Giants use it as a pebble.",
		{
			accent = "#A2A1AC",
			specialty = "control",
		}
	),
	m(
		"megastar",
		"Megastar",
		1047000000000,
		"cosmic",
		"#FFDB45",
		"crystal",
		"Glass",
		"Took a whole mountain to carry it here.",
		{
			accent = "#FFEFAB",
			specialty = "luck",
		}
	),
	m(
		"megalithstone",
		"Megalith Stone",
		1058000000000,
		"stone",
		"#69738D",
		"stone",
		"Rock",
		"Casts a shadow over three villages.",
		{
			accent = "#BCC0CC",
			specialty = "control",
		}
	),
	m(
		"toweringteak",
		"Towering Teak",
		1068000000000,
		"wood",
		"#553423",
		"wood",
		"Wood",
		"Measured in hills, not inches.",
		{
			accent = "#B3A49C",
			specialty = "power",
		}
	),
	m(
		"megatonlead",
		"Megaton Lead",
		1079000000000,
		"metal",
		"#506876",
		"metal",
		"Metal",
		"Far too big to fit in your pocket.",
		{
			accent = "#B0BBC1",
			specialty = "luck",
		}
	),
	m(
		"megajade",
		"Megajade",
		1089000000000,
		"gem",
		"#3EA275",
		"crystal",
		"Glass",
		"Giants use it as a pebble.",
		{
			accent = "#A8D5C1",
			specialty = "control",
		}
	),
	m(
		"giantspidersilk",
		"Giant Spider Silk",
		1100000000000,
		"organic",
		"#BDBACE",
		"wood",
		"Fabric",
		"Took a whole mountain to carry it here.",
		{
			accent = "#E1E0E9",
			specialty = "power",
		}
	),
	m(
		"greatflood",
		"Great Flood",
		1111000000000,
		"elemental",
		"#529AE1",
		"crystal",
		"Glass",
		"Casts a shadow over three villages.",
		{
			accent = "#B1D2F2",
			specialty = "power",
		}
	),
	m(
		"galaxywall",
		"Galaxy Wall",
		1122000000000,
		"cosmic",
		"#2A1C70",
		"crystal",
		"Glass",
		"Measured in hills, not inches.",
		{
			accent = "#9F99BF",
			specialty = "control",
		}
	),
	m(
		"hugeshardlimestone",
		"Hugeshard Limestone",
		1133000000000,
		"stone",
		"#EDE2DF",
		"stone",
		"Limestone",
		"Far too big to fit in your pocket.",
		{
			accent = "#F7F2F1",
			specialty = "luck",
		}
	),
	m(
		"greatbeamplanks",
		"Greatbeam Planks",
		1144000000000,
		"wood",
		"#48281C",
		"wood",
		"WoodPlanks",
		"Giants use it as a pebble.",
		{
			accent = "#AD9E99",
			specialty = "luck",
		}
	),
	m(
		"hulkingbrass",
		"Hulking Brass",
		1156000000000,
		"metal",
		"#B79932",
		"metal",
		"Metal",
		"Took a whole mountain to carry it here.",
		{
			accent = "#DFD1A3",
			specialty = "control",
		}
	),
	m(
		"hugecitrine",
		"Huge Citrine",
		1167000000000,
		"gem",
		"#F8DD4B",
		"crystal",
		"Glass",
		"Casts a shadow over three villages.",
		{
			accent = "#FCF0AE",
			specialty = "power",
		}
	),
	m(
		"colossalleaf",
		"Colossal Leaf",
		1179000000000,
		"organic",
		"#1F5B43",
		"wood",
		"LeafyGrass",
		"Measured in hills, not inches.",
		{
			accent = "#9AB5AA",
			specialty = "luck",
		}
	),
	m(
		"livinglight",
		"Living Light",
		1190000000000,
		"elemental",
		"#FFEE6E",
		"crystal",
		"Neon",
		"Lights up any room it is dropped in.",
		{
			accent = "#FFF7BE",
			specialty = "luck",
		}
	),
	m(
		"lighthousestar",
		"Lighthouse Star",
		1202000000000,
		"cosmic",
		"#F0EAFF",
		"crystal",
		"Glass",
		"Glows even at the bottom of a bag.",
		{
			accent = "#F8F6FF",
			specialty = "power",
		}
	),
	m(
		"lighthousegranite",
		"Lighthouse Granite",
		1214000000000,
		"stone",
		"#CED4DD",
		"stone",
		"Granite",
		"Bring sunglasses. Seriously.",
		{
			accent = "#E9ECF0",
			specialty = "power",
		}
	),
	m(
		"lampwood",
		"Lampwood",
		1226000000000,
		"wood",
		"#EB9820",
		"wood",
		"Wood",
		"The moon borrows light from it.",
		{
			accent = "#F6D19B",
			specialty = "control",
		}
	),
	m(
		"lamplighterbrass",
		"Lamplighter Brass",
		1238000000000,
		"metal",
		"#BEA342",
		"metal",
		"Metal",
		"Never casts a shadow.",
		{
			accent = "#E2D6AA",
			specialty = "power",
		}
	),
	m(
		"prismdiamond",
		"Prism Diamond",
		1251000000000,
		"gem",
		"#F4EAFB",
		"crystal",
		"Glass",
		"Lights up any room it is dropped in.",
		{
			accent = "#FAF6FD",
			specialty = "luck",
		}
	),
	m(
		"fireflylantern",
		"Firefly Lantern",
		1263000000000,
		"organic",
		"#A4C839",
		"crystal",
		"Glass",
		"Glows even at the bottom of a bag.",
		{
			accent = "#D6E6A6",
			specialty = "control",
		}
	),
	m(
		"solarflame",
		"Solar Flame",
		1276000000000,
		"elemental",
		"#F67A23",
		"stone",
		"CrackedLava",
		"Bring sunglasses. Seriously.",
		{
			accent = "#FBC39C",
			specialty = "control",
		}
	),
	m(
		"quasarbeam",
		"Quasar Beam",
		1288000000000,
		"cosmic",
		"#3CDCEF",
		"crystal",
		"Neon",
		"The moon borrows light from it.",
		{
			accent = "#A7EFF8",
			specialty = "luck",
		}
	),
	m(
		"lanternlimestone",
		"Lantern Limestone",
		1301000000000,
		"stone",
		"#D5D8D1",
		"stone",
		"Limestone",
		"Never casts a shadow.",
		{
			accent = "#ECEDEA",
			specialty = "control",
		}
	),
	m(
		"beaconoak",
		"Beacon Oak",
		1314000000000,
		"wood",
		"#503E23",
		"wood",
		"Wood",
		"Lights up any room it is dropped in.",
		{
			accent = "#B0A89C",
			specialty = "power",
		}
	),
	m(
		"beacongold",
		"Beacon Gold",
		1327000000000,
		"metal",
		"#E5B11E",
		"metal",
		"Metal",
		"Glows even at the bottom of a bag.",
		{
			accent = "#F3DC9A",
			specialty = "luck",
		}
	),
	m(
		"radianttopaz",
		"Radiant Topaz",
		1340000000000,
		"gem",
		"#F6A819",
		"crystal",
		"Glass",
		"Bring sunglasses. Seriously.",
		{
			accent = "#FBD898",
			specialty = "control",
		}
	),
	m(
		"glowthreadsilk",
		"Glowthread Silk",
		1353000000000,
		"organic",
		"#8BD6A9",
		"wood",
		"Fabric",
		"The moon borrows light from it.",
		{
			accent = "#CBEDD8",
			specialty = "power",
		}
	),
	m(
		"prismray",
		"Prism Ray",
		1367000000000,
		"elemental",
		"#15BED8",
		"crystal",
		"Glass",
		"Never casts a shadow.",
		{
			accent = "#96E2ED",
			specialty = "power",
		}
	),
	m(
		"brightnova",
		"Bright Nova",
		1380000000000,
		"cosmic",
		"#FFDD4B",
		"crystal",
		"Glass",
		"Lights up any room it is dropped in.",
		{
			accent = "#FFF0AE",
			specialty = "control",
		}
	),
	m(
		"beaconbasalt",
		"Beacon Basalt",
		1394000000000,
		"stone",
		"#1B242F",
		"stone",
		"Basalt",
		"Glows even at the bottom of a bag.",
		{
			accent = "#989CA1",
			specialty = "luck",
		}
	),
	m(
		"glowbarkbirch",
		"Glowbark Birch",
		1408000000000,
		"wood",
		"#BFDADC",
		"wood",
		"Wood",
		"Bring sunglasses. Seriously.",
		{
			accent = "#E2EEEF",
			specialty = "luck",
		}
	),
	m(
		"shiningsilver",
		"Shining Silver",
		1422000000000,
		"metal",
		"#C1C3D1",
		"metal",
		"Metal",
		"The moon borrows light from it.",
		{
			accent = "#E3E4EA",
			specialty = "control",
		}
	),
	m(
		"glowstonequartz",
		"Glowstone Quartz",
		1436000000000,
		"gem",
		"#FFEB57",
		"crystal",
		"Glass",
		"Never casts a shadow.",
		{
			accent = "#FFF6B3",
			specialty = "power",
		}
	),
	m(
		"sunflowersilk",
		"Sunflower Silk",
		1450000000000,
		"organic",
		"#EEE260",
		"wood",
		"Fabric",
		"Lights up any room it is dropped in.",
		{
			accent = "#F7F2B7",
			specialty = "luck",
		}
	),
	m(
		"glowember",
		"Glow Ember",
		1465000000000,
		"elemental",
		"#EE6033",
		"stone",
		"CrackedLava",
		"Glows even at the bottom of a bag.",
		{
			accent = "#F7B7A3",
			specialty = "luck",
		}
	),
	m(
		"glowingnebula",
		"Glowing Nebula",
		1479000000000,
		"cosmic",
		"#C66EC8",
		"crystal",
		"Glass",
		"Bring sunglasses. Seriously.",
		{
			accent = "#E5BEE6",
			specialty = "power",
		}
	),
	m(
		"glowingmarble",
		"Glowing Marble",
		1494000000000,
		"stone",
		"#D0DADA",
		"stone",
		"Marble",
		"The moon borrows light from it.",
		{
			accent = "#EAEEEE",
			specialty = "power",
		}
	),
	m(
		"candlepine",
		"Candle Pine",
		1509000000000,
		"wood",
		"#2E4637",
		"wood",
		"Wood",
		"Never casts a shadow.",
		{
			accent = "#A1ACA5",
			specialty = "control",
		}
	),
	m(
		"gleamsteel",
		"Gleam Steel",
		1524000000000,
		"metal",
		"#5E7A93",
		"metal",
		"Metal",
		"Lights up any room it is dropped in.",
		{
			accent = "#B7C3CE",
			specialty = "power",
		}
	),
	m(
		"beaconruby",
		"Beacon Ruby",
		1539000000000,
		"gem",
		"#CC0347",
		"crystal",
		"Glass",
		"Glows even at the bottom of a bag.",
		{
			accent = "#E88EAC",
			specialty = "luck",
		}
	),
	m(
		"glowcapmoss",
		"Glowcap Moss",
		1554000000000,
		"organic",
		"#33CCBA",
		"wood",
		"LeafyGrass",
		"Bring sunglasses. Seriously.",
		{
			accent = "#A3E8E0",
			specialty = "control",
		}
	),
	m(
		"dawnfire",
		"Dawnfire",
		1569000000000,
		"elemental",
		"#FE3A3E",
		"stone",
		"CrackedLava",
		"The moon borrows light from it.",
		{
			accent = "#FFA6A8",
			specialty = "control",
		}
	),
	m(
		"sunrisemoon",
		"Sunrise Moon",
		1585000000000,
		"cosmic",
		"#D3C7CB",
		"stone",
		"Basalt",
		"Never casts a shadow.",
		{
			accent = "#EBE6E8",
			specialty = "luck",
		}
	),
	m(
		"shiningslate",
		"Shining Slate",
		1601000000000,
		"stone",
		"#4B7A99",
		"stone",
		"Slate",
		"Lights up any room it is dropped in.",
		{
			accent = "#AEC3D1",
			specialty = "control",
		}
	),
	m(
		"sunbeammaple",
		"Sunbeam Maple",
		1616000000000,
		"wood",
		"#C8531C",
		"wood",
		"Wood",
		"Glows even at the bottom of a bag.",
		{
			accent = "#E6B299",
			specialty = "power",
		}
	),
	m(
		"glintplatinum",
		"Glint Platinum",
		1633000000000,
		"metal",
		"#8D9D9B",
		"metal",
		"Metal",
		"Bring sunglasses. Seriously.",
		{
			accent = "#CCD3D2",
			specialty = "luck",
		}
	),
	m(
		"lanterncitrine",
		"Lantern Citrine",
		1649000000000,
		"gem",
		"#E8B52E",
		"crystal",
		"Glass",
		"The moon borrows light from it.",
		{
			accent = "#F5DEA1",
			specialty = "control",
		}
	),
	m(
		"lightbugwing",
		"Lightbug Wing",
		1665000000000,
		"organic",
		"#44C9E3",
		"crystal",
		"Glass",
		"Never casts a shadow.",
		{
			accent = "#ABE7F2",
			specialty = "power",
		}
	),
	m(
		"lightninglantern",
		"Lightning Lantern",
		1682000000000,
		"elemental",
		"#F4F471",
		"crystal",
		"Neon",
		"Lights up any room it is dropped in.",
		{
			accent = "#FAFABF",
			specialty = "power",
		}
	),
	m(
		"starbeacon",
		"Starbeacon",
		1698000000000,
		"cosmic",
		"#A8B9E8",
		"crystal",
		"Glass",
		"Glows even at the bottom of a bag.",
		{
			accent = "#D8E0F5",
			specialty = "control",
		}
	),
	m(
		"sunlitcobble",
		"Sunlit Cobble",
		1715000000000,
		"stone",
		"#B1832F",
		"stone",
		"Cobblestone",
		"Bring sunglasses. Seriously.",
		{
			accent = "#DCC7A1",
			specialty = "luck",
		}
	),
	m(
		"torchwood",
		"Torchwood",
		1732000000000,
		"wood",
		"#571D16",
		"wood",
		"Wood",
		"The moon borrows light from it.",
		{
			accent = "#B39996",
			specialty = "luck",
		}
	),
	m(
		"glowbronze",
		"Glow Bronze",
		1749000000000,
		"metal",
		"#886625",
		"metal",
		"Metal",
		"Never casts a shadow.",
		{
			accent = "#C9BA9D",
			specialty = "control",
		}
	),
	m(
		"shinesapphire",
		"Shine Sapphire",
		1767000000000,
		"gem",
		"#1C76C9",
		"crystal",
		"Glass",
		"Lights up any room it is dropped in.",
		{
			accent = "#99C1E7",
			specialty = "power",
		}
	),
	m(
		"moonmothsilk",
		"Moonmoth Silk",
		1784000000000,
		"organic",
		"#BDB1EE",
		"wood",
		"Fabric",
		"Glows even at the bottom of a bag.",
		{
			accent = "#E1DCF7",
			specialty = "luck",
		}
	),
	m(
		"sunlitdrizzle",
		"Sunlit Drizzle",
		1802000000000,
		"elemental",
		"#5CDFC6",
		"crystal",
		"Glass",
		"Bring sunglasses. Seriously.",
		{
			accent = "#B6F1E5",
			specialty = "luck",
		}
	),
	m(
		"lumencomet",
		"Lumen Comet",
		1820000000000,
		"cosmic",
		"#3DF4B2",
		"crystal",
		"Ice",
		"The moon borrows light from it.",
		{
			accent = "#A8FADC",
			specialty = "power",
		}
	),
	m(
		"brightquarryrock",
		"Bright Quarry Rock",
		1838000000000,
		"stone",
		"#A6A3B4",
		"stone",
		"Rock",
		"Never casts a shadow.",
		{
			accent = "#D7D6DD",
			specialty = "power",
		}
	),
	m(
		"shimmerelm",
		"Shimmer Elm",
		1856000000000,
		"wood",
		"#9DA888",
		"wood",
		"Wood",
		"Lights up any room it is dropped in.",
		{
			accent = "#D3D8C9",
			specialty = "control",
		}
	),
	m(
		"sunplateiron",
		"Sunplate Iron",
		1874000000000,
		"metal",
		"#31363D",
		"metal",
		"DiamondPlate",
		"Glows even at the bottom of a bag.",
		{
			accent = "#A2A5A8",
			specialty = "power",
		}
	),
	m(
		"gleamingperidot",
		"Gleaming Peridot",
		1893000000000,
		"gem",
		"#98D046",
		"crystal",
		"Glass",
		"Bring sunglasses. Seriously.",
		{
			accent = "#D1EAAC",
			specialty = "luck",
		}
	),
	m(
		"sunbathedleather",
		"Sunbathed Leather",
		1912000000000,
		"organic",
		"#4F3D24",
		"wood",
		"Leather",
		"The moon borrows light from it.",
		{
			accent = "#B0A89C",
			specialty = "control",
		}
	),
	m(
		"radiantfrost",
		"Radiant Frost",
		1931000000000,
		"elemental",
		"#C6D9EC",
		"crystal",
		"Ice",
		"Never casts a shadow.",
		{
			accent = "#E5EEF6",
			specialty = "control",
		}
	),
	m(
		"mirrormoon",
		"Mirror Moon",
		1950000000000,
		"cosmic",
		"#D8D5DF",
		"stone",
		"Basalt",
		"There are two of it. Possibly more.",
		{
			accent = "#EDECF1",
			specialty = "luck",
		}
	),
	m(
		"mirrormarble",
		"Mirror Marble",
		1969000000000,
		"stone",
		"#CBD7E1",
		"stone",
		"Marble",
		"Copies whatever hits it, politely.",
		{
			accent = "#E8EDF2",
			specialty = "control",
		}
	),
	m(
		"mirrorlakewillow",
		"Mirror Lake Willow",
		1989000000000,
		"wood",
		"#198F95",
		"wood",
		"Wood",
		"Left is right and right is left.",
		{
			accent = "#98CDCF",
			specialty = "power",
		}
	),
	m(
		"quicksilver",
		"Quicksilver",
		2008000000000,
		"metal",
		"#CFD7DC",
		"metal",
		"Metal",
		"Its twin is somewhere, waving.",
		{
			accent = "#E9EDEF",
			specialty = "luck",
		}
	),
	m(
		"lookingglassdiamond",
		"Looking Glass Diamond",
		2028000000000,
		"gem",
		"#D4E2EB",
		"crystal",
		"Glass",
		"Exactly the same on both sides.",
		{
			accent = "#ECF2F6",
			specialty = "control",
		}
	),
	m(
		"mirrormothsilk",
		"Mirror Moth Silk",
		2048000000000,
		"organic",
		"#8E8988",
		"wood",
		"Fabric",
		"There are two of it. Possibly more.",
		{
			accent = "#CCCAC9",
			specialty = "power",
		}
	),
	m(
		"mirrorice",
		"Mirror Ice",
		2069000000000,
		"elemental",
		"#93BAD0",
		"crystal",
		"Ice",
		"Copies whatever hits it, politely.",
		{
			accent = "#CEE0EA",
			specialty = "power",
		}
	),
	m(
		"twinsuns",
		"Twin Suns",
		2089000000000,
		"cosmic",
		"#FFE44D",
		"crystal",
		"Glass",
		"Left is right and right is left.",
		{
			accent = "#FFF3AF",
			specialty = "control",
		}
	),
	m(
		"twinpeakgranite",
		"Twin Peak Granite",
		2110000000000,
		"stone",
		"#8D8485",
		"stone",
		"Granite",
		"Its twin is somewhere, waving.",
		{
			accent = "#CCC8C8",
			specialty = "luck",
		}
	),
	m(
		"twinnedoak",
		"Twinned Oak",
		2131000000000,
		"wood",
		"#544322",
		"wood",
		"Wood",
		"Exactly the same on both sides.",
		{
			accent = "#B2AA9C",
			specialty = "luck",
		}
	),
	m(
		"mirrorsteel",
		"Mirror Steel",
		2152000000000,
		"metal",
		"#4E6173",
		"metal",
		"Metal",
		"There are two of it. Possibly more.",
		{
			accent = "#AFB8C0",
			specialty = "control",
		}
	),
	m(
		"twinsapphire",
		"Twin Sapphire",
		2173000000000,
		"gem",
		"#1A57CB",
		"crystal",
		"Glass",
		"Copies whatever hits it, politely.",
		{
			accent = "#98B3E8",
			specialty = "power",
		}
	),
	m(
		"twinleaf",
		"Twin Leaf",
		2195000000000,
		"organic",
		"#315330",
		"wood",
		"LeafyGrass",
		"Left is right and right is left.",
		{
			accent = "#A2B2A2",
			specialty = "luck",
		}
	),
	m(
		"twinflame",
		"Twin Flame",
		2217000000000,
		"elemental",
		"#FF8537",
		"stone",
		"CrackedLava",
		"Its twin is somewhere, waving.",
		{
			accent = "#FFC8A5",
			specialty = "luck",
		}
	),
	m(
		"binarypair",
		"Binary Pair",
		2239000000000,
		"cosmic",
		"#E6EDFF",
		"crystal",
		"Glass",
		"Exactly the same on both sides.",
		{
			accent = "#F4F7FF",
			specialty = "power",
		}
	),
	m(
		"reflectingslate",
		"Reflecting Slate",
		2261000000000,
		"stone",
		"#2B2741",
		"stone",
		"Slate",
		"There are two of it. Possibly more.",
		{
			accent = "#A09EAA",
			specialty = "power",
		}
	),
	m(
		"reflectionbirch",
		"Reflection Birch",
		2283000000000,
		"wood",
		"#CAE9F3",
		"wood",
		"Wood",
		"Copies whatever hits it, politely.",
		{
			accent = "#E7F5FA",
			specialty = "control",
		}
	),
	m(
		"twingold",
		"Twin Gold",
		2306000000000,
		"metal",
		"#D3A430",
		"metal",
		"Metal",
		"Left is right and right is left.",
		{
			accent = "#EBD6A2",
			specialty = "power",
		}
	),
	m(
		"mirroremerald",
		"Mirror Emerald",
		2329000000000,
		"gem",
		"#00A25C",
		"crystal",
		"Glass",
		"Its twin is somewhere, waving.",
		{
			accent = "#8CD5B6",
			specialty = "luck",
		}
	),
	m(
		"mirrorpondmoss",
		"Mirror Pond Moss",
		2352000000000,
		"organic",
		"#577949",
		"wood",
		"LeafyGrass",
		"Exactly the same on both sides.",
		{
			accent = "#B3C3AD",
			specialty = "control",
		}
	),
	m(
		"reflectedlightning",
		"Reflected Lightning",
		2375000000000,
		"elemental",
		"#EAE768",
		"crystal",
		"Neon",
		"There are two of it. Possibly more.",
		{
			accent = "#F6F4BB",
			specialty = "control",
		}
	),
	m(
		"reflectedgalaxy",
		"Reflected Galaxy",
		2399000000000,
		"cosmic",
		"#8F58F2",
		"crystal",
		"Glass",
		"Copies whatever hits it, politely.",
		{
			accent = "#CDB4F9",
			specialty = "luck",
		}
	),
	m(
		"lookalikerock",
		"Lookalike Rock",
		2423000000000,
		"stone",
		"#86807A",
		"stone",
		"Rock",
		"Left is right and right is left.",
		{
			accent = "#C9C6C3",
			specialty = "control",
		}
	),
	m(
		"mirrorframewalnut",
		"Mirror Frame Walnut",
		2447000000000,
		"wood",
		"#544239",
		"wood",
		"WoodPlanks",
		"Its twin is somewhere, waving.",
		{
			accent = "#B2AAA6",
			specialty = "power",
		}
	),
	m(
		"polishedchrome",
		"Polished Chrome",
		2471000000000,
		"metal",
		"#989FA4",
		"metal",
		"Metal",
		"Exactly the same on both sides.",
		{
			accent = "#D1D4D6",
			specialty = "luck",
		}
	),
	m(
		"reflectionopal",
		"Reflection Opal",
		2495000000000,
		"gem",
		"#85DDB6",
		"crystal",
		"Glass",
		"There are two of it. Possibly more.",
		{
			accent = "#C8F0DE",
			specialty = "control",
		}
	),
	m(
		"silveredfeather",
		"Silvered Feather",
		2520000000000,
		"organic",
		"#D7CCD0",
		"wood",
		"Fabric",
		"Copies whatever hits it, politely.",
		{
			accent = "#EDE8EA",
			specialty = "power",
		}
	),
	m(
		"stilllakewater",
		"Still Lake Water",
		2545000000000,
		"elemental",
		"#225277",
		"crystal",
		"Glass",
		"Left is right and right is left.",
		{
			accent = "#9CB1C2",
			specialty = "power",
		}
	),
	m(
		"parallelworldrock",
		"Parallel World Rock",
		2570000000000,
		"cosmic",
		"#4C5565",
		"stone",
		"Rock",
		"Its twin is somewhere, waving.",
		{
			accent = "#AEB3BA",
			specialty = "control",
		}
	),
	m(
		"doubledbasalt",
		"Doubled Basalt",
		2596000000000,
		"stone",
		"#3D3332",
		"stone",
		"Basalt",
		"Exactly the same on both sides.",
		{
			accent = "#A8A3A3",
			specialty = "luck",
		}
	),
	m(
		"doubletrunkpine",
		"Double Trunk Pine",
		2622000000000,
		"wood",
		"#073D30",
		"wood",
		"Wood",
		"There are two of it. Possibly more.",
		{
			accent = "#8FA8A2",
			specialty = "luck",
		}
	),
	m(
		"doppelbrass",
		"Doppel Brass",
		2648000000000,
		"metal",
		"#D1A43A",
		"metal",
		"Metal",
		"Copies whatever hits it, politely.",
		{
			accent = "#EAD6A6",
			specialty = "control",
		}
	),
	m(
		"doubleamethyst",
		"Double Amethyst",
		2674000000000,
		"gem",
		"#9159BB",
		"crystal",
		"Glass",
		"Left is right and right is left.",
		{
			accent = "#CEB4E0",
			specialty = "power",
		}
	),
	m(
		"lookalikeleather",
		"Lookalike Leather",
		2700000000000,
		"organic",
		"#4C2E27",
		"wood",
		"Leather",
		"Its twin is somewhere, waving.",
		{
			accent = "#AEA19E",
			specialty = "luck",
		}
	),
	m(
		"echowind",
		"Echo Wind",
		2727000000000,
		"elemental",
		"#CBCCD1",
		"crystal",
		"Glass",
		"Exactly the same on both sides.",
		{
			accent = "#E8E8EA",
			specialty = "luck",
		}
	),
	m(
		"echonebula",
		"Echo Nebula",
		2754000000000,
		"cosmic",
		"#64269D",
		"crystal",
		"Glass",
		"There are two of it. Possibly more.",
		{
			accent = "#B99DD3",
			specialty = "power",
		}
	),
	m(
		"echolimestone",
		"Echo Limestone",
		2782000000000,
		"stone",
		"#C9D3CE",
		"stone",
		"Limestone",
		"Copies whatever hits it, politely.",
		{
			accent = "#E7EBE9",
			specialty = "power",
		}
	),
	m(
		"flipsideelm",
		"Flipside Elm",
		2809000000000,
		"wood",
		"#798140",
		"wood",
		"Wood",
		"Left is right and right is left.",
		{
			accent = "#C3C6A9",
			specialty = "control",
		}
	),
	m(
		"inverseiron",
		"Inverse Iron",
		2837000000000,
		"metal",
		"#252928",
		"metal",
		"Metal",
		"Its twin is somewhere, waving.",
		{
			accent = "#9D9F9E",
			specialty = "power",
		}
	),
	m(
		"echogarnet",
		"Echo Garnet",
		2865000000000,
		"gem",
		"#49111A",
		"crystal",
		"Glass",
		"Exactly the same on both sides.",
		{
			accent = "#AD9498",
			specialty = "luck",
		}
	),
	m(
		"echoseed",
		"Echo Seed",
		2894000000000,
		"organic",
		"#8AB296",
		"stone",
		"Pebble",
		"There are two of it. Possibly more.",
		{
			accent = "#CADCD0",
			specialty = "control",
		}
	),
	m(
		"mirageheat",
		"Mirage Heat",
		2922000000000,
		"elemental",
		"#FEA920",
		"crystal",
		"Glass",
		"Copies whatever hits it, politely.",
		{
			accent = "#FFD89B",
			specialty = "control",
		}
	),
	m(
		"mirroruniverse",
		"Mirror Universe",
		2951000000000,
		"cosmic",
		"#2B287F",
		"crystal",
		"Glass",
		"Left is right and right is left.",
		{
			accent = "#A09EC5",
			specialty = "luck",
		}
	),
	m(
		"reversecobble",
		"Reverse Cobble",
		2980000000000,
		"stone",
		"#746E81",
		"stone",
		"Cobblestone",
		"Its twin is somewhere, waving.",
		{
			accent = "#C0BEC6",
			specialty = "control",
		}
	),
	m(
		"copycatcedar",
		"Copycat Cedar",
		3010000000000,
		"wood",
		"#472413",
		"wood",
		"Wood",
		"Exactly the same on both sides.",
		{
			accent = "#AC9C95",
			specialty = "power",
		}
	),
	m(
		"mirrorplate",
		"Mirrorplate",
		3040000000000,
		"metal",
		"#C6E2F1",
		"metal",
		"DiamondPlate",
		"There are two of it. Possibly more.",
		{
			accent = "#E5F2F9",
			specialty = "luck",
		}
	),
	m(
		"geminitopaz",
		"Gemini Topaz",
		3070000000000,
		"gem",
		"#F5B02B",
		"crystal",
		"Glass",
		"Copies whatever hits it, politely.",
		{
			accent = "#FBDBA0",
			specialty = "control",
		}
	),
	m(
		"doubledsilk",
		"Doubled Silk",
		3100000000000,
		"organic",
		"#C1AFF4",
		"wood",
		"Fabric",
		"Left is right and right is left.",
		{
			accent = "#E3DBFA",
			specialty = "power",
		}
	),
	m(
		"doublerainbow",
		"Double Rainbow",
		3131000000000,
		"elemental",
		"#60DEA5",
		"crystal",
		"Glass",
		"Its twin is somewhere, waving.",
		{
			accent = "#B7F0D6",
			specialty = "power",
		}
	),
	m(
		"antimattershard",
		"Antimatter Shard",
		3162000000000,
		"cosmic",
		"#BF2793",
		"crystal",
		"Glass",
		"Exactly the same on both sides.",
		{
			accent = "#E29ECE",
			specialty = "control",
		}
	),
	m(
		"eldergranite",
		"Eldergranite",
		3194000000000,
		"stone",
		"#8F95A2",
		"stone",
		"Granite",
		"Was already old when the mountains were young.",
		{
			accent = "#CDCFD5",
			specialty = "luck",
		}
	),
	m(
		"elderoak",
		"Elder Oak",
		3225000000000,
		"wood",
		"#654223",
		"wood",
		"Wood",
		"Wise, patient, and a little grumpy.",
		{
			accent = "#BAAA9C",
			specialty = "luck",
		}
	),
	m(
		"elderiron",
		"Elder Iron",
		3257000000000,
		"metal",
		"#383747",
		"metal",
		"CorrodedMetal",
		"Has outlived every hammer that hit it.",
		{
			accent = "#A5A5AC",
			specialty = "control",
		}
	),
	m(
		"elderemerald",
		"Elder Emerald",
		3290000000000,
		"gem",
		"#355942",
		"crystal",
		"Glass",
		"Remembers the first rain.",
		{
			accent = "#A4B4AA",
			specialty = "power",
		}
	),
	m(
		"eldermoss",
		"Elder Moss",
		3322000000000,
		"organic",
		"#57623B",
		"wood",
		"LeafyGrass",
		"Older than old. Then some.",
		{
			accent = "#B3B8A7",
			specialty = "luck",
		}
	),
	m(
		"elderflame",
		"Elder Flame",
		3355000000000,
		"elemental",
		"#F47025",
		"stone",
		"CrackedLava",
		"Was already old when the mountains were young.",
		{
			accent = "#FABF9D",
			specialty = "luck",
		}
	),
	m(
		"elderstar",
		"Elder Star",
		3388000000000,
		"cosmic",
		"#E0E7FC",
		"crystal",
		"Glass",
		"Wise, patient, and a little grumpy.",
		{
			accent = "#F1F4FE",
			specialty = "power",
		}
	),
	m(
		"ancientmonolith",
		"Ancient Monolith",
		3422000000000,
		"stone",
		"#313531",
		"stone",
		"Basalt",
		"Has outlived every hammer that hit it.",
		{
			accent = "#A2A4A2",
			specialty = "power",
		}
	),
	m(
		"methuselahpine",
		"Methuselah Pine",
		3456000000000,
		"wood",
		"#1C3424",
		"wood",
		"Wood",
		"Remembers the first rain.",
		{
			accent = "#99A49C",
			specialty = "control",
		}
	),
	m(
		"ancientbronze",
		"Ancient Bronze",
		3490000000000,
		"metal",
		"#886E23",
		"metal",
		"Metal",
		"Older than old. Then some.",
		{
			accent = "#C9BE9C",
			specialty = "power",
		}
	),
	m(
		"ancientsapphire",
		"Ancient Sapphire",
		3525000000000,
		"gem",
		"#00366B",
		"crystal",
		"Glass",
		"Was already old when the mountains were young.",
		{
			accent = "#8CA5BC",
			specialty = "luck",
		}
	),
	m(
		"ancientfern",
		"Ancient Fern",
		3560000000000,
		"organic",
		"#3A684F",
		"wood",
		"LeafyGrass",
		"Wise, patient, and a little grumpy.",
		{
			accent = "#A6BBB0",
			specialty = "control",
		}
	),
	m(
		"ancientglacier",
		"Ancient Glacier",
		3595000000000,
		"elemental",
		"#86D5E8",
		"crystal",
		"Glacier",
		"Has outlived every hammer that hit it.",
		{
			accent = "#C9ECF5",
			specialty = "control",
		}
	),
	m(
		"ancientmoon",
		"Ancient Moon",
		3631000000000,
		"cosmic",
		"#969FA0",
		"stone",
		"Basalt",
		"Remembers the first rain.",
		{
			accent = "#D0D4D4",
			specialty = "luck",
		}
	),
	m(
		"wiseoldboulder",
		"Wise Old Boulder",
		3667000000000,
		"stone",
		"#797880",
		"stone",
		"Rock",
		"Older than old. Then some.",
		{
			accent = "#C3C2C6",
			specialty = "control",
		}
	),
	m(
		"ancientyew",
		"Ancient Yew",
		3703000000000,
		"wood",
		"#385C47",
		"wood",
		"Wood",
		"Was already old when the mountains were young.",
		{
			accent = "#A5B6AC",
			specialty = "power",
		}
	),
	m(
		"oldhoardgold",
		"Old Hoard Gold",
		3740000000000,
		"metal",
		"#E0BA38",
		"metal",
		"Metal",
		"Wise, patient, and a little grumpy.",
		{
			accent = "#F1E0A5",
			specialty = "luck",
		}
	),
	m(
		"heirloomruby",
		"Heirloom Ruby",
		3777000000000,
		"gem",
		"#B72246",
		"crystal",
		"Glass",
		"Has outlived every hammer that hit it.",
		{
			accent = "#DF9CAC",
			specialty = "control",
		}
	),
	m(
		"oldowlfeather",
		"Old Owl Feather",
		3814000000000,
		"organic",
		"#2D2114",
		"wood",
		"Fabric",
		"Remembers the first rain.",
		{
			accent = "#A09B95",
			specialty = "power",
		}
	),
	m(
		"oldstorm",
		"Old Storm",
		3852000000000,
		"elemental",
		"#515F73",
		"stone",
		"Slate",
		"Older than old. Then some.",
		{
			accent = "#B1B7C0",
			specialty = "power",
		}
	),
	m(
		"oldestcomet",
		"Oldest Comet",
		3890000000000,
		"cosmic",
		"#9EBAF7",
		"crystal",
		"Ice",
		"Was already old when the mountains were young.",
		{
			accent = "#D3E0FB",
			specialty = "control",
		}
	),
	m(
		"fossilbedslate",
		"Fossil Bed Slate",
		3929000000000,
		"stone",
		"#4A4C53",
		"stone",
		"Slate",
		"Wise, patient, and a little grumpy.",
		{
			accent = "#AEAEB2",
			specialty = "luck",
		}
	),
	m(
		"greybeardwillow",
		"Greybeard Willow",
		3968000000000,
		"wood",
		"#858788",
		"wood",
		"Wood",
		"Has outlived every hammer that hit it.",
		{
			accent = "#C8C9C9",
			specialty = "luck",
		}
	),
	m(
		"patinabrass",
		"Patina Brass",
		4007000000000,
		"metal",
		"#0A9C71",
		"metal",
		"CorrodedMetal",
		"Remembers the first rain.",
		{
			accent = "#91D2BF",
			specialty = "control",
		}
	),
	m(
		"oldglowopal",
		"Oldglow Opal",
		4047000000000,
		"gem",
		"#6ACBA9",
		"crystal",
		"Glass",
		"Older than old. Then some.",
		{
			accent = "#BCE8D8",
			specialty = "power",
		}
	),
	m(
		"heirloomtapestry",
		"Heirloom Tapestry",
		4087000000000,
		"organic",
		"#461221",
		"wood",
		"Fabric",
		"Was already old when the mountains were young.",
		{
			accent = "#AC949B",
			specialty = "luck",
		}
	),
	m(
		"primevalmagma",
		"Primeval Magma",
		4128000000000,
		"elemental",
		"#90270A",
		"stone",
		"CrackedLava",
		"Wise, patient, and a little grumpy.",
		{
			accent = "#CD9E91",
			specialty = "luck",
		}
	),
	m(
		"eldernebula",
		"Elder Nebula",
		4169000000000,
		"cosmic",
		"#4F1642",
		"crystal",
		"Glass",
		"Has outlived every hammer that hit it.",
		{
			accent = "#B096AA",
			specialty = "power",
		}
	),
	m(
		"oldworldmarble",
		"Old World Marble",
		4210000000000,
		"stone",
		"#D0E3EE",
		"stone",
		"Marble",
		"Remembers the first rain.",
		{
			accent = "#EAF2F7",
			specialty = "power",
		}
	),
	m(
		"oldgrowthcedar",
		"Old Growth Cedar",
		4252000000000,
		"wood",
		"#69371E",
		"wood",
		"Wood",
		"Older than old. Then some.",
		{
			accent = "#BCA59A",
			specialty = "control",
		}
	),
	m(
		"heirloomsilver",
		"Heirloom Silver",
		4294000000000,
		"metal",
		"#CBD5E3",
		"metal",
		"Metal",
		"Was already old when the mountains were young.",
		{
			accent = "#E8ECF2",
			specialty = "power",
		}
	),
	m(
		"relicamethyst",
		"Relic Amethyst",
		4337000000000,
		"gem",
		"#4C2B5E",
		"crystal",
		"Glass",
		"Wise, patient, and a little grumpy.",
		{
			accent = "#AEA0B7",
			specialty = "luck",
		}
	),
	m(
		"fossilleaf",
		"Fossil Leaf",
		4380000000000,
		"organic",
		"#8AA082",
		"stone",
		"Slate",
		"Has outlived every hammer that hit it.",
		{
			accent = "#CAD4C7",
			specialty = "control",
		}
	),
	m(
		"agedlightning",
		"Aged Lightning",
		4423000000000,
		"elemental",
		"#E1D84F",
		"crystal",
		"Neon",
		"Remembers the first rain.",
		{
			accent = "#F2EDB0",
			specialty = "control",
		}
	),
	m(
		"fossilstarrock",
		"Fossil Star Rock",
		4467000000000,
		"cosmic",
		"#575667",
		"stone",
		"Rock",
		"Older than old. Then some.",
		{
			accent = "#B3B3BB",
			specialty = "luck",
		}
	),
	m(
		"runeelderstone",
		"Rune Elder Stone",
		4511000000000,
		"stone",
		"#576571",
		"stone",
		"Rock",
		"Was already old when the mountains were young.",
		{
			accent = "#B3BABF",
			specialty = "control",
		}
	),
	m(
		"patriarchredwood",
		"Patriarch Redwood",
		4556000000000,
		"wood",
		"#792C17",
		"wood",
		"Wood",
		"Wise, patient, and a little grumpy.",
		{
			accent = "#C3A097",
			specialty = "power",
		}
	),
	m(
		"relicsteel",
		"Relic Steel",
		4601000000000,
		"metal",
		"#677081",
		"metal",
		"Metal",
		"Has outlived every hammer that hit it.",
		{
			accent = "#BBBFC6",
			specialty = "luck",
		}
	),
	m(
		"sagejade",
		"Sage Jade",
		4647000000000,
		"gem",
		"#7E9C86",
		"crystal",
		"Glass",
		"Remembers the first rain.",
		{
			accent = "#C5D2C9",
			specialty = "control",
		}
	),
	m(
		"venerableleather",
		"Venerable Leather",
		4693000000000,
		"organic",
		"#4D2D28",
		"wood",
		"Leather",
		"Older than old. Then some.",
		{
			accent = "#AFA09E",
			specialty = "power",
		}
	),
	m(
		"elderwind",
		"Elder Wind",
		4739000000000,
		"elemental",
		"#94B196",
		"crystal",
		"Glass",
		"Was already old when the mountains were young.",
		{
			accent = "#CFDCD0",
			specialty = "power",
		}
	),
	m(
		"ancientvoid",
		"Ancient Void",
		4786000000000,
		"cosmic",
		"#16151B",
		"stone",
		"Slate",
		"Wise, patient, and a little grumpy.",
		{
			accent = "#969698",
			specialty = "control",
		}
	),
	m(
		"grandmothercobble",
		"Grandmother Cobble",
		4834000000000,
		"stone",
		"#97AC8A",
		"stone",
		"Cobblestone",
		"Has outlived every hammer that hit it.",
		{
			accent = "#D0DACA",
			specialty = "luck",
		}
	),
	m(
		"wiseelm",
		"Wise Elm",
		4882000000000,
		"wood",
		"#666930",
		"wood",
		"Wood",
		"Remembers the first rain.",
		{
			accent = "#BABCA2",
			specialty = "luck",
		}
	),
	m(
		"grandsiretin",
		"Grandsire Tin",
		4930000000000,
		"metal",
		"#80959A",
		"metal",
		"Foil",
		"Older than old. Then some.",
		{
			accent = "#C6CFD2",
			specialty = "control",
		}
	),
	m(
		"wisdomtopaz",
		"Wisdom Topaz",
		4979000000000,
		"gem",
		"#AA8631",
		"crystal",
		"Glass",
		"Was already old when the mountains were young.",
		{
			accent = "#D9C9A2",
			specialty = "power",
		}
	),
	m(
		"oldshepherdwool",
		"Old Shepherd Wool",
		5028000000000,
		"organic",
		"#868982",
		"wood",
		"Fabric",
		"Wise, patient, and a little grumpy.",
		{
			accent = "#C9CAC7",
			specialty = "luck",
		}
	),
	m(
		"oldrain",
		"Old Rain",
		5078000000000,
		"elemental",
		"#777F9B",
		"crystal",
		"Glass",
		"Has outlived every hammer that hit it.",
		{
			accent = "#C2C5D2",
			specialty = "luck",
		}
	),
	m(
		"greydwarfstar",
		"Grey Dwarf Star",
		5129000000000,
		"cosmic",
		"#9C9BAA",
		"crystal",
		"Glass",
		"Remembers the first rain.",
		{
			accent = "#D2D2D9",
			specialty = "power",
		}
	),
	m(
		"lichenelderrock",
		"Lichen Elder Rock",
		5179000000000,
		"stone",
		"#737E4B",
		"stone",
		"Rock",
		"Older than old. Then some.",
		{
			accent = "#C0C5AE",
			specialty = "power",
		}
	),
	m(
		"seedofforests",
		"Seed of Forests",
		5231000000000,
		"wood",
		"#325832",
		"wood",
		"Wood",
		"Here before anything else was.",
		{
			accent = "#A3B4A3",
			specialty = "control",
		}
	),
	m(
		"originiron",
		"Origin Iron",
		5283000000000,
		"metal",
		"#383542",
		"metal",
		"Metal",
		"The first of its kind, and it knows it.",
		{
			accent = "#A5A4AA",
			specialty = "power",
		}
	),
	m(
		"origindiamond",
		"Origin Diamond",
		5335000000000,
		"gem",
		"#DDD7EC",
		"crystal",
		"Glass",
		"Made on the morning of the first day.",
		{
			accent = "#F0EDF6",
			specialty = "luck",
		}
	),
	m(
		"firstsoupjelly",
		"First Soup Jelly",
		5388000000000,
		"organic",
		"#34D2BB",
		"crystal",
		"Glass",
		"Still has that new-world smell.",
		{
			accent = "#A4EBE0",
			specialty = "control",
		}
	),
	m(
		"sparkofcreation",
		"Spark of Creation",
		5441000000000,
		"elemental",
		"#F7EA5B",
		"crystal",
		"Neon",
		"Where all the other materials came from.",
		{
			accent = "#FBF6B5",
			specialty = "control",
		}
	),
	m(
		"bigbangdust",
		"Big Bang Dust",
		5495000000000,
		"cosmic",
		"#F2EAFF",
		"stone",
		"Sand",
		"Here before anything else was.",
		{
			accent = "#F9F6FF",
			specialty = "luck",
		}
	),
	m(
		"origingranite",
		"Origin Granite",
		5550000000000,
		"stone",
		"#9590A1",
		"stone",
		"Granite",
		"The first of its kind, and it knows it.",
		{
			accent = "#CFCDD5",
			specialty = "control",
		}
	),
	m(
		"firstroot",
		"Firstroot",
		5605000000000,
		"wood",
		"#4B2C1E",
		"wood",
		"Wood",
		"Made on the morning of the first day.",
		{
			accent = "#AEA09A",
			specialty = "power",
		}
	),
	m(
		"dawnbronze",
		"Dawn Bronze",
		5661000000000,
		"metal",
		"#806C1F",
		"metal",
		"Metal",
		"Still has that new-world smell.",
		{
			accent = "#C6BD9A",
			specialty = "luck",
		}
	),
	m(
		"dawnruby",
		"Dawn Ruby",
		5717000000000,
		"gem",
		"#D3272D",
		"crystal",
		"Glass",
		"Where all the other materials came from.",
		{
			accent = "#EB9EA0",
			specialty = "control",
		}
	),
	m(
		"dawnfeather",
		"Dawn Feather",
		5773000000000,
		"organic",
		"#FDEA58",
		"wood",
		"Fabric",
		"Here before anything else was.",
		{
			accent = "#FEF6B4",
			specialty = "power",
		}
	),
	m(
		"dawnwind",
		"Dawn Wind",
		5831000000000,
		"elemental",
		"#BCD7E8",
		"crystal",
		"Glass",
		"The first of its kind, and it knows it.",
		{
			accent = "#E1EDF5",
			specialty = "power",
		}
	),
	m(
		"earliestgalaxy",
		"Earliest Galaxy",
		5888000000000,
		"cosmic",
		"#5B43D1",
		"crystal",
		"Glass",
		"Made on the morning of the first day.",
		{
			accent = "#B5AAEA",
			specialty = "control",
		}
	),
	m(
		"dayonebedrock",
		"Day One Bedrock",
		5947000000000,
		"stone",
		"#2D2E33",
		"stone",
		"Basalt",
		"Still has that new-world smell.",
		{
			accent = "#A0A1A3",
			specialty = "luck",
		}
	),
	m(
		"originoak",
		"Origin Oak",
		6006000000000,
		"wood",
		"#6D4B30",
		"wood",
		"Wood",
		"Where all the other materials came from.",
		{
			accent = "#BDAEA2",
			specialty = "luck",
		}
	),
	m(
		"creationgold",
		"Creation Gold",
		6065000000000,
		"metal",
		"#CE9E0A",
		"metal",
		"Metal",
		"Here before anything else was.",
		{
			accent = "#E9D391",
			specialty = "control",
		}
	),
	m(
		"creationemerald",
		"Creation Emerald",
		6126000000000,
		"gem",
		"#00B673",
		"crystal",
		"Glass",
		"The first of its kind, and it knows it.",
		{
			accent = "#8CDEC0",
			specialty = "power",
		}
	),
	m(
		"firstleaf",
		"First Leaf",
		6186000000000,
		"organic",
		"#AEE84A",
		"wood",
		"LeafyGrass",
		"Made on the morning of the first day.",
		{
			accent = "#DBF5AE",
			specialty = "luck",
		}
	),
	m(
		"originice",
		"Origin Ice",
		6248000000000,
		"elemental",
		"#B0D3F2",
		"crystal",
		"Ice",
		"Still has that new-world smell.",
		{
			accent = "#DBEBF9",
			specialty = "luck",
		}
	),
	m(
		"cradlenebula",
		"Cradle Nebula",
		6310000000000,
		"cosmic",
		"#5235A0",
		"crystal",
		"Glass",
		"Where all the other materials came from.",
		{
			accent = "#B1A4D4",
			specialty = "power",
		}
	),
	m(
		"dawnstoneslate",
		"Dawnstone Slate",
		6372000000000,
		"stone",
		"#5A7F93",
		"stone",
		"Slate",
		"Here before anything else was.",
		{
			accent = "#B5C5CE",
			specialty = "power",
		}
	),
	m(
		"dawnsapling",
		"Dawn Sapling",
		6435000000000,
		"wood",
		"#A9CE38",
		"wood",
		"Wood",
		"The first of its kind, and it knows it.",
		{
			accent = "#D8E9A5",
			specialty = "control",
		}
	),
	m(
		"primaloresteel",
		"Primal Ore Steel",
		6499000000000,
		"metal",
		"#646C83",
		"metal",
		"Metal",
		"Made on the morning of the first day.",
		{
			accent = "#B9BDC7",
			specialty = "power",
		}
	),
	m(
		"genesissapphire",
		"Genesis Sapphire",
		6564000000000,
		"gem",
		"#5A80CB",
		"crystal",
		"Glass",
		"Still has that new-world smell.",
		{
			accent = "#B5C6E8",
			specialty = "luck",
		}
	),
	m(
		"genesismoss",
		"Genesis Moss",
		6629000000000,
		"organic",
		"#5C7035",
		"wood",
		"LeafyGrass",
		"Where all the other materials came from.",
		{
			accent = "#B6BFA4",
			specialty = "control",
		}
	),
	m(
		"primalrain",
		"Primal Rain",
		6694000000000,
		"elemental",
		"#5989D5",
		"crystal",
		"Glass",
		"Here before anything else was.",
		{
			accent = "#B4CAEC",
			specialty = "control",
		}
	),
	m(
		"originstar",
		"Origin Star",
		6761000000000,
		"cosmic",
		"#F6CA24",
		"crystal",
		"Glass",
		"The first of its kind, and it knows it.",
		{
			accent = "#FBE79C",
			specialty = "luck",
		}
	),
	m(
		"cradlemarble",
		"Cradle Marble",
		6828000000000,
		"stone",
		"#D8E7E4",
		"stone",
		"Marble",
		"Made on the morning of the first day.",
		{
			accent = "#EDF4F3",
			specialty = "control",
		}
	),
	m(
		"cradlewood",
		"Cradlewood",
		6896000000000,
		"wood",
		"#5E3B2E",
		"wood",
		"WoodPlanks",
		"Still has that new-world smell.",
		{
			accent = "#B7A7A1",
			specialty = "power",
		}
	),
	m(
		"cradlesilver",
		"Cradle Silver",
		6964000000000,
		"metal",
		"#C0C7D2",
		"metal",
		"Metal",
		"Where all the other materials came from.",
		{
			accent = "#E3E6EB",
			specialty = "luck",
		}
	),
	m(
		"firstlightopal",
		"First Light Opal",
		7033000000000,
		"gem",
		"#AAEBC8",
		"crystal",
		"Glass",
		"Here before anything else was.",
		{
			accent = "#D9F6E6",
			specialty = "control",
		}
	),
	m(
		"originsilk",
		"Origin Silk",
		7103000000000,
		"organic",
		"#B08CCD",
		"wood",
		"Fabric",
		"The first of its kind, and it knows it.",
		{
			accent = "#DBCBE8",
			specialty = "power",
		}
	),
	m(
		"creationmagma",
		"Creation Magma",
		7173000000000,
		"elemental",
		"#C00F0F",
		"stone",
		"CrackedLava",
		"Made on the morning of the first day.",
		{
			accent = "#E39393",
			specialty = "power",
		}
	),
	m(
		"newbornmoon",
		"Newborn Moon",
		7244000000000,
		"cosmic",
		"#ECE6F5",
		"stone",
		"Basalt",
		"Still has that new-world smell.",
		{
			accent = "#F6F4FB",
			specialty = "control",
		}
	),
	m(
		"genesiscobble",
		"Genesis Cobble",
		7316000000000,
		"stone",
		"#5D6476",
		"stone",
		"Cobblestone",
		"Where all the other materials came from.",
		{
			accent = "#B6B9C1",
			specialty = "luck",
		}
	),
	m(
		"sproutingcedar",
		"Sprouting Cedar",
		7389000000000,
		"wood",
		"#5B2F21",
		"wood",
		"Wood",
		"Here before anything else was.",
		{
			accent = "#B5A19B",
			specialty = "luck",
		}
	),
	m(
		"genesisbrass",
		"Genesis Brass",
		7462000000000,
		"metal",
		"#B2850B",
		"metal",
		"Metal",
		"The first of its kind, and it knows it.",
		{
			accent = "#DCC891",
			specialty = "control",
		}
	),
	m(
		"seedgarnet",
		"Seed Garnet",
		7536000000000,
		"gem",
		"#511725",
		"crystal",
		"Glass",
		"Made on the morning of the first day.",
		{
			accent = "#B1979D",
			specialty = "power",
		}
	),
	m(
		"newgrowthfern",
		"New Growth Fern",
		7611000000000,
		"organic",
		"#3CB05D",
		"wood",
		"LeafyGrass",
		"Still has that new-world smell.",
		{
			accent = "#A7DBB6",
			specialty = "luck",
		}
	),
	m(
		"genesisstorm",
		"Genesis Storm",
		7686000000000,
		"elemental",
		"#515267",
		"stone",
		"Slate",
		"Where all the other materials came from.",
		{
			accent = "#B1B1BB",
			specialty = "luck",
		}
	),
	m(
		"dawncomet",
		"Dawn Comet",
		7762000000000,
		"cosmic",
		"#9BBEFE",
		"crystal",
		"Ice",
		"Here before anything else was.",
		{
			accent = "#D2E2FF",
			specialty = "power",
		}
	),
	m(
		"birthplacerock",
		"Birthplace Rock",
		7839000000000,
		"stone",
		"#779F83",
		"stone",
		"Rock",
		"The first of its kind, and it knows it.",
		{
			accent = "#C2D4C7",
			specialty = "power",
		}
	),
	m(
		"genesispine",
		"Genesis Pine",
		7917000000000,
		"wood",
		"#10321D",
		"wood",
		"Wood",
		"Made on the morning of the first day.",
		{
			accent = "#93A399",
			specialty = "control",
		}
	),
	m(
		"startertin",
		"Starter Tin",
		7996000000000,
		"metal",
		"#9DA3AB",
		"metal",
		"Foil",
		"Still has that new-world smell.",
		{
			accent = "#D3D6D9",
			specialty = "power",
		}
	),
	m(
		"cradleamethyst",
		"Cradle Amethyst",
		8075000000000,
		"gem",
		"#5A4AD8",
		"crystal",
		"Glass",
		"Where all the other materials came from.",
		{
			accent = "#B5AEED",
			specialty = "luck",
		}
	),
	m(
		"beginnerwool",
		"Beginner Wool",
		8155000000000,
		"organic",
		"#969F98",
		"wood",
		"Fabric",
		"Here before anything else was.",
		{
			accent = "#D0D4D1",
			specialty = "control",
		}
	),
	m(
		"newbornember",
		"Newborn Ember",
		8236000000000,
		"elemental",
		"#EB5D30",
		"stone",
		"CrackedLava",
		"The first of its kind, and it knows it.",
		{
			accent = "#F6B6A2",
			specialty = "control",
		}
	),
	m(
		"genesisvoid",
		"Genesis Void",
		8318000000000,
		"cosmic",
		"#1E1A1E",
		"stone",
		"Slate",
		"Made on the morning of the first day.",
		{
			accent = "#9A989A",
			specialty = "luck",
		}
	),
	m(
		"foundationlimestone",
		"Foundation Limestone",
		8400000000000,
		"stone",
		"#E0D9D3",
		"stone",
		"Limestone",
		"Still has that new-world smell.",
		{
			accent = "#F1EEEB",
			specialty = "control",
		}
	),
	m(
		"beginningbirch",
		"Beginning Birch",
		8483000000000,
		"wood",
		"#C5EAFE",
		"wood",
		"Wood",
		"Where all the other materials came from.",
		{
			accent = "#E5F6FF",
			specialty = "power",
		}
	),
	m(
		"worldforgedsteel",
		"Worldforged Steel",
		8568000000000,
		"metal",
		"#587395",
		"metal",
		"Metal",
		"Hammered into shape on the anvil of worlds.",
		{
			accent = "#B4C0CF",
			specialty = "luck",
		}
	),
	m(
		"forgefireruby",
		"Forgefire Ruby",
		8653000000000,
		"gem",
		"#DC205A",
		"crystal",
		"Glass",
		"Quenched in a whole ocean.",
		{
			accent = "#EF9BB5",
			specialty = "control",
		}
	),
	m(
		"apronleather",
		"Apron Leather",
		8738000000000,
		"organic",
		"#381F16",
		"wood",
		"Leather",
		"Still warm from the first forge.",
		{
			accent = "#A59A96",
			specialty = "power",
		}
	),
	m(
		"forgeflame",
		"Forge Flame",
		8825000000000,
		"elemental",
		"#FF7B1C",
		"stone",
		"CrackedLava",
		"Shaped by a hammer the size of a moon.",
		{
			accent = "#FFC499",
			specialty = "power",
		}
	),
	m(
		"planetanvil",
		"Planet Anvil",
		8913000000000,
		"cosmic",
		"#403434",
		"stone",
		"Basalt",
		"Rings like a bell when struck.",
		{
			accent = "#A9A4A4",
			specialty = "control",
		}
	),
	m(
		"anvilstone",
		"Anvil Stone",
		9001000000000,
		"stone",
		"#2B2F2F",
		"stone",
		"Basalt",
		"Hammered into shape on the anvil of worlds.",
		{
			accent = "#A0A1A1",
			specialty = "luck",
		}
	),
	m(
		"bellowsoak",
		"Bellows Oak",
		9090000000000,
		"wood",
		"#554324",
		"wood",
		"Wood",
		"Quenched in a whole ocean.",
		{
			accent = "#B3AA9C",
			specialty = "luck",
		}
	),
	m(
		"anviliron",
		"Anvil Iron",
		9180000000000,
		"metal",
		"#2B242E",
		"metal",
		"Metal",
		"Still warm from the first forge.",
		{
			accent = "#A09CA1",
			specialty = "control",
		}
	),
	m(
		"quenchsapphire",
		"Quench Sapphire",
		9271000000000,
		"gem",
		"#243FA1",
		"crystal",
		"Glass",
		"Shaped by a hammer the size of a moon.",
		{
			accent = "#9CA9D5",
			specialty = "power",
		}
	),
	m(
		"bellowsleather",
		"Bellows Leather",
		9363000000000,
		"organic",
		"#4E2F2A",
		"wood",
		"Leather",
		"Rings like a bell when struck.",
		{
			accent = "#AFA19F",
			specialty = "luck",
		}
	),
	m(
		"quenchsteam",
		"Quench Steam",
		9456000000000,
		"elemental",
		"#C7D7DE",
		"crystal",
		"Glass",
		"Hammered into shape on the anvil of worlds.",
		{
			accent = "#E6EDF0",
			specialty = "luck",
		}
	),
	m(
		"starcrucible",
		"Star Crucible",
		9550000000000,
		"cosmic",
		"#FFE54D",
		"crystal",
		"Glass",
		"Quenched in a whole ocean.",
		{
			accent = "#FFF3AF",
			specialty = "power",
		}
	),
	m(
		"whetstone",
		"Whetstone",
		9645000000000,
		"stone",
		"#3E5258",
		"stone",
		"Slate",
		"Still warm from the first forge.",
		{
			accent = "#A8B1B4",
			specialty = "power",
		}
	),
	m(
		"hammerhaftash",
		"Hammer Haft Ash",
		9740000000000,
		"wood",
		"#9A949B",
		"wood",
		"Wood",
		"Shaped by a hammer the size of a moon.",
		{
			accent = "#D2CFD2",
			specialty = "control",
		}
	),
	m(
		"bellowsbrass",
		"Bellows Brass",
		9837000000000,
		"metal",
		"#B99828",
		"metal",
		"Metal",
		"Rings like a bell when struck.",
		{
			accent = "#E0D19E",
			specialty = "power",
		}
	),
	m(
		"anvildiamond",
		"Anvil Diamond",
		9934000000000,
		"gem",
		"#DEE7FF",
		"crystal",
		"Glass",
		"Hammered into shape on the anvil of worlds.",
		{
			accent = "#F0F4FF",
			specialty = "luck",
		}
	),
	m(
		"smithglovecanvas",
		"Smith Glove Canvas",
		10030000000000,
		"organic",
		"#78868C",
		"wood",
		"Fabric",
		"Quenched in a whole ocean.",
		{
			accent = "#C2C9CB",
			specialty = "control",
		}
	),
	m(
		"whiteheat",
		"White Heat",
		10130000000000,
		"elemental",
		"#FFEE6D",
		"crystal",
		"Neon",
		"Still warm from the first forge.",
		{
			accent = "#FFF7BD",
			specialty = "control",
		}
	),
	m(
		"worldore",
		"World Ore",
		10230000000000,
		"cosmic",
		"#395267",
		"stone",
		"Rock",
		"Shaped by a hammer the size of a moon.",
		{
			accent = "#A6B1BB",
			specialty = "luck",
		}
	),
	m(
		"grindstone",
		"Grindstone",
		10330000000000,
		"stone",
		"#A1A4B2",
		"stone",
		"Granite",
		"Rings like a bell when struck.",
		{
			accent = "#D5D6DC",
			specialty = "control",
		}
	),
	m(
		"tongshandlehickory",
		"Tongs Handle Hickory",
		10440000000000,
		"wood",
		"#593E28",
		"wood",
		"Wood",
		"Hammered into shape on the anvil of worlds.",
		{
			accent = "#B4A89E",
			specialty = "power",
		}
	),
	m(
		"quenchbronze",
		"Quench Bronze",
		10540000000000,
		"metal",
		"#865F13",
		"metal",
		"Metal",
		"Quenched in a whole ocean.",
		{
			accent = "#C9B795",
			specialty = "luck",
		}
	),
	m(
		"smithyemerald",
		"Smithy Emerald",
		10640000000000,
		"gem",
		"#3CB763",
		"crystal",
		"Glass",
		"Still warm from the first forge.",
		{
			accent = "#A7DFB9",
			specialty = "control",
		}
	),
	m(
		"forgesootmoss",
		"Forge Soot Moss",
		10750000000000,
		"organic",
		"#1B2425",
		"wood",
		"LeafyGrass",
		"Shaped by a hammer the size of a moon.",
		{
			accent = "#989C9D",
			specialty = "power",
		}
	),
	m(
		"bellowswind",
		"Bellows Wind",
		10860000000000,
		"elemental",
		"#90BBE9",
		"crystal",
		"Glass",
		"Rings like a bell when struck.",
		{
			accent = "#CDE0F5",
			specialty = "power",
		}
	),
	m(
		"mooningot",
		"Moon Ingot",
		10960000000000,
		"cosmic",
		"#9CA5A3",
		"metal",
		"Metal",
		"Hammered into shape on the anvil of worlds.",
		{
			accent = "#D2D6D6",
			specialty = "control",
		}
	),
	m(
		"forgehearthbrick",
		"Forge Hearth Brick",
		11070000000000,
		"stone",
		"#8D3723",
		"stone",
		"Brick",
		"Quenched in a whole ocean.",
		{
			accent = "#CCA59C",
			specialty = "luck",
		}
	),
	m(
		"charcoalpine",
		"Charcoal Pine",
		11180000000000,
		"wood",
		"#192933",
		"wood",
		"Wood",
		"Still warm from the first forge.",
		{
			accent = "#989FA3",
			specialty = "luck",
		}
	),
	m(
		"temperedgold",
		"Tempered Gold",
		11290000000000,
		"metal",
		"#CAA421",
		"metal",
		"Metal",
		"Shaped by a hammer the size of a moon.",
		{
			accent = "#E7D69B",
			specialty = "control",
		}
	),
	m(
		"hearthgarnet",
		"Hearth Garnet",
		11410000000000,
		"gem",
		"#9E1D34",
		"crystal",
		"Glass",
		"Rings like a bell when struck.",
		{
			accent = "#D399A4",
			specialty = "power",
		}
	),
	m(
		"quenchoilsilk",
		"Quench Oil Silk",
		11520000000000,
		"organic",
		"#121028",
		"wood",
		"Fabric",
		"Hammered into shape on the anvil of worlds.",
		{
			accent = "#94939E",
			specialty = "luck",
		}
	),
	m(
		"moltencore",
		"Molten Core",
		11630000000000,
		"elemental",
		"#C12605",
		"stone",
		"CrackedLava",
		"Quenched in a whole ocean.",
		{
			accent = "#E39D8E",
			specialty = "luck",
		}
	),
	m(
		"forgeworldrock",
		"Forgeworld Rock",
		11750000000000,
		"cosmic",
		"#7A3514",
		"stone",
		"Rock",
		"Still warm from the first forge.",
		{
			accent = "#C3A495",
			specialty = "power",
		}
	),
	m(
		"cruciblerock",
		"Crucible Rock",
		11870000000000,
		"stone",
		"#605E6F",
		"stone",
		"Rock",
		"Shaped by a hammer the size of a moon.",
		{
			accent = "#B7B7BE",
			specialty = "power",
		}
	),
	m(
		"smithyplanks",
		"Smithy Planks",
		11980000000000,
		"wood",
		"#4C260F",
		"wood",
		"WoodPlanks",
		"Rings like a bell when struck.",
		{
			accent = "#AE9D93",
			specialty = "control",
		}
	),
	m(
		"hammeredsilver",
		"Hammered Silver",
		12100000000000,
		"metal",
		"#C7C3D5",
		"metal",
		"Metal",
		"Hammered into shape on the anvil of worlds.",
		{
			accent = "#E6E4EC",
			specialty = "power",
		}
	),
	m(
		"temperedtopaz",
		"Tempered Topaz",
		12220000000000,
		"gem",
		"#DB931B",
		"crystal",
		"Glass",
		"Quenched in a whole ocean.",
		{
			accent = "#EFCE98",
			specialty = "luck",
		}
	),
	m(
		"hearthwool",
		"Hearth Wool",
		12340000000000,
		"organic",
		"#47091F",
		"wood",
		"Fabric",
		"Still warm from the first forge.",
		{
			accent = "#AC909A",
			specialty = "control",
		}
	),
	m(
		"sparkshower",
		"Spark Shower",
		12470000000000,
		"elemental",
		"#E59722",
		"crystal",
		"Neon",
		"Shaped by a hammer the size of a moon.",
		{
			accent = "#F3D09C",
			specialty = "control",
		}
	),
	m(
		"cometslag",
		"Comet Slag",
		12590000000000,
		"cosmic",
		"#9BB5E8",
		"crystal",
		"Ice",
		"Rings like a bell when struck.",
		{
			accent = "#D2DEF5",
			specialty = "luck",
		}
	),
	m(
		"quenchpoolmarble",
		"Quench Pool Marble",
		12710000000000,
		"stone",
		"#D8E1E6",
		"stone",
		"Marble",
		"Hammered into shape on the anvil of worlds.",
		{
			accent = "#EDF2F4",
			specialty = "control",
		}
	),
	m(
		"forgedoorelm",
		"Forge Door Elm",
		12840000000000,
		"wood",
		"#4F362C",
		"wood",
		"WoodPlanks",
		"Quenched in a whole ocean.",
		{
			accent = "#B0A5A0",
			specialty = "power",
		}
	),
	m(
		"cruciblealloy",
		"Crucible Alloy",
		12970000000000,
		"metal",
		"#9C9CA7",
		"metal",
		"Metal",
		"Still warm from the first forge.",
		{
			accent = "#D2D2D7",
			specialty = "luck",
		}
	),
	m(
		"slagonyx",
		"Slag Onyx",
		13100000000000,
		"gem",
		"#1A1616",
		"crystal",
		"Glass",
		"Shaped by a hammer the size of a moon.",
		{
			accent = "#989696",
			specialty = "control",
		}
	),
	m(
		"coalfern",
		"Coal Fern",
		13230000000000,
		"organic",
		"#254B29",
		"wood",
		"LeafyGrass",
		"Rings like a bell when struck.",
		{
			accent = "#9DAE9F",
			specialty = "power",
		}
	),
	m(
		"cinderash",
		"Cinder Ash",
		13360000000000,
		"elemental",
		"#7F7880",
		"stone",
		"Ground",
		"Hammered into shape on the anvil of worlds.",
		{
			accent = "#C5C2C6",
			specialty = "power",
		}
	),
	m(
		"galaxyhearth",
		"Galaxy Hearth",
		13490000000000,
		"cosmic",
		"#6640C2",
		"crystal",
		"Glass",
		"Quenched in a whole ocean.",
		{
			accent = "#BAA9E4",
			specialty = "control",
		}
	),
	m(
		"slagcobble",
		"Slag Cobble",
		13620000000000,
		"stone",
		"#807988",
		"stone",
		"Cobblestone",
		"Still warm from the first forge.",
		{
			accent = "#C6C3C9",
			specialty = "luck",
		}
	),
	m(
		"quenchbarrelcedar",
		"Quench Barrel Cedar",
		13760000000000,
		"wood",
		"#6E2E1C",
		"wood",
		"Wood",
		"Shaped by a hammer the size of a moon.",
		{
			accent = "#BEA199",
			specialty = "luck",
		}
	),
	m(
		"rivetplate",
		"Rivet Plate",
		13890000000000,
		"metal",
		"#586677",
		"metal",
		"DiamondPlate",
		"Rings like a bell when struck.",
		{
			accent = "#B4BAC2",
			specialty = "control",
		}
	),
	m(
		"starforgeddiamond",
		"Starforged Diamond",
		14030000000000,
		"gem",
		"#D7EAFF",
		"crystal",
		"Glass",
		"Forged in the heart of a dying star.",
		{
			accent = "#EDF6FF",
			specialty = "power",
		}
	),
	m(
		"starmothsilk",
		"Starmoth Silk",
		14170000000000,
		"organic",
		"#B8A3F6",
		"wood",
		"Fabric",
		"Hums the note a star sings.",
		{
			accent = "#DFD6FB",
			specialty = "luck",
		}
	),
	m(
		"solargale",
		"Solar Gale",
		14310000000000,
		"elemental",
		"#F4BD19",
		"crystal",
		"Glass",
		"Cooled in the space between galaxies.",
		{
			accent = "#FAE198",
			specialty = "luck",
		}
	),
	m(
		"neutronstar",
		"Neutron Star",
		14450000000000,
		"cosmic",
		"#AFBEC5",
		"metal",
		"Metal",
		"Pressed by gravity, polished by light.",
		{
			accent = "#DBE2E5",
			specialty = "power",
		}
	),
	m(
		"neutrongranite",
		"Neutron Granite",
		14600000000000,
		"stone",
		"#A3A0AF",
		"stone",
		"Granite",
		"Bright enough to read by at night.",
		{
			accent = "#D6D4DB",
			specialty = "power",
		}
	),
	m(
		"starbarkoak",
		"Starbark Oak",
		14740000000000,
		"wood",
		"#744E32",
		"wood",
		"Wood",
		"Forged in the heart of a dying star.",
		{
			accent = "#C0AFA3",
			specialty = "control",
		}
	),
	m(
		"starforgedsteel",
		"Starforged Steel",
		14890000000000,
		"metal",
		"#C5F2FA",
		"metal",
		"Metal",
		"Hums the note a star sings.",
		{
			accent = "#E5F9FD",
			specialty = "power",
		}
	),
	m(
		"supernovaruby",
		"Supernova Ruby",
		15040000000000,
		"gem",
		"#F23A2E",
		"crystal",
		"Glass",
		"Cooled in the space between galaxies.",
		{
			accent = "#F9A6A1",
			specialty = "luck",
		}
	),
	m(
		"sunbirdfeather",
		"Sunbird Feather",
		15190000000000,
		"organic",
		"#F07737",
		"wood",
		"Fabric",
		"Pressed by gravity, polished by light.",
		{
			accent = "#F8C2A5",
			specialty = "control",
		}
	),
	m(
		"stellarflame",
		"Stellar Flame",
		15340000000000,
		"elemental",
		"#EE6D00",
		"stone",
		"CrackedLava",
		"Bright enough to read by at night.",
		{
			accent = "#F7BD8C",
			specialty = "control",
		}
	),
	m(
		"pulsarcore",
		"Pulsar Core",
		15490000000000,
		"cosmic",
		"#53D0E5",
		"crystal",
		"Glass",
		"Forged in the heart of a dying star.",
		{
			accent = "#B2EAF3",
			specialty = "luck",
		}
	),
	m(
		"meteoricbasalt",
		"Meteoric Basalt",
		15640000000000,
		"stone",
		"#3D3C45",
		"stone",
		"Basalt",
		"Hums the note a star sings.",
		{
			accent = "#A8A7AB",
			specialty = "control",
		}
	),
	m(
		"sunforgedcedar",
		"Sunforged Cedar",
		15800000000000,
		"wood",
		"#462C11",
		"wood",
		"Wood",
		"Cooled in the space between galaxies.",
		{
			accent = "#ACA094",
			specialty = "power",
		}
	),
	m(
		"neutroniron",
		"Neutron Iron",
		15950000000000,
		"metal",
		"#313938",
		"metal",
		"Metal",
		"Pressed by gravity, polished by light.",
		{
			accent = "#A2A6A5",
			specialty = "luck",
		}
	),
	m(
		"pulsarsapphire",
		"Pulsar Sapphire",
		16110000000000,
		"gem",
		"#368AD1",
		"crystal",
		"Glass",
		"Bright enough to read by at night.",
		{
			accent = "#A5CAEA",
			specialty = "control",
		}
	),
	m(
		"cosmicmoss",
		"Cosmic Moss",
		16270000000000,
		"organic",
		"#0C1F80",
		"wood",
		"LeafyGrass",
		"Forged in the heart of a dying star.",
		{
			accent = "#929AC6",
			specialty = "power",
		}
	),
	m(
		"plasmaarc",
		"Plasma Arc",
		16430000000000,
		"elemental",
		"#B91FA0",
		"crystal",
		"Neon",
		"Hums the note a star sings.",
		{
			accent = "#E09AD4",
			specialty = "power",
		}
	),
	m(
		"supernovashard",
		"Supernova Shard",
		16600000000000,
		"cosmic",
		"#D174CF",
		"crystal",
		"Glass",
		"Cooled in the space between galaxies.",
		{
			accent = "#EAC0E9",
			specialty = "control",
		}
	),
	m(
		"pulsarslate",
		"Pulsar Slate",
		16760000000000,
		"stone",
		"#5A617A",
		"stone",
		"Slate",
		"Pressed by gravity, polished by light.",
		{
			accent = "#B5B8C3",
			specialty = "luck",
		}
	),
	m(
		"quasarpine",
		"Quasar Pine",
		16930000000000,
		"wood",
		"#274835",
		"wood",
		"Wood",
		"Bright enough to read by at night.",
		{
			accent = "#9EADA4",
			specialty = "luck",
		}
	),
	m(
		"supernovagold",
		"Supernova Gold",
		17090000000000,
		"metal",
		"#D5B02A",
		"metal",
		"Metal",
		"Forged in the heart of a dying star.",
		{
			accent = "#ECDB9F",
			specialty = "control",
		}
	),
	m(
		"neutronemerald",
		"Neutron Emerald",
		17260000000000,
		"gem",
		"#009856",
		"crystal",
		"Glass",
		"Hums the note a star sings.",
		{
			accent = "#8CD1B3",
			specialty = "power",
		}
	),
	m(
		"starleaf",
		"Starleaf",
		17440000000000,
		"organic",
		"#008086",
		"wood",
		"LeafyGrass",
		"Cooled in the space between galaxies.",
		{
			accent = "#8CC6C9",
			specialty = "luck",
		}
	),
	m(
		"starfrost",
		"Starfrost",
		17610000000000,
		"elemental",
		"#A1CFE2",
		"crystal",
		"Ice",
		"Pressed by gravity, polished by light.",
		{
			accent = "#D5E9F2",
			specialty = "luck",
		}
	),
	m(
		"reddwarf",
		"Red Dwarf",
		17780000000000,
		"cosmic",
		"#BC3142",
		"crystal",
		"Glass",
		"Bright enough to read by at night.",
		{
			accent = "#E1A2AA",
			specialty = "power",
		}
	),
	m(
		"supernovamarble",
		"Supernova Marble",
		17960000000000,
		"stone",
		"#F5EBF5",
		"stone",
		"Marble",
		"Forged in the heart of a dying star.",
		{
			accent = "#FBF6FB",
			specialty = "power",
		}
	),
	m(
		"moonlitwalnut",
		"Moonlit Walnut",
		18140000000000,
		"wood",
		"#4D2C1D",
		"wood",
		"Wood",
		"Hums the note a star sings.",
		{
			accent = "#AFA099",
			specialty = "control",
		}
	),
	m(
		"pulsarsilver",
		"Pulsar Silver",
		18320000000000,
		"metal",
		"#B1BABA",
		"metal",
		"Metal",
		"Cooled in the space between galaxies.",
		{
			accent = "#DCE0E0",
			specialty = "power",
		}
	),
	m(
		"solartopaz",
		"Solar Topaz",
		18500000000000,
		"gem",
		"#F29A21",
		"crystal",
		"Glass",
		"Pressed by gravity, polished by light.",
		{
			accent = "#F9D29B",
			specialty = "luck",
		}
	),
	m(
		"solarwool",
		"Solar Wool",
		18680000000000,
		"organic",
		"#E5D755",
		"wood",
		"Fabric",
		"Bright enough to read by at night.",
		{
			accent = "#F3EDB3",
			specialty = "control",
		}
	),
	m(
		"flarefire",
		"Flare Fire",
		18870000000000,
		"elemental",
		"#F83340",
		"stone",
		"CrackedLava",
		"Forged in the heart of a dying star.",
		{
			accent = "#FCA3A9",
			specialty = "control",
		}
	),
	m(
		"whitedwarfshard",
		"White Dwarf Shard",
		19050000000000,
		"cosmic",
		"#CCDAEF",
		"crystal",
		"Glass",
		"Hums the note a star sings.",
		{
			accent = "#E8EEF8",
			specialty = "luck",
		}
	),
	m(
		"solarstone",
		"Solarstone",
		19240000000000,
		"stone",
		"#AA872C",
		"stone",
		"Rock",
		"Cooled in the space between galaxies.",
		{
			accent = "#D9C9A0",
			specialty = "control",
		}
	),
	m(
		"novamaple",
		"Nova Maple",
		19430000000000,
		"wood",
		"#A70031",
		"wood",
		"Wood",
		"Pressed by gravity, polished by light.",
		{
			accent = "#D78CA2",
			specialty = "power",
		}
	),
	m(
		"solarbronze",
		"Solar Bronze",
		19630000000000,
		"metal",
		"#87671C",
		"metal",
		"Metal",
		"Bright enough to read by at night.",
		{
			accent = "#C9BB99",
			specialty = "luck",
		}
	),
	m(
		"nebulaamethyst",
		"Nebula Amethyst",
		19820000000000,
		"gem",
		"#9454C6",
		"crystal",
		"Glass",
		"Forged in the heart of a dying star.",
		{
			accent = "#CFB2E5",
			specialty = "control",
		}
	),
	m(
		"novafern",
		"Nova Fern",
		20020000000000,
		"organic",
		"#B3E359",
		"wood",
		"LeafyGrass",
		"Hums the note a star sings.",
		{
			accent = "#DDF2B4",
			specialty = "power",
		}
	),
	m(
		"cosmicstorm",
		"Cosmic Storm",
		20220000000000,
		"elemental",
		"#6B667A",
		"stone",
		"Slate",
		"Cooled in the space between galaxies.",
		{
			accent = "#BCBAC3",
			specialty = "power",
		}
	),
	m(
		"starforgenebula",
		"Starforge Nebula",
		20420000000000,
		"cosmic",
		"#803BA7",
		"crystal",
		"Glass",
		"Pressed by gravity, polished by light.",
		{
			accent = "#C6A7D7",
			specialty = "control",
		}
	),
	m(
		"stardustlimestone",
		"Stardust Limestone",
		20620000000000,
		"stone",
		"#F7EBE8",
		"stone",
		"Limestone",
		"Bright enough to read by at night.",
		{
			accent = "#FBF6F5",
			specialty = "luck",
		}
	),
	m(
		"stellarbirch",
		"Stellar Birch",
		20820000000000,
		"wood",
		"#E6E7ED",
		"wood",
		"Wood",
		"Forged in the heart of a dying star.",
		{
			accent = "#F4F4F7",
			specialty = "luck",
		}
	),
	m(
		"skyfalliron",
		"Skyfall Iron",
		21030000000000,
		"metal",
		"#55656A",
		"metal",
		"Metal",
		"Hums the note a star sings.",
		{
			accent = "#B3BABC",
			specialty = "control",
		}
	),
	m(
		"quasaropal",
		"Quasar Opal",
		21240000000000,
		"gem",
		"#21DBD1",
		"crystal",
		"Glass",
		"Cooled in the space between galaxies.",
		{
			accent = "#9BEFEA",
			specialty = "power",
		}
	),
	m(
		"comettailsilk",
		"Comet Tail Silk",
		21450000000000,
		"organic",
		"#BEDAFF",
		"wood",
		"Fabric",
		"Pressed by gravity, polished by light.",
		{
			accent = "#E2EEFF",
			specialty = "luck",
		}
	),
	m(
		"ionrain",
		"Ion Rain",
		21660000000000,
		"elemental",
		"#65D2E2",
		"crystal",
		"Glass",
		"Bright enough to read by at night.",
		{
			accent = "#BAEBF2",
			specialty = "luck",
		}
	),
	m(
		"magnetarcore",
		"Magnetar Core",
		21880000000000,
		"cosmic",
		"#8B51E6",
		"crystal",
		"Glass",
		"Forged in the heart of a dying star.",
		{
			accent = "#CBB1F4",
			specialty = "power",
		}
	),
	m(
		"cometrockcobble",
		"Cometrock Cobble",
		22090000000000,
		"stone",
		"#565460",
		"stone",
		"Cobblestone",
		"Hums the note a star sings.",
		{
			accent = "#B3B2B7",
			specialty = "power",
		}
	),
	m(
		"orbitwoodplanks",
		"Orbitwood Planks",
		22310000000000,
		"wood",
		"#402518",
		"wood",
		"WoodPlanks",
		"Cooled in the space between galaxies.",
		{
			accent = "#A99D97",
			specialty = "control",
		}
	),
	m(
		"plasmabrass",
		"Plasma Brass",
		22530000000000,
		"metal",
		"#A08919",
		"metal",
		"Metal",
		"Pressed by gravity, polished by light.",
		{
			accent = "#D4CA98",
			specialty = "power",
		}
	),
	m(
		"starheartgarnet",
		"Starheart Garnet",
		22760000000000,
		"gem",
		"#4D0F27",
		"crystal",
		"Glass",
		"Bright enough to read by at night.",
		{
			accent = "#AF939E",
			specialty = "luck",
		}
	),
	m(
		"shadowmothsilk",
		"Shadow Moth Silk",
		22980000000000,
		"organic",
		"#373A48",
		"wood",
		"Fabric",
		"Only turns up when the sun goes dark.",
		{
			accent = "#A5A6AD",
			specialty = "control",
		}
	),
	m(
		"coronafire",
		"Corona Fire",
		23210000000000,
		"elemental",
		"#EEC424",
		"stone",
		"CrackedLava",
		"Wears a ring of fire like a crown.",
		{
			accent = "#F7E49C",
			specialty = "control",
		}
	),
	m(
		"blacksun",
		"Black Sun",
		23440000000000,
		"cosmic",
		"#16141D",
		"crystal",
		"Glass",
		"Half light, half shadow, all trouble.",
		{
			accent = "#969599",
			specialty = "luck",
		}
	),
	m(
		"umbrabasalt",
		"Umbra Basalt",
		23670000000000,
		"stone",
		"#170A0D",
		"stone",
		"Basalt",
		"Swallows light and asks for more.",
		{
			accent = "#979192",
			specialty = "control",
		}
	),
	m(
		"shadowbarkoak",
		"Shadowbark Oak",
		23910000000000,
		"wood",
		"#2C2122",
		"wood",
		"Wood",
		"Blinks once every few hundred years.",
		{
			accent = "#A09B9C",
			specialty = "power",
		}
	),
	m(
		"coronagold",
		"Corona Gold",
		24150000000000,
		"metal",
		"#EEBD37",
		"metal",
		"Metal",
		"Only turns up when the sun goes dark.",
		{
			accent = "#F7E1A5",
			specialty = "luck",
		}
	),
	m(
		"coronatopaz",
		"Corona Topaz",
		24390000000000,
		"gem",
		"#ED9E32",
		"crystal",
		"Glass",
		"Wears a ring of fire like a crown.",
		{
			accent = "#F7D3A3",
			specialty = "control",
		}
	),
	m(
		"ravenfeather",
		"Raven Feather",
		24630000000000,
		"organic",
		"#211835",
		"wood",
		"Fabric",
		"Half light, half shadow, all trouble.",
		{
			accent = "#9B97A4",
			specialty = "power",
		}
	),
	m(
		"shadowflame",
		"Shadow Flame",
		24870000000000,
		"elemental",
		"#8343CB",
		"stone",
		"CrackedLava",
		"Swallows light and asks for more.",
		{
			accent = "#C7AAE8",
			specialty = "power",
		}
	),
	m(
		"coronaring",
		"Corona Ring",
		25120000000000,
		"cosmic",
		"#E4D44D",
		"crystal",
		"Glass",
		"Blinks once every few hundred years.",
		{
			accent = "#F3ECAF",
			specialty = "control",
		}
	),
	m(
		"penumbraslate",
		"Penumbra Slate",
		25370000000000,
		"stone",
		"#1E1F3B",
		"stone",
		"Slate",
		"Only turns up when the sun goes dark.",
		{
			accent = "#9A9AA7",
			specialty = "luck",
		}
	),
	m(
		"umbrapine",
		"Umbra Pine",
		25620000000000,
		"wood",
		"#073426",
		"wood",
		"Wood",
		"Wears a ring of fire like a crown.",
		{
			accent = "#8FA49D",
			specialty = "luck",
		}
	),
	m(
		"umbralsteel",
		"Umbral Steel",
		25870000000000,
		"metal",
		"#3C4C66",
		"metal",
		"Metal",
		"Half light, half shadow, all trouble.",
		{
			accent = "#A7AEBA",
			specialty = "control",
		}
	),
	m(
		"umbraonyx",
		"Umbra Onyx",
		26130000000000,
		"gem",
		"#0B1926",
		"crystal",
		"Glass",
		"Swallows light and asks for more.",
		{
			accent = "#91989D",
			specialty = "power",
		}
	),
	m(
		"nightbloommoss",
		"Nightbloom Moss",
		26390000000000,
		"organic",
		"#623268",
		"wood",
		"LeafyGrass",
		"Blinks once every few hundred years.",
		{
			accent = "#B8A3BB",
			specialty = "luck",
		}
	),
	m(
		"eclipsewind",
		"Eclipse Wind",
		26650000000000,
		"elemental",
		"#5D5B73",
		"crystal",
		"Glass",
		"Only turns up when the sun goes dark.",
		{
			accent = "#B6B5C0",
			specialty = "luck",
		}
	),
	m(
		"crescentmoon",
		"Crescent Moon",
		26920000000000,
		"cosmic",
		"#C3C7D8",
		"stone",
		"Basalt",
		"Wears a ring of fire like a crown.",
		{
			accent = "#E4E6ED",
			specialty = "power",
		}
	),
	m(
		"totalitygranite",
		"Totality Granite",
		27180000000000,
		"stone",
		"#2E3332",
		"stone",
		"Granite",
		"Half light, half shadow, all trouble.",
		{
			accent = "#A1A3A3",
			specialty = "power",
		}
	),
	m(
		"darkenedebony",
		"Darkened Ebony",
		27450000000000,
		"wood",
		"#181E28",
		"wood",
		"Wood",
		"Swallows light and asks for more.",
		{
			accent = "#979A9E",
			specialty = "control",
		}
	),
	m(
		"eclipsesilver",
		"Eclipse Silver",
		27720000000000,
		"metal",
		"#D4DAED",
		"metal",
		"Metal",
		"Blinks once every few hundred years.",
		{
			accent = "#ECEEF7",
			specialty = "power",
		}
	),
	m(
		"eclipsesapphire",
		"Eclipse Sapphire",
		28000000000000,
		"gem",
		"#002149",
		"crystal",
		"Glass",
		"Only turns up when the sun goes dark.",
		{
			accent = "#8C9BAD",
			specialty = "luck",
		}
	),
	m(
		"batwingleather",
		"Bat Wing Leather",
		28280000000000,
		"organic",
		"#3D2820",
		"wood",
		"Leather",
		"Wears a ring of fire like a crown.",
		{
			accent = "#A89E9B",
			specialty = "control",
		}
	),
	m(
		"umbralice",
		"Umbral Ice",
		28560000000000,
		"elemental",
		"#2F2A45",
		"crystal",
		"Ice",
		"Half light, half shadow, all trouble.",
		{
			accent = "#A19FAB",
			specialty = "control",
		}
	),
	m(
		"umbranebula",
		"Umbra Nebula",
		28840000000000,
		"cosmic",
		"#55164B",
		"crystal",
		"Glass",
		"Swallows light and asks for more.",
		{
			accent = "#B396AE",
			specialty = "luck",
		}
	),
	m(
		"crescentmoonmarble",
		"Crescent Moon Marble",
		29130000000000,
		"stone",
		"#E1CFD8",
		"stone",
		"Marble",
		"Blinks once every few hundred years.",
		{
			accent = "#F2E9ED",
			specialty = "control",
		}
	),
	m(
		"duskwillow",
		"Duskwillow",
		29420000000000,
		"wood",
		"#4D348E",
		"wood",
		"Wood",
		"Only turns up when the sun goes dark.",
		{
			accent = "#AFA4CC",
			specialty = "power",
		}
	),
	m(
		"totalityiron",
		"Totality Iron",
		29710000000000,
		"metal",
		"#2D2D2E",
		"metal",
		"Metal",
		"Wears a ring of fire like a crown.",
		{
			accent = "#A0A0A1",
			specialty = "luck",
		}
	),
	m(
		"totalitydiamond",
		"Totality Diamond",
		30000000000000,
		"gem",
		"#C8D9F0",
		"crystal",
		"Glass",
		"Half light, half shadow, all trouble.",
		{
			accent = "#E6EEF8",
			specialty = "control",
		}
	),
	m(
		"eclipsevelvet",
		"Eclipse Velvet",
		30300000000000,
		"organic",
		"#1A0811",
		"wood",
		"Fabric",
		"Swallows light and asks for more.",
		{
			accent = "#989094",
			specialty = "power",
		}
	),
	m(
		"shadowlightning",
		"Shadow Lightning",
		30600000000000,
		"elemental",
		"#4B389E",
		"crystal",
		"Neon",
		"Blinks once every few hundred years.",
		{
			accent = "#AEA5D3",
			specialty = "power",
		}
	),
	m(
		"totalitystar",
		"Totality Star",
		30900000000000,
		"cosmic",
		"#E1F0F7",
		"crystal",
		"Glass",
		"Only turns up when the sun goes dark.",
		{
			accent = "#F2F8FB",
			specialty = "control",
		}
	),
	m(
		"shadowfallrock",
		"Shadowfall Rock",
		31210000000000,
		"stone",
		"#414354",
		"stone",
		"Rock",
		"Wears a ring of fire like a crown.",
		{
			accent = "#AAAAB2",
			specialty = "luck",
		}
	),
	m(
		"crescentelm",
		"Crescent Elm",
		31520000000000,
		"wood",
		"#595E18",
		"wood",
		"Wood",
		"Half light, half shadow, all trouble.",
		{
			accent = "#B4B797",
			specialty = "luck",
		}
	),
	m(
		"shadowbronze",
		"Shadow Bronze",
		31830000000000,
		"metal",
		"#7F6917",
		"metal",
		"Metal",
		"Swallows light and asks for more.",
		{
			accent = "#C5BC97",
			specialty = "control",
		}
	),
	m(
		"crescentopal",
		"Crescent Opal",
		32150000000000,
		"gem",
		"#80CCAA",
		"crystal",
		"Glass",
		"Blinks once every few hundred years.",
		{
			accent = "#C6E8D9",
			specialty = "power",
		}
	),
	m(
		"duskfern",
		"Duskfern",
		32470000000000,
		"organic",
		"#2D6145",
		"wood",
		"LeafyGrass",
		"Only turns up when the sun goes dark.",
		{
			accent = "#A0B8AB",
			specialty = "luck",
		}
	),
	m(
		"duskmist",
		"Dusk Mist",
		32790000000000,
		"elemental",
		"#BEA6EF",
		"crystal",
		"Glass",
		"Wears a ring of fire like a crown.",
		{
			accent = "#E2D7F8",
			specialty = "luck",
		}
	),
	m(
		"darkcomet",
		"Dark Comet",
		33110000000000,
		"cosmic",
		"#23303D",
		"crystal",
		"Ice",
		"Half light, half shadow, all trouble.",
		{
			accent = "#9CA2A8",
			specialty = "power",
		}
	),
	m(
		"darkenedlimestone",
		"Darkened Limestone",
		33440000000000,
		"stone",
		"#556980",
		"stone",
		"Limestone",
		"Swallows light and asks for more.",
		{
			accent = "#B3BCC6",
			specialty = "power",
		}
	),
	m(
		"moonshadewalnut",
		"Moonshade Walnut",
		33770000000000,
		"wood",
		"#4F3724",
		"wood",
		"Wood",
		"Blinks once every few hundred years.",
		{
			accent = "#B0A59C",
			specialty = "control",
		}
	),
	m(
		"crescentplatinum",
		"Crescent Platinum",
		34110000000000,
		"metal",
		"#939DA6",
		"metal",
		"Metal",
		"Only turns up when the sun goes dark.",
		{
			accent = "#CED3D7",
			specialty = "power",
		}
	),
	m(
		"shadowamethyst",
		"Shadow Amethyst",
		34450000000000,
		"gem",
		"#5F3059",
		"crystal",
		"Glass",
		"Wears a ring of fire like a crown.",
		{
			accent = "#B7A2B4",
			specialty = "luck",
		}
	),
	m(
		"crescentleaf",
		"Crescent Leaf",
		34790000000000,
		"organic",
		"#7E7930",
		"wood",
		"LeafyGrass",
		"Half light, half shadow, all trouble.",
		{
			accent = "#C5C3A2",
			specialty = "control",
		}
	),
	m(
		"nightrain",
		"Night Rain",
		35130000000000,
		"elemental",
		"#142456",
		"crystal",
		"Glass",
		"Swallows light and asks for more.",
		{
			accent = "#959CB3",
			specialty = "control",
		}
	),
	m(
		"eclipseshard",
		"Eclipse Shard",
		35480000000000,
		"cosmic",
		"#241D3D",
		"crystal",
		"Glass",
		"Blinks once every few hundred years.",
		{
			accent = "#9C99A8",
			specialty = "luck",
		}
	),
	m(
		"eclipsecobble",
		"Eclipse Cobble",
		35830000000000,
		"stone",
		"#515D69",
		"stone",
		"Cobblestone",
		"Only turns up when the sun goes dark.",
		{
			accent = "#B1B6BC",
			specialty = "control",
		}
	),
	m(
		"nightfallplanks",
		"Nightfall Planks",
		36190000000000,
		"wood",
		"#261C3A",
		"wood",
		"WoodPlanks",
		"Wears a ring of fire like a crown.",
		{
			accent = "#9D99A6",
			specialty = "power",
		}
	),
	m(
		"darksunbrass",
		"Darksun Brass",
		36550000000000,
		"metal",
		"#C19421",
		"metal",
		"Metal",
		"Half light, half shadow, all trouble.",
		{
			accent = "#E3CF9B",
			specialty = "luck",
		}
	),
	m(
		"darkmoongarnet",
		"Darkmoon Garnet",
		36910000000000,
		"gem",
		"#672934",
		"crystal",
		"Glass",
		"Swallows light and asks for more.",
		{
			accent = "#BB9FA4",
			specialty = "control",
		}
	),
	m(
		"umbralwool",
		"Umbral Wool",
		37280000000000,
		"organic",
		"#383657",
		"wood",
		"Fabric",
		"Blinks once every few hundred years.",
		{
			accent = "#A5A5B3",
			specialty = "power",
		}
	),
	m(
		"summitwind",
		"Summit Wind",
		37650000000000,
		"elemental",
		"#DCECF9",
		"crystal",
		"Glass",
		"Found at the very top of everything.",
		{
			accent = "#EFF6FC",
			specialty = "power",
		}
	),
	m(
		"zenithstar",
		"Zenith Star",
		38020000000000,
		"cosmic",
		"#DFE4F5",
		"crystal",
		"Glass",
		"Nothing sits higher than this.",
		{
			accent = "#F1F3FB",
			specialty = "control",
		}
	),
	m(
		"summitgranite",
		"Summit Granite",
		38400000000000,
		"stone",
		"#CBCFD6",
		"stone",
		"Granite",
		"The view from up here is excellent.",
		{
			accent = "#E8E9ED",
			specialty = "luck",
		}
	),
	m(
		"summitpine",
		"Summit Pine",
		38780000000000,
		"wood",
		"#153629",
		"wood",
		"Wood",
		"Climbed every peak to get here.",
		{
			accent = "#96A59F",
			specialty = "luck",
		}
	),
	m(
		"apexgold",
		"Apex Gold",
		39160000000000,
		"metal",
		"#E3B233",
		"metal",
		"Metal",
		"Highest, finest, toughest.",
		{
			accent = "#F2DCA3",
			specialty = "control",
		}
	),
	m(
		"apexdiamond",
		"Apex Diamond",
		39550000000000,
		"gem",
		"#EAEEF8",
		"crystal",
		"Glass",
		"Found at the very top of everything.",
		{
			accent = "#F6F7FC",
			specialty = "power",
		}
	),
	m(
		"eaglefeather",
		"Eagle Feather",
		39940000000000,
		"organic",
		"#381E19",
		"wood",
		"Fabric",
		"Nothing sits higher than this.",
		{
			accent = "#A59A98",
			specialty = "luck",
		}
	),
	m(
		"peaklightning",
		"Peak Lightning",
		40340000000000,
		"elemental",
		"#F3E06B",
		"crystal",
		"Neon",
		"The view from up here is excellent.",
		{
			accent = "#FAF1BC",
			specialty = "luck",
		}
	),
	m(
		"apexmoon",
		"Apex Moon",
		40740000000000,
		"cosmic",
		"#CCCFD0",
		"stone",
		"Basalt",
		"Climbed every peak to get here.",
		{
			accent = "#E8E9EA",
			specialty = "power",
		}
	),
	m(
		"pinnaclemarble",
		"Pinnacle Marble",
		41140000000000,
		"stone",
		"#D8E5E6",
		"stone",
		"Marble",
		"Highest, finest, toughest.",
		{
			accent = "#EDF3F4",
			specialty = "power",
		}
	),
	m(
		"treelinefir",
		"Treeline Fir",
		41550000000000,
		"wood",
		"#114D25",
		"wood",
		"Wood",
		"Found at the very top of everything.",
		{
			accent = "#94AF9D",
			specialty = "control",
		}
	),
	m(
		"summitsteel",
		"Summit Steel",
		41960000000000,
		"metal",
		"#5E7C90",
		"metal",
		"Metal",
		"Nothing sits higher than this.",
		{
			accent = "#B7C4CD",
			specialty = "power",
		}
	),
	m(
		"zenithsapphire",
		"Zenith Sapphire",
		42380000000000,
		"gem",
		"#4790DD",
		"crystal",
		"Glass",
		"The view from up here is excellent.",
		{
			accent = "#ACCDF0",
			specialty = "luck",
		}
	),
	m(
		"summitmoss",
		"Summit Moss",
		42800000000000,
		"organic",
		"#5A7C4D",
		"wood",
		"LeafyGrass",
		"Climbed every peak to get here.",
		{
			accent = "#B5C4AF",
			specialty = "control",
		}
	),
	m(
		"zenithsunfire",
		"Zenith Sunfire",
		43220000000000,
		"elemental",
		"#FFE449",
		"stone",
		"CrackedLava",
		"Highest, finest, toughest.",
		{
			accent = "#FFF3AD",
			specialty = "control",
		}
	),
	m(
		"summitnebula",
		"Summit Nebula",
		43650000000000,
		"cosmic",
		"#7D4EB1",
		"crystal",
		"Glass",
		"Found at the very top of everything.",
		{
			accent = "#C4AFDC",
			specialty = "luck",
		}
	),
	m(
		"zenithslate",
		"Zenith Slate",
		44080000000000,
		"stone",
		"#577586",
		"stone",
		"Slate",
		"Nothing sits higher than this.",
		{
			accent = "#B3C1C9",
			specialty = "control",
		}
	),
	m(
		"topmostoak",
		"Topmost Oak",
		44520000000000,
		"wood",
		"#6C5436",
		"wood",
		"Wood",
		"The view from up here is excellent.",
		{
			accent = "#BDB2A5",
			specialty = "power",
		}
	),
	m(
		"zenithsilver",
		"Zenith Silver",
		44960000000000,
		"metal",
		"#DCCED5",
		"metal",
		"Metal",
		"Climbed every peak to get here.",
		{
			accent = "#EFE9EC",
			specialty = "luck",
		}
	),
	m(
		"summitemerald",
		"Summit Emerald",
		45410000000000,
		"gem",
		"#009754",
		"crystal",
		"Glass",
		"Highest, finest, toughest.",
		{
			accent = "#8CD0B2",
			specialty = "control",
		}
	),
	m(
		"mountaingoatwool",
		"Mountain Goat Wool",
		45860000000000,
		"organic",
		"#8B8F91",
		"wood",
		"Fabric",
		"Found at the very top of everything.",
		{
			accent = "#CBCDCE",
			specialty = "power",
		}
	),
	m(
		"highestglacier",
		"Highest Glacier",
		46310000000000,
		"elemental",
		"#A2D5EB",
		"crystal",
		"Glacier",
		"Nothing sits higher than this.",
		{
			accent = "#D5ECF6",
			specialty = "power",
		}
	),
	m(
		"highestcomet",
		"Highest Comet",
		46770000000000,
		"cosmic",
		"#A2C4F8",
		"crystal",
		"Ice",
		"The view from up here is excellent.",
		{
			accent = "#D5E4FC",
			specialty = "control",
		}
	),
	m(
		"highestpeakrock",
		"Highest Peak Rock",
		47240000000000,
		"stone",
		"#9C969A",
		"stone",
		"Rock",
		"Climbed every peak to get here.",
		{
			accent = "#D2D0D2",
			specialty = "luck",
		}
	),
	m(
		"peakcedar",
		"Peak Cedar",
		47710000000000,
		"wood",
		"#522717",
		"wood",
		"Wood",
		"Highest, finest, toughest.",
		{
			accent = "#B19E97",
			specialty = "luck",
		}
	),
	m(
		"pinnacleplatinum",
		"Pinnacle Platinum",
		48180000000000,
		"metal",
		"#8A93A0",
		"metal",
		"Metal",
		"Found at the very top of everything.",
		{
			accent = "#CACED4",
			specialty = "control",
		}
	),
	m(
		"peakruby",
		"Peak Ruby",
		48660000000000,
		"gem",
		"#C6293E",
		"crystal",
		"Glass",
		"Nothing sits higher than this.",
		{
			accent = "#E59FA8",
			specialty = "power",
		}
	),
	m(
		"alpinelichen",
		"Alpine Lichen",
		49140000000000,
		"organic",
		"#A5B497",
		"wood",
		"LeafyGrass",
		"The view from up here is excellent.",
		{
			accent = "#D6DDD0",
			specialty = "luck",
		}
	),
	m(
		"alpinestorm",
		"Alpine Storm",
		49630000000000,
		"elemental",
		"#576D7D",
		"stone",
		"Slate",
		"Climbed every peak to get here.",
		{
			accent = "#B3BDC4",
			specialty = "luck",
		}
	),
	m(
		"pinnaclegalaxy",
		"Pinnacle Galaxy",
		50120000000000,
		"cosmic",
		"#843EC8",
		"crystal",
		"Glass",
		"Highest, finest, toughest.",
		{
			accent = "#C8A8E6",
			specialty = "power",
		}
	),
	m(
		"ridgecrestbasalt",
		"Ridgecrest Basalt",
		50620000000000,
		"stone",
		"#251F27",
		"stone",
		"Basalt",
		"Found at the very top of everything.",
		{
			accent = "#9D9A9E",
			specialty = "power",
		}
	),
	m(
		"highlandwalnut",
		"Highland Walnut",
		51120000000000,
		"wood",
		"#53362B",
		"wood",
		"Wood",
		"Nothing sits higher than this.",
		{
			accent = "#B2A5A0",
			specialty = "control",
		}
	),
	m(
		"peakbronze",
		"Peak Bronze",
		51620000000000,
		"metal",
		"#77622B",
		"metal",
		"Metal",
		"The view from up here is excellent.",
		{
			accent = "#C2B8A0",
			specialty = "power",
		}
	),
	m(
		"pinnacletopaz",
		"Pinnacle Topaz",
		52140000000000,
		"gem",
		"#EDA52D",
		"crystal",
		"Glass",
		"Climbed every peak to get here.",
		{
			accent = "#F7D6A0",
			specialty = "luck",
		}
	),
	m(
		"yakwool",
		"Yak Wool",
		52650000000000,
		"organic",
		"#4B341E",
		"wood",
		"Fabric",
		"Highest, finest, toughest.",
		{
			accent = "#AEA49A",
			specialty = "control",
		}
	),
	m(
		"topmostember",
		"Topmost Ember",
		53180000000000,
		"elemental",
		"#D55C26",
		"stone",
		"CrackedLava",
		"Found at the very top of everything.",
		{
			accent = "#ECB69D",
			specialty = "control",
		}
	),
	m(
		"peakquasar",
		"Peak Quasar",
		53700000000000,
		"cosmic",
		"#00CBE0",
		"crystal",
		"Glass",
		"Nothing sits higher than this.",
		{
			accent = "#8CE8F1",
			specialty = "luck",
		}
	),
	m(
		"capstone",
		"Capstone",
		54240000000000,
		"stone",
		"#92979E",
		"stone",
		"Limestone",
		"The view from up here is excellent.",
		{
			accent = "#CED0D3",
			specialty = "control",
		}
	),
	m(
		"pinnaclebirch",
		"Pinnacle Birch",
		54770000000000,
		"wood",
		"#CED1D8",
		"wood",
		"Wood",
		"Climbed every peak to get here.",
		{
			accent = "#E9EAED",
			specialty = "power",
		}
	),
	m(
		"topflightbrass",
		"Topflight Brass",
		55320000000000,
		"metal",
		"#BB9021",
		"metal",
		"Metal",
		"Highest, finest, toughest.",
		{
			accent = "#E0CD9B",
			specialty = "luck",
		}
	),
	m(
		"highestopal",
		"Highest Opal",
		55870000000000,
		"gem",
		"#00CABF",
		"crystal",
		"Glass",
		"Found at the very top of everything.",
		{
			accent = "#8CE7E2",
			specialty = "control",
		}
	),
	m(
		"peakleather",
		"Peak Leather",
		56420000000000,
		"organic",
		"#462713",
		"wood",
		"Leather",
		"Nothing sits higher than this.",
		{
			accent = "#AC9E95",
			specialty = "power",
		}
	),
	m(
		"apexavalanche",
		"Apex Avalanche",
		56980000000000,
		"elemental",
		"#DEEAF2",
		"stone",
		"Snow",
		"The view from up here is excellent.",
		{
			accent = "#F0F6F9",
			specialty = "power",
		}
	),
	m(
		"topofthesky",
		"Top of the Sky",
		57540000000000,
		"cosmic",
		"#5A81CF",
		"crystal",
		"Glass",
		"Climbed every peak to get here.",
		{
			accent = "#B5C6E9",
			specialty = "control",
		}
	),
	m(
		"apexcobble",
		"Apex Cobble",
		58110000000000,
		"stone",
		"#4A5669",
		"stone",
		"Cobblestone",
		"Highest, finest, toughest.",
		{
			accent = "#AEB3BC",
			specialty = "luck",
		}
	),
	m(
		"lookoutplanks",
		"Lookout Planks",
		58690000000000,
		"wood",
		"#412C18",
		"wood",
		"WoodPlanks",
		"Found at the very top of everything.",
		{
			accent = "#AAA097",
			specialty = "luck",
		}
	),
	m(
		"championiron",
		"Champion Iron",
		59270000000000,
		"metal",
		"#282938",
		"metal",
		"Metal",
		"Nothing sits higher than this.",
		{
			accent = "#9E9FA5",
			specialty = "control",
		}
	),
	m(
		"championamethyst",
		"Champion Amethyst",
		59860000000000,
		"gem",
		"#9640AC",
		"crystal",
		"Glass",
		"The view from up here is excellent.",
		{
			accent = "#D0A9DA",
			specialty = "power",
		}
	),
	m(
		"condordown",
		"Condor Down",
		60450000000000,
		"organic",
		"#23212F",
		"wood",
		"Fabric",
		"Climbed every peak to get here.",
		{
			accent = "#9C9BA1",
			specialty = "luck",
		}
	),
	m(
		"cloudpeakrain",
		"Cloudpeak Rain",
		61050000000000,
		"elemental",
		"#63BBF3",
		"crystal",
		"Glass",
		"Highest, finest, toughest.",
		{
			accent = "#B9E0FA",
			specialty = "luck",
		}
	),
	m(
		"laststar",
		"Last Star",
		61660000000000,
		"cosmic",
		"#CBD7ED",
		"crystal",
		"Glass",
		"There is nothing after this. Almost.",
		{
			accent = "#E8EDF7",
			specialty = "power",
		}
	),
	m(
		"finalgranite",
		"Final Granite",
		62270000000000,
		"stone",
		"#7D8A8B",
		"stone",
		"Granite",
		"The last chapter of the last book.",
		{
			accent = "#C4CACB",
			specialty = "power",
		}
	),
	m(
		"finaloak",
		"Final Oak",
		62890000000000,
		"wood",
		"#604631",
		"wood",
		"Wood",
		"Takes a final bow after every hit.",
		{
			accent = "#B7ACA2",
			specialty = "control",
		}
	),
	m(
		"finalsteel",
		"Final Steel",
		63510000000000,
		"metal",
		"#506D89",
		"metal",
		"Metal",
		"Saved the best for last.",
		{
			accent = "#B0BDCA",
			specialty = "power",
		}
	),
	m(
		"ultimatediamond",
		"Ultimate Diamond",
		64140000000000,
		"gem",
		"#D4EBFF",
		"crystal",
		"Glass",
		"No sequel planned.",
		{
			accent = "#ECF6FF",
			specialty = "luck",
		}
	),
	m(
		"lastfeather",
		"Last Feather",
		64780000000000,
		"organic",
		"#879492",
		"wood",
		"Fabric",
		"There is nothing after this. Almost.",
		{
			accent = "#C9CFCE",
			specialty = "control",
		}
	),
	m(
		"finalflame",
		"Final Flame",
		65420000000000,
		"elemental",
		"#FF7E1F",
		"stone",
		"CrackedLava",
		"The last chapter of the last book.",
		{
			accent = "#FFC59A",
			specialty = "control",
		}
	),
	m(
		"finalgalaxy",
		"Final Galaxy",
		66070000000000,
		"cosmic",
		"#7556E6",
		"crystal",
		"Glass",
		"Takes a final bow after every hit.",
		{
			accent = "#C1B3F4",
			specialty = "luck",
		}
	),
	m(
		"endgamebasalt",
		"Endgame Basalt",
		66720000000000,
		"stone",
		"#3D3949",
		"stone",
		"Basalt",
		"Saved the best for last.",
		{
			accent = "#A8A6AD",
			specialty = "control",
		}
	),
	m(
		"finalautumnmaple",
		"Final Autumn Maple",
		67390000000000,
		"wood",
		"#C0264A",
		"wood",
		"Wood",
		"No sequel planned.",
		{
			accent = "#E39DAE",
			specialty = "power",
		}
	),
	m(
		"ultimategold",
		"Ultimate Gold",
		68050000000000,
		"metal",
		"#D6B136",
		"metal",
		"Metal",
		"There is nothing after this. Almost.",
		{
			accent = "#EDDCA5",
			specialty = "luck",
		}
	),
	m(
		"finalsapphire",
		"Final Sapphire",
		68730000000000,
		"gem",
		"#4050C7",
		"crystal",
		"Glass",
		"The last chapter of the last book.",
		{
			accent = "#A9B0E6",
			specialty = "control",
		}
	),
	m(
		"finalbloommoss",
		"Final Bloom Moss",
		69410000000000,
		"organic",
		"#5A7736",
		"wood",
		"LeafyGrass",
		"Takes a final bow after every hit.",
		{
			accent = "#B5C2A5",
			specialty = "power",
		}
	),
	m(
		"lastlightning",
		"Last Lightning",
		70100000000000,
		"elemental",
		"#F2F479",
		"crystal",
		"Neon",
		"Saved the best for last.",
		{
			accent = "#F9FAC3",
			specialty = "power",
		}
	),
	m(
		"ultimatenebula",
		"Ultimate Nebula",
		70790000000000,
		"cosmic",
		"#7F3AAC",
		"crystal",
		"Glass",
		"No sequel planned.",
		{
			accent = "#C5A6DA",
			specialty = "control",
		}
	),
	m(
		"finalsayslate",
		"Final Say Slate",
		71500000000000,
		"stone",
		"#13243E",
		"stone",
		"Slate",
		"There is nothing after this. Almost.",
		{
			accent = "#959CA8",
			specialty = "luck",
		}
	),
	m(
		"endwood",
		"Endwood",
		72210000000000,
		"wood",
		"#342822",
		"wood",
		"Wood",
		"The last chapter of the last book.",
		{
			accent = "#A49E9C",
			specialty = "luck",
		}
	),
	m(
		"lastbellbronze",
		"Last Bell Bronze",
		72920000000000,
		"metal",
		"#966B26",
		"metal",
		"Metal",
		"Takes a final bow after every hit.",
		{
			accent = "#D0BC9D",
			specialty = "control",
		}
	),
	m(
		"lastemerald",
		"Last Emerald",
		73640000000000,
		"gem",
		"#40B06D",
		"crystal",
		"Glass",
		"Saved the best for last.",
		{
			accent = "#A9DBBD",
			specialty = "power",
		}
	),
	m(
		"curtainvelvet",
		"Curtain Velvet",
		74380000000000,
		"organic",
		"#631B35",
		"wood",
		"Fabric",
		"No sequel planned.",
		{
			accent = "#B998A4",
			specialty = "luck",
		}
	),
	m(
		"ultimatefrost",
		"Ultimate Frost",
		75110000000000,
		"elemental",
		"#CFF0FF",
		"crystal",
		"Ice",
		"There is nothing after this. Almost.",
		{
			accent = "#E9F8FF",
			specialty = "luck",
		}
	),
	m(
		"heatdeathdust",
		"Heat Death Dust",
		75860000000000,
		"cosmic",
		"#868187",
		"stone",
		"Sand",
		"The last chapter of the last book.",
		{
			accent = "#C9C6C9",
			specialty = "power",
		}
	),
	m(
		"curtaincallmarble",
		"Curtain Call Marble",
		76610000000000,
		"stone",
		"#D9D8E6",
		"stone",
		"Marble",
		"Takes a final bow after every hit.",
		{
			accent = "#EEEDF4",
			specialty = "power",
		}
	),
	m(
		"curtainpine",
		"Curtain Pine",
		77370000000000,
		"wood",
		"#193D23",
		"wood",
		"Wood",
		"Saved the best for last.",
		{
			accent = "#98A89C",
			specialty = "control",
		}
	),
	m(
		"endgamesilver",
		"Endgame Silver",
		78140000000000,
		"metal",
		"#CACDDE",
		"metal",
		"Metal",
		"No sequel planned.",
		{
			accent = "#E7E8F0",
			specialty = "power",
		}
	),
	m(
		"endgameruby",
		"Endgame Ruby",
		78910000000000,
		"gem",
		"#E0415A",
		"crystal",
		"Glass",
		"There is nothing after this. Almost.",
		{
			accent = "#F1AAB5",
			specialty = "luck",
		}
	),
	m(
		"ultimatesilk",
		"Ultimate Silk",
		79690000000000,
		"organic",
		"#B8A6F9",
		"wood",
		"Fabric",
		"The last chapter of the last book.",
		{
			accent = "#DFD7FC",
			specialty = "control",
		}
	),
	m(
		"endstorm",
		"Endstorm",
		80480000000000,
		"elemental",
		"#3C3950",
		"stone",
		"Slate",
		"Takes a final bow after every hit.",
		{
			accent = "#A7A6B0",
			specialty = "control",
		}
	),
	m(
		"finalmoon",
		"Final Moon",
		81280000000000,
		"cosmic",
		"#DCE4EA",
		"stone",
		"Basalt",
		"Saved the best for last.",
		{
			accent = "#EFF3F6",
			specialty = "luck",
		}
	),
	m(
		"ultimateboulder",
		"Ultimate Boulder",
		82090000000000,
		"stone",
		"#8E9DA7",
		"stone",
		"Rock",
		"No sequel planned.",
		{
			accent = "#CCD3D7",
			specialty = "control",
		}
	),
	m(
		"ultimatewalnut",
		"Ultimate Walnut",
		82900000000000,
		"wood",
		"#463624",
		"wood",
		"Wood",
		"There is nothing after this. Almost.",
		{
			accent = "#ACA59C",
			specialty = "power",
		}
	),
	m(
		"finalebrass",
		"Finale Brass",
		83730000000000,
		"metal",
		"#B69E3F",
		"metal",
		"Metal",
		"The last chapter of the last book.",
		{
			accent = "#DED3A9",
			specialty = "luck",
		}
	),
	m(
		"finaleopal",
		"Finale Opal",
		84560000000000,
		"gem",
		"#4FE6DA",
		"crystal",
		"Glass",
		"Takes a final bow after every hit.",
		{
			accent = "#B0F4EE",
			specialty = "control",
		}
	),
	m(
		"endgameleather",
		"Endgame Leather",
		85390000000000,
		"organic",
		"#433828",
		"wood",
		"Leather",
		"Saved the best for last.",
		{
			accent = "#AAA59E",
			specialty = "power",
		}
	),
	m(
		"dyingember",
		"Dying Ember",
		86240000000000,
		"elemental",
		"#D76127",
		"stone",
		"CrackedLava",
		"No sequel planned.",
		{
			accent = "#EDB89E",
			specialty = "power",
		}
	),
	m(
		"ultimatevoid",
		"Ultimate Void",
		87100000000000,
		"cosmic",
		"#151124",
		"stone",
		"Slate",
		"There is nothing after this. Almost.",
		{
			accent = "#96949C",
			specialty = "control",
		}
	),
	m(
		"finalelimestone",
		"Finale Limestone",
		87960000000000,
		"stone",
		"#D7E4D4",
		"stone",
		"Limestone",
		"The last chapter of the last book.",
		{
			accent = "#EDF3EC",
			specialty = "luck",
		}
	),
	m(
		"finalebirch",
		"Finale Birch",
		88830000000000,
		"wood",
		"#C9DEE5",
		"wood",
		"Wood",
		"Takes a final bow after every hit.",
		{
			accent = "#E7F0F3",
			specialty = "luck",
		}
	),
	m(
		"omegairon",
		"Omega Iron",
		89710000000000,
		"metal",
		"#303432",
		"metal",
		"Metal",
		"Saved the best for last.",
		{
			accent = "#A2A4A3",
			specialty = "control",
		}
	),
	m(
		"lastlighttopaz",
		"Last Light Topaz",
		90600000000000,
		"gem",
		"#DC9200",
		"crystal",
		"Glass",
		"No sequel planned.",
		{
			accent = "#EFCE8C",
			specialty = "power",
		}
	),
	m(
		"lastleaf",
		"Last Leaf",
		91500000000000,
		"organic",
		"#7F7329",
		"wood",
		"LeafyGrass",
		"There is nothing after this. Almost.",
		{
			accent = "#C5C09F",
			specialty = "luck",
		}
	),
	m(
		"closingwind",
		"Closing Wind",
		92410000000000,
		"elemental",
		"#CDD2E4",
		"crystal",
		"Glass",
		"The last chapter of the last book.",
		{
			accent = "#E8EBF3",
			specialty = "luck",
		}
	),
	m(
		"lastcomet",
		"Last Comet",
		93330000000000,
		"cosmic",
		"#96B8F5",
		"crystal",
		"Ice",
		"Takes a final bow after every hit.",
		{
			accent = "#D0DFFB",
			specialty = "power",
		}
	),
	m(
		"closingstone",
		"Closing Stone",
		94250000000000,
		"stone",
		"#56657A",
		"stone",
		"Cobblestone",
		"Saved the best for last.",
		{
			accent = "#B3BAC3",
			specialty = "power",
		}
	),
	m(
		"laststandcedar",
		"Last Stand Cedar",
		95190000000000,
		"wood",
		"#482C17",
		"wood",
		"Wood",
		"No sequel planned.",
		{
			accent = "#ADA097",
			specialty = "control",
		}
	),
	m(
		"ultimateamethyst",
		"Ultimate Amethyst",
		96130000000000,
		"gem",
		"#9761CC",
		"crystal",
		"Glass",
		"There is nothing after this. Almost.",
		{
			accent = "#D0B8E8",
			specialty = "luck",
		}
	),
	m(
		"farewellwool",
		"Farewell Wool",
		97080000000000,
		"organic",
		"#D2CED6",
		"wood",
		"Fabric",
		"The last chapter of the last book.",
		{
			accent = "#EBE9ED",
			specialty = "control",
		}
	),
	m(
		"closingtide",
		"Closing Tide",
		98050000000000,
		"elemental",
		"#036B90",
		"crystal",
		"Glass",
		"Takes a final bow after every hit.",
		{
			accent = "#8EBCCD",
			specialty = "control",
		}
	),
	m(
		"omegaquasar",
		"Omega Quasar",
		99020000000000,
		"cosmic",
		"#36CED7",
		"crystal",
		"Glass",
		"Saved the best for last.",
		{
			accent = "#A5E9ED",
			specialty = "luck",
		}
	),
	m(
		"theverylastnail",
		"The Very Last Nail",
		100000000000000,
		"metal",
		"#888D93",
		"metal",
		"Metal",
		"No, really. This one is the last.",
		{
			accent = "#C9CCCE",
			specialty = "power",
		}
	),
	m(
		"stagefloorgranite",
		"Stage Floor Granite",
		100900000000000,
		"stone",
		"#485155",
		"stone",
		"Granite",
		"Came back out for one more bow.",
		{
			accent = "#ADB1B3",
			specialty = "power",
		}
	),
	m(
		"stageplankoak",
		"Stage Plank Oak",
		101900000000000,
		"wood",
		"#533813",
		"wood",
		"WoodPlanks",
		"The crowd asked, so here it is again.",
		{
			accent = "#B2A595",
			specialty = "control",
		}
	),
	m(
		"footlightbrass",
		"Footlight Brass",
		102900000000000,
		"metal",
		"#BB9B37",
		"metal",
		"Metal",
		"Takes a bow after every hit.",
		{
			accent = "#E0D2A5",
			specialty = "power",
		}
	),
	m(
		"standingovationdiamond",
		"Standing Ovation Diamond",
		103800000000000,
		"gem",
		"#DFE0F0",
		"crystal",
		"Glass",
		"Best seat in the house.",
		{
			accent = "#F1F1F8",
			specialty = "luck",
		}
	),
	m(
		"stagecurtainvelvet",
		"Stage Curtain Velvet",
		104800000000000,
		"organic",
		"#632D36",
		"wood",
		"Fabric",
		"Lights up when the curtain rises.",
		{
			accent = "#B9A0A5",
			specialty = "control",
		}
	),
	m(
		"limelight",
		"Limelight",
		105800000000000,
		"elemental",
		"#BBDF53",
		"crystal",
		"Neon",
		"Came back out for one more bow.",
		{
			accent = "#E0F1B2",
			specialty = "control",
		}
	),
	m(
		"curtaincallmoon",
		"Curtain Call Moon",
		106800000000000,
		"cosmic",
		"#DBEDFD",
		"stone",
		"Basalt",
		"The crowd asked, so here it is again.",
		{
			accent = "#EFF7FE",
			specialty = "luck",
		}
	),
	m(
		"amphitheatremarble",
		"Amphitheatre Marble",
		107800000000000,
		"stone",
		"#D2DEEC",
		"stone",
		"Marble",
		"Takes a bow after every hit.",
		{
			accent = "#EBF0F6",
			specialty = "control",
		}
	),
	m(
		"trapdoorpine",
		"Trapdoor Pine",
		108800000000000,
		"wood",
		"#334730",
		"wood",
		"WoodPlanks",
		"Best seat in the house.",
		{
			accent = "#A3ACA2",
			specialty = "power",
		}
	),
	m(
		"spotlightsilver",
		"Spotlight Silver",
		109900000000000,
		"metal",
		"#C5D2DF",
		"metal",
		"Metal",
		"Lights up when the curtain rises.",
		{
			accent = "#E5EBF1",
			specialty = "luck",
		}
	),
	m(
		"velvetseatruby",
		"Velvet Seat Ruby",
		110900000000000,
		"gem",
		"#C70048",
		"crystal",
		"Glass",
		"Came back out for one more bow.",
		{
			accent = "#E68CAD",
			specialty = "control",
		}
	),
	m(
		"costumesilk",
		"Costume Silk",
		111900000000000,
		"organic",
		"#BC9DE4",
		"wood",
		"Fabric",
		"The crowd asked, so here it is again.",
		{
			accent = "#E1D3F3",
			specialty = "power",
		}
	),
	m(
		"pyrotechnicflame",
		"Pyrotechnic Flame",
		113000000000000,
		"elemental",
		"#E96800",
		"stone",
		"CrackedLava",
		"Takes a bow after every hit.",
		{
			accent = "#F5BB8C",
			specialty = "power",
		}
	),
	m(
		"encorestar",
		"Encore Star",
		114100000000000,
		"cosmic",
		"#E0D9F6",
		"crystal",
		"Glass",
		"Best seat in the house.",
		{
			accent = "#F1EEFB",
			specialty = "control",
		}
	),
	m(
		"applauseslate",
		"Applause Slate",
		115100000000000,
		"stone",
		"#5E667B",
		"stone",
		"Slate",
		"Lights up when the curtain rises.",
		{
			accent = "#B7BAC4",
			specialty = "luck",
		}
	),
	m(
		"orchestrapitwalnut",
		"Orchestra Pit Walnut",
		116200000000000,
		"wood",
		"#512F26",
		"wood",
		"Wood",
		"Came back out for one more bow.",
		{
			accent = "#B1A19D",
			specialty = "luck",
		}
	),
	m(
		"trophygold",
		"Trophy Gold",
		117300000000000,
		"metal",
		"#D6AC3A",
		"metal",
		"Metal",
		"The crowd asked, so here it is again.",
		{
			accent = "#EDDAA6",
			specialty = "control",
		}
	),
	m(
		"spotlighttopaz",
		"Spotlight Topaz",
		118400000000000,
		"gem",
		"#E08F1D",
		"crystal",
		"Glass",
		"Takes a bow after every hit.",
		{
			accent = "#F1CD99",
			specialty = "power",
		}
	),
	m(
		"bouquetfern",
		"Bouquet Fern",
		119600000000000,
		"organic",
		"#246240",
		"wood",
		"LeafyGrass",
		"Best seat in the house.",
		{
			accent = "#9CB8A9",
			specialty = "luck",
		}
	),
	m(
		"fogmachinemist",
		"Fog Machine Mist",
		120700000000000,
		"elemental",
		"#E0E8F3",
		"crystal",
		"Glass",
		"Lights up when the curtain rises.",
		{
			accent = "#F1F5FA",
			specialty = "luck",
		}
	),
	m(
		"secondactcomet",
		"Second Act Comet",
		121800000000000,
		"cosmic",
		"#A5C6FF",
		"crystal",
		"Ice",
		"Came back out for one more bow.",
		{
			accent = "#D6E5FF",
			specialty = "power",
		}
	),
	m(
		"ovationbasalt",
		"Ovation Basalt",
		123000000000000,
		"stone",
		"#1B252A",
		"stone",
		"Basalt",
		"The crowd asked, so here it is again.",
		{
			accent = "#989D9F",
			specialty = "power",
		}
	),
	m(
		"proproomelm",
		"Prop Room Elm",
		124100000000000,
		"wood",
		"#7B772B",
		"wood",
		"Wood",
		"Takes a bow after every hit.",
		{
			accent = "#C4C2A0",
			specialty = "control",
		}
	),
	m(
		"riggingsteel",
		"Rigging Steel",
		125300000000000,
		"metal",
		"#4F6273",
		"metal",
		"Metal",
		"Best seat in the house.",
		{
			accent = "#B0B8C0",
			specialty = "power",
		}
	),
	m(
		"encoresapphire",
		"Encore Sapphire",
		126500000000000,
		"gem",
		"#0040AE",
		"crystal",
		"Glass",
		"Lights up when the curtain rises.",
		{
			accent = "#8CA9DB",
			specialty = "luck",
		}
	),
	m(
		"bowtiesatin",
		"Bow Tie Satin",
		127700000000000,
		"organic",
		"#29396E",
		"wood",
		"Fabric",
		"Came back out for one more bow.",
		{
			accent = "#9FA6BE",
			specialty = "control",
		}
	),
	m(
		"thundersheetstorm",
		"Thunder Sheet Storm",
		128900000000000,
		"elemental",
		"#2E4161",
		"stone",
		"Slate",
		"The crowd asked, so here it is again.",
		{
			accent = "#A1AAB8",
			specialty = "control",
		}
	),
	m(
		"spotlightnebula",
		"Spotlight Nebula",
		130100000000000,
		"cosmic",
		"#C666CB",
		"crystal",
		"Glass",
		"Takes a bow after every hit.",
		{
			accent = "#E5BAE8",
			specialty = "luck",
		}
	),
	m(
		"prosceniumlimestone",
		"Proscenium Limestone",
		131300000000000,
		"stone",
		"#D2DCD2",
		"stone",
		"Limestone",
		"Best seat in the house.",
		{
			accent = "#EBEFEB",
			specialty = "control",
		}
	),
	m(
		"balconycedar",
		"Balcony Cedar",
		132600000000000,
		"wood",
		"#512C1E",
		"wood",
		"Wood",
		"Lights up when the curtain rises.",
		{
			accent = "#B1A09A",
			specialty = "power",
		}
	),
	m(
		"cymbalbronze",
		"Cymbal Bronze",
		133800000000000,
		"metal",
		"#755A21",
		"metal",
		"Metal",
		"Came back out for one more bow.",
		{
			accent = "#C1B59B",
			specialty = "luck",
		}
	),
	m(
		"matineeemerald",
		"Matinee Emerald",
		135100000000000,
		"gem",
		"#43A95C",
		"crystal",
		"Glass",
		"The crowd asked, so here it is again.",
		{
			accent = "#AAD8B6",
			specialty = "control",
		}
	),
	m(
		"ticketboothmoss",
		"Ticket Booth Moss",
		136400000000000,
		"organic",
		"#5E6639",
		"wood",
		"LeafyGrass",
		"Takes a bow after every hit.",
		{
			accent = "#B7BAA6",
			specialty = "power",
		}
	),
	m(
		"footlightember",
		"Footlight Ember",
		137600000000000,
		"elemental",
		"#F26837",
		"stone",
		"CrackedLava",
		"Best seat in the house.",
		{
			accent = "#F9BBA5",
			specialty = "power",
		}
	),
	m(
		"grandfinalenova",
		"Grand Finale Nova",
		138900000000000,
		"cosmic",
		"#FBD34E",
		"crystal",
		"Glass",
		"Lights up when the curtain rises.",
		{
			accent = "#FDEBAF",
			specialty = "control",
		}
	),
	m(
		"backstagerock",
		"Backstage Rock",
		140300000000000,
		"stone",
		"#7C7D8A",
		"stone",
		"Rock",
		"Came back out for one more bow.",
		{
			accent = "#C4C4CA",
			specialty = "luck",
		}
	),
	m(
		"bandstandmaple",
		"Bandstand Maple",
		141600000000000,
		"wood",
		"#A30027",
		"wood",
		"Wood",
		"The crowd asked, so here it is again.",
		{
			accent = "#D68C9E",
			specialty = "luck",
		}
	),
	m(
		"curtainrailiron",
		"Curtain Rail Iron",
		142900000000000,
		"metal",
		"#252F3A",
		"metal",
		"Metal",
		"Takes a bow after every hit.",
		{
			accent = "#9DA1A6",
			specialty = "control",
		}
	),
	m(
		"operaglassamethyst",
		"Opera Glass Amethyst",
		144300000000000,
		"gem",
		"#A052BD",
		"crystal",
		"Glass",
		"Best seat in the house.",
		{
			accent = "#D4B1E1",
			specialty = "power",
		}
	),
	m(
		"dressingroomleather",
		"Dressing Room Leather",
		145600000000000,
		"organic",
		"#312216",
		"wood",
		"Leather",
		"Lights up when the curtain rises.",
		{
			accent = "#A29C96",
			specialty = "luck",
		}
	),
	m(
		"stagesnow",
		"Stage Snow",
		147000000000000,
		"elemental",
		"#DEF1F7",
		"stone",
		"Snow",
		"Came back out for one more bow.",
		{
			accent = "#F0F9FB",
			specialty = "luck",
		}
	),
	m(
		"starstruckrock",
		"Starstruck Rock",
		148400000000000,
		"cosmic",
		"#425E73",
		"stone",
		"Rock",
		"The crowd asked, so here it is again.",
		{
			accent = "#AAB7C0",
			specialty = "power",
		}
	),
	m(
		"curtaincallcobble",
		"Curtain Call Cobble",
		149800000000000,
		"stone",
		"#555A65",
		"stone",
		"Cobblestone",
		"Takes a bow after every hit.",
		{
			accent = "#B3B5BA",
			specialty = "power",
		}
	),
	m(
		"encoreash",
		"Encore Ash",
		151200000000000,
		"wood",
		"#8E9F7E",
		"wood",
		"Wood",
		"Best seat in the house.",
		{
			accent = "#CCD4C5",
			specialty = "control",
		}
	),
	m(
		"ticketstubtin",
		"Ticket Stub Tin",
		152600000000000,
		"metal",
		"#A1A1B6",
		"metal",
		"Foil",
		"Lights up when the curtain rises.",
		{
			accent = "#D5D5DE",
			specialty = "power",
		}
	),
	m(
		"applauseopal",
		"Applause Opal",
		154100000000000,
		"gem",
		"#8BE3B4",
		"crystal",
		"Glass",
		"Came back out for one more bow.",
		{
			accent = "#CBF2DD",
			specialty = "luck",
		}
	),
	m(
		"encorefeather",
		"Encore Feather",
		155500000000000,
		"organic",
		"#FFED59",
		"wood",
		"Fabric",
		"The crowd asked, so here it is again.",
		{
			accent = "#FFF7B4",
			specialty = "control",
		}
	),
	m(
		"spotlightbeam",
		"Spotlight Beam",
		157000000000000,
		"elemental",
		"#F4CA3C",
		"crystal",
		"Neon",
		"Takes a bow after every hit.",
		{
			accent = "#FAE7A7",
			specialty = "control",
		}
	),
	m(
		"stagelitgalaxy",
		"Stagelit Galaxy",
		158500000000000,
		"cosmic",
		"#7F50D4",
		"crystal",
		"Glass",
		"Best seat in the house.",
		{
			accent = "#C5B0EC",
			specialty = "luck",
		}
	),
	m(
		"duskgranite",
		"Dusk Granite",
		160000000000000,
		"stone",
		"#79838C",
		"stone",
		"Granite",
		"Still warm long after the sun went down.",
		{
			accent = "#C3C7CB",
			specialty = "control",
		}
	),
	m(
		"sundownoak",
		"Sundown Oak",
		161500000000000,
		"wood",
		"#704B36",
		"wood",
		"Wood",
		"Glows softly once the day is done.",
		{
			accent = "#BFAEA5",
			specialty = "power",
		}
	),
	m(
		"sunsetgold",
		"Sunset Gold",
		163000000000000,
		"metal",
		"#D6A736",
		"metal",
		"Metal",
		"The last light of the evening.",
		{
			accent = "#EDD7A5",
			specialty = "luck",
		}
	),
	m(
		"sunsettopaz",
		"Sunset Topaz",
		164600000000000,
		"gem",
		"#DA8800",
		"crystal",
		"Glass",
		"Holds on to the sunset.",
		{
			accent = "#EEC98C",
			specialty = "control",
		}
	),
	m(
		"fireflysilk",
		"Firefly Silk",
		166100000000000,
		"organic",
		"#B3ED54",
		"wood",
		"Fabric",
		"Cools slowly, glows long.",
		{
			accent = "#DDF7B2",
			specialty = "power",
		}
	),
	m(
		"afterglowember",
		"Afterglow Ember",
		167700000000000,
		"elemental",
		"#E96C1B",
		"stone",
		"CrackedLava",
		"Still warm long after the sun went down.",
		{
			accent = "#F5BD98",
			specialty = "power",
		}
	),
	m(
		"eveningstar",
		"Evening Star",
		169300000000000,
		"cosmic",
		"#DBD6EE",
		"crystal",
		"Glass",
		"Glows softly once the day is done.",
		{
			accent = "#EFEDF7",
			specialty = "control",
		}
	),
	m(
		"sunsetsandstone",
		"Sunset Sandstone",
		170900000000000,
		"stone",
		"#AE7B19",
		"stone",
		"Sandstone",
		"The last light of the evening.",
		{
			accent = "#DBC498",
			specialty = "luck",
		}
	),
	m(
		"duskywalnut",
		"Dusky Walnut",
		172500000000000,
		"wood",
		"#4B2C18",
		"wood",
		"Wood",
		"Holds on to the sunset.",
		{
			accent = "#AEA097",
			specialty = "luck",
		}
	),
	m(
		"duskbronze",
		"Dusk Bronze",
		174100000000000,
		"metal",
		"#947B2D",
		"metal",
		"Metal",
		"Cools slowly, glows long.",
		{
			accent = "#CFC4A0",
			specialty = "control",
		}
	),
	m(
		"twilightamethyst",
		"Twilight Amethyst",
		175800000000000,
		"gem",
		"#8350E5",
		"crystal",
		"Glass",
		"Still warm long after the sun went down.",
		{
			accent = "#C7B0F3",
			specialty = "power",
		}
	),
	m(
		"gloamingfern",
		"Gloaming Fern",
		177400000000000,
		"organic",
		"#3A614B",
		"wood",
		"LeafyGrass",
		"Glows softly once the day is done.",
		{
			accent = "#A6B8AE",
			specialty = "luck",
		}
	),
	m(
		"sunsetflame",
		"Sunset Flame",
		179100000000000,
		"elemental",
		"#FF7A31",
		"stone",
		"CrackedLava",
		"The last light of the evening.",
		{
			accent = "#FFC3A2",
			specialty = "luck",
		}
	),
	m(
		"twilightmoon",
		"Twilight Moon",
		180800000000000,
		"cosmic",
		"#CBE1F0",
		"stone",
		"Basalt",
		"Holds on to the sunset.",
		{
			accent = "#E8F2F8",
			specialty = "power",
		}
	),
	m(
		"twilightslate",
		"Twilight Slate",
		182500000000000,
		"stone",
		"#342781",
		"stone",
		"Slate",
		"Cools slowly, glows long.",
		{
			accent = "#A49EC6",
			specialty = "power",
		}
	),
	m(
		"emberglowcedar",
		"Ember Glow Cedar",
		184200000000000,
		"wood",
		"#4A2208",
		"wood",
		"Wood",
		"Still warm long after the sun went down.",
		{
			accent = "#AE9C90",
			specialty = "control",
		}
	),
	m(
		"warmbrass",
		"Warm Brass",
		185900000000000,
		"metal",
		"#A9912F",
		"metal",
		"Metal",
		"Glows softly once the day is done.",
		{
			accent = "#D8CEA1",
			specialty = "power",
		}
	),
	m(
		"dusksapphire",
		"Dusk Sapphire",
		187700000000000,
		"gem",
		"#172E59",
		"crystal",
		"Glass",
		"The last light of the evening.",
		{
			accent = "#97A1B4",
			specialty = "luck",
		}
	),
	m(
		"campfirewool",
		"Campfire Wool",
		189500000000000,
		"organic",
		"#5E2935",
		"wood",
		"Fabric",
		"Holds on to the sunset.",
		{
			accent = "#B79FA4",
			specialty = "control",
		}
	),
	m(
		"duskbreeze",
		"Dusk Breeze",
		191300000000000,
		"elemental",
		"#83B9E3",
		"crystal",
		"Glass",
		"Cools slowly, glows long.",
		{
			accent = "#C7E0F2",
			specialty = "control",
		}
	),
	m(
		"sunsetplanet",
		"Sunset Planet",
		193100000000000,
		"cosmic",
		"#9E6D04",
		"stone",
		"Rock",
		"Still warm long after the sun went down.",
		{
			accent = "#D3BD8E",
			specialty = "luck",
		}
	),
	m(
		"eveningbasalt",
		"Evening Basalt",
		194900000000000,
		"stone",
		"#382E33",
		"stone",
		"Basalt",
		"Glows softly once the day is done.",
		{
			accent = "#A5A1A3",
			specialty = "control",
		}
	),
	m(
		"twilightpine",
		"Twilight Pine",
		196700000000000,
		"wood",
		"#1B3E2E",
		"wood",
		"Wood",
		"The last light of the evening.",
		{
			accent = "#98A8A1",
			specialty = "power",
		}
	),
	m(
		"coolingsteel",
		"Cooling Steel",
		198600000000000,
		"metal",
		"#74788C",
		"metal",
		"Metal",
		"Holds on to the sunset.",
		{
			accent = "#C0C2CB",
			specialty = "luck",
		}
	),
	m(
		"afterglowgarnet",
		"Afterglow Garnet",
		200500000000000,
		"gem",
		"#4A0520",
		"crystal",
		"Glass",
		"Cools slowly, glows long.",
		{
			accent = "#AE8E9B",
			specialty = "control",
		}
	),
	m(
		"nightmothsilk",
		"Night Moth Silk",
		202400000000000,
		"organic",
		"#8B7C80",
		"wood",
		"Fabric",
		"Still warm long after the sun went down.",
		{
			accent = "#CBC4C6",
			specialty = "power",
		}
	),
	m(
		"twilightmist",
		"Twilight Mist",
		204300000000000,
		"elemental",
		"#ADA3EA",
		"crystal",
		"Glass",
		"Glows softly once the day is done.",
		{
			accent = "#DAD6F6",
			specialty = "power",
		}
	),
	m(
		"duskcomet",
		"Dusk Comet",
		206200000000000,
		"cosmic",
		"#AEB9ED",
		"crystal",
		"Ice",
		"The last light of the evening.",
		{
			accent = "#DBE0F7",
			specialty = "control",
		}
	),
	m(
		"afterglowmarble",
		"Afterglow Marble",
		208100000000000,
		"stone",
		"#D3D2E1",
		"stone",
		"Marble",
		"Holds on to the sunset.",
		{
			accent = "#EBEBF2",
			specialty = "luck",
		}
	),
	m(
		"lanternlitelm",
		"Lantern Lit Elm",
		210100000000000,
		"wood",
		"#60681D",
		"wood",
		"Wood",
		"Cools slowly, glows long.",
		{
			accent = "#B7BB99",
			specialty = "luck",
		}
	),
	m(
		"glowingingotiron",
		"Glowing Ingot Iron",
		212100000000000,
		"metal",
		"#33313F",
		"metal",
		"Metal",
		"Still warm long after the sun went down.",
		{
			accent = "#A3A2A9",
			specialty = "control",
		}
	),
	m(
		"eveningemerald",
		"Evening Emerald",
		214100000000000,
		"gem",
		"#335F37",
		"crystal",
		"Glass",
		"Glows softly once the day is done.",
		{
			accent = "#A3B7A5",
			specialty = "power",
		}
	),
	m(
		"sundownlinen",
		"Sundown Linen",
		216100000000000,
		"organic",
		"#B38220",
		"wood",
		"Fabric",
		"The last light of the evening.",
		{
			accent = "#DDC79B",
			specialty = "luck",
		}
	),
	m(
		"lastspark",
		"Last Spark",
		218200000000000,
		"elemental",
		"#E0E66E",
		"crystal",
		"Neon",
		"Holds on to the sunset.",
		{
			accent = "#F1F4BE",
			specialty = "luck",
		}
	),
	m(
		"afterglownebula",
		"Afterglow Nebula",
		220200000000000,
		"cosmic",
		"#6E3DA8",
		"crystal",
		"Glass",
		"Cools slowly, glows long.",
		{
			accent = "#BEA8D8",
			specialty = "power",
		}
	),
	m(
		"gloamingrock",
		"Gloaming Rock",
		222300000000000,
		"stone",
		"#656989",
		"stone",
		"Rock",
		"Still warm long after the sun went down.",
		{
			accent = "#BABCCA",
			specialty = "power",
		}
	),
	m(
		"campfirehickory",
		"Campfire Hickory",
		224400000000000,
		"wood",
		"#482E26",
		"wood",
		"Wood",
		"Glows softly once the day is done.",
		{
			accent = "#ADA19D",
			specialty = "control",
		}
	),
	m(
		"twilightsilver",
		"Twilight Silver",
		226500000000000,
		"metal",
		"#B5BFCC",
		"metal",
		"Metal",
		"The last light of the evening.",
		{
			accent = "#DEE2E8",
			specialty = "power",
		}
	),
	m(
		"gloamingopal",
		"Gloaming Opal",
		228700000000000,
		"gem",
		"#A6A3F1",
		"crystal",
		"Glass",
		"Holds on to the sunset.",
		{
			accent = "#D7D6F9",
			specialty = "luck",
		}
	),
	m(
		"twilightmoss",
		"Twilight Moss",
		230800000000000,
		"organic",
		"#298A8C",
		"wood",
		"LeafyGrass",
		"Cools slowly, glows long.",
		{
			accent = "#9FCACB",
			specialty = "control",
		}
	),
	m(
		"eveningrain",
		"Evening Rain",
		233000000000000,
		"elemental",
		"#4B87CF",
		"crystal",
		"Glass",
		"Still warm long after the sun went down.",
		{
			accent = "#AEC9E9",
			specialty = "control",
		}
	),
	m(
		"redskydwarf",
		"Red Sky Dwarf",
		235200000000000,
		"cosmic",
		"#EF3D3C",
		"crystal",
		"Glass",
		"Glows softly once the day is done.",
		{
			accent = "#F8A8A7",
			specialty = "luck",
		}
	),
	m(
		"lingeringlimestone",
		"Lingering Limestone",
		237400000000000,
		"stone",
		"#E7F0E6",
		"stone",
		"Limestone",
		"The last light of the evening.",
		{
			accent = "#F4F8F4",
			specialty = "control",
		}
	),
	m(
		"eveningbirch",
		"Evening Birch",
		239700000000000,
		"wood",
		"#BBD3E2",
		"wood",
		"Wood",
		"Holds on to the sunset.",
		{
			accent = "#E0EBF2",
			specialty = "power",
		}
	),
	m(
		"afterglowcopper",
		"Afterglow Copper",
		241900000000000,
		"metal",
		"#6D2B0B",
		"metal",
		"Metal",
		"Cools slowly, glows long.",
		{
			accent = "#BDA091",
			specialty = "luck",
		}
	),
	m(
		"lastlightcitrine",
		"Last Light Citrine",
		244200000000000,
		"gem",
		"#FFE660",
		"crystal",
		"Glass",
		"Still warm long after the sun went down.",
		{
			accent = "#FFF4B7",
			specialty = "control",
		}
	),
	m(
		"hearthsideleather",
		"Hearthside Leather",
		246500000000000,
		"organic",
		"#563724",
		"wood",
		"Leather",
		"Glows softly once the day is done.",
		{
			accent = "#B3A59C",
			specialty = "power",
		}
	),
	m(
		"coolingmagma",
		"Cooling Magma",
		248800000000000,
		"elemental",
		"#82230C",
		"stone",
		"CrackedLava",
		"The last light of the evening.",
		{
			accent = "#C79C92",
			specialty = "power",
		}
	),
	m(
		"gloaminggalaxy",
		"Gloaming Galaxy",
		251200000000000,
		"cosmic",
		"#032B8C",
		"crystal",
		"Glass",
		"Holds on to the sunset.",
		{
			accent = "#8EA0CB",
			specialty = "control",
		}
	),
	m(
		"librarymarble",
		"Library Marble",
		253600000000000,
		"stone",
		"#D1DEDE",
		"stone",
		"Marble",
		"Written on the very last page.",
		{
			accent = "#EAF0F0",
			specialty = "luck",
		}
	),
	m(
		"bookshelfoak",
		"Bookshelf Oak",
		256000000000000,
		"wood",
		"#614F38",
		"wood",
		"WoodPlanks",
		"Read this after the story ends.",
		{
			accent = "#B8B0A5",
			specialty = "luck",
		}
	),
	m(
		"bookmarkbrass",
		"Bookmark Brass",
		258400000000000,
		"metal",
		"#BDA034",
		"metal",
		"Metal",
		"The part after The End.",
		{
			accent = "#E1D4A4",
			specialty = "control",
		}
	),
	m(
		"epiloguesapphire",
		"Epilogue Sapphire",
		260800000000000,
		"gem",
		"#242C58",
		"crystal",
		"Glass",
		"Every book saves one of these.",
		{
			accent = "#9CA0B4",
			specialty = "power",
		}
	),
	m(
		"parchmentlinen",
		"Parchment Linen",
		263300000000000,
		"organic",
		"#E9E9E7",
		"wood",
		"Fabric",
		"Smells faintly of old ink.",
		{
			accent = "#F5F5F4",
			specialty = "luck",
		}
	),
	m(
		"inkstorm",
		"Ink Storm",
		265800000000000,
		"elemental",
		"#241932",
		"stone",
		"Slate",
		"Written on the very last page.",
		{
			accent = "#9C98A3",
			specialty = "luck",
		}
	),
	m(
		"finalchaptermoon",
		"Final Chapter Moon",
		268300000000000,
		"cosmic",
		"#CEC6D2",
		"stone",
		"Basalt",
		"Read this after the story ends.",
		{
			accent = "#E9E5EB",
			specialty = "power",
		}
	),
	m(
		"inkstone",
		"Inkstone",
		270800000000000,
		"stone",
		"#232148",
		"stone",
		"Slate",
		"The part after The End.",
		{
			accent = "#9C9BAD",
			specialty = "power",
		}
	),
	m(
		"readingdeskwalnut",
		"Reading Desk Walnut",
		273400000000000,
		"wood",
		"#482C1A",
		"wood",
		"Wood",
		"Every book saves one of these.",
		{
			accent = "#ADA098",
			specialty = "control",
		}
	),
	m(
		"gildededgegold",
		"Gilded Edge Gold",
		275900000000000,
		"metal",
		"#D0A000",
		"metal",
		"Metal",
		"Smells faintly of old ink.",
		{
			accent = "#EAD48C",
			specialty = "power",
		}
	),
	m(
		"lastchapterruby",
		"Last Chapter Ruby",
		278500000000000,
		"gem",
		"#AC2332",
		"crystal",
		"Glass",
		"Written on the very last page.",
		{
			accent = "#DA9CA3",
			specialty = "luck",
		}
	),
	m(
		"bookclothvelvet",
		"Bookcloth Velvet",
		281200000000000,
		"organic",
		"#54212C",
		"wood",
		"Fabric",
		"Read this after the story ends.",
		{
			accent = "#B29BA0",
			specialty = "control",
		}
	),
	m(
		"candlelight",
		"Candlelight",
		283800000000000,
		"elemental",
		"#E5A22C",
		"crystal",
		"Neon",
		"The part after The End.",
		{
			accent = "#F3D5A0",
			specialty = "control",
		}
	),
	m(
		"onceuponastar",
		"Once Upon A Star",
		286500000000000,
		"cosmic",
		"#D6DDFC",
		"crystal",
		"Glass",
		"Every book saves one of these.",
		{
			accent = "#EDF0FE",
			specialty = "luck",
		}
	),
	m(
		"bookendgranite",
		"Bookend Granite",
		289200000000000,
		"stone",
		"#718590",
		"stone",
		"Granite",
		"Smells faintly of old ink.",
		{
			accent = "#BFC8CD",
			specialty = "control",
		}
	),
	m(
		"lecternmahogany",
		"Lectern Mahogany",
		291900000000000,
		"wood",
		"#5A2D26",
		"wood",
		"Wood",
		"Written on the very last page.",
		{
			accent = "#B5A09D",
			specialty = "power",
		}
	),
	m(
		"quillnibsteel",
		"Quill Nib Steel",
		294700000000000,
		"metal",
		"#707E97",
		"metal",
		"Metal",
		"Read this after the story ends.",
		{
			accent = "#BFC5D0",
			specialty = "luck",
		}
	),
	m(
		"indexemerald",
		"Index Emerald",
		297500000000000,
		"gem",
		"#119550",
		"crystal",
		"Glass",
		"The part after The End.",
		{
			accent = "#94CFB0",
			specialty = "control",
		}
	),
	m(
		"ribbonmarkersilk",
		"Ribbon Marker Silk",
		300300000000000,
		"organic",
		"#A80029",
		"wood",
		"Fabric",
		"Every book saves one of these.",
		{
			accent = "#D88C9F",
			specialty = "power",
		}
	),
	m(
		"lampoilflame",
		"Lamp Oil Flame",
		303100000000000,
		"elemental",
		"#FF8027",
		"stone",
		"CrackedLava",
		"Smells faintly of old ink.",
		{
			accent = "#FFC69E",
			specialty = "power",
		}
	),
	m(
		"afterwordcomet",
		"Afterword Comet",
		306000000000000,
		"cosmic",
		"#B1D4FF",
		"crystal",
		"Ice",
		"Written on the very last page.",
		{
			accent = "#DCECFF",
			specialty = "control",
		}
	),
	m(
		"archivebasalt",
		"Archive Basalt",
		308900000000000,
		"stone",
		"#3A3E3F",
		"stone",
		"Basalt",
		"Read this after the story ends.",
		{
			accent = "#A6A8A9",
			specialty = "luck",
		}
	),
	m(
		"pencilcedar",
		"Pencil Cedar",
		311800000000000,
		"wood",
		"#592D23",
		"wood",
		"Wood",
		"The part after The End.",
		{
			accent = "#B4A09C",
			specialty = "luck",
		}
	),
	m(
		"bookclaspsilver",
		"Book Clasp Silver",
		314700000000000,
		"metal",
		"#B9C2CA",
		"metal",
		"Metal",
		"Every book saves one of these.",
		{
			accent = "#E0E4E7",
			specialty = "control",
		}
	),
	m(
		"footnotetopaz",
		"Footnote Topaz",
		317700000000000,
		"gem",
		"#A48617",
		"crystal",
		"Glass",
		"Smells faintly of old ink.",
		{
			accent = "#D6C997",
			specialty = "power",
		}
	),
	m(
		"bindingleather",
		"Binding Leather",
		320700000000000,
		"organic",
		"#4A2D1C",
		"wood",
		"Leather",
		"Written on the very last page.",
		{
			accent = "#AEA099",
			specialty = "luck",
		}
	),
	m(
		"readingroomdraught",
		"Reading Room Draught",
		323700000000000,
		"elemental",
		"#DCECFF",
		"crystal",
		"Glass",
		"Read this after the story ends.",
		{
			accent = "#EFF6FF",
			specialty = "luck",
		}
	),
	m(
		"inknebula",
		"Ink Nebula",
		326800000000000,
		"cosmic",
		"#35268C",
		"crystal",
		"Glass",
		"The part after The End.",
		{
			accent = "#A49DCB",
			specialty = "power",
		}
	),
	m(
		"scriptoriumlimestone",
		"Scriptorium Limestone",
		329900000000000,
		"stone",
		"#E6EEF3",
		"stone",
		"Limestone",
		"Every book saves one of these.",
		{
			accent = "#F4F7FA",
			specialty = "power",
		}
	),
	m(
		"paperbirch",
		"Paper Birch",
		333000000000000,
		"wood",
		"#D9EEEF",
		"wood",
		"Wood",
		"Smells faintly of old ink.",
		{
			accent = "#EEF7F8",
			specialty = "control",
		}
	),
	m(
		"movabletypelead",
		"Movable Type Lead",
		336100000000000,
		"metal",
		"#524D56",
		"metal",
		"Metal",
		"Written on the very last page.",
		{
			accent = "#B1AFB3",
			specialty = "power",
		}
	),
	m(
		"afterwordamethyst",
		"Afterword Amethyst",
		339300000000000,
		"gem",
		"#6C376D",
		"crystal",
		"Glass",
		"Read this after the story ends.",
		{
			accent = "#BDA5BD",
			specialty = "luck",
		}
	),
	m(
		"pressedfern",
		"Pressed Fern",
		342500000000000,
		"organic",
		"#316B51",
		"wood",
		"LeafyGrass",
		"The part after The End.",
		{
			accent = "#A2BCB1",
			specialty = "control",
		}
	),
	m(
		"spilledinkrain",
		"Spilled Ink Rain",
		345800000000000,
		"elemental",
		"#263A64",
		"crystal",
		"Glass",
		"Every book saves one of these.",
		{
			accent = "#9DA6B9",
			specialty = "control",
		}
	),
	m(
		"closinglinevoid",
		"Closing Line Void",
		349000000000000,
		"cosmic",
		"#080E1A",
		"stone",
		"Slate",
		"Smells faintly of old ink.",
		{
			accent = "#909398",
			specialty = "luck",
		}
	),
	m(
		"finalpageslate",
		"Final Page Slate",
		352300000000000,
		"stone",
		"#3F4A60",
		"stone",
		"Slate",
		"Written on the very last page.",
		{
			accent = "#A9AEB7",
			specialty = "control",
		}
	),
	m(
		"libraryladderpine",
		"Library Ladder Pine",
		355600000000000,
		"wood",
		"#1E321B",
		"wood",
		"Wood",
		"Read this after the story ends.",
		{
			accent = "#9AA398",
			specialty = "power",
		}
	),
	m(
		"printingpressiron",
		"Printing Press Iron",
		359000000000000,
		"metal",
		"#3C393F",
		"metal",
		"Metal",
		"The part after The End.",
		{
			accent = "#A7A6A9",
			specialty = "luck",
		}
	),
	m(
		"marginopal",
		"Margin Opal",
		362400000000000,
		"gem",
		"#88C7A8",
		"crystal",
		"Glass",
		"Every book saves one of these.",
		{
			accent = "#C9E6D8",
			specialty = "control",
		}
	),
	m(
		"librarymoss",
		"Library Moss",
		365800000000000,
		"organic",
		"#52673B",
		"wood",
		"LeafyGrass",
		"Smells faintly of old ink.",
		{
			accent = "#B1BBA7",
			specialty = "power",
		}
	),
	m(
		"midnightoilember",
		"Midnight Oil Ember",
		369300000000000,
		"elemental",
		"#E76828",
		"stone",
		"CrackedLava",
		"Written on the very last page.",
		{
			accent = "#F4BB9E",
			specialty = "power",
		}
	),
	m(
		"bookmarkplanet",
		"Bookmark Planet",
		372800000000000,
		"cosmic",
		"#A67A1E",
		"stone",
		"Rock",
		"Read this after the story ends.",
		{
			accent = "#D7C39A",
			specialty = "control",
		}
	),
	m(
		"claytabletrock",
		"Clay Tablet Rock",
		376300000000000,
		"stone",
		"#978C88",
		"stone",
		"Rock",
		"The part after The End.",
		{
			accent = "#D0CBC9",
			specialty = "luck",
		}
	),
	m(
		"bookbinderelm",
		"Bookbinder Elm",
		379800000000000,
		"wood",
		"#6F6E2B",
		"wood",
		"Wood",
		"Every book saves one of these.",
		{
			accent = "#BEBEA0",
			specialty = "luck",
		}
	),
	m(
		"inkwellbronze",
		"Inkwell Bronze",
		383400000000000,
		"metal",
		"#8B7323",
		"metal",
		"Metal",
		"Smells faintly of old ink.",
		{
			accent = "#CBC09C",
			specialty = "control",
		}
	),
	m(
		"colophondiamond",
		"Colophon Diamond",
		387000000000000,
		"gem",
		"#F2ECF7",
		"crystal",
		"Glass",
		"Written on the very last page.",
		{
			accent = "#F9F6FB",
			specialty = "power",
		}
	),
	m(
		"quillfeather",
		"Quill Feather",
		390700000000000,
		"organic",
		"#75818D",
		"wood",
		"Fabric",
		"Read this after the story ends.",
		{
			accent = "#C1C6CC",
			specialty = "luck",
		}
	),
	m(
		"papersnow",
		"Paper Snow",
		394400000000000,
		"elemental",
		"#CDE1EB",
		"stone",
		"Snow",
		"The part after The End.",
		{
			accent = "#E8F2F6",
			specialty = "luck",
		}
	),
	m(
		"theendgalaxy",
		"The End Galaxy",
		398100000000000,
		"cosmic",
		"#6E44D5",
		"crystal",
		"Glass",
		"Every book saves one of these.",
		{
			accent = "#BEABEC",
			specialty = "power",
		}
	),
	m(
		"everstonegranite",
		"Everstone Granite",
		401900000000000,
		"stone",
		"#888A9C",
		"stone",
		"Granite",
		"Never wears out, never fades.",
		{
			accent = "#C9CAD2",
			specialty = "power",
		}
	),
	m(
		"evergreenpine",
		"Evergreen Pine",
		405700000000000,
		"wood",
		"#033A2C",
		"wood",
		"Wood",
		"Was here before and will be here after.",
		{
			accent = "#8EA6A0",
			specialty = "control",
		}
	),
	m(
		"rustlesssteel",
		"Rustless Steel",
		409500000000000,
		"metal",
		"#4A6A78",
		"metal",
		"Metal",
		"Lasts longer than anything else.",
		{
			accent = "#AEBCC2",
			specialty = "power",
		}
	),
	m(
		"everlastingdiamond",
		"Everlasting Diamond",
		413400000000000,
		"gem",
		"#DDDBFC",
		"crystal",
		"Glass",
		"Does not know the word end.",
		{
			accent = "#F0EFFE",
			specialty = "luck",
		}
	),
	m(
		"evergreenmoss",
		"Evergreen Moss",
		417300000000000,
		"organic",
		"#3F5F31",
		"wood",
		"LeafyGrass",
		"Always and always.",
		{
			accent = "#A9B7A2",
			specialty = "control",
		}
	),
	m(
		"everburningflame",
		"Everburning Flame",
		421200000000000,
		"elemental",
		"#FF8E32",
		"stone",
		"CrackedLava",
		"Never wears out, never fades.",
		{
			accent = "#FFCCA3",
			specialty = "control",
		}
	),
	m(
		"everlastingstar",
		"Everlasting Star",
		425200000000000,
		"cosmic",
		"#EDE5FF",
		"crystal",
		"Glass",
		"Was here before and will be here after.",
		{
			accent = "#F7F3FF",
			specialty = "luck",
		}
	),
	m(
		"unendingmarble",
		"Unending Marble",
		429200000000000,
		"stone",
		"#D0E7F1",
		"stone",
		"Marble",
		"Lasts longer than anything else.",
		{
			accent = "#EAF4F9",
			specialty = "control",
		}
	),
	m(
		"everlastingoak",
		"Everlasting Oak",
		433200000000000,
		"wood",
		"#5B4723",
		"wood",
		"Wood",
		"Does not know the word end.",
		{
			accent = "#B5AC9C",
			specialty = "power",
		}
	),
	m(
		"untarnishedsilver",
		"Untarnished Silver",
		437300000000000,
		"metal",
		"#B8C1D3",
		"metal",
		"Metal",
		"Always and always.",
		{
			accent = "#DFE3EB",
			specialty = "luck",
		}
	),
	m(
		"undyingemerald",
		"Undying Emerald",
		441500000000000,
		"gem",
		"#27A662",
		"crystal",
		"Glass",
		"Never wears out, never fades.",
		{
			accent = "#9ED7B8",
			specialty = "control",
		}
	),
	m(
		"everlastingwool",
		"Everlasting Wool",
		445600000000000,
		"organic",
		"#8C8789",
		"wood",
		"Fabric",
		"Was here before and will be here after.",
		{
			accent = "#CBC9CA",
			specialty = "power",
		}
	),
	m(
		"ceaselessrain",
		"Ceaseless Rain",
		449800000000000,
		"elemental",
		"#4780CC",
		"crystal",
		"Glass",
		"Lasts longer than anything else.",
		{
			accent = "#ACC6E8",
			specialty = "power",
		}
	),
	m(
		"endlessorbitrock",
		"Endless Orbit Rock",
		454100000000000,
		"cosmic",
		"#3F4E60",
		"stone",
		"Rock",
		"Does not know the word end.",
		{
			accent = "#A9AFB7",
			specialty = "control",
		}
	),
	m(
		"perpetualbasalt",
		"Perpetual Basalt",
		458400000000000,
		"stone",
		"#251E1E",
		"stone",
		"Basalt",
		"Always and always.",
		{
			accent = "#9D9A9A",
			specialty = "luck",
		}
	),
	m(
		"undyingyew",
		"Undying Yew",
		462700000000000,
		"wood",
		"#2B4A2D",
		"wood",
		"Wood",
		"Never wears out, never fades.",
		{
			accent = "#A0AEA0",
			specialty = "luck",
		}
	),
	m(
		"evergold",
		"Evergold",
		467100000000000,
		"metal",
		"#CEA906",
		"metal",
		"Metal",
		"Was here before and will be here after.",
		{
			accent = "#E9D88F",
			specialty = "control",
		}
	),
	m(
		"undimmedsapphire",
		"Undimmed Sapphire",
		471500000000000,
		"gem",
		"#007ED4",
		"crystal",
		"Glass",
		"Lasts longer than anything else.",
		{
			accent = "#8CC5EC",
			specialty = "power",
		}
	),
	m(
		"perennialfern",
		"Perennial Fern",
		475900000000000,
		"organic",
		"#00A35F",
		"wood",
		"LeafyGrass",
		"Does not know the word end.",
		{
			accent = "#8CD6B7",
			specialty = "luck",
		}
	),
	m(
		"perpetualstorm",
		"Perpetual Storm",
		480400000000000,
		"elemental",
		"#515B6E",
		"stone",
		"Slate",
		"Always and always.",
		{
			accent = "#B1B5BE",
			specialty = "luck",
		}
	),
	m(
		"perpetualmoon",
		"Perpetual Moon",
		485000000000000,
		"cosmic",
		"#E9EAEE",
		"stone",
		"Basalt",
		"Never wears out, never fades.",
		{
			accent = "#F5F6F7",
			specialty = "power",
		}
	),
	m(
		"evermoreslate",
		"Evermore Slate",
		489500000000000,
		"stone",
		"#59677C",
		"stone",
		"Slate",
		"Was here before and will be here after.",
		{
			accent = "#B4BBC4",
			specialty = "power",
		}
	),
	m(
		"perennialcedar",
		"Perennial Cedar",
		494200000000000,
		"wood",
		"#4B2213",
		"wood",
		"Wood",
		"Lasts longer than anything else.",
		{
			accent = "#AE9C95",
			specialty = "control",
		}
	),
	m(
		"perpetualbronze",
		"Perpetual Bronze",
		498800000000000,
		"metal",
		"#765C13",
		"metal",
		"Metal",
		"Does not know the word end.",
		{
			accent = "#C1B695",
			specialty = "power",
		}
	),
	m(
		"foreverruby",
		"Forever Ruby",
		503500000000000,
		"gem",
		"#DB385C",
		"crystal",
		"Glass",
		"Always and always.",
		{
			accent = "#EFA5B6",
			specialty = "luck",
		}
	),
	m(
		"undyingivy",
		"Undying Ivy",
		508300000000000,
		"organic",
		"#2C663E",
		"wood",
		"LeafyGrass",
		"Never wears out, never fades.",
		{
			accent = "#A0BAA8",
			specialty = "control",
		}
	),
	m(
		"undyingspark",
		"Undying Spark",
		513100000000000,
		"elemental",
		"#FFEF6E",
		"crystal",
		"Neon",
		"Was here before and will be here after.",
		{
			accent = "#FFF8BE",
			specialty = "control",
		}
	),
	m(
		"forevercomet",
		"Forever Comet",
		517900000000000,
		"cosmic",
		"#97B6E6",
		"crystal",
		"Ice",
		"Lasts longer than anything else.",
		{
			accent = "#D0DEF4",
			specialty = "luck",
		}
	),
	m(
		"everlastingrock",
		"Everlasting Rock",
		522800000000000,
		"stone",
		"#708188",
		"stone",
		"Rock",
		"Does not know the word end.",
		{
			accent = "#BFC6C9",
			specialty = "control",
		}
	),
	m(
		"foreverelm",
		"Forever Elm",
		527800000000000,
		"wood",
		"#696721",
		"wood",
		"Wood",
		"Always and always.",
		{
			accent = "#BCBB9B",
			specialty = "power",
		}
	),
	m(
		"endlessiron",
		"Endless Iron",
		532800000000000,
		"metal",
		"#2E3638",
		"metal",
		"Metal",
		"Never wears out, never fades.",
		{
			accent = "#A1A5A5",
			specialty = "luck",
		}
	),
	m(
		"perennialjade",
		"Perennial Jade",
		537800000000000,
		"gem",
		"#2D9A6D",
		"crystal",
		"Glass",
		"Was here before and will be here after.",
		{
			accent = "#A0D2BD",
			specialty = "control",
		}
	),
	m(
		"foreversilk",
		"Forever Silk",
		542900000000000,
		"organic",
		"#A39DE6",
		"wood",
		"Fabric",
		"Lasts longer than anything else.",
		{
			accent = "#D6D3F4",
			specialty = "power",
		}
	),
	m(
		"nevermeltingice",
		"Never Melting Ice",
		548000000000000,
		"elemental",
		"#A3CDE4",
		"crystal",
		"Ice",
		"Does not know the word end.",
		{
			accent = "#D6E8F3",
			specialty = "power",
		}
	),
	m(
		"unendingnebula",
		"Unending Nebula",
		553200000000000,
		"cosmic",
		"#5438A9",
		"crystal",
		"Glass",
		"Always and always.",
		{
			accent = "#B2A5D8",
			specialty = "control",
		}
	),
	m(
		"neverworncobble",
		"Neverworn Cobble",
		558400000000000,
		"stone",
		"#5E5B6F",
		"stone",
		"Cobblestone",
		"Never wears out, never fades.",
		{
			accent = "#B7B5BE",
			specialty = "luck",
		}
	),
	m(
		"unfadingwalnut",
		"Unfading Walnut",
		563700000000000,
		"wood",
		"#502F19",
		"wood",
		"Wood",
		"Was here before and will be here after.",
		{
			accent = "#B0A198",
			specialty = "luck",
		}
	),
	m(
		"foreverbrass",
		"Forever Brass",
		569000000000000,
		"metal",
		"#A89012",
		"metal",
		"Metal",
		"Lasts longer than anything else.",
		{
			accent = "#D8CD94",
			specialty = "control",
		}
	),
	m(
		"unendingamethyst",
		"Unending Amethyst",
		574400000000000,
		"gem",
		"#9050C2",
		"crystal",
		"Glass",
		"Does not know the word end.",
		{
			accent = "#CDB0E4",
			specialty = "power",
		}
	),
	m(
		"neverwornleather",
		"Neverworn Leather",
		579800000000000,
		"organic",
		"#493B27",
		"wood",
		"Leather",
		"Always and always.",
		{
			accent = "#ADA79E",
			specialty = "luck",
		}
	),
	m(
		"everwind",
		"Everwind",
		585300000000000,
		"elemental",
		"#B1D8EA",
		"crystal",
		"Glass",
		"Never wears out, never fades.",
		{
			accent = "#DCEDF6",
			specialty = "luck",
		}
	),
	m(
		"evermoregalaxy",
		"Evermore Galaxy",
		590800000000000,
		"cosmic",
		"#7036BF",
		"crystal",
		"Glass",
		"Was here before and will be here after.",
		{
			accent = "#BFA5E2",
			specialty = "power",
		}
	),
	m(
		"foreverlimestone",
		"Forever Limestone",
		596400000000000,
		"stone",
		"#EAEBEC",
		"stone",
		"Limestone",
		"Lasts longer than anything else.",
		{
			accent = "#F6F6F6",
			specialty = "power",
		}
	),
	m(
		"evermorespruce",
		"Evermore Spruce",
		602000000000000,
		"wood",
		"#6E7C47",
		"wood",
		"Wood",
		"Does not know the word end.",
		{
			accent = "#BEC4AC",
			specialty = "control",
		}
	),
	m(
		"unbreakingtitanium",
		"Unbreaking Titanium",
		607700000000000,
		"metal",
		"#86828F",
		"metal",
		"Metal",
		"Always and always.",
		{
			accent = "#C9C7CD",
			specialty = "power",
		}
	),
	m(
		"unfadingopal",
		"Unfading Opal",
		613400000000000,
		"gem",
		"#55E1D9",
		"crystal",
		"Glass",
		"Never wears out, never fades.",
		{
			accent = "#B3F2EE",
			specialty = "luck",
		}
	),
	m(
		"endlesslinen",
		"Endless Linen",
		619200000000000,
		"organic",
		"#7FC2FA",
		"wood",
		"Fabric",
		"Was here before and will be here after.",
		{
			accent = "#C5E4FD",
			specialty = "control",
		}
	),
	m(
		"ceaselesstide",
		"Ceaseless Tide",
		625100000000000,
		"elemental",
		"#376983",
		"crystal",
		"Glass",
		"Lasts longer than anything else.",
		{
			accent = "#A5BCC7",
			specialty = "control",
		}
	),
	m(
		"bottomlessvoid",
		"Bottomless Void",
		631000000000000,
		"cosmic",
		"#060E20",
		"stone",
		"Slate",
		"Does not know the word end.",
		{
			accent = "#8F939B",
			specialty = "luck",
		}
	),
	m(
		"omegagranite",
		"Omega Granite",
		636900000000000,
		"stone",
		"#99A7B0",
		"stone",
		"Granite",
		"The last letter of everything.",
		{
			accent = "#D1D7DB",
			specialty = "control",
		}
	),
	m(
		"omegaoak",
		"Omega Oak",
		642900000000000,
		"wood",
		"#5B4529",
		"wood",
		"Wood",
		"Nothing comes after this.",
		{
			accent = "#B5AB9F",
			specialty = "power",
		}
	),
	m(
		"omegasteel",
		"Omega Steel",
		649000000000000,
		"metal",
		"#467291",
		"metal",
		"Metal",
		"The end of the line, for real.",
		{
			accent = "#ACC0CE",
			specialty = "luck",
		}
	),
	m(
		"omegadiamond",
		"Omega Diamond",
		655100000000000,
		"gem",
		"#E0E5F4",
		"crystal",
		"Glass",
		"Found where every road stops.",
		{
			accent = "#F1F3FA",
			specialty = "control",
		}
	),
	m(
		"omegafeather",
		"Omega Feather",
		661300000000000,
		"organic",
		"#574849",
		"wood",
		"Fabric",
		"A quadrillion to one.",
		{
			accent = "#A59F9F",
			specialty = "power",
		}
	),
	m(
		"omegaflame",
		"Omega Flame",
		667600000000000,
		"elemental",
		"#EB7300",
		"stone",
		"CrackedLava",
		"The last letter of everything.",
		{
			accent = "#F6C08C",
			specialty = "power",
		}
	),
	m(
		"omegastar",
		"Omega Star",
		673900000000000,
		"cosmic",
		"#F4E8FC",
		"crystal",
		"Glass",
		"Nothing comes after this.",
		{
			accent = "#FAF5FE",
			specialty = "control",
		}
	),
	m(
		"lastletterslate",
		"Last Letter Slate",
		680200000000000,
		"stone",
		"#4C4C5D",
		"stone",
		"Slate",
		"The end of the line, for real.",
		{
			accent = "#AEAEB6",
			specialty = "luck",
		}
	),
	m(
		"lasttreepine",
		"Last Tree Pine",
		686600000000000,
		"wood",
		"#2F422B",
		"wood",
		"Wood",
		"Found where every road stops.",
		{
			accent = "#A1AAA0",
			specialty = "luck",
		}
	),
	m(
		"endgamegold",
		"Endgame Gold",
		693100000000000,
		"metal",
		"#F4C047",
		"metal",
		"Metal",
		"A quadrillion to one.",
		{
			accent = "#FAE3AC",
			specialty = "control",
		}
	),
	m(
		"finalruby",
		"Final Ruby",
		699700000000000,
		"gem",
		"#D6074F",
		"crystal",
		"Glass",
		"The last letter of everything.",
		{
			accent = "#ED8FB0",
			specialty = "power",
		}
	),
	m(
		"omegasilk",
		"Omega Silk",
		706300000000000,
		"organic",
		"#BBA4E6",
		"wood",
		"Fabric",
		"Nothing comes after this.",
		{
			accent = "#E0D6F4",
			specialty = "luck",
		}
	),
	m(
		"omegalightning",
		"Omega Lightning",
		713000000000000,
		"elemental",
		"#F8E774",
		"crystal",
		"Neon",
		"The end of the line, for real.",
		{
			accent = "#FCF4C0",
			specialty = "luck",
		}
	),
	m(
		"lastmoon",
		"Last Moon",
		719700000000000,
		"cosmic",
		"#83888E",
		"stone",
		"Basalt",
		"Found where every road stops.",
		{
			accent = "#C7C9CC",
			specialty = "power",
		}
	),
	m(
		"endpointbasalt",
		"Endpoint Basalt",
		726500000000000,
		"stone",
		"#2F3039",
		"stone",
		"Basalt",
		"A quadrillion to one.",
		{
			accent = "#A1A2A6",
			specialty = "power",
		}
	),
	m(
		"endgrainwalnut",
		"Endgrain Walnut",
		733300000000000,
		"wood",
		"#57412F",
		"wood",
		"Wood",
		"The last letter of everything.",
		{
			accent = "#B3AAA1",
			specialty = "control",
		}
	),
	m(
		"finalforgeiron",
		"Final Forge Iron",
		740300000000000,
		"metal",
		"#3E3031",
		"metal",
		"Metal",
		"Nothing comes after this.",
		{
			accent = "#A8A2A2",
			specialty = "power",
		}
	),
	m(
		"endgameemerald",
		"Endgame Emerald",
		747300000000000,
		"gem",
		"#3CB76F",
		"crystal",
		"Glass",
		"The end of the line, for real.",
		{
			accent = "#A7DFBE",
			specialty = "luck",
		}
	),
	m(
		"finalfern",
		"Final Fern",
		754300000000000,
		"organic",
		"#406940",
		"wood",
		"LeafyGrass",
		"Found where every road stops.",
		{
			accent = "#A9BCA9",
			specialty = "control",
		}
	),
	m(
		"finalfrost",
		"Final Frost",
		761400000000000,
		"elemental",
		"#ABD7EB",
		"crystal",
		"Glacier",
		"A quadrillion to one.",
		{
			accent = "#D9EDF6",
			specialty = "control",
		}
	),
	m(
		"finalcomet",
		"Final Comet",
		768600000000000,
		"cosmic",
		"#AEC6F9",
		"crystal",
		"Ice",
		"The last letter of everything.",
		{
			accent = "#DBE5FC",
			specialty = "luck",
		}
	),
	m(
		"finalmarble",
		"Final Marble",
		775900000000000,
		"stone",
		"#CBDCEA",
		"stone",
		"Marble",
		"Nothing comes after this.",
		{
			accent = "#E8EFF6",
			specialty = "control",
		}
	),
	m(
		"finalringcedar",
		"Final Ring Cedar",
		783200000000000,
		"wood",
		"#462117",
		"wood",
		"Wood",
		"The end of the line, for real.",
		{
			accent = "#AC9B97",
			specialty = "power",
		}
	),
	m(
		"lastcoinsilver",
		"Last Coin Silver",
		790600000000000,
		"metal",
		"#BBC7C6",
		"metal",
		"Metal",
		"Found where every road stops.",
		{
			accent = "#E0E6E5",
			specialty = "luck",
		}
	),
	m(
		"omegasapphire",
		"Omega Sapphire",
		798100000000000,
		"gem",
		"#3952B8",
		"crystal",
		"Glass",
		"A quadrillion to one.",
		{
			accent = "#A6B1DF",
			specialty = "control",
		}
	),
	m(
		"endgamemoss",
		"Endgame Moss",
		805600000000000,
		"organic",
		"#60753D",
		"wood",
		"LeafyGrass",
		"The last letter of everything.",
		{
			accent = "#B7C1A8",
			specialty = "power",
		}
	),
	m(
		"finalstorm",
		"Final Storm",
		813200000000000,
		"elemental",
		"#333143",
		"stone",
		"Slate",
		"Nothing comes after this.",
		{
			accent = "#A3A2AA",
			specialty = "power",
		}
	),
	m(
		"omeganebula",
		"Omega Nebula",
		820900000000000,
		"cosmic",
		"#552D95",
		"crystal",
		"Glass",
		"The end of the line, for real.",
		{
			accent = "#B3A0CF",
			specialty = "control",
		}
	),
	m(
		"omegamonolith",
		"Omega Monolith",
		828600000000000,
		"stone",
		"#4A5E71",
		"stone",
		"Rock",
		"Found where every road stops.",
		{
			accent = "#AEB7BF",
			specialty = "luck",
		}
	),
	m(
		"closingdoorplanks",
		"Closing Door Planks",
		836500000000000,
		"wood",
		"#391C11",
		"wood",
		"WoodPlanks",
		"A quadrillion to one.",
		{
			accent = "#A69994",
			specialty = "luck",
		}
	),
	m(
		"terminalbronze",
		"Terminal Bronze",
		844400000000000,
		"metal",
		"#826A1A",
		"metal",
		"Metal",
		"The last letter of everything.",
		{
			accent = "#C7BC98",
			specialty = "control",
		}
	),
	m(
		"lastlightamethyst",
		"Last Light Amethyst",
		852300000000000,
		"gem",
		"#8B5CDE",
		"crystal",
		"Glass",
		"Nothing comes after this.",
		{
			accent = "#CBB6F0",
			specialty = "power",
		}
	),
	m(
		"lastthreadlinen",
		"Last Thread Linen",
		860400000000000,
		"organic",
		"#8D9193",
		"wood",
		"Fabric",
		"The end of the line, for real.",
		{
			accent = "#CCCECE",
			specialty = "luck",
		}
	),
	m(
		"omegatide",
		"Omega Tide",
		868500000000000,
		"elemental",
		"#1B547A",
		"crystal",
		"Glass",
		"Found where every road stops.",
		{
			accent = "#98B2C3",
			specialty = "luck",
		}
	),
	m(
		"endofspacevoid",
		"End Of Space Void",
		876700000000000,
		"cosmic",
		"#181326",
		"stone",
		"Slate",
		"A quadrillion to one.",
		{
			accent = "#97959D",
			specialty = "power",
		}
	),
	m(
		"worldsendrock",
		"Worlds End Rock",
		885000000000000,
		"stone",
		"#7E8890",
		"stone",
		"Rock",
		"The last letter of everything.",
		{
			accent = "#C5C9CD",
			specialty = "power",
		}
	),
	m(
		"lastleafelm",
		"Last Leaf Elm",
		893300000000000,
		"wood",
		"#70712C",
		"wood",
		"Wood",
		"Nothing comes after this.",
		{
			accent = "#BFBFA0",
			specialty = "control",
		}
	),
	m(
		"omegabrass",
		"Omega Brass",
		901800000000000,
		"metal",
		"#BB8D1B",
		"metal",
		"Metal",
		"The end of the line, for real.",
		{
			accent = "#E0CC98",
			specialty = "power",
		}
	),
	m(
		"terminaltopaz",
		"Terminal Topaz",
		910300000000000,
		"gem",
		"#D89200",
		"crystal",
		"Glass",
		"Found where every road stops.",
		{
			accent = "#EDCE8C",
			specialty = "luck",
		}
	),
	m(
		"omegaleather",
		"Omega Leather",
		918900000000000,
		"organic",
		"#34231C",
		"wood",
		"Leather",
		"A quadrillion to one.",
		{
			accent = "#A49C99",
			specialty = "control",
		}
	),
	m(
		"finalember",
		"Final Ember",
		927600000000000,
		"elemental",
		"#E7612F",
		"stone",
		"CrackedLava",
		"The last letter of everything.",
		{
			accent = "#F4B8A1",
			specialty = "control",
		}
	),
	m(
		"heatdeathrock",
		"Heat Death Rock",
		936300000000000,
		"cosmic",
		"#413840",
		"stone",
		"Rock",
		"Nothing comes after this.",
		{
			accent = "#AAA5A9",
			specialty = "luck",
		}
	),
	m(
		"laststandlimestone",
		"Last Stand Limestone",
		945200000000000,
		"stone",
		"#EEE6E6",
		"stone",
		"Limestone",
		"The end of the line, for real.",
		{
			accent = "#F7F4F4",
			specialty = "control",
		}
	),
	m(
		"omegayew",
		"Omega Yew",
		954100000000000,
		"wood",
		"#2F4D2C",
		"wood",
		"Wood",
		"Found where every road stops.",
		{
			accent = "#A1AFA0",
			specialty = "power",
		}
	),
	m(
		"quadrillionplatinum",
		"Quadrillion Platinum",
		963100000000000,
		"metal",
		"#888D9C",
		"metal",
		"Metal",
		"A quadrillion to one.",
		{
			accent = "#C9CCD2",
			specialty = "luck",
		}
	),
	m(
		"quadrillionopal",
		"Quadrillion Opal",
		972200000000000,
		"gem",
		"#22C9C4",
		"crystal",
		"Glass",
		"The last letter of everything.",
		{
			accent = "#9CE7E4",
			specialty = "control",
		}
	),
	m(
		"closingcurtainwool",
		"Closing Curtain Wool",
		981400000000000,
		"organic",
		"#500122",
		"wood",
		"Fabric",
		"Nothing comes after this.",
		{
			accent = "#B08D9C",
			specialty = "power",
		}
	),
	m(
		"omegawind",
		"Omega Wind",
		990600000000000,
		"elemental",
		"#CBD5DC",
		"crystal",
		"Glass",
		"The end of the line, for real.",
		{
			accent = "#E8ECEF",
			specialty = "power",
		}
	),
	m(
		"thefinalfinalnail",
		"The Final Final Nail",
		1000000000000000,
		"cosmic",
		"#8897AA",
		"metal",
		"Metal",
		"Not the last nail. Not the very last nail. The final final one.",
		{
			accent = "#C9D0D9",
			specialty = "control",
		}
	),
	m(
		"titanobsidian",
		"Titan Obsidian",
		1250000000000000,
		"stone",
		"#1A1020",
		"crystal",
		"Basalt",
		"The Obsidian Titan's burning hide.",
		{
			accent = "#D040FF",
			boss = "titan",
			hammerName = "Titan Hammer",
		}
	),
}

---------------------------------------------------------------------------
-- Decades (request: "Make loops endless"). Past the base track the loops
-- (Config.LOOP_*) make things rarer than the largest number a Roblox
-- number holds (about 1.8 x 10^308, from the 21st loop on), and the luck,
-- power and coins that come with them grow as fast. Such a number is
-- math.huge, and its decades (log10 of it: how many zeros it has) say how
-- far it is: a material's `decades`, a hammer template's `decades`, a
-- bench's `luckDecades`, and so on. *Call*: a number that still fits
-- keeps its own exact maths, so the base track and the first 20 loops
-- play exactly as they did; the decades take over only where a number
-- can't hold the value.
---------------------------------------------------------------------------

-- log10 of a "1 in n" number: 0 for 1 or less (and NaN), math.huge for
-- math.huge.
function Config.decades(n: number): number
	if n ~= n or n <= 1 then
		return 0
	end
	return math.log10(n)
end

-- A "1 in n" number's decades while it fits, else `decades` (how far past
-- the largest number it is; math.huge when that isn't given).
function Config.decadesOr(n: number, decades: number?): number
	if n == math.huge then
		return decades or math.huge
	end
	return Config.decades(n)
end

-- log10(1 + 10^x), for an x of any size (x itself once 10^x dwarfs 1).
function Config.log10OnePlus(x: number): number
	if x > 30 then
		return x
	end
	return math.log10(1 + 10 ^ x)
end

-- Whether 1 in `a` (decades `aDecades`) is rarer than 1 in `b`: the
-- numbers themselves while both fit, else their decades.
function Config.rarerThan(a: number, aDecades: number?, b: number, bDecades: number?): boolean
	if a < math.huge and b < math.huge then
		return a > b
	end
	return Config.decadesOr(a, aDecades) > Config.decadesOr(b, bDecades)
end

---------------------------------------------------------------------------
-- Hammers: the starter, and one for every material. A material's hammer
-- takes its stats from how rare the material is (these formulas).
--   power      = HAMMER_POWER * chance ^ HAMMER_POWER_EXP
--   luck       = Config.hammerLuck(chance)          (1 = no bonus)
--   comboGain  = HAMMER_COMBO_GAIN * log10(chance)   (fraction)
---------------------------------------------------------------------------
Config.STARTER_HAMMER = "rusty"
Config.HAMMER_POWER = 10
Config.HAMMER_POWER_EXP = 0.72
-- A hammer's luck is innate, from how rare it is (there's no climb as you
-- break more). Since anything as rare as 1 in X comes up with chance
-- luck / X, a 1-in-X hammer (or luck socket) finds a material as rare as
-- itself about every
-- HAMMER_LUCK_NAILS * d ^ HAMMER_LUCK_EXP * HAMMER_LUCK_GROWTH ^ (d - 1)
-- nails, d = log10(X) (at least 1), but never more than 1 /
-- Config.luckShare(X): 8 at 1 in 10, 29 from 1 in 100 to 1 in 500,000
-- (LUCK_RARER_SHARE, 3.4%), 33 at 1 in a million
-- (LUCK_SHARE_MILLION, 3%), then more: 200 at 1 in 100 million
-- (LUCK_SHARE_FLOOR, 0.5%, at LUCK_SHARE_FLOOR_AT) and 1,000 from 1 in a
-- trillion on (LUCK_SHARE_TRILLION, 0.1%, at LUCK_SHARE_TRILLION_AT). So a
-- luck socket turns up something rarer than itself about 3.4% of the time
-- up to 1 in 500,000, about 3% at 1 in a million, and less past that,
-- evenly (in decades) down to 0.5% at 1 in 100 million, then evenly again
-- down to 0.1% at 1 in a trillion, and 0.1% from there to the top
-- (requests: "the 5% luck buff should stop at around 500k. it drops to
-- around 3% at 1m, and then falls more after 1m"; then "how about it
-- scaling to 0.5% at 1 in 100m, and then staying there?"; then "Make it
-- be lowered to 0.1% at 1 trillion"). *Call*: 0.1% stays from 1 in a
-- trillion to the top, as 0.5% stayed before, and through every loop past
-- 1 in a quadrillion (Config.LOOP_*), as asked with the loops: "no need for
-- the 0.01% luck falling off anymore with this change as well, just keep
-- it at 0.1%".
-- Was, briefly: evenly down to 0.01% at 1 in a quadrillion ("Let it fall
-- to 0.01% at 1 in quadrillion"). A player who never lost a slab then took
-- about 8.9 hours to 1 in a quadrillion, against about 4.9 at 0.1%.
-- Was: 0.5% from 1 in 100 million to the top. A player who never lost a
-- slab then reached 1 in 100 trillion in about 2 hours (6,600 slabs),
-- against about 130 hours for one who misses by 50 ms on average.
-- Was: it fell 5.5 times a decade (0.55%, 182 nails, at 1 in 10 million;
-- 0.1%, 990, at 1 in 100 million; 0.022%, 4,600, at 1 in 3 billion), and
-- the climb from a million to 1 in 3 billion took a nonstop player about
-- 93 hours. Then it stopped at 1% from 1 in 4.4 million (request: "what
-- happens if you cap the luck descaling to around 1% at 1 in 4.4m
-- instead?"), and that climb took about 6.
-- Was 5% (20 nails) up to 1 in 500,000: with the workshop upgrades (the
-- Slab Chute above all) that took a player from their first find to 1 in
-- a million in 85 minutes instead of the 104 it took before upgrades, so
-- the share below a million came down until it takes as long again
-- (request: "rebalance the luck from 1 to 1m such that the upgrades fit
-- in, but players still take as long as before to go from 1 to 1m in
-- terms of material rarity"); past a million nothing changed. It went
-- to 3.2%, then back up to 3.4% when the Socket Lens took the Cauldron's
-- place: AUTO strikes don't build the combo, so with AUTO on nails as rare
-- as the socket a hand player's swings are weaker and the climb to a
-- million took 5 minutes longer (request: "Remove cauldron. Instead, put
-- the upgrade that lets you auto up to the socket rarity in its place").
-- Ten times rarer than itself takes ten times that many nails. Materials
-- commoner than a hammer's luck stop coming up with it (equip a lesser one
-- for those).
-- Was: the nails grew with the rarity (30 at 1 in 100, 75 at 1,000, 164 at
-- 10,000, 329 at 100,000, 622 at 1,000,000, 1,957 at 100 million), so a
-- rare socket found something rarer than itself under 1% of the time
-- (request: "buff luck more, so that you get rarer materials than what
-- your socket is about 5% of the time").
Config.HAMMER_LUCK_NAILS = 8
Config.HAMMER_LUCK_EXP = 1.3
Config.HAMMER_LUCK_GROWTH = 1.5
Config.LUCK_RARER_SHARE = 0.034
Config.LUCK_SHARE_KNEE = 500000
Config.LUCK_SHARE_MILLION = 0.03
Config.LUCK_SHARE_FLOOR = 0.005
Config.LUCK_SHARE_FLOOR_AT = 1e8
Config.LUCK_SHARE_TRILLION = 0.001
Config.LUCK_SHARE_TRILLION_AT = 1e12

-- The least share of nails on which a 1-in-`chance` luck socket finds
-- something at least as rare as itself: LUCK_RARER_SHARE up to 1 in
-- LUCK_SHARE_KNEE, then evenly in decades to LUCK_SHARE_MILLION at 1 in a
-- million, from there evenly in decades to LUCK_SHARE_FLOOR at 1 in
-- LUCK_SHARE_FLOOR_AT (2.45 times less a decade: 1.2% at 1 in 10 million),
-- then evenly in decades to LUCK_SHARE_TRILLION at 1 in
-- LUCK_SHARE_TRILLION_AT (1.5 times less a decade: 0.33% at 1 in a
-- billion, 0.22% at 10 billion, 0.15% at 100 billion), and
-- LUCK_SHARE_TRILLION from there on.
function Config.luckShare(chance: number): number
	return Config.luckShareAt(math.log10(math.max(1, chance)))
end

-- The same for a socket `d` decades rare (Config.decades).
function Config.luckShareAt(d: number): number
	local top = Config.LUCK_RARER_SHARE
	local million = Config.LUCK_SHARE_MILLION
	local floorAt = math.log10(Config.LUCK_SHARE_FLOOR_AT)
	if d >= floorAt then
		local floor = Config.LUCK_SHARE_FLOOR
		local f = math.min(1, (d - floorAt) / (math.log10(Config.LUCK_SHARE_TRILLION_AT) - floorAt))
		return floor * (Config.LUCK_SHARE_TRILLION / floor) ^ f
	end
	if d >= 6 then
		local f = math.min(1, (d - 6) / (math.log10(Config.LUCK_SHARE_FLOOR_AT) - 6))
		return million * (Config.LUCK_SHARE_FLOOR / million) ^ f
	end
	local knee = math.log10(Config.LUCK_SHARE_KNEE)
	if d <= knee then
		return top
	end
	return top * (million / top) ^ ((d - knee) / (6 - knee))
end

-- A 1-in-`chance` material's luck (above): 1 for anything commoner than
-- HAMMER_LUCK_NAILS.
function Config.hammerLuck(chance: number): number
	local c = math.max(1, chance)
	local d = math.max(math.log10(c), 1)
	local nails = Config.HAMMER_LUCK_NAILS
		* d ^ Config.HAMMER_LUCK_EXP
		* Config.HAMMER_LUCK_GROWTH ^ (d - 1)
	return math.max(1, c / math.min(nails, 1 / Config.luckShare(c)))
end

-- The same as decades (log10 of the luck) for a material `d` decades rare,
-- past what a number holds as well (Config.decades).
function Config.hammerLuckDecades(d: number): number
	local rare = math.max(d, 0)
	local dd = math.max(rare, 1)
	local nails = Config.HAMMER_LUCK_NAILS
		* dd ^ Config.HAMMER_LUCK_EXP
		* Config.HAMMER_LUCK_GROWTH ^ (dd - 1)
	return math.max(0, rare - math.log10(math.min(nails, 1 / Config.luckShareAt(rare))))
end

-- The decades of the power (HAMMER_POWER * chance ^ HAMMER_POWER_EXP) of a
-- material `d` decades rare.
function Config.powerDecades(d: number): number
	return math.log10(Config.HAMMER_POWER) + Config.HAMMER_POWER_EXP * math.max(d, 0)
end

-- Pity (Logic/Pity): after enough nails in a row with nothing rarer than
-- the hammer's socket, the next one is. "Enough" is `stretch` times the
-- nails the hammer's own luck takes on average to turn one up, rounded up:
-- `early` times for a socket of 1 in 10^fromDecade or commoner, rising
-- evenly (in decades) to `late` times at 1 in 10^toDecade and rarer. So
-- the starter's socket (Birch, 1 in 9) is owed one after 14 nails, a
-- 1 in 10,000 socket after about 79, a 1 in 100,000 one after about 89,
-- a 1 in a million one after about 112, a 1 in 100M one after about
-- 800 and a 1 in a trillion one after about 4,000 (at their full luck; a
-- luck socket's own wait is 1 / Config.luckShare: 29 nails up to 1 in
-- 500,000, more past it, 200 at 1 in 100 million, 1,000 from 1 in a
-- trillion on). A streak
-- that long comes about e^-stretch of the time (22% early, 2% at the
-- top), so pity mostly rescues bad luck. The owed nail lands within `reach` times the next
-- material up from the socket (unless its draw was luckier anyway), so it
-- doesn't hand out the far finds that set the climb's pace.
Config.PITY = {
	enabled = true,
	early = 1.5,
	late = 4,
	fromDecade = 1,
	toDecade = 8,
	reach = 3,
}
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
	wood = { "control", "power", "control", "luck", "luck" },
	stone = { "power", "control", "power", "control", "luck" },
	metal = { "power", "luck", "power", "control", "luck" },
	gem = { "luck", "control", "luck", "power", "power" },
	organic = { "control", "power", "luck", "control", "power" },
	elemental = { "control", "power", "luck", "luck", "control" },
	cosmic = { "luck", "control", "power", "luck", "control" },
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
	lightning = "power",
	stormstone = "power",
	thunderstone = "power",
} :: { [string]: Types.Specialty }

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
		decades = math.log10(math.max(1, spec.chance)),
		family = spec.family,
		color = spec.color,
		accent = spec.accent,
		impact = spec.impact,
		robloxMaterial = spec.robloxMaterial,
		boss = spec.boss,
		hammer = hammerId,
		specialty = specialty,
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
		headColor = spec.headColor or spec.color,
		handleColor = spec.handleColor or HANDLE_BY_FAMILY[spec.family] or darker(spec.color, 0.45),
	}
	table.insert(Config.HAMMERS, template)
end

---------------------------------------------------------------------------
-- Loops (request: "after 1 in 1 quadrillion, make the track of materials
-- start over, but with Transcendent x, where x is the material so that it
-- infinitely loops, the rarity and stats still going up, starting from 1
-- in 1 quadrillion. After transcendent, it is Omnipotent, then 10 more
-- words, then goes back to Transcendent (2) x, then repeats").
-- Past the rarest material the track (LOOP_TRACK: every material but the
-- bosses', commonest first) comes round again, LOOP_SPAN times rarer each
-- time round, under a word of LOOP_WORDS: loop 1 runs from Transcendent
-- Balsa (1 in 2 quadrillion) to Transcendent The Final Final Nail (1 in
-- 10^30), loop 2 from Omnipotent Balsa, and so on; when the words run out
-- they start over with a count, "Transcendent (2) Balsa" (loop 13).
-- A loop material is its base material (looks, family, slot, sounds) with
-- its own id ("balsa+1": the loop after a "+", which every look already
-- strips), name, chance and rarity. Every stat that comes from a chance
-- (power, luck, control, coins, and how hard a nail is) keeps growing with
-- it. Its rarity is its base's under the loop's word ("Transcendent
-- Common"), worn like its base's: the colours start over with the track
-- (Config.loopRarity).
-- Loop materials aren't listed (Config.MATERIALS stays the base track):
-- Config.MATERIAL_BY_ID makes one when asked for its id, and
-- Logic/Materials rolls and orders them.
-- *Call*: the ten words after Omnipotent, Ascendant to Zenith, none of
-- them a rarity's name already.
-- *Call*: LOOP_SPAN is a quadrillion, the base track's own span from 1 in
-- 1: Transcendent Balsa is twice as rare as The Final Final Nail, as Balsa
-- is twice 1 in 1.
-- The loops used to stop at the 19th, Sublime (2), whose rarest is 1 in
-- 10^300, since a Roblox number stops at about 1.8 x 10^308. Now they go on
-- (request: "Make loops endless"): past that, a material's rarity and the
-- stats from it are kept as decades (Config.decades), and a loop's
-- materials are found by their decades, LOOP_DECADES more each time round.
-- *Call*: LOOP_MAX, ten million loops ("Empyrean (833334) The Final
-- Final Nail", 1 in 10^150,000,015). At the pace of the last loops (each
-- takes far longer than the whole base track) no one could reach it in a
-- lifetime of play, and every score still fits a leaderboard exactly up
-- to it (Logic/Leaderboard). A player who reaches its last material keeps
-- finding it.
---------------------------------------------------------------------------
Config.LOOP_SPAN = 1e15
-- log10(LOOP_SPAN)
Config.LOOP_DECADES = 15
Config.LOOP_MAX = 10000000
Config.LOOP_WORDS = {
	"Transcendent",
	"Omnipotent",
	"Ascendant",
	"Empyrean",
	"Supreme",
	"Hallowed",
	"Sublime",
	"Paramount",
	"Immortal",
	"Almighty",
	"Unfathomable",
	"Zenith",
}

Config.LOOP_TRACK = {} :: { MaterialDef }
for _, material in Config.MATERIALS do
	if not material.boss then
		table.insert(Config.LOOP_TRACK, material)
	end
end

-- The word a loop goes by: "Transcendent" (1), "Omnipotent" (2), ...,
-- "Zenith" (12), "Transcendent (2)" (13), ...
function Config.loopWord(loop: number): string
	local words = Config.LOOP_WORDS
	local word = words[(loop - 1) % #words + 1]
	local round = (loop - 1) // #words + 1
	return if round > 1 then `{word} ({round})` else word
end

-- A base chance in loop `loop` (0: the base track itself); math.huge
-- past what a number holds (then see Config.loopDecades).
function Config.loopChance(chance: number, loop: number): number
	return chance * Config.LOOP_SPAN ^ loop
end

-- A base material's decades in loop `loop` (0: the base track itself).
function Config.loopDecades(decades: number, loop: number): number
	return decades + Config.LOOP_DECADES * loop
end

-- The rarest a loop material can be, as decades (the last loop's last
-- material).
Config.LOOP_TOP_DECADES =
	Config.loopDecades(Config.LOOP_TRACK[#Config.LOOP_TRACK].decades, Config.LOOP_MAX)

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
-- the nail's own tightening (WINDOW_PER_DECADE):
--   control = 1 + CONTROL_SCALE * log10(1 + power / 10)
-- (1 in 100: x1.15, 1 in 10,000: x1.29, 1 in a million: x1.43, 1 in 100
-- million x1.58, 1 in 400 million x1.62, 1 in 3 billion x1.68, 1 in 100
-- billion x1.79, 1 in 100 trillion x2.01, 1 in a quadrillion x2.08). It
-- had a cap just past the rarest handle's, so no handle reached it (1.6
-- until the rarest went from 1 in 99 million to 1 in 400 million, 1.65
-- until it went on to 1 in 3 billion, 1.7 until 1 in 100 billion, 1.8
-- until 1 in 100 trillion, 2.05 until 1 in a quadrillion; see the loops
-- below for the rest).
Config.CONTROL_SCALE = 0.1

-- A handle of a 1-in-`chance` material's control at full strength
-- (Logic/Parts.baseControl).
function Config.controlAt(chance: number): number
	local power = Config.HAMMER_POWER * math.max(1, chance) ^ Config.HAMMER_POWER_EXP
	return 1 + Config.CONTROL_SCALE * math.log10(1 + power / 10)
end

-- The same for a material `d` decades rare, past what a number holds as
-- well (Config.decades).
function Config.controlAtDecades(d: number): number
	return 1 + Config.CONTROL_SCALE * Config.log10OnePlus(Config.powerDecades(d) - 1)
end

-- Loops (Config.LOOP_*): control keeps growing through them (x2.08 at the
-- end of the base track, x3.2 at the end of loop 1, x22.6 at the end of
-- loop 19, about x1,080 at loop 1,000), with no cap since the loops went on
-- for good (request: "Make loops endless"; it sat just past the rarest
-- handle: 2.12 while the base track ended at 1 in a quadrillion, 22.64
-- while the loops stopped at the 19th). A loop nail's windows narrow
-- further in step (Logic/Run.windowFloor), so a handle as rare as a loop
-- nail times it as the base track's rarest handle does its own.

---------------------------------------------------------------------------
-- Money: every material broken pays coins, rarer ones more:
--   coins = COIN_BASE * chance ^ COIN_EXP, rounded
-- (1 in 2: 13, 1 in 100: 63, 1 in 10,000: 398, 1 in a million: 2,512, 1 in
-- 100 million: 15,849, 1 in 400 million: 27,595, 1 in 3 billion: 61,780).
-- The 2x Money pass and Midas potions multiply it.
-- *Call*: coins stop growing at 1 in COIN_TOP (10^300, where the loops
-- used to end: about 10^121 a break), so a wallet, which is saved, never
-- passes what a number holds now that the loops go on (request: "Make
-- loops endless"). Nothing costs anywhere near that.
---------------------------------------------------------------------------
Config.COIN_BASE = 10
Config.COIN_EXP = 0.4
Config.COIN_TOP = 1e300

---------------------------------------------------------------------------
-- Potions (Logic/Potions). Six tiers, commonest first. A tier's `weight` is
-- how often the market stocks a potion of it, `stock` how many of each
-- such offer one player may buy in a rotation, `price` its coins (times
-- its kind's `cost`).
---------------------------------------------------------------------------
Config.POTION_TIERS = {
	{ id = "Common", order = 1, weight = 40, stock = 10, price = 450, color = "#D9CFC4" },
	{ id = "Uncommon", order = 2, weight = 27, stock = 6, price = 1800, color = "#7FDB6A" },
	{ id = "Rare", order = 3, weight = 17, stock = 4, price = 7500, color = "#5FB0FF" },
	{ id = "Epic", order = 4, weight = 10, stock = 2, price = 30000, color = "#C084FF" },
	{ id = "Legendary", order = 5, weight = 4.5, stock = 1, price = 120000, color = "#FFC23D" },
	{ id = "Mythic", order = 6, weight = 1.5, stock = 1, price = 450000, color = "#FF5E7E" },
} :: { Types.PotionTierDef }

-- What each kind of potion does, and at each tier it comes in, how strong
-- ({ strength, minutes }). Each works for its minutes from when drunk.
--   luck       luck times strength
--   power      the head's power times strength
--   midas      coins from breaks times strength
--   haste      the hammer sways (and AUTO strikes) strength times as fast
--   twin       a strength chance that each break's material comes twice
--   reach      AUTO hammers materials up to strength times as rare, x2 at
--              every tier: its tier sets only how long it lasts
--   sledge     every AUTO strike drives its nail home in one
-- `market` (1 if left out) is how often a kind is drawn against the
-- others of its tier in the market.
--
-- Potion nerf (request: "Remove control potions. Make the wheel blessing
-- only x1.2. Halve potion effects. Triple the shop refresh cooldown. Make
-- luck potions appear 1/5 as often", then "Make them cost 3 times as much
-- as well", "Halve their durations as well, unless it is 1 min"): every
-- boost over x1 is half what it was (x2 is x1.5, x1.5 is x1.25) and every
-- chance half (Twin, Fortune); Sledge works or doesn't, so its strength is
-- as it was. Every timed potion lasts half as long (none lasted 1 minute;
-- Fortune's materials are a count, not minutes, so they stay). The tier
-- prices above are three times what they were.
--
-- Steady Hand and Instant Drive are gone (request: "Remove steady hand
-- potions", "Remove instant drive"); profile v15 pays held ones back.
-- So is Fortune (request: "Remove fortune potions"); profile v21 pays
-- held ones back.
Config.POTION_KINDS = {
	{
		id = "luck",
		name = "Luck",
		icon = "clover",
		color = "#5FD16B",
		cost = 1,
		-- at most x1.5: it was x2 at most (request: "nerf luck potions such
		-- that the strongest luck potion is x2"), halved over x1
		tiers = { { 1.05, 1.5 }, { 1.1, 2 }, { 1.175, 2.5 }, { 1.25, 3 }, { 1.375, 4 }, { 1.5, 5 } },
		-- a fifth as often as it was (Logic/Potions.pick). In the market
		-- 1/9.75 against each other potion of its tier makes Luck 4.7%
		-- of the offers (23.7% it was; 1/11.5 did it with six offers a
		-- restock, fewer repeats now): the market never shows
		-- a potion twice, so once the other Commons are taken Luck keeps
		-- coming up, and the weight has to be low.
		market = 1 / 9.75,
	},
	{
		id = "power",
		name = "Power",
		icon = "hammer",
		color = "#FF7A45",
		cost = 1,
		tiers = { { 1.125, 1.5 }, { 1.25, 2 }, { 1.5, 2.5 }, { 2, 3 }, { 2.5, 4 }, { 3.5, 5 } },
	},
	{
		-- request: "Add a potion that doubles auto threshold by 2, with
		-- variants across tiers including common, tiers affecting duration
		-- instead". x2 AUTO reach at every tier; a rarer one lasts longer.
		-- Drinking one while another works adds its time, whatever their
		-- tiers (Logic/Potions.drink: their strength is the same). Every
		-- tier lasts twice as long as it did (request: "double the time of
		-- all auto reach potions"): 2 to 20 minutes was 4 to 40.
		id = "reach",
		name = "Auto Reach",
		icon = "spark4",
		color = "#5AA8FF",
		cost = 1,
		tiers = { { 2, 4 }, { 2, 6 }, { 2, 10 }, { 2, 16 }, { 2, 24 }, { 2, 40 } },
	},
	{
		id = "midas",
		name = "Midas",
		icon = "coin",
		color = "#FFD34D",
		cost = 1.25,
		tiers = { nil, { 1.25, 2 }, { 1.5, 2.5 }, { 2, 3 }, { 2.5, 4 }, { 3, 5 } },
	},
	{
		id = "haste",
		name = "Haste",
		icon = "spark4",
		color = "#7FE8D8",
		cost = 1.25,
		tiers = { nil, nil, { 1.075, 1.5 }, { 1.125, 2 }, { 1.175, 2.5 }, { 1.25, 3 } },
	},
	{
		id = "twin",
		name = "Twin Finds",
		icon = "cubes",
		color = "#FFB347",
		cost = 1.5,
		tiers = { nil, nil, nil, { 0.125, 2 }, { 0.25, 2.5 }, { 0.5, 3 } },
	},
	{
		id = "sledge",
		name = "Sledge",
		icon = "hammer",
		color = "#FF8A3A",
		cost = 2,
		tiers = { nil, nil, nil, nil, { 1, 1 }, { 1, 2 } },
	},
	-- Only from the Daily Wheel (Config.WHEEL), never in the market
	-- (`wheelOnly`). Request: "make potions in the daily wheel all unique
	-- potions, some even having special effects. make their durations long,
	-- around 3h minimum". Twelve kinds, one a slice; the names, effects,
	-- odds and times are calls.
	--   blessing     the final luck (everything else's luck together) times
	--                strength. Its time runs on while you're away too
	--                (`realTime`): a Mythic one is half a day's luck.
	--   elixir       luck and power both times strength, over the potions
	--                of those kinds (it stacks with them)
	--   clockwork    AUTO hammers materials up to strength times as rare,
	--                and adds its x2 more to an Auto Reach potion or Long
	--                Arm (x2 becomes x4) instead of taking its place
	--                (request: "make the 3h one triple the auto reach, or
	--                an additional x2 when stacked with other auto reach
	--                effects")
	--   treasure     1 slab in strength pays strength times its coins
	--   merchant     the market's prices less this share
	--   mirror       every break's material comes twice
	--   hourglass    potions drunk while it works last strength times as
	--                long (not another Hourglass)
	--   phoenix      this share of the nails you snap come back by
	--                themselves
	--   quicksilver  your own hits sweep the slab they break off as AUTO's
	--                do, so the next is there at once
	--   token        each augment token counts for strength of them (how
	--                often they come stays as it is)
	--   tide         each slab is rolled at strength times the luck or at
	--                1/strength of it, an even draw
	--   comet        every COMET_EVERY-th slab is rolled at strength times
	--                the luck
	{
		id = "blessing",
		name = "Blessing",
		icon = "clover",
		color = "#FFE38A",
		cost = 3,
		wheelOnly = true,
		realTime = true,
		-- the Mythic one x1.2 (request: "Make the wheel blessing only
		-- x1.2"; it was x1.5) for 12 h. The Legendary one is no longer on
		-- the wheel: it's here for the ones won before
		tiers = { nil, nil, nil, nil, { 1.125, 60 }, { 1.2, 720 } },
	},
	{
		id = "elixir",
		name = "Elixir",
		icon = "star",
		color = "#FF8FD8",
		cost = 3,
		wheelOnly = true,
		-- x1.5 for 7.5 minutes until the wheel's potions went to hours
		tiers = { nil, nil, nil, nil, { 1.25, 180 } },
	},
	{
		id = "clockwork",
		name = "Clockwork",
		icon = "spark4",
		color = "#4F86FF",
		cost = 3,
		wheelOnly = true,
		tiers = { nil, nil, nil, { 3, 180 } },
	},
	{
		id = "treasure",
		name = "Treasure",
		icon = "coin",
		color = "#E0485A",
		cost = 3,
		wheelOnly = true,
		tiers = { nil, nil, nil, { 50, 240 } },
	},
	{
		id = "merchant",
		name = "Merchant",
		icon = "coin",
		color = "#A6D04A",
		cost = 3,
		wheelOnly = true,
		tiers = { nil, nil, { 0.5, 360 } },
	},
	{
		id = "mirror",
		name = "Mirror",
		icon = "cubes",
		color = "#B9A5FF",
		cost = 3,
		wheelOnly = true,
		tiers = { nil, nil, nil, { 1, 180 } },
	},
	{
		id = "hourglass",
		name = "Hourglass",
		icon = "star",
		color = "#EBCB8B",
		cost = 3,
		wheelOnly = true,
		tiers = { nil, nil, { 2, 360 } },
	},
	{
		id = "phoenix",
		name = "Phoenix",
		icon = "star",
		color = "#FF6A2E",
		cost = 3,
		wheelOnly = true,
		tiers = { nil, nil, nil, { 0.5, 240 } },
	},
	{
		id = "quicksilver",
		name = "Quicksilver",
		icon = "hammer",
		color = "#C2CCDA",
		cost = 3,
		wheelOnly = true,
		tiers = { nil, nil, nil, nil, { 1, 180 } },
	},
	{
		id = "token",
		name = "Token",
		icon = "coin",
		color = "#E39A5C",
		cost = 3,
		wheelOnly = true,
		tiers = { nil, nil, nil, nil, { 2, 180 } },
	},
	{
		id = "tide",
		name = "Tide",
		icon = "clover",
		color = "#2CC5C0",
		cost = 3,
		wheelOnly = true,
		tiers = { nil, nil, nil, nil, { 2, 240 } },
	},
	{
		id = "comet",
		name = "Comet",
		icon = "star",
		color = "#7C6CFF",
		cost = 3,
		wheelOnly = true,
		tiers = { nil, nil, nil, nil, nil, { 10, 360 } },
	},
} :: { Types.PotionKindDef }
-- a Comet Potion lifts the luck of every this many slabs
Config.COMET_EVERY = 50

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
-- a timed potion's time runs up to this many minutes when topped up (or
-- twice its own, for one longer than half of that: a Blessing)
Config.POTION_MAX_MINUTES = 60

---------------------------------------------------------------------------
-- The market (Logic/Market): the same offers in every server, a fresh set
-- every ROTATION seconds, each a potion of a tier drawn by its weight.
---------------------------------------------------------------------------
-- A fresh set every 30 minutes (request: "Triple the shop refresh
-- cooldown"; it was 10). `tries`: draws of a potion already on offer
-- before a slot moves up a tier (Logic/Market.offers). Four potions a
-- restock (request: "Try running it with only 4 potions per refresh",
-- then "Make a ui with 4 slots for the shop as well"; it was 6).
Config.MARKET = { rotation = 1800, slots = 4, seed = 7331, tries = 3 }

---------------------------------------------------------------------------
-- Robux. The ids and prices are the ones on the Creator Dashboard
-- (request: "here are the passes and products and their ids, add them
-- in"); the dashboard's names differ (Big Stock, Double Money, Longer
-- Potions, Rewind) and the game keeps its own. A price here is only what
-- the button shows: Roblox charges the dashboard's, so keep them equal.
-- An id of 0 means not made yet: the buy button says so outside Studio,
-- and in Studio it grants at once for testing (Systems/Store).
---------------------------------------------------------------------------
-- The group to join to use AUTO (0 would make AUTO free for all). It is the
-- group that owns the experience (request: "Require group join").
Config.GROUP_ID = 129934499

-- Game passes: bought once, kept for good. The lines are the user's
-- ("change these descriptions to: ...").
Config.PASSES = {
	{
		id = "money",
		name = "2x Money",
		description = "Gain twice as much gold.",
		icon = "coin",
		gamePassId = 2130435585,
		robux = 99,
	},
	{
		id = "brew",
		name = "Long Brews",
		description = "Potions last 1.5x Longer.",
		icon = "star",
		gamePassId = 2129497592,
		robux = 49,
	},
	{
		id = "stock",
		name = "Big Market",
		description = "Market Stock is Doubled.",
		icon = "cubes",
		gamePassId = 2130045652,
		robux = 99,
	},
	{
		id = "vip",
		name = "VIP",
		description = "x1.2 Final Luck, +1 Daily Spin",
		icon = "crown",
		gamePassId = 2128831619,
		robux = 249,
	},
} :: { Types.PassDef }
Config.PASS_MONEY = 2 -- coins times this with the 2x Money pass
-- final luck times this with VIP (request: "remove lucky forge, make vip
-- give x1.2 luck"; the Lucky Forge pass, x1.5, is gone)
Config.PASS_VIP_LUCK = 1.2
Config.PASS_BREW = 1.5 -- potions' minutes times this
Config.PASS_STOCK = 2

-- Starter packs: each bought once (developer products; the button goes
-- once it is bought).
Config.STARTER_PACKS = {
	{
		id = "starter",
		name = "Starter Pack",
		productId = 3748056853,
		robux = 99,
		coins = 25000,
		-- Haste where Control was (Control potions are gone); three
		-- Uncommon Power where its three Basic Potion Packs were (packs are
		-- gone: request "Remove potion packs and the ability to buy them")
		potions = { luck3 = 2, power3 = 2, haste3 = 2, power2 = 3 },
	},
	{
		id = "forger",
		name = "Forger's Bundle",
		productId = 3748057011,
		robux = 199,
		coins = 200000,
		-- Auto Reach where Overdrive was (Overdrive potions are gone); three
		-- Rare Power where its three Greater Potion Packs were
		potions = { luck4 = 2, reach4 = 1, twin4 = 1, power3 = 3 },
	},
} :: { Types.StarterPackDef }

-- Retrying a lost nail: one revive for a nail of any rarity (request:
-- "only one rewind product is necessary, just make all of them one 9
-- robux revive"; the dashboard's Rewind product costs 19 R$, so the
-- button shows 19). There were three, by the lost material's rarity
-- (9, 29 and 79 R$); credits bought for them carry over to this one
-- (Market.foldRetries). The list keeps its bands (`below`: chances under
-- it) in case more are wanted again. A retry bought is a credit; the lost
-- nail comes back at once if it was lost in the last RETRY_WINDOW seconds,
-- otherwise the credit waits for the next nail lost.
Config.RETRY_PRODUCTS = {
	{ id = "revive", below = math.huge, productId = 3748057119, robux = 19 },
} :: { Types.RetryProductDef }
Config.RETRY_WINDOW = 20
-- no retry is offered for materials commoner than 1 in this (the next one
-- comes along soon enough)
Config.RETRY_MIN_CHANCE = 10
-- receipts remembered per profile, newest kept (ProcessReceipt is
-- answered from these if Roblox asks again)
Config.RECEIPTS_KEPT = 200

---------------------------------------------------------------------------
-- The Daily Wheel (Logic/Wheel): spun for potions found nowhere else, a
-- different one on every slice, each working for hours (request: "make
-- potions in the daily wheel all unique potions, some even having special
-- effects. make their durations long, around 3h minimum"). `spins` a day
-- for everyone, `vipSpins` with the
-- VIP pass; the day turns at 00:00 UTC and spins left over don't carry on.
-- Every segment is drawn as big as the others; its `weight` (out of their
-- total, 100 here) is its real chance, written on it. A player's first spin
-- ever lands on `first`'s segment: the 1% Mythic Blessing (x1.2 final luck
-- for 12 hours). Segments go round clockwise from the top.
---------------------------------------------------------------------------
Config.WHEEL = {
	day = 86400,
	spins = 1,
	vipSpins = 2,
	first = "blessing6",
	segments = {
		-- the tiers and chances are where they were
		{ potion = "treasure4", count = 1, weight = 13 },
		{ potion = "merchant3", count = 1, weight = 11 },
		{ potion = "elixir5", count = 1, weight = 10 },
		{ potion = "mirror4", count = 1, weight = 9 },
		{ potion = "hourglass3", count = 1, weight = 13 },
		{ potion = "blessing6", count = 1, weight = 1 },
		{ potion = "clockwork4", count = 1, weight = 8 },
		{ potion = "tide5", count = 1, weight = 8 },
		{ potion = "phoenix4", count = 1, weight = 10 },
		{ potion = "quicksilver5", count = 1, weight = 6 },
		{ potion = "token5", count = 1, weight = 7 },
		{ potion = "comet6", count = 1, weight = 4 },
	} :: { Types.WheelSegment },
}

---------------------------------------------------------------------------
-- Workshop upgrades (Logic/Upgrades), bought for good on the Market's
-- Upgrades tab with coins and materials; each puts its prop in the
-- workshop (request: "in market, make an upgrades tab. this tab allows you
-- to buy permanant upgrades in your workshop, like an anvil, cauldron,
-- statue, etc. that appear in your workshop when you buy them").
--
-- Prices follow the progression simulation (nonstop play with potions,
-- docs/expansion.md): an upgrade of `stage` n is meant to be bought at
-- about the play time STAGE_HOURS[n] gives, so there is always one to work
-- toward and never all at once (request: "balance them in a way that
-- allows for all of these upgrades are something to work to in every
-- single stage of gameplay, and not all in one shot"). Its coins are about
-- a third of what a player has earned by then, and its materials come
-- from the rarities they are finding then. The first eight (stages 1-3,
-- Anvil to Moonstone Altar) are priced instead so that a player saving
-- for them buys one about every 14 minutes on the way from their first
-- find to 1 in a million (at 8, 22, 35, 48, 62, 76, 90 and 106 minutes in
-- the simulation), the Altar about when 1 in a million first comes up
-- (request: "this should also spread the upgrades apart more from 1 to
-- 1m"). Was 600 / 2,500 / 8,000 / 25,000 / 45,000 / 200,000 / 600,000 /
-- 1,200,000 coins, bought at 8, 13, 22, 34, 45, 67, 93 and 120 minutes.
-- The sixth was the Cauldron; the Socket Lens took its place, price and
-- lots (request: "Remove cauldron. Instead, put the upgrade that lets you
-- auto up to the socket rarity in its place"), and the Apprentice and
-- Altar came down (250,000 and 320,000 coins before) so they still come
-- 14 minutes apart. A lot takes materials at least
-- as rare as its rarity (of its family, if it names one): the commonest
-- that will do and spare copies first, so a late player pays an early lot
-- with what they have now. The materials stay in the collection.
--
-- The luck shrines (the major ones) each change the whole forge, its
-- colours or where it stands (THEMES): x1.04 to x1.10, x1.64 all told.
---------------------------------------------------------------------------
-- The upgrades are switched off for now (request: "remove the upgrades for
-- now. make it such that the auto animation upgrade is the default"): no
-- Upgrades tab in the Market, nothing to buy, no props or forge themes, no
-- coins or materials while away, and what a player already bought does
-- nothing (it stays on their profile). Everyone has the Slab Chute's quick
-- swap, and a blow drives as deep as it can, as before the Anvil (Logic/
-- Upgrades.none). Everything else about them is still here; set this to
-- true to bring them back.
Config.UPGRADES_ENABLED = false

-- The plaza is switched off: nothing leads there since its button went.
-- It isn't built and its meshes aren't loaded. Everything about it is
-- still here; set this to true to bring it back.
Config.PLAZA_ENABLED = false

-- The sandbox is switched off for now (request: "remove the sandbox for
-- now"): no Sandbox tab, no field or plots, its meshes aren't loaded and
-- nothing answers its remotes. What a player built and crafted stays in
-- their profile, untouched, and is back when it is. Everything about it
-- is still here (Systems/Sandbox, Client.Sandbox, Logic/Plot); set this
-- to true to bring it back. (With the plaza on as well, both would answer
-- "Travel" and both send players walking: bring back one at a time.)
Config.SANDBOX_ENABLED = false

---------------------------------------------------------------------------
-- Augment tokens and augments (request: "Make augument tokens. These appear
-- 1 in 100, 1 in 1000, 1 in 10000 and 1 in 100000, and arent affected by
-- luck or power. ... Tokens can be used to be exchanged for equippable
-- auguments ... Only 1 augument can be equipped at once which provides
-- special effects while equipped").
--
-- A token comes up in a slab's place, by a draw of its own (Logic/Rng.
-- TOKEN, Logic/Run): exactly 1 in `chance` of all slabs, whatever the luck,
-- the hammer, the potions or pity. It takes TOKEN_HITS Perfect hits from
-- any hammer, whatever its power and the combo; its timing narrows by its
-- own rarity alone. Shaped like a MaterialDef so the bench and the banner
-- can treat it as a slab, but it isn't a material: it never enters the
-- stash, the hammer or the Materials page (Config.MATERIAL_BY_ID doesn't
-- know it; Logic/Materials.get does).
---------------------------------------------------------------------------
Config.TOKEN_HITS = 3
local function token(tier: string, chance: number, color: string): MaterialDef
	return {
		id = `token{string.lower(tier)}`,
		name = `{tier} Token`,
		description = "Exchange it for augments in the Market.",
		chance = chance,
		decades = math.log10(chance),
		family = "metal",
		color = color,
		impact = "metal",
		robloxMaterial = "Metal",
		hammer = "",
		specialty = "all",
		token = tier,
	}
end
-- Commonest first.
Config.TOKENS = {
	token("Bronze", 100, "#8A6A45"),
	token("Silver", 1000, "#C3C7CC"),
	token("Gold", 10000, "#E2B24A"),
	token("Prismatic", 100000, "#3E9FB0"),
} :: { MaterialDef }

-- Commonest tier first. 1,000 slabs (an hour or so of play) bring about 10
-- bronze, 1 silver, a tenth of a gold and a hundredth of a prismatic token:
-- the first augment comes within the first hour, the silver ones over the
-- first evenings, the gold ones after 10,000 slabs and more, the prismatic
-- ones are for the long run.
Config.AUGMENTS = {
	{
		id = "cushion",
		name = "Cushion",
		blurb = "A miss halves your combo instead of ending it.",
		tier = "Bronze",
		cost = { tokenbronze = 3 },
		effect = { cushion = 0.5 },
	},
	-- request: "make long arm do x1.5 instead, and become x2.5 with potions":
	-- what it adds goes on top of an Auto Reach potion's x2 (Logic/Stats)
	{
		id = "tipjar",
		name = "Tip Jar",
		blurb = "Slabs you break with Perfect hits alone pay 3x coins.",
		tier = "Bronze",
		cost = { tokenbronze = 5 },
		effect = { tip = 3 },
	},
	{
		id = "longarm",
		name = "Long Arm",
		blurb = "AUTO takes slabs 1.5x rarer, or 2.5x with an Auto Reach potion.",
		tier = "Bronze",
		cost = { tokenbronze = 8 },
		effect = { reach = 1.5 },
	},
	{
		id = "headstart",
		name = "Head Start",
		blurb = "Every nail starts a third of the way in.",
		tier = "Silver",
		cost = { tokensilver = 1, tokenbronze = 10 },
		effect = { headStart = 1 / 3 },
	},
	{
		id = "safetypin",
		name = "Safety Pin",
		blurb = "Nails only snap after 5 off-center strikes instead.",
		tier = "Silver",
		cost = { tokensilver = 2, tokenbronze = 15 },
		effect = { offSnap = 5 },
	},
	{
		id = "pouch",
		name = "Potion Pouch",
		blurb = "Every 100th slab you break has a potion inside.",
		tier = "Silver",
		cost = { tokensilver = 3, tokenbronze = 20 },
		effect = { pouch = 100 },
	},
	{
		id = "domino",
		name = "Domino",
		blurb = "A Perfect break has a 1 in 3 chance to break the next slab too, if it's no rarer than your socket.",
		tier = "Gold",
		cost = { tokengold = 1, tokensilver = 5 },
		effect = { domino = 1 / 3 },
	},
	{
		id = "haymaker",
		name = "Haymaker",
		blurb = "Every 5th hit in a row drives the nail all the way in.",
		tier = "Gold",
		cost = { tokengold = 1, tokensilver = 10 },
		effect = { haymaker = 5 },
	},
	{
		id = "streak",
		name = "Lucky Streak",
		blurb = "Luck climbs with your combo, up to 1.5x at 50 hits.",
		tier = "Gold",
		cost = { tokengold = 2, tokensilver = 10 },
		effect = { streakLuck = 1.5, streakAt = 50 },
	},
	{
		id = "ironwill",
		name = "Iron Will",
		blurb = "Your nails never snap.",
		tier = "Prismatic",
		cost = { tokenprismatic = 1, tokengold = 5 },
		effect = { noSnap = true },
	},
	{
		id = "secondlook",
		name = "Second Look",
		blurb = "Every slab is rolled twice, and you get the rarer one.",
		tier = "Prismatic",
		cost = { tokenprismatic = 1, tokengold = 8 },
		effect = { secondLook = true },
	},
	-- request: "Change destiny to the last augument, requiring 3 of the
	-- rarest tokens"
	{
		id = "destiny",
		name = "Destiny",
		blurb = "Auto can now work on every material.",
		tier = "Prismatic",
		cost = { tokenprismatic = 3 },
		effect = { autoAll = true },
	},
} :: { Types.AugmentDef }

---------------------------------------------------------------------------
-- Christmas (request: "make the workshop christmas themed. also, make snow
-- tokens. these tokens come in 1 in 200, and can be exchanged for a new row
-- of limited auguments. balance the row in a way that the first requires a
-- few, second a lot, and the last a challenge to get").
--
-- It lasts until CHRISTMAS_ENDS (Logic/Season): 6 January 2027, 00:00 UTC,
-- so the last of the twelve days is still in it. To end it at another
-- moment, change this one number (Unix seconds). Then the decorations come
-- down, no more Snow Tokens come up and their augments can't be exchanged
-- for; the ones a player has stay theirs and keep working.
---------------------------------------------------------------------------
Config.CHRISTMAS_ENDS = 1799193600

-- 1 in 200 of all slabs, by the same draw as the other tokens (a slab never
-- is two of them), and just like them otherwise.
Config.SNOW_TOKEN = token("Snow", 200, "#BCD9EA")

-- A strong hammer breaks 1,400 to 1,700 slabs an hour striking on every
-- swing, or with AUTO; 900 to 1,200 in easy play: 5 to 8 Snow Tokens. The
-- first is under an hour; the second about six; the third over twenty, an
-- hour and a half to two each day the season has left, less with the Sack's
-- own tokens on the way.
Config.SNOW_AUGMENTS = {
	{
		id = "snowball",
		name = "Snowball",
		blurb = "Each slab you break pays 2% more coins than the last, up to x2, until you lose one.",
		tier = "Snow",
		cost = { tokensnow = 5 },
		effect = { snowball = 0.02, snowballTop = 2 },
	},
	{
		id = "sack",
		name = "Santa's Sack",
		blurb = "Every 50th slab you break has a present inside: a potion, coins or a token.",
		tier = "Snow",
		cost = { tokensnow = 40 },
		effect = { sack = 50 },
	},
	{
		id = "twelvedays",
		name = "Twelve Days",
		blurb = "Every 12th slab comes with x12 luck.",
		tier = "Snow",
		cost = { tokensnow = 150 },
		effect = { giftEvery = 12, giftLuck = 12 },
	},
} :: { Types.AugmentDef }

-- What a present in Santa's Sack is: a token this often (a Snow Token at
-- Christmas, a bronze one after it), a potion as the market stocks them
-- this often, and coins the rest of the time: what this many slabs as rare
-- as the hammer's socket pay.
Config.SACK = { token = 0.2, potion = 0.4, coins = 10 }

-- Every token and every augment, the season's last.
local function also<T>(list: { T }, ...: T): { T }
	local out = table.clone(list)
	for _, item in { ... } do
		table.insert(out, item)
	end
	return out
end
Config.EVERY_TOKEN = also(Config.TOKENS, Config.SNOW_TOKEN)
Config.EVERY_AUGMENT = also(Config.AUGMENTS, table.unpack(Config.SNOW_AUGMENTS))

Config.UPGRADE_STAGES = {
	{ name = "First swings", hours = 0.25 },
	{ name = "Apprentice", hours = 0.85 },
	{ name = "Journeyman", hours = 1.5 },
	{ name = "Smith", hours = 6 },
	{ name = "Master", hours = 15 },
	{ name = "Grandmaster", hours = 40 },
	{ name = "Legend", hours = 100 },
	{ name = "Mythsmith", hours = 200 },
	{ name = "Forge-god", hours = 500 },
}

Config.UPGRADES = {
	-- 1: the first minutes
	{
		id = "anvil",
		name = "Anvil",
		blurb = "Common slabs break in a single hit. Without it, no blow drives more than half a nail.",
		stage = 1,
		coins = 600,
		lots = { { rarity = "Common", family = "stone", count = 12 } },
		effect = { oneBlow = true },
		prop = "Anvil",
	},
	{
		id = "chute",
		name = "Slab Chute",
		blurb = "AUTO sweeps a broken slab away and the next one drops at once.",
		stage = 1,
		needs = { "anvil" },
		coins = 8000,
		lots = {
			{ rarity = "Common", family = "wood", count = 25 },
			{ rarity = "Uncommon", count = 10 },
		},
		effect = { quickSwap = true },
		prop = "Chute",
	},
	-- 2: the first hour
	{
		id = "strongbox",
		name = "Strongbox",
		blurb = "Earn coins while you're away: the bench works on, one nail every 20 seconds, for up to 4 hours.",
		stage = 2,
		coins = 25000,
		lots = {
			{ rarity = "Uncommon", family = "metal", count = 15 },
			{ rarity = "Rare", count = 8 },
		},
		effect = { offlineCoins = true },
		prop = "Strongbox",
	},
	{
		id = "brazier",
		name = "Ember Brazier",
		blurb = "x1.04 luck. Turns the forge to autumn.",
		stage = 2,
		coins = 45000,
		lots = {
			{ rarity = "Rare", family = "elemental", count = 10 },
			{ rarity = "Rare", family = "wood", count = 10 },
		},
		effect = { luck = 1.04 },
		prop = "Brazier",
		theme = "ember",
	},
	{
		id = "grindstone",
		name = "Grindstone",
		blurb = "+10% coins from every break.",
		stage = 2,
		coins = 90000,
		lots = { { rarity = "Epic", family = "stone", count = 12 } },
		effect = { coins = 1.1 },
		prop = "Grindstone",
	},
	-- 3: Journeyman
	{
		id = "lens",
		name = "Socket Lens",
		blurb = "AUTO reaches as far as your socket's rarity. You can switch it off.",
		stage = 3,
		coins = 150000,
		lots = {
			{ rarity = "Epic", family = "metal", count = 15 },
			{ rarity = "Legendary", family = "elemental", count = 10 },
		},
		effect = { autoSocket = true },
		prop = "Lens",
	},
	{
		id = "apprentice",
		name = "Clockwork Apprentice",
		blurb = "Keeps the materials of the nails worked while you're away, if AUTO could break them.",
		stage = 3,
		needs = { "strongbox" },
		coins = 190000,
		lots = {
			{ rarity = "Legendary", family = "metal", count = 30 },
			{ rarity = "Mythic", count = 10 },
		},
		effect = { offlineMaterials = true },
		prop = "Apprentice",
	},
	{
		id = "altar",
		name = "Moonstone Altar",
		blurb = "x1.05 luck. Moonlit night over the forge.",
		stage = 3,
		coins = 215000,
		lots = {
			{ rarity = "Legendary", family = "gem", count = 18 },
			{ rarity = "Mythic", family = "gem", count = 6 },
		},
		effect = { luck = 1.05 },
		prop = "Altar",
		theme = "moonlit",
	},
	-- 4: Smith
	{
		id = "shelf",
		name = "Potion Shelf",
		blurb = "Potions stack up to 90 minutes instead of 60.",
		stage = 4,
		coins = 2000000,
		lots = {
			{ rarity = "Legendary", family = "wood", count = 40 },
			{ rarity = "Mythic", family = "organic", count = 20 },
		},
		effect = { potionMinutes = 90 },
		prop = "Shelf",
	},
	{
		id = "statue",
		name = "Smith's Statue",
		blurb = "x1.05 luck.",
		stage = 4,
		coins = 7000000,
		lots = {
			{ rarity = "Mythic", family = "stone", count = 100 },
			{ rarity = "Astral", count = 12 },
		},
		effect = { luck = 1.05 },
		prop = "Statue",
	},
	-- 5: Master
	{
		id = "scales",
		name = "Haggler's Scales",
		blurb = "Market potions cost 15% less.",
		stage = 5,
		coins = 9000000,
		lots = {
			{ rarity = "Mythic", family = "metal", count = 150 },
			{ rarity = "Cosmic", family = "gem", count = 25 },
		},
		effect = { discount = 0.15 },
		prop = "Scales",
	},
	{
		id = "lantern",
		name = "Night Lantern",
		blurb = "Time away counts for up to 12 hours.",
		stage = 5,
		needs = { "strongbox" },
		coins = 12000000,
		lots = {
			{ rarity = "Cosmic", family = "elemental", count = 30 },
			{ rarity = "Ethereal", count = 12 },
		},
		effect = { offlineHours = 12 },
		prop = "Lantern",
	},
	{
		id = "volcano",
		name = "Volcanic Forge Heart",
		blurb = "x1.07 luck. Moves the forge to the foot of a volcano.",
		stage = 5,
		coins = 18000000,
		lots = {
			{ rarity = "Astral", family = "elemental", count = 25 },
			{ rarity = "Celestial", count = 15 },
		},
		effect = { luck = 1.07 },
		prop = "ForgeHeart",
		theme = "volcano",
	},
	{
		id = "horseshoe",
		name = "Lucky Horseshoe",
		blurb = "Pity comes a quarter sooner.",
		stage = 5,
		coins = 25000000,
		lots = {
			{ rarity = "Mythic", family = "metal", count = 250 },
			{ rarity = "Ethereal", count = 25 },
		},
		effect = { pity = 0.75 },
		prop = "Horseshoe",
	},
	-- 6: Grandmaster
	{
		id = "bellows",
		name = "Great Bellows",
		blurb = "The bench works twice as fast while you're away.",
		stage = 6,
		needs = { "strongbox" },
		coins = 45000000,
		lots = {
			{ rarity = "Astral", family = "organic", count = 60 },
			{ rarity = "Divine", count = 25 },
		},
		effect = { offlineRate = 2 },
		prop = "Bellows",
	},
	{
		id = "wheelstand",
		name = "Fortune Wheel",
		blurb = "+1 Daily Wheel spin every day.",
		stage = 6,
		coins = 55000000,
		lots = {
			{ rarity = "Ethereal", family = "wood", count = 40 },
			{ rarity = "Exalted", count = 10 },
		},
		effect = { spins = 1 },
		prop = "WheelStand",
	},
	{
		id = "obelisk",
		name = "Frost Obelisk",
		blurb = "x1.07 luck. Moves the forge up among snowy peaks.",
		stage = 6,
		coins = 70000000,
		lots = {
			{ rarity = "Celestial", family = "gem", count = 40 },
			{ rarity = "Exalted", count = 20 },
		},
		effect = { luck = 1.07 },
		prop = "Obelisk",
		theme = "frost",
	},
	-- 7: Legend
	{
		id = "crucible",
		name = "Twin Crucible",
		blurb = "+5% chance a break's material comes twice.",
		stage = 7,
		coins = 120000000,
		lots = {
			{ rarity = "Divine", family = "metal", count = 40 },
			{ rarity = "Transcendent", count = 25 },
		},
		effect = { twin = 0.05 },
		prop = "Crucible",
	},
	{
		id = "sundial",
		name = "Canyon Sundial",
		blurb = "x1.08 luck. Moves the forge into a red-rock canyon.",
		stage = 7,
		coins = 260000000,
		lots = {
			{ rarity = "Transcendent", family = "stone", count = 30 },
			{ rarity = "Primordial", count = 8 },
		},
		effect = { luck = 1.08 },
		prop = "Sundial",
		theme = "canyon",
	},
	-- 8: Mythsmith
	{
		id = "hourglass",
		name = "Hourglass of Ages",
		blurb = "Time away counts for up to 24 hours.",
		stage = 8,
		needs = { "lantern" },
		coins = 450000000,
		lots = {
			{ rarity = "Transcendent", family = "cosmic", count = 40 },
			{ rarity = "Primordial", count = 20 },
		},
		effect = { offlineHours = 24 },
		prop = "Hourglass",
	},
	{
		id = "goldstone",
		name = "Gilded Grindstone",
		blurb = "+15% more coins from every break.",
		stage = 8,
		needs = { "grindstone" },
		coins = 700000000,
		lots = {
			{ rarity = "Eternal", family = "metal", count = 25 },
			{ rarity = "Infinite", count = 12 },
		},
		effect = { coins = 1.15 },
		prop = "Goldstone",
	},
	-- 9: Forge-god
	{
		id = "orrery",
		name = "Star Orrery",
		blurb = "x1.10 luck. Sets the forge under a starry mountain sky.",
		stage = 9,
		coins = 1100000000,
		lots = {
			{ rarity = "Primordial", family = "cosmic", count = 30 },
			{ rarity = "Absolute", count = 12 },
		},
		effect = { luck = 1.1 },
		prop = "Orrery",
		theme = "starfall",
	},
	{
		id = "eternal",
		name = "Eternal Flame",
		blurb = "x1.05 luck and +10% coins.",
		stage = 9,
		coins = 5000000000,
		lots = {
			{ rarity = "Absolute", family = "elemental", count = 40 },
			{ rarity = "Omnipotent", count = 40 },
		},
		effect = { luck = 1.05, coins = 1.1 },
		prop = "Flame",
	},
} :: { Types.UpgradeDef }

-- The forge themes the luck shrines unlock, picked on the Upgrades tab
-- (Client/Controllers/Theme): a colour grade over the workshop, the sky's
-- colours and the painting at the end of the yard (Shared/Textures
-- `backdrop`). nil grade values leave the game's own.
Config.THEMES = {
	{
		id = "ember",
		name = "Autumn",
		backdrop = "BackdropEmber",
		tint = "#FFE2C2",
		saturation = 0.1,
		brightness = 0,
		contrast = 0.04,
		sky = { "#E98A4F", "#F6C892" },
		fog = "#C9845A",
	},
	{
		id = "moonlit",
		name = "Moonlit",
		backdrop = "BackdropMoonlit",
		tint = "#AFC2FF",
		saturation = -0.15,
		brightness = -0.08,
		contrast = 0.08,
		sky = { "#141C3D", "#3E4C86" },
		fog = "#28335E",
	},
	{
		id = "volcano",
		name = "Volcano",
		backdrop = "BackdropVolcano",
		tint = "#FFC6A8",
		saturation = 0.05,
		brightness = -0.03,
		contrast = 0.1,
		sky = { "#3A1612", "#B5462A" },
		fog = "#6B2A1E",
	},
	{
		id = "frost",
		name = "Frost Peaks",
		backdrop = "BackdropFrost",
		tint = "#DDEBFF",
		saturation = -0.1,
		brightness = 0.02,
		contrast = 0.02,
		sky = { "#6F9BD6", "#DCE9F7" },
		fog = "#B8CDE6",
	},
	{
		id = "canyon",
		name = "Canyon",
		backdrop = "BackdropCanyon",
		tint = "#FFD9B0",
		saturation = 0.08,
		brightness = 0.01,
		contrast = 0.06,
		sky = { "#4D8FD1", "#F2C98E" },
		fog = "#D79A6A",
	},
	{
		id = "starfall",
		name = "Starfall",
		backdrop = "BackdropStarfall",
		tint = "#D2C4FF",
		saturation = 0.05,
		brightness = -0.06,
		contrast = 0.12,
		sky = { "#07061A", "#3A2370" },
		fog = "#251A4D",
	},
}

-- While away (Logic/Offline): with the Strongbox the bench works one nail
-- every `every` seconds (the Great Bellows halves it) for up to `hours`
-- hours away (the Night Lantern and Hourglass raise it); nothing counts
-- under `least` seconds. Only nails AUTO could break count, rolled with
-- the hammer's luck, the passes and the shrines (potions don't work
-- while away). Every nail is rolled up to `rolls` (enough for the longest
-- time away at the fastest rate); past that the rest are paid in proportion.
Config.OFFLINE = { every = 20, hours = 4, least = 120, rolls = 10000 }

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
Config.TOKEN_BY_ID = index(Config.EVERY_TOKEN)
Config.AUGMENT_BY_ID = index(Config.EVERY_AUGMENT)
Config.HAMMER_BY_ID = index(Config.HAMMERS)
Config.BOSS_BY_ID = index(Config.BOSSES)
Config.POTION_TIER_BY_ID = index(Config.POTION_TIERS)
Config.POTION_KIND_BY_ID = index(Config.POTION_KINDS)
Config.POTION_BY_ID = index(Config.POTIONS)
Config.PASS_BY_ID = index(Config.PASSES)
Config.STARTER_PACK_BY_ID = index(Config.STARTER_PACKS)
Config.RETRY_PRODUCT_BY_ID = index(Config.RETRY_PRODUCTS)
Config.UPGRADE_BY_ID = index(Config.UPGRADES)
Config.THEME_BY_ID = index(Config.THEMES)

-- Loops (Config.LOOP_*): their materials and rarities aren't listed, so
-- the lookups make one the first time its id is asked for, and keep it.
-- A loop material's id is its base's, a "+" and the loop ("balsa+1"),
-- written only that way (no "balsa+01"), so one material has one id.
local loopMaterials: { [string]: MaterialDef } = {}
local function loopMaterial(id: string): MaterialDef?
	local made = loopMaterials[id]
	if made then
		return made
	end
	if #id > 64 then
		return nil
	end
	local baseId, digits = string.match(id, "^([^+]+)%+([1-9]%d*)$")
	if not baseId or not digits or #digits > #tostring(Config.LOOP_MAX) then
		return nil
	end
	local loop = tonumber(digits) :: number
	local base = rawget(Config.MATERIAL_BY_ID, baseId) :: MaterialDef?
	if not base or base.boss or loop > Config.LOOP_MAX then
		return nil
	end
	local def = table.clone(base) :: any
	def.id = id
	def.name = `{Config.loopWord(loop)} {base.name}`
	-- math.huge past what a number holds: the decades say how rare
	def.chance = Config.loopChance(base.chance, loop)
	def.decades = Config.loopDecades(base.decades, loop)
	def.base = base.id
	def.loop = loop
	table.freeze(def)
	loopMaterials[id] = def
	return def
end

-- A base rarity in loop `loop`: "Transcendent Common", worn like Common
-- (its colour; Logic/Materials.rarityLook for what keys on its id) and
-- ordered after every rarity of the loops before it.
local loopRarities: { [string]: RarityDef } = {}
function Config.loopRarity(base: RarityDef, loop: number): RarityDef
	if loop < 1 then
		return base
	end
	local id = `{Config.loopWord(loop)} {base.id}`
	local made = loopRarities[id]
	if made then
		return made
	end
	local def: RarityDef = table.freeze({
		id = id,
		order = base.order + #Config.RARITIES * loop,
		color = base.color,
		below = Config.loopChance(base.below, loop),
		base = base.id,
		loop = loop,
	})
	loopRarities[id] = def
	return def
end

-- A loop rarity's id read back: its word ("Transcendent"), its round when
-- past the first ("(2)"), and the base rarity's id.
local WORD_INDEX: { [string]: number } = {}
for i, word in Config.LOOP_WORDS do
	WORD_INDEX[word] = i
end
local function loopRarityById(id: string): RarityDef?
	local made = loopRarities[id]
	if made then
		return made
	end
	if #id > 64 then
		return nil
	end
	local round = 1
	local word, digits, rest = string.match(id, "^(%a+) %(([1-9]%d*)%) (.+)$")
	if word and digits then
		round = tonumber(digits) :: number
		if round < 2 then
			return nil
		end
	else
		word, rest = string.match(id, "^(%a+) (.+)$")
	end
	local index = if word then WORD_INDEX[word] else nil
	if not index or not rest then
		return nil
	end
	local loop = (round - 1) * #Config.LOOP_WORDS + index
	if loop > Config.LOOP_MAX then
		return nil
	end
	local base = rawget(Config.RARITY_BY_ID, rest) :: RarityDef?
	if not base or base.loop then
		return nil
	end
	return Config.loopRarity(base, loop)
end

setmetatable(Config.MATERIAL_BY_ID :: any, {
	__index = function(_, key: unknown): MaterialDef?
		return if type(key) == "string" then loopMaterial(key) else nil
	end,
})
setmetatable(Config.RARITY_BY_ID :: any, {
	__index = function(_, key: unknown): RarityDef?
		return if type(key) == "string" then loopRarityById(key) else nil
	end,
})

return deepFreeze(Config)
