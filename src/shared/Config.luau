--!strict
-- All tunable gameplay numbers and content tables live here.
-- NOTE: replicated to clients. Nothing secret; the server never trusts a
-- client-reported value from this file.

local Types = require(script.Parent.Types)

type MaterialDef = Types.MaterialDef
type ChestDef = Types.ChestDef
type RarityDef = Types.RarityDef
type HammerTemplate = Types.HammerTemplate
type MutationDef = Types.MutationDef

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
Config.PERFECT_HALF = 0.5 -- times hammer size and material windowMult
Config.GOOD_HALF = 0.95 -- times hammer size and material windowMult
Config.MAX_TILT = math.rad(35) -- nail tilt at |bend| = 1
Config.MAX_EFFECTIVE_SIZE = 2.2

---------------------------------------------------------------------------
-- Strike tuning
---------------------------------------------------------------------------
Config.BASE_DEPTH = 0.07 -- fraction of a nail per strike at power 1, hardness 1
Config.QUALITY_DEPTH = { Perfect = 1, Good = 0.6, Off = 0.25, Miss = 0 }
Config.BEND_PER_OFFSET = 2.0 -- bend per sway unit outside the perfect window
Config.PERFECT_STRAIGHTEN = 0.1 -- perfect hits pull bend this much toward 0
Config.BENT_DEPTH_PENALTY = 0.5 -- depth lost at full bend (scales linearly)

-- A clean miss empties the bar.
Config.COMBO_GAIN = { Perfect = 0.14, Good = 0.06, Off = -0.3, Miss = -1 }
Config.COMBO_BONUS = 2.0 -- strength = 1 + fill * COMBO_BONUS * hammer combo
-- Both scale with the hammer's swing speed: faster hammers keep the combo longer.
Config.COMBO_GRACE = 1.0 -- seconds after a strike before the bar drains
Config.COMBO_DRAIN = 0.22 -- fill lost per second once draining
-- Each clean hit in a row speeds the sway up by this much, up to the cap
-- (2x at a 10-hit streak). Back to normal speed when the combo breaks or runs dry.
Config.COMBO_SWAY_STEP = 0.1
Config.COMBO_SWAY_MAX = 2.0

-- Frenzy: filling the combo bar sends the hammer into a frenzy. It spins,
-- locks onto the nail, and for FRENZY_TIME every strike is a full-power
-- Perfect: click as fast as you can. The bar is spent afterwards.
Config.FRENZY_INTRO = 0.6 -- the spin-in; no strikes during it
Config.FRENZY_TIME = 3.5

-- No cooldown between strikes. This tiny gap (faster than anyone clicks) only
-- stops one strike timestamp from being sent over and over.
Config.MIN_STRIKE_GAP = 0.06
Config.START_DELAY = 1.5 -- seconds before the hammer starts swinging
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
Config.PROFILE_VERSION = 1
Config.AUTOSAVE_INTERVAL = 60
Config.MAX_HAMMERS = 100
Config.STARTER_HAMMER = "rusty"
Config.STATION_COUNT = 12
Config.STATION_SPACING = 34

