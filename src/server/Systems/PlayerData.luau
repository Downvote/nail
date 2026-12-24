--!strict
-- Player profiles: session-locked DataStore persistence.
--
-- Gameplay code never touches DataStores. It reads and mutates the in-memory
-- profile from PlayerData.get(), then calls pushProfile so the client sees
-- the change. This module owns loading, autosaving, releasing and the
-- session lock that stops two servers from writing one player's data.

local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local SandboxItems = require(Shared.SandboxItems)
local SandboxRules = require(Shared.SandboxRules)
local Net = require(Shared.Net)
local Signal = require(Shared.Signal)
local Types = require(Shared.Types)
local Build = require(Shared.Logic.Build)
local Market = require(Shared.Logic.Market)
local Parts = require(Shared.Logic.Parts)
local Potions = require(Shared.Logic.Potions)

type Profile = Types.Profile
type HammerData = Types.HammerData

local STORE_NAME = "NailProfiles_v1"
-- A live session refreshes its lock on every autosave. A lock older than this
-- belongs to a server that died without releasing it.
local LOCK_STALE_SECONDS = Config.AUTOSAVE_INTERVAL + 30
local LOAD_ATTEMPTS = 8 -- about 40 s of backoff while another server releases
-- pity's count can't usefully pass the longest limit there is (a few
-- tens of thousands of nails); this only keeps a bad value small
local PITY_MAX = 1e6
local POUCH_MAX = 1000 -- far past what a potion takes (Config.AUGMENTS)

type Session = {
	profile: Profile,
	lockId: string,
	persistent: boolean, -- false without DataStore access (Studio) or after losing the lock
	saving: boolean,
	releasing: boolean, -- set when the final save starts; no more changes accepted
	releaseDone: boolean,
	nextAutosave: number,
	nailsValue: IntValue,
	-- seconds since the profile was last played, until Systems/Upgrades
	-- takes it for the welcome-back gains (PlayerData.takeAway)
	away: number,
}

local PlayerData = {}

-- Fires once a player's profile is ready: (player, profile)
PlayerData.Loaded = Signal.new() :: Signal.Signal<Player, Profile>

local sessions: { [Player]: Session } = {}
-- What brings the profile up to date just before each save (the sandbox
-- writes its plot out only then); they must not yield.
local beforeSave: { (player: Player, profile: Profile) -> () } = {}
local loading: { [Player]: boolean } = {}
local store: DataStore? = nil
local closing = false

---------------------------------------------------------------------------
-- Profile shape
---------------------------------------------------------------------------
local function defaultProfile(): Profile
	return {
		version = Config.PROFILE_VERSION,
		-- empty slots: the starter build's parts (Build.parts)
		hammer = {},
		rarest = 0,
		totalNails = 0,
		totalDepth = 0,
		found = {
			[Config.STARTER_BUILD.head] = true,
			[Config.STARTER_BUILD.handle] = true,
			[Config.STARTER_BUILD.socket] = true,
		},
		broken = {},
		materials = {},
		coins = 0,
		potions = {},
		active = {},
		lastSeen = 0,
		pity = 0,
		market = { rotation = 0, bought = {} },
		starters = {},
		passes = {},
		retries = {},
		receipts = {},
		wheel = { day = 0, used = 0, spins = 0 },
		tutorialDone = false, -- a new player gets the tutorial (Logic/Tutorial)
		tutorialGift = false, -- and its three materials once (Systems/Tutorial)
		upgrades = {}, -- workshop upgrades bought (Logic/Upgrades)
		options = {}, -- the choices they give
		-- the smallest plot, with nothing on it (Systems/Sandbox)
		sandbox = { size = 1, items = {}, plot = "", bar = table.create(SandboxRules.BAR, "") },
		tokens = {}, -- augment tokens held (Logic/Augments)
		augments = {}, -- the augments they were exchanged for
		augment = nil, -- the one equipped
		pouch = 0, -- the Potion Pouch's slabs toward its next potion
		sack = 0, -- Santa's Sack's slabs toward its next present
	}
end
PlayerData.defaultProfile = defaultProfile