---------------------------------------------------------------------------
-- Materials, softest first. Past the last one the run goes endless:
-- the last material repeats with ENDLESS_* scaling per extra level.
---------------------------------------------------------------------------
Config.MATERIALS = {
	{
		id = "balsa",
		name = "Balsa",
		hardness = 1,
		swayPeriod = 2.6,
		windowMult = 1,
		bendFactor = 0.7,
		coinsPerMm = 1,
		robloxMaterial = "Wood",
		color = "#E6CFA0",
		impact = "wood",
		milestones = {
			{ depth = 0.5, chest = "Wooden" },
			{ depth = 1, chest = "Wooden" },
		},
	},
	{
		id = "pine",
		name = "Pine",
		hardness = 1.6,
		swayPeriod = 2.45,
		windowMult = 0.9,
		bendFactor = 0.8,
		coinsPerMm = 2,
		robloxMaterial = "WoodPlanks",
		color = "#D2A86E",
		impact = "wood",
		milestones = {
			{ depth = 0.33, chest = "Wooden" },
			{ depth = 0.66, chest = "Wooden" },
			{ depth = 1, chest = "Iron" },
		},
	},
	{
		id = "oak",
		name = "Oak",
		hardness = 2.5,
		swayPeriod = 2.3,
		windowMult = 0.81,
		bendFactor = 0.9,
		coinsPerMm = 4,
		robloxMaterial = "Wood",
		color = "#8A5A32",
		impact = "wood",
		milestones = {
			{ depth = 0.33, chest = "Wooden" },
			{ depth = 0.66, chest = "Iron" },
			{ depth = 1, chest = "Iron" },
		},
	},
	{
		id = "brick",
		name = "Brick",
		hardness = 4,
		swayPeriod = 2.15,
		windowMult = 0.73,
		bendFactor = 1.02,
		coinsPerMm = 8,
		robloxMaterial = "Brick",
		color = "#A65A44",
		impact = "stone",
		milestones = {
			{ depth = 0.33, chest = "Iron" },
			{ depth = 0.66, chest = "Iron" },
			{ depth = 1, chest = "Gold" },
		},
	},
	{
		id = "concrete",
		name = "Concrete",
		hardness = 6.5,
		swayPeriod = 2,
		windowMult = 0.66,
		bendFactor = 1.15,
		coinsPerMm = 15,
		robloxMaterial = "Concrete",
		color = "#A3A39E",
		impact = "stone",
		milestones = {
			{ depth = 0.25, chest = "Iron" },
			{ depth = 0.5, chest = "Iron" },
			{ depth = 0.75, chest = "Gold" },
			{ depth = 1, chest = "Gold" },
		},
	},
	{
		id = "granite",
		name = "Granite",
		hardness = 10,
		swayPeriod = 1.9,
		windowMult = 0.6,
		bendFactor = 1.3,
		coinsPerMm = 28,
		robloxMaterial = "Granite",
		color = "#7A747A",
		impact = "stone",
		milestones = {
			{ depth = 0.25, chest = "Iron" },
			{ depth = 0.5, chest = "Gold" },
			{ depth = 0.75, chest = "Gold" },
			{ depth = 1, chest = "Diamond" },
		},
	},
	{
		id = "steel",
		name = "Steel",
		hardness = 16,
		swayPeriod = 1.8,
		windowMult = 0.55,
		bendFactor = 1.45,
		coinsPerMm = 50,
		robloxMaterial = "DiamondPlate",
		color = "#9AA2AA",
		impact = "metal",
		milestones = {
			{ depth = 0.25, chest = "Gold" },
			{ depth = 0.5, chest = "Gold" },
			{ depth = 0.75, chest = "Diamond" },
			{ depth = 1, chest = "Diamond" },
		},
	},
	{
		id = "titanium",
		name = "Titanium",
		hardness = 25,
		swayPeriod = 1.7,
		windowMult = 0.51,
		bendFactor = 1.62,
		coinsPerMm = 90,
		robloxMaterial = "Metal",
		color = "#B9C2CF",
		impact = "metal",
		milestones = {
			{ depth = 0.25, chest = "Gold" },
			{ depth = 0.5, chest = "Diamond" },
			{ depth = 0.75, chest = "Diamond" },
			{ depth = 1, chest = "Cosmic" },
		},
	},
	{
		id = "obsidian",
		name = "Obsidian",
		hardness = 40,
		swayPeriod = 1.6,
		windowMult = 0.48,
		bendFactor = 1.8,
		coinsPerMm = 160,
		robloxMaterial = "Basalt",
		color = "#241D2E",
		impact = "crystal",
		milestones = {
			{ depth = 0.25, chest = "Diamond" },
			{ depth = 0.5, chest = "Diamond" },
			{ depth = 0.75, chest = "Cosmic" },
			{ depth = 1, chest = "Cosmic" },
		},
	},
	{
		id = "adamantite",
		name = "Adamantite",
		hardness = 65,
		swayPeriod = 1.5,
		windowMult = 0.45,
		bendFactor = 2,
		coinsPerMm = 300,
		robloxMaterial = "CrackedLava",
		color = "#4B2A7A",
		impact = "crystal",
		milestones = {
			{ depth = 0.25, chest = "Diamond" },
			{ depth = 0.5, chest = "Cosmic" },
			{ depth = 0.75, chest = "Cosmic" },
			{ depth = 1, chest = "Cosmic" },
		},
	},
} :: { MaterialDef }

Config.ENDLESS_HARDNESS = 1.6
Config.ENDLESS_COINS = 1.6
Config.ENDLESS_SWAY = 0.97
Config.ENDLESS_MIN_SWAY = 1.25
Config.ENDLESS_WINDOW = 0.95 -- timing windows keep shrinking...
Config.ENDLESS_MIN_WINDOW = 0.25
Config.ENDLESS_BEND = 1.05 -- ...and mistakes keep bending harder
Config.ENDLESS_MAX_BEND = 3

---------------------------------------------------------------------------
-- Rarities, chests, hammers, mutations
---------------------------------------------------------------------------
Config.RARITIES = {
	{ id = "Common", order = 1, color = "#B0B4BA", scrapValue = 10 },
	{ id = "Uncommon", order = 2, color = "#5BD15B", scrapValue = 30 },
	{ id = "Rare", order = 3, color = "#3DA5FF", scrapValue = 100 },
	{ id = "Epic", order = 4, color = "#B45CFF", scrapValue = 350 },
	{ id = "Legendary", order = 5, color = "#FFB52E", scrapValue = 1200 },
	{ id = "Mythic", order = 6, color = "#FF4D6D", scrapValue = 5000 },
} :: { RarityDef }

Config.CHESTS = {
	{
		id = "Wooden",
		name = "Wooden Chest",
		order = 1,
		color = "#A87442",
		price = 200,
		rarityWeights = { Common = 72, Uncommon = 24, Rare = 4 },
		mutationChances = { 0.12 },
	},
	{
		id = "Iron",
		name = "Iron Chest",
		order = 2,
		color = "#9AA4AE",
		price = 900,
		rarityWeights = { Common = 40, Uncommon = 40, Rare = 17, Epic = 3 },
		mutationChances = { 0.22, 0.05 },
	},
	{
		id = "Gold",
		name = "Gold Chest",
		order = 3,
		color = "#F5C542",
		price = 4000,
		rarityWeights = { Uncommon = 30, Rare = 42, Epic = 22, Legendary = 6 },
		mutationChances = { 0.35, 0.1 },
	},
	{
		id = "Diamond",
		name = "Diamond Chest",
		order = 4,
		color = "#6FE3F2",
		price = 16000,
		rarityWeights = { Rare = 30, Epic = 42, Legendary = 23, Mythic = 5 },
		mutationChances = { 0.5, 0.2, 0.05 },
	},
	{
		id = "Cosmic",
		name = "Cosmic Chest",
		order = 5,
		color = "#B26BFF",
		price = 60000,
		rarityWeights = { Epic = 35, Legendary = 47, Mythic = 18 },
		mutationChances = { 0.75, 0.4, 0.15 },
	},
} :: { ChestDef }

local function stats(
	power: number,
	size: number,
	speed: number,
	combo: number,
	stability: number,
	coins: number
): Types.HammerStats
	return {
		power = power,
		size = size,
		speed = speed,
		combo = combo,
		stability = stability,
		coins = coins,
	}
end