-- version N -> N + 1. Add a step whenever the saved shape changes.
local MIGRATIONS: { [number]: (any) -> any } = {
	-- v2: workshop upgrades, and a chosen material to start runs on (no
	-- longer read: runs always start on the first material, and sanitize
	-- drops the field)
	[1] = function(raw)
		raw.upgrades = {}
		raw.startMaterial = 1
		return raw
	end,
	-- v3: workshop upgrades are gone (training replaced them). Refund every
	-- coin spent on them, at the prices they had, and start trained power at 0.
	[2] = function(raw)
		local prices: { [string]: { number } } = {
			precision = { 150, 1.5 },
			strength = { 100, 1.5 },
			technique = { 100, 1.5 },
			fortune = { 75, 1.55 },
			efficiency = { 75, 1.5 },
		}
		local refund = 0
		if type(raw.upgrades) == "table" then
			for id, price in prices do
				local level = raw.upgrades[id]
				if type(level) == "number" and level == level then
					for bought = 0, math.clamp(math.floor(level), 0, 15) - 1 do
						refund += math.floor(price[1] * price[2] ^ bought + 0.5)
					end
				end
			end
		end
		raw.upgrades = nil
		if type(raw.coins) == "number" and raw.coins == raw.coins then
			raw.coins += refund
		end
		raw.power = 0
		return raw
	end,
	-- v4: duplicates sell as chests open (on to start with), and the
	-- collection remembers every kind found, starting with the kinds owned.
	[3] = function(raw)
		raw.autoSell = true
		local found: { [string]: boolean } = {}
		if type(raw.hammers) == "table" then
			for _, h in raw.hammers do
				if type(h) == "table" and type(h.template) == "string" then
					found[h.template] = true
				end
			end
		end
		raw.found = found
		return raw
	end,
	-- v5: every material is rolled by luck and gives its own hammer; chests
	-- and mutations are gone. The old hammers no longer exist, so each one
	-- (but a starter) is sold at what it fetched then, unopened chests are
	-- refunded at their price, and the player starts over with the starter.
	-- The furthest material reached becomes the furthest level.
	[4] = function(raw)
		local scrap: { [string]: number } = {
			claw = 10,
			mallet = 30,
			peen = 30,
			sledge = 100,
			framer = 100,
			thunder = 350,
			feather = 350,
			titan = 1200,
			clockwork = 1200,
			starforged = 5000,
			void = 5000,
		}
		local chestPrice: { [string]: number } = {
			Wooden = 200,
			Iron = 900,
			Gold = 4000,
			Diamond = 16000,
			Cosmic = 60000,
		}
		local refund = 0
		if type(raw.hammers) == "table" then
			for _, h in raw.hammers do
				if type(h) == "table" and type(h.template) == "string" then
					local mutations = if type(h.mutations) == "table"
						then math.min(#h.mutations, 10)
						else 0
					refund += math.floor((scrap[h.template] or 0) * (1 + 0.5 * mutations))
				end
			end
		end
		if type(raw.chests) == "table" then
			for id, count in raw.chests do
				if type(id) == "string" and type(count) == "number" and count == count then
					refund += (chestPrice[id] or 0) * math.clamp(math.floor(count), 0, 10000)
				end
			end
		end
		if type(raw.coins) == "number" and raw.coins == raw.coins then
			raw.coins += refund
		else
			raw.coins = refund
		end
		raw.hammers = nil
		raw.equipped = nil
		raw.chests = nil
		raw.found = nil
		raw.bestLevel = raw.bestMaterial
		raw.bestMaterial = nil
		return raw
	end,
	-- v6: training levelled hammers instead of the player (hammer levels
	-- are gone since v7, so nothing of this step is kept but dropping the
	-- player's power).
	[5] = function(raw)
		raw.power = nil
		return raw
	end,
	-- v7: no runs and no training. Run history, the run count and the best
	-- run go; hammers lose their levels; the total depth starts from the
	-- deepest run there was (at least that much was driven).
	[6] = function(raw)
		raw.totalDepth = raw.bestDepth
		raw.bestDepth = nil
		raw.bestLevel = nil
		raw.runs = nil
		raw.history = nil
		if type(raw.hammers) == "table" then
			for _, h in raw.hammers do
				if type(h) == "table" then
					h.level = nil
					h.exp = nil
				end
			end
		end
		return raw
	end,
	-- v8: hammers are built from three parts; crafting and its boost are
	-- gone. A material's own hammer becomes that material in every slot,
	-- the starter (and anything unknown) the starter build. The stash's
	-- materials keep their counts as plain (unmutated) parts, and the
	-- collection of found kinds becomes the parts found.
	[7] = function(raw)
		if type(raw.hammers) == "table" then
			for _, h in raw.hammers do
				if type(h) == "table" and h.head == nil then
					local parts =
						Build.fromTemplate(if type(h.template) == "string" then h.template else "")
					h.head, h.handle, h.socket = parts.head, parts.handle, parts.socket
					h.template = nil
				end
			end
		end
		raw.boost = nil
		raw.found = nil
		return raw
	end,
	-- v9: one hammer. The equipped hammer is it; every other hammer comes
	-- apart, its parts going into the stash (Build.unrack). Stars and
	-- hammer ids go with the rack.
	[8] = function(raw)
		local hammers: { HammerData } = {}
		if type(raw.hammers) == "table" then
			for _, h in raw.hammers do
				if type(h) == "table" and type(h.id) == "string" then
					table.insert(
						hammers,
						{ id = h.id, head = h.head, handle = h.handle, socket = h.socket }
					)
				end
			end
		end
		local stash: { [string]: number } = {}
		if type(raw.materials) == "table" then
			for key, count in raw.materials do
				if type(key) == "string" and type(count) == "number" and count == count then
					stash[key] = count
				end
			end
		end
		raw.hammer = Build.unrack(
			hammers,
			if type(raw.equipped) == "string" then raw.equipped else nil,
			stash
		)
		raw.materials = stash
		raw.hammers = nil
		raw.equipped = nil
		raw.favorites = nil
		raw.nextHammerId = nil
		return raw
	end,
	-- v10: money is back (coins left over from before v8 are not: they
	-- start at 0), with potions, potion packs, the market, game passes,
	-- starter packs, retry credits and Robux receipts, all empty.
	[9] = function(raw)
		raw.coins = 0
		raw.potions = {}
		raw.packs = {}
		raw.active = {}
		raw.lastSeen = 0
		raw.market = { rotation = 0, bought = {} }
		raw.starters = {}
		raw.passes = {}
		raw.retries = {}
		raw.receipts = {}
		return raw
	end,
	-- v11: the Daily Wheel, never spun (so its first spin is everyone's
	-- rigged one, old players too).
	[10] = function(raw)
		raw.wheel = { day = 0, used = 0, spins = 0 }
		return raw
	end,
	-- v12: mutations are gone. A mutated part becomes its plain material:
	-- stash counts are added together, and the hammer's slots and the found
	-- list follow. Mutagen potions become Luck potions of the same tier,
	-- held ones one for one and a working one as one held.
	[11] = function(raw)
		local function plain(key: any): any
			if type(key) == "string" then
				return string.match(key, "^([%w_]+):[%w_]+$") or key
			end
			return key
		end
		if type(raw.materials) == "table" then
			local stash: { [string]: number } = {}
			for key, count in raw.materials do
				if type(key) == "string" and type(count) == "number" and count == count then
					local id = plain(key)
					stash[id] = (stash[id] or 0) + count
				end
			end
			raw.materials = stash
		end
		if type(raw.hammer) == "table" then
			for _, slot in Parts.SLOTS do
				raw.hammer[slot] = plain(raw.hammer[slot])
			end
		end
		if type(raw.found) == "table" then
			local found: { [any]: any } = {}
			for key, on in raw.found do
				found[plain(key)] = on
			end
			raw.found = found
		end
		local potions: { [string]: number } = {}
		if type(raw.potions) == "table" then
			for id, count in raw.potions do
				if type(id) == "string" and type(count) == "number" and count == count then
					local tier = string.match(id, "^mutagen(%d)$")
					local into = if tier then `luck{tier}` else id
					potions[into] = (potions[into] or 0) + count
				end
			end
		end
		if type(raw.active) == "table" then
			local working = raw.active.mutagen
			if type(working) == "table" and type(working.tier) == "number" then
				local into = `luck{math.floor(working.tier)}`
				potions[into] = (potions[into] or 0) + 1
			end
			raw.active.mutagen = nil
		end
		raw.potions = potions
		return raw
	end,
	-- v13: Control potions are gone. Held ones become Power potions of the
	-- same tier, one for one, and a working one one held. The market is on
	-- 30-minute restocks now, so this restock's purchases start afresh.
	[12] = function(raw)
		local potions: { [string]: number } = {}
		if type(raw.potions) == "table" then
			for id, count in raw.potions do
				if type(id) == "string" and type(count) == "number" and count == count then
					local tier = string.match(id, "^control(%d)$")
					local into = if tier then `power{tier}` else id
					potions[into] = (potions[into] or 0) + count
				end
			end
		end
		if type(raw.active) == "table" then
			local working = raw.active.control
			if type(working) == "table" and type(working.tier) == "number" then
				local into = `power{math.floor(working.tier)}`
				potions[into] = (potions[into] or 0) + 1
			end
			raw.active.control = nil
		end
		raw.potions = potions
		raw.market = nil
		return raw
	end,
	-- v14: Overdrive potions are gone. Held ones become Auto Reach potions
	-- of the same tier (both reach further with AUTO), one for one, and a
	-- working one one held.
	[13] = function(raw)
		local potions: { [string]: number } = {}
		if type(raw.potions) == "table" then
			for id, count in raw.potions do
				if type(id) == "string" and type(count) == "number" and count == count then
					local tier = string.match(id, "^overdrive(%d)$")
					local into = if tier then `reach{tier}` else id
					potions[into] = (potions[into] or 0) + count
				end
			end
		end
		if type(raw.active) == "table" then
			local working = raw.active.overdrive
			if type(working) == "table" and type(working.tier) == "number" then
				local into = `reach{math.floor(working.tier)}`
				potions[into] = (potions[into] or 0) + 1
			end
			raw.active.overdrive = nil
		end
		raw.potions = potions
		return raw
	end,
	-- v15: Steady Hand and Instant Drive potions are gone (request: "Remove
	-- steady hand potions", "Remove instant drive"). Held ones are paid back
	-- in coins at what the market asked for them, and a working Steady Hand
	-- as one held. Their prices are kept here: Config no longer has them.
	[14] = function(raw)
		local prices: { [string]: number } = {
			steady4 = 45000,
			steady5 = 180000,
			steady6 = 675000,
			instant5 = 240000,
			instant6 = 900000,
		}
		local refund = 0
		local potions: { [string]: number } = {}
		if type(raw.potions) == "table" then
			for id, count in raw.potions do
				if type(id) == "string" and type(count) == "number" and count == count then
					local price = prices[id]
					if price then
						refund += price * math.clamp(math.floor(count), 0, 10000)
					else
						potions[id] = count
					end
				end
			end
		end
		if type(raw.active) == "table" then
			local working = raw.active.steady
			if type(working) == "table" and type(working.tier) == "number" then
				refund += prices[`steady{math.floor(working.tier)}`] or 0
			end
			raw.active.steady = nil
		end
		raw.potions = potions
		if type(raw.coins) == "number" and raw.coins == raw.coins then
			raw.coins += refund
		else
			raw.coins = refund
		end
		return raw
	end,
	-- v16: potion packs are gone (request: "Remove potion packs and the
	-- ability to buy them"). Each unopened one becomes a Power potion one
	-- tier above the tier it gave most often: a Basic pack an Uncommon, a
	-- Greater a Rare, a Mythic a Legendary (the starter packs hold the same
	-- in place of their packs).
	[15] = function(raw)
		local into: { [string]: string } = {
			basic = "power2",
			greater = "power3",
			mythic = "power5",
		}
		local potions: { [string]: number } = {}
		if type(raw.potions) == "table" then
			for id, count in raw.potions do
				if type(id) == "string" and type(count) == "number" and count == count then
					potions[id] = count
				end
			end
		end
		if type(raw.packs) == "table" then
			for id, count in raw.packs do
				local potion = if type(id) == "string" then into[id] else nil
				if potion and type(count) == "number" and count == count then
					local n = math.clamp(math.floor(count), 0, 10000)
					potions[potion] = (potions[potion] or 0) + n
				end
			end
		end
		raw.potions = potions
		raw.packs = nil
		return raw
	end,
}

-- v17: the first-join tutorial. Everyone saved before it has played
-- already, so they never get it.
MIGRATIONS[16] = function(raw)
	raw.tutorialDone = true
	return raw
end

-- v18: the three retry products are one revive (Config.RETRY_PRODUCTS):
-- credits held for any of them become credits for it.
MIGRATIONS[17] = function(raw)
	raw.retries = Market.foldRetries(raw.retries)
	return raw
end

-- v19: workshop upgrades (Config.UPGRADES), their options and the
-- Cauldron's brews, all empty. (An `upgrades` field from v2's long-gone
-- upgrades was refunded and dropped at v3; any left over is cleared.)
MIGRATIONS[18] = function(raw)
	raw.upgrades = {}
	raw.options = {}
	raw.brews = {}
	return raw
end

-- v20: the Cauldron is gone, and the upgrades that only worked with it
-- (the Dowsing Rod, the Copper Still, the Second and Grand Cauldrons); the
-- Socket Lens took its place (request: "Remove cauldron. Instead, put the
-- upgrade that lets you auto up to the socket rarity in its place"). Each
-- one owned is refunded its coins at the price it first sold for (the
-- materials it took are not given back); every brew, ready or not, is
-- bottled into the potions held; the Rod's recipe goes.
local REMOVED_UPGRADES: { [string]: number } = {
	cauldron = 200000,
	dowsing = 3000000,
	still = 4500000,
	cauldron2 = 35000000,
	cauldron3 = 2500000000,
}
MIGRATIONS[19] = function(raw)
	local refund = 0
	if type(raw.upgrades) == "table" then
		for id, price in REMOVED_UPGRADES do
			if raw.upgrades[id] == true then
				refund += price
			end
			raw.upgrades[id] = nil
		end
	end
	if refund > 0 and type(raw.coins) == "number" and raw.coins == raw.coins then
		raw.coins += refund
	end
	if type(raw.brews) == "table" then
		if type(raw.potions) ~= "table" then
			raw.potions = {}
		end
		for _, brew in raw.brews do
			local id = if type(brew) == "table" then brew.recipe else nil
			-- a recipe's id was its potion's
			if type(id) == "string" and Config.POTION_BY_ID[id] then
				local held = raw.potions[id]
				raw.potions[id] = (if type(held) == "number" and held == held then held else 0) + 1
			end
		end
	end
	raw.brews = nil
	if type(raw.options) == "table" then
		raw.options.dowse = nil
	end
	return raw
end

-- v21: Fortune potions are gone (request: "Remove fortune potions"). Held
-- ones are paid back in coins at what the market asked for them; the
-- Fortune nails a drunk one still owed (kept with the profile between
-- sessions) at a Legendary one's price each, no more than a Mythic one's.
-- Their prices are kept here: Config no longer has them.
local FORTUNE_PRICES: { [string]: number } = {
	fortune5 = 240000,
	fortune6 = 900000,
}
MIGRATIONS[20] = function(raw)
	local refund = 0
	if type(raw.potions) == "table" then
		for id, price in FORTUNE_PRICES do
			local count = raw.potions[id]
			if type(count) == "number" and count == count then
				refund += price * math.clamp(math.floor(count), 0, 10000)
			end
			raw.potions[id] = nil
		end
	end
	local owed = raw.fortune
	if type(owed) == "table" and type(owed.nails) == "number" and owed.nails == owed.nails then
		local nails = math.clamp(math.floor(owed.nails), 0, 10)
		refund += math.min(nails * FORTUNE_PRICES.fortune5, FORTUNE_PRICES.fortune6)
	end
	raw.fortune = nil
	if type(raw.active) == "table" then
		raw.active.fortune = nil
	end
	if refund > 0 then
		if type(raw.coins) == "number" and raw.coins == raw.coins then
			raw.coins += refund
		else
			raw.coins = refund
		end
	end
	return raw
end

-- v22 was Growth Rings, the skill tree (nothing to change going in).
MIGRATIONS[21] = function(raw)
	return raw
end

-- v23: Growth Rings is gone (request: "Remove the skill tree"). The
-- materials set in the layout in use had left the stash: they go back in
-- (the other layouts only remembered names, so nothing is owed for them).
-- The sandbox (Logic/Plot) starts empty.
local RING_INLAYS_MAX = 200 -- more than any tree could hold: a save made by hand
MIGRATIONS[22] = function(raw)
	local rings = raw.rings
	local layouts = if type(rings) == "table" then rings.layouts else nil
	local layout = if type(layouts) == "table" and type(rings.at) == "number"
		then layouts[rings.at]
		else nil
	local inlays = if type(layout) == "table" then layout.inlays else nil
	if type(inlays) == "table" then
		if type(raw.materials) ~= "table" then
			raw.materials = {}
		end
		local back = 0
		for _, id in inlays do
			if back < RING_INLAYS_MAX and type(id) == "string" and Parts.valid(id) then
				back += 1
				local held = raw.materials[id]
				raw.materials[id] = (if type(held) == "number" and held == held then held else 0)
					+ 1
			end
		end
	end
	raw.rings = nil
	raw.sandbox = nil
	return raw
end

-- v24: augment tokens and augments (Logic/Augments): nobody has any yet.
MIGRATIONS[23] = function(raw)
	raw.tokens = nil
	raw.augments = nil
	raw.augment = nil
	raw.pouch = nil
	return raw
end

-- v25: the count of the Christmas augment Santa's Sack: nobody has it yet.
MIGRATIONS[24] = function(raw)
	raw.sack = nil
	return raw
end

local function migrate(raw: any): any
	if type(raw) ~= "table" then
		return raw
	end
	local version = if type(raw.version) == "number" then raw.version else 1
	while version < Config.PROFILE_VERSION do
		local step = MIGRATIONS[version]
		if not step then
			error(`missing profile migration from v{version}`)
		end
		raw = step(raw)
		version += 1
		raw.version = version
	end
	return raw
end

local function nonNegative(value: any, fallback: number): number
	if type(value) == "number" and value == value and value >= 0 and value < math.huge then
		return value
	end
	return fallback
end

-- id -> whole positive count, for ids in `known` only (nil: any).
local function counts(raw: any, known: { [string]: any }?): { [string]: number }
	local out: { [string]: number } = {}
	if type(raw) == "table" then
		for id, count in raw do
			if type(id) == "string" and (not known or known[id] ~= nil) then
				local n = math.floor(nonNegative(count, 0))
				if n > 0 then
					out[id] = n
				end
			end
		end
	end
	return out
end

-- id -> true, for ids in `known` only.
local function flags(raw: any, known: { [string]: any }): { [string]: boolean }
	local out: { [string]: boolean } = {}
	if type(raw) == "table" then
		for id, on in raw do
			if type(id) == "string" and known[id] ~= nil and on == true then
				out[id] = true
			end
		end
	end
	return out
end

-- Rebuild a profile from stored data, keeping only well-formed fields.
local function sanitize(raw: any): Profile
	local profile = defaultProfile()
	if type(raw) ~= "table" then
		return profile
	end

	profile.rarest = nonNegative(raw.rarest, 0)
	profile.totalNails = math.floor(nonNegative(raw.totalNails, 0))
	profile.totalDepth = nonNegative(raw.totalDepth, 0)

	-- the hammer: a real part or nothing in each slot
	if type(raw.hammer) == "table" then
		for _, slot in Parts.SLOTS do
			local key = raw.hammer[slot]
			if Parts.valid(key) then
				(profile.hammer :: any)[slot] = key
			end
		end
	end

	-- real parts only, plus every part in the hammer
	profile.found = Build.cleanFound(raw.found, profile.hammer)

	if type(raw.broken) == "table" then
		for id, count in raw.broken do
			if type(id) == "string" and Config.MATERIAL_BY_ID[id] then
				local n = math.floor(nonNegative(count, 0))
				if n > 0 then
					profile.broken[id] = n
				end
			end
		end
	end

	-- the stash: real parts only (known materials), whole
	-- positive counts; every part held counts as found
	if type(raw.materials) == "table" then
		for key, count in raw.materials do
			if Parts.valid(key) then
				local n = math.floor(nonNegative(count, 0))
				if n > 0 then
					profile.materials[key] = n
					profile.found[key] = true
				end
			end
		end
	end

	profile.coins = math.floor(nonNegative(raw.coins, 0))
	profile.potions = counts(raw.potions, Config.POTION_BY_ID)
	profile.retries = counts(raw.retries, Config.RETRY_PRODUCT_BY_ID)
	profile.starters = flags(raw.starters, Config.STARTER_PACK_BY_ID)
	profile.passes = flags(raw.passes, Config.PASS_BY_ID)
	profile.lastSeen = nonNegative(raw.lastSeen, 0)
	-- pity's count: a whole number of nails (none for a profile from before it)
	profile.pity = math.min(math.floor(nonNegative(raw.pity, 0)), PITY_MAX)

	-- augments: known tokens and augments only, and one of the player's
	-- own equipped
	profile.tokens = counts(raw.tokens, Config.TOKEN_BY_ID)
	profile.augments = flags(raw.augments, Config.AUGMENT_BY_ID)
	if type(raw.augment) == "string" and profile.augments[raw.augment] then
		profile.augment = raw.augment
	end
	profile.pouch = math.min(math.floor(nonNegative(raw.pouch, 0)), POUCH_MAX)
	profile.sack = math.min(math.floor(nonNegative(raw.sack, 0)), POUCH_MAX)

	-- potions working: a timed potion that exists, ending at a real time
	if type(raw.active) == "table" then
		for kind, entry in raw.active do
			if
				type(kind) == "string"
				and type(entry) == "table"
				and type(entry.tier) == "number"
				and Config.POTION_BY_ID[`{kind}{entry.tier}`]
			then
				local ends = nonNegative(entry.ends, 0)
				if ends > 0 then
					profile.active[kind] = { tier = entry.tier, ends = ends }
				end
			end
		end
	end

	-- this rotation's purchases: slot "1".."n" -> whole counts
	if type(raw.market) == "table" then
		profile.market.rotation = math.floor(nonNegative(raw.market.rotation, 0))
		if type(raw.market.bought) == "table" then
			for slot = 1, Config.MARKET.slots do
				local n = math.floor(nonNegative(raw.market.bought[tostring(slot)], 0))
				if n > 0 then
					profile.market.bought[tostring(slot)] = n
				end
			end
		end
	end

	-- Robux receipts granted: purchase id strings, newest last, capped
	if type(raw.receipts) == "table" then
		for _, id in raw.receipts do
			if type(id) == "string" and #id <= 100 then
				table.insert(profile.receipts, id)
			end
		end
		while #profile.receipts > Config.RECEIPTS_KEPT do
			table.remove(profile.receipts, 1)
		end
	end

	-- the Daily Wheel: whole non-negative day, spins used that day, spins ever
	if type(raw.wheel) == "table" then
		profile.wheel.day = math.floor(nonNegative(raw.wheel.day, 0))
		profile.wheel.used = math.floor(nonNegative(raw.wheel.used, 0))
		profile.wheel.spins = math.floor(nonNegative(raw.wheel.spins, 0))
	end

	profile.tutorialDone = raw.tutorialDone == true
	profile.tutorialGift = raw.tutorialGift == true

	-- workshop upgrades: known ones only; options only of the right kinds
	-- (a theme that no longer exists is dropped)
	profile.upgrades = flags(raw.upgrades, Config.UPGRADE_BY_ID)
	if type(raw.options) == "table" then
		local o = raw.options
		if o.quickSwap == false then
			profile.options.quickSwap = false
		end
		if o.autoSocket == false then
			profile.options.autoSocket = false
		end
		if type(o.theme) == "string" and Config.THEME_BY_ID[o.theme] then
			profile.options.theme = o.theme
		end
	end
	-- the rarest hammer built (Logic/Leaderboard): a build's key, or none
	if type(raw.bestHammer) == "string" and Build.fromId(Build.PREFIX .. raw.bestHammer) then
		profile.bestHammer = raw.bestHammer
	end

	-- the sandbox: a plot size there is, items, a hotbar of things that
	-- exist. Items this server doesn't know are kept (unseen): while a new
	-- version rolls out, old servers run beside it. The plot's text is read when the plot is built, which leaves out
	-- what doesn't belong (Logic/Plot.decode).
	if type(raw.sandbox) == "table" then
		local s, sandbox = raw.sandbox, profile.sandbox
		sandbox.size = math.clamp(math.floor(nonNegative(s.size, 1)), 1, #SandboxRules.SIZES)
		sandbox.items = counts(s.items)
		for id in sandbox.items do
			if not SandboxItems.sound(id) then
				sandbox.items[id] = nil
			end
		end
		if type(s.plot) == "string" then
			sandbox.plot = s.plot
		end
		if type(s.bar) == "table" then
			for place = 1, SandboxRules.BAR do
				local id = s.bar[place]
				if
					type(id) == "string"
					and (SandboxItems.BY_ID[id] ~= nil or Config.MATERIAL_BY_ID[id] ~= nil)
				then
					sandbox.bar[place] = id
				end
			end
		end
	end

	return profile
end

---------------------------------------------------------------------------
-- DataStore access
---------------------------------------------------------------------------
-- Stored value: { data = Profile, lock = { id, time, studio }? }
-- Every session gets its own lock id, so even a quick rejoin on the same
-- server can't be confused with the session that is still releasing.

local function keyFor(userId: number): string
	return `u_{userId}`
end

local function lockBlocksClaim(lock: any, lockId: string): boolean
	if type(lock) ~= "table" or lock.id == lockId then
		return false
	end
	if RunService:IsStudio() and lock.studio == true then
		return false -- a stopped playtest never released; take it over
	end
	return type(lock.time) == "number" and os.time() - lock.time < LOCK_STALE_SECONDS
end

local function newLock(lockId: string)
	return { id = lockId, time = os.time(), studio = RunService:IsStudio() }
end

-- "newer": the profile was saved by a newer version of the game than this
-- server runs; it is left alone (an older sanitize would drop what it
-- doesn't know, paid items included).
type ClaimStatus = "ok" | "locked" | "error" | "left" | "nostore" | "newer"

-- Load the profile and take the session lock in one atomic UpdateAsync.
local function claim(player: Player, lockId: string): (ClaimStatus, Profile?)
	local dataStore = store
	if not dataStore then
		return "nostore", nil
	end

	local key = keyFor(player.UserId)
	local delaySeconds = 1
	local status: ClaimStatus = "error"
	for attempt = 1, LOAD_ATTEMPTS do
		local lockedElsewhere = false
		local tooNew = false
		local claimed: Profile? = nil
		local ok, err = pcall(function()
			dataStore:UpdateAsync(key, function(old: any)
				-- may run more than once; never yield in here
				lockedElsewhere = false
				tooNew = false
				claimed = nil
				local stored = if type(old) == "table" then old else nil
				if stored and lockBlocksClaim(stored.lock, lockId) then
					lockedElsewhere = true
					return nil -- abort: another session still owns this profile
				end
				local data = stored and stored.data
				if
					type(data) == "table"
					and type(data.version) == "number"
					and data.version > Config.PROFILE_VERSION
				then
					tooNew = true
					return nil -- abort: saved by a newer version than this server's
				end
				local profile = sanitize(migrate(stored and stored.data))
				claimed = profile
				return { data = profile, lock = newLock(lockId) }
			end)
		end)

		if ok and claimed then
			return "ok", claimed
		end
		if ok and tooNew then
			return "newer", nil
		end
		if ok and lockedElsewhere then
			status = "locked"
		else
			status = "error"
			warn(
				`[PlayerData] load attempt {attempt}/{LOAD_ATTEMPTS} for {player.UserId} failed: {err}`
			)
			if RunService:IsStudio() then
				return "error", nil -- usually "API services disabled"; don't stall playtests
			end
		end

		if player.Parent == nil then
			return "left", nil
		end
		if attempt < LOAD_ATTEMPTS then
			task.wait(delaySeconds)
			delaySeconds = math.min(delaySeconds * 2, 8)
		end
	end
	return status, nil
end

-- "lost": the stored lock isn't ours any more, so nothing was written.
type WriteResult = "ok" | "lost" | "failed"

-- `ready` runs in the same moment the profile is handed over, so what a
-- system writes into it then (the sandbox's plot) and the rest of it (the
-- slabs that plot is made of) can't be from different times: requests can
-- wait or be tried again for seconds. It must not yield.
local function write(
	userId: number,
	profile: Profile,
	lockId: string,
	release: boolean,
	ready: (() -> ())?
): WriteResult
	local dataStore = store
	if not dataStore then
		return "failed"
	end
	local key = keyFor(userId)
	local delaySeconds = 1
	for attempt = 1, 4 do
		local lost = false
		local ok, err = pcall(function()
			dataStore:UpdateAsync(key, function(old: any)
				lost = false
				local stored = if type(old) == "table" then old else nil
				local lock = stored and stored.lock
				if type(lock) ~= "table" or lock.id ~= lockId then
					-- Another session took this profile over. Never overwrite it.
					lost = true
					return nil
				end
				if ready then
					ready()
				end
				return { data = profile, lock = if release then nil else newLock(lockId) }
			end)
		end)
		if ok then
			return if lost then "lost" else "ok"
		end
		warn(`[PlayerData] save attempt {attempt} for {userId} failed: {err}`)
		if attempt < 4 then
			task.wait(delaySeconds)
			delaySeconds *= 2
		end
	end
	return "failed"
end

-- Saves are serialized per session. A release save is final: the session
-- accepts no more changes once it starts, and any later release request
-- waits for that first one to finish.
-- True when the profile as it was is now stored.
local function saveSession(player: Player, session: Session, release: boolean): boolean
	if session.releasing then
		if release then
			while not session.releaseDone do
				task.wait(0.1)
			end
		end
		return false
	end
	if release then
		session.releasing = true
	end
	while session.saving do
		task.wait(0.1)
	end
	local saved = false
	if session.persistent then
		session.saving = true
		local result = write(player.UserId, session.profile, session.lockId, release, function()
			for _, prepare in beforeSave do
				local ok, err = pcall(prepare, player, session.profile)
				if not ok then
					warn(`[PlayerData] {player.UserId}: preparing the save failed: {err}`)
				end
			end
		end)
		session.saving = false
		saved = result == "ok"
		if result == "lost" then
			warn(`[PlayerData] {player.UserId}: session lock lost; this session stops saving`)
			session.persistent = false
			if not release and player.Parent then
				player:Kick("Your data was opened on another server. Please rejoin.")
			end
		end
	end
	if release then
		session.releaseDone = true
	end
	return saved
end

---------------------------------------------------------------------------
-- Sessions
---------------------------------------------------------------------------
local function makeLeaderstats(player: Player): IntValue
	local folder = Instance.new("Folder")
	folder.Name = "leaderstats"
	local nails = Instance.new("IntValue")
	nails.Name = "Nails"
	nails.Parent = folder
	folder.Parent = player
	return nails
end

-- Sends the client its profile, without the purchase receipts (up to
-- Config.RECEIPTS_KEPT ids only the server needs).
local NO_RECEIPTS: { string } = table.freeze({})
local function sendProfile(player: Player, profile: Profile)
	local view = table.clone(profile)
	view.receipts = NO_RECEIPTS
	-- the plot goes to whoever is in the sandbox, cell by cell ("PlotSync")
	view.sandbox = table.clone(profile.sandbox)
	view.sandbox.plot = ""
	Net.event("Profile"):FireClient(player, view)
end

local function startSession(player: Player, profile: Profile, lockId: string, persistent: boolean)
	-- Potions only work while their player plays: the clocks of the ones
	-- working move on past the time away (Systems/Shop keeps lastSeen).
	-- A Blessing's runs on real time, away or not.
	local now = Workspace:GetServerTimeNow()
	local away = 0
	if profile.lastSeen > 0 and now > profile.lastSeen then
		away = now - profile.lastSeen
		for kind, entry in profile.active do
			if not Potions.realTime(kind) then
				entry.ends += away
			end
		end
	end
	profile.lastSeen = now
	local nailsValue = makeLeaderstats(player)
	nailsValue.Value = profile.totalNails
	local session: Session = {
		profile = profile,
		lockId = lockId,
		persistent = persistent,
		saving = false,
		releasing = false,
		releaseDone = false,
		-- first autosave lands somewhere in the first interval, spreading players out
		nextAutosave = os.clock()
			+ Config.AUTOSAVE_INTERVAL * (0.3 + 0.7 * (player.UserId % 97) / 97),
		nailsValue = nailsValue,
		away = away,
	}
	sessions[player] = session
	sendProfile(player, profile)
	PlayerData.Loaded:Fire(player, profile)
end

local function loadPlayer(player: Player)
	local lockId = HttpService:GenerateGUID(false)
	local status, profile = claim(player, lockId)

	if status == "ok" and profile then
		if player.Parent == nil or closing then
			write(player.UserId, profile, lockId, true) -- left while loading: release
			return
		end
		startSession(player, profile, lockId, true)
	elseif status == "left" then
		return
	elseif status == "newer" then
		player:Kick("This server runs an older version of the game. Please rejoin.")
	elseif RunService:IsStudio() then
		warn(
			"[PlayerData] DataStores unavailable in Studio; progress won't save this session."
				.. " Enable 'Studio Access to API Services' to test saving."
		)
		startSession(player, defaultProfile(), lockId, false)
	elseif status == "locked" then
		player:Kick("Your data is still saving from another server. Please rejoin in a moment.")
	else
		player:Kick("Couldn't load your data. Please rejoin.")
	end
end

local function onPlayerAdded(player: Player)
	if loading[player] or sessions[player] then
		return
	end
	loading[player] = true
	local ok, err = pcall(loadPlayer, player)
	loading[player] = nil
	if not ok then
		warn(`[PlayerData] load error for {player.UserId}: {err}`)
		if player.Parent and not sessions[player] then
			player:Kick("Couldn't load your data. Please rejoin.")
		end
	end
end

local function onPlayerRemoving(player: Player)
	local session = sessions[player]
	if session then
		saveSession(player, session, true)
		sessions[player] = nil
	end
end

---------------------------------------------------------------------------
-- Public API
---------------------------------------------------------------------------

-- The live profile, or nil if not loaded (or already being released).
function PlayerData.get(player: Player): Profile?
	local session = sessions[player]
	if not session or session.releasing then
		return nil
	end
	return session.profile
end

-- The time away before this session (seconds), once: later calls get 0.
function PlayerData.takeAway(player: Player): number
	local session = sessions[player]
	if not session or session.releasing then
		return 0
	end
	local away = session.away
	session.away = 0
	return away
end

-- Has `prepare` run just before every save, the last one included.
function PlayerData.onSave(prepare: (player: Player, profile: Profile) -> ())
	table.insert(beforeSave, prepare)
end

function PlayerData.pushProfile(player: Player)
	local session = sessions[player]
	if session and not session.releasing then
		session.nailsValue.Value = session.profile.totalNails
		sendProfile(player, session.profile)
	end
end

function PlayerData.refreshLeaderstats(player: Player)
	local session = sessions[player]
	if session then
		session.nailsValue.Value = session.profile.totalNails
	end
end

-- Saves the profile now (a Robux purchase was just granted): true once it
-- is stored. A Studio session that isn't saving (no DataStore access)
-- says true, so purchases can be tried there.
function PlayerData.saveNow(player: Player): boolean
	local session = sessions[player]
	if not session or session.releasing then
		return false
	end
	if not session.persistent then
		return RunService:IsStudio()
	end
	session.nextAutosave = os.clock() + Config.AUTOSAVE_INTERVAL
	return saveSession(player, session, false)
end

-- QA only (Cheats): wipe to a fresh profile, keeping the session.
function PlayerData.reset(player: Player)
	local session = sessions[player]
	if session and not session.releasing then
		session.profile = defaultProfile()
		PlayerData.refreshLeaderstats(player)
		sendProfile(player, session.profile)
	end
end

---------------------------------------------------------------------------
-- Lifecycle
---------------------------------------------------------------------------
function PlayerData.init()
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(STORE_NAME)
	end)
	if ok then
		store = result
	else
		warn(`[PlayerData] DataStore unavailable: {result}`)
	end

	Players.PlayerAdded:Connect(onPlayerAdded)
	Players.PlayerRemoving:Connect(onPlayerRemoving)

	game:BindToClose(function()
		closing = true
		local deadline = os.clock() + (if RunService:IsStudio() then 5 else 25)
		local started: { [Session]: boolean } = {}
		-- Keep sweeping: a player still loading gets a session (or releases) later.
		while os.clock() < deadline do
			local allDone = next(loading) == nil
			for player, session in sessions do
				if not started[session] then
					started[session] = true
					task.spawn(saveSession, player, session, true)
				end
				if not session.releaseDone then
					allDone = false
				end
			end
			if allDone then
				break
			end
			task.wait(0.1)
		end
	end)
end

function PlayerData.start()
	-- Players who joined before init ran (Play Solo can do this)
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayerAdded, player)
	end

	-- Staggered autosave
	while true do
		task.wait(1)
		local now = os.clock()
		for player, session in sessions do
			if not session.releasing and not session.saving and now >= session.nextAutosave then
				session.nextAutosave = now + Config.AUTOSAVE_INTERVAL
				task.spawn(saveSession, player, session, false)
			end
		end
	end
end

return PlayerData