Config.HAMMERS = {
	-- Common
	{
		id = "rusty",
		name = "Rusty Hammer",
		rarity = "Common",
		stats = stats(1, 1, 1, 1, 1, 1),
		headColor = "#7D5A44",
		handleColor = "#6B4A2E",
		headMaterial = "CorrodedMetal",
	},
	{
		id = "claw",
		name = "Claw Hammer",
		rarity = "Common",
		stats = stats(1.15, 1, 1.05, 1, 1.1, 1),
		headColor = "#8E959C",
		handleColor = "#3A3A3A",
		headMaterial = "Metal",
	},
	-- Uncommon
	{
		id = "mallet",
		name = "Rubber Mallet",
		rarity = "Uncommon",
		stats = stats(1.2, 1.3, 0.95, 1.05, 1.25, 1),
		headColor = "#2B2B2B",
		handleColor = "#C8A26B",
		headMaterial = "SmoothPlastic",
	},
	{
		id = "peen",
		name = "Ball-Peen Hammer",
		rarity = "Uncommon",
		stats = stats(1.35, 1.05, 1.2, 1.1, 1.05, 1),
		headColor = "#A7B0B8",
		handleColor = "#8B5A2B",
		headMaterial = "Metal",
	},
	-- Rare
	{
		id = "sledge",
		name = "Sledgehammer",
		rarity = "Rare",
		stats = stats(1.9, 1.2, 0.85, 1.1, 1.15, 1),
		headColor = "#5E6670",
		handleColor = "#9C6B3C",
		headMaterial = "Metal",
	},
	{
		id = "framer",
		name = "Framing Hammer",
		rarity = "Rare",
		stats = stats(1.6, 1.1, 1.3, 1.2, 1.1, 1.1),
		headColor = "#C0392B",
		handleColor = "#222222",
		headMaterial = "Metal",
	},
	-- Epic
	{
		id = "thunder",
		name = "Thunder Maul",
		rarity = "Epic",
		stats = stats(2.4, 1.2, 1, 1.45, 1.2, 1.1),
		headColor = "#4A7BFF",
		handleColor = "#1C2A4A",
		headMaterial = "SmoothPlastic",
	},
	{
		id = "feather",
		name = "Featherstrike",
		rarity = "Epic",
		stats = stats(2, 1.35, 1.6, 1.25, 1.35, 1.15),
		headColor = "#DDEEFF",
		handleColor = "#F2F2F2",
		headMaterial = "Ice",
	},
	-- Legendary
	{
		id = "titan",
		name = "Titan's Gavel",
		rarity = "Legendary",
		stats = stats(3.4, 1.45, 0.95, 1.4, 1.4, 1.2),
		headColor = "#E0B84C",
		handleColor = "#5B3A1A",
		headMaterial = "Foil",
	},
	{
		id = "clockwork",
		name = "Clockwork Hammer",
		rarity = "Legendary",
		stats = stats(2.8, 1.25, 1.8, 1.6, 1.3, 1.25),
		headColor = "#B87333",
		handleColor = "#3D2B1F",
		headMaterial = "Metal",
	},
	-- Mythic
	{
		id = "starforged",
		name = "Starforged Hammer",
		rarity = "Mythic",
		stats = stats(4.4, 1.5, 1.4, 1.9, 1.6, 1.4),
		headColor = "#FFF3B0",
		handleColor = "#2D1B4E",
		headMaterial = "Neon",
	},
	{
		id = "void",
		name = "Void Breaker",
		rarity = "Mythic",
		stats = stats(5.2, 1.3, 1.5, 2.1, 1.4, 1.5),
		headColor = "#3A1466",
		handleColor = "#0D0D0D",
		headMaterial = "Glass",
	},
} :: { HammerTemplate }

Config.MUTATIONS = {
	{
		id = "heavy",
		name = "Heavy",
		description = "+30% power",
		color = "#C9CED6",
		weight = 10,
		mods = { power = 1.3 },
	},
	{
		id = "giant",
		name = "Giant",
		description = "+30% size",
		color = "#7CD992",
		weight = 10,
		mods = { size = 1.3 },
	},
	{
		id = "swift",
		name = "Swift",
		description = "+30% swing speed (combo lasts longer)",
		color = "#7FD3FF",
		weight = 10,
		mods = { speed = 1.3 },
	},
	{
		id = "charged",
		name = "Charged",
		description = "+30% combo multiplier",
		color = "#FFE066",
		weight = 10,
		mods = { combo = 1.3 },
	},
	{
		id = "steady",
		name = "Steady",
		description = "+40% stability",
		color = "#D9A066",
		weight = 10,
		mods = { stability = 1.4 },
	},
	{
		id = "golden",
		name = "Golden",
		description = "+50% coins",
		color = "#FFC93C",
		weight = 8,
		mods = { coins = 1.5 },
	},
	{
		id = "titanic",
		name = "Titanic",
		description = "+50% size, +40% power",
		color = "#FF8A5B",
		weight = 2,
		mods = { size = 1.5, power = 1.4 },
	},
	{
		id = "overclocked",
		name = "Overclocked",
		description = "+50% swing speed, +50% combo multiplier",
		color = "#FF5BD6",
		weight = 2,
		mods = { speed = 1.5, combo = 1.5 },
	},
	{
		id = "prismatic",
		name = "Prismatic",
		description = "+20% to everything",
		color = "#9DFFF0",
		weight = 1,
		mods = {
			power = 1.2,
			size = 1.2,
			speed = 1.2,
			combo = 1.2,
			stability = 1.2,
			coins = 1.2,
		},
	},
} :: { MutationDef }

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
Config.CHEST_BY_ID = index(Config.CHESTS)
Config.HAMMER_BY_ID = index(Config.HAMMERS)
Config.MUTATION_BY_ID = index(Config.MUTATIONS)

return deepFreeze(Config)
