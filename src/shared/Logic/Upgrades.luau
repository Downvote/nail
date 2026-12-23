--!strict
-- Workshop upgrades (Config.UPGRADES): which a profile owns, what they add
-- up to (perks), and paying for one with coins and materials. Pure: the
-- server buys with these, and the client shows the same costs and lots.
--
-- A lot asks for `count` copies of materials at least as rare as its
-- rarity (of its family, if it names one). What pays is chosen so as to
-- cost the player the least: lots that name a family go first (an
-- any-family lot could otherwise eat what they need), and each takes the
-- commonest materials that will do, spare copies before the last one of a
-- material. Taken materials leave the stash but stay in the collection
-- (Profile.found).

local Config = require(script.Parent.Parent.Config)
local Types = require(script.Parent.Parent.Types)
local Materials = require(script.Parent.Materials)

type Profile = Types.Profile
type Perks = Types.Perks
type UpgradeDef = Types.UpgradeDef
type UpgradeLot = Types.UpgradeLot
type UpgradeOptions = Types.UpgradeOptions

local Upgrades = {}

-- Whether the upgrades are in the game (Config.UPGRADES_ENABLED; the specs
-- flip it here, since Config is frozen). While they're off, what a player
-- bought stays on their profile but does nothing: no perks, no props, no
-- themes, nothing to buy.
Upgrades.enabled = Config.UPGRADES_ENABLED

function Upgrades.get(id: string): UpgradeDef?
	return Config.UPGRADE_BY_ID[id]
end

-- Whether a profile has an upgrade in force (never while they're off).
function Upgrades.owned(profile: Profile, id: string): boolean
	local owned = profile.upgrades
	return Upgrades.enabled and owned ~= nil and owned[id] == true
end

-- A fresh options table: nothing chosen, every switch on.
function Upgrades.freshOptions(): UpgradeOptions
	return {}
end

-- A switch's setting: on unless the player turned it off.
function Upgrades.switch(options: UpgradeOptions?, key: "quickSwap" | "autoSocket"): boolean
	return not (options and (options :: any)[key] == false)
end

-- Nothing bought. The Slab Chute's quick swap is everyone's (request:
-- "make it such that the auto animation upgrade is the default"), and while
-- the upgrades are off a blow drives as deep as it can, as before there
-- were upgrades (the Anvil's one blow).
function Upgrades.none(): Perks
	return {
		luck = 1,
		coins = 1,
		twin = 0,
		oneBlow = not Upgrades.enabled,
		quickSwap = true,
		autoSocket = false,
		offlineCoins = false,
		offlineMaterials = false,
		offlineRate = 1,
		offlineHours = Config.OFFLINE.hours,
		potionMinutes = Config.POTION_MAX_MINUTES,
		discount = 0,
		pity = 1,
		spins = 0,
	}
end

-- What the upgrades a profile owns add up to, its switches applied (a
-- switched-off Chute or Lens does nothing).
function Upgrades.perks(profile: Profile?): Perks
	local perks = Upgrades.none()
	if not Upgrades.enabled or not profile or not profile.upgrades then
		return perks
	end
	for _, def in Config.UPGRADES do
		if profile.upgrades[def.id] ~= true then
			continue
		end
		local e = def.effect
		if e.luck then
			perks.luck *= e.luck
		end
		if e.coins then
			perks.coins *= e.coins
		end
		if e.twin then
			perks.twin += e.twin
		end
		if e.oneBlow then
			perks.oneBlow = true
		end
		if e.quickSwap then
			perks.quickSwap = true
		end
		if e.autoSocket then
			perks.autoSocket = true
		end
		if e.offlineCoins then
			perks.offlineCoins = true
		end
		if e.offlineMaterials then
			perks.offlineMaterials = true
		end
		if e.offlineRate then
			perks.offlineRate *= e.offlineRate
		end
		if e.offlineHours then
			perks.offlineHours = math.max(perks.offlineHours, e.offlineHours)
		end
		if e.potionMinutes then
			perks.potionMinutes = math.max(perks.potionMinutes, e.potionMinutes)
		end
		if e.discount then
			perks.discount = math.max(perks.discount, e.discount)
		end
		if e.pity then
			perks.pity *= e.pity
		end
		if e.spins then
			perks.spins += e.spins
		end
	end
	local options = profile.options
	perks.quickSwap = perks.quickSwap and Upgrades.switch(options, "quickSwap")
	perks.autoSocket = perks.autoSocket and Upgrades.switch(options, "autoSocket")
	return perks
end

---------------------------------------------------------------------------
-- Prices
---------------------------------------------------------------------------

-- A rarity's order (1: Common); 0 for an unknown id.
local function order(rarity: string): number
	local def = Config.RARITY_BY_ID[rarity]
	return if def then def.order else 0
end

-- Whether a material may go toward a lot.
function Upgrades.fits(lot: UpgradeLot, materialId: string): boolean
	local material = Config.MATERIAL_BY_ID[materialId]
	if not material or not Materials.inPlay(material) then
		return false
	end
	if lot.family and material.family ~= lot.family then
		return false
	end
	local need = order(lot.rarity)
	return need > 0 and Materials.rarity(material).order >= need
end

-- How many copies in the stash could go toward a lot (each counted for
-- every lot it fits; Upgrades.plan shares them out).
function Upgrades.held(profile: Profile, lot: UpgradeLot): number
	local total = 0
	for id, copies in profile.materials do
		if copies > 0 and Upgrades.fits(lot, id) then
			total += copies
		end
	end
	return total
end

-- The lots in the order they are paid: family lots first, then by rarity
-- (rarest first: a commoner lot can take what a rarer one leaves).
local function payOrder(lots: { UpgradeLot }): { number }
	local indices = {}
	for i in lots do
		table.insert(indices, i)
	end
	table.sort(indices, function(a, b)
		local la, lb = lots[a], lots[b]
		local fa, fb = la.family ~= nil, lb.family ~= nil
		if fa ~= fb then
			return fa
		end
		local oa, ob = order(la.rarity), order(lb.rarity)
		if oa ~= ob then
			return oa > ob
		end
		return a < b
	end)
	return indices
end

export type Plan = {
	ok: boolean, -- every lot is covered
	take: { [string]: number }, -- material id -> copies the price takes
	short: { number }, -- by lot: copies still missing (0: covered)
}

-- What paying an upgrade's lots would take from the stash, and what is
-- missing (Plan.ok when nothing is).
function Upgrades.plan(profile: Profile, def: UpgradeDef): Plan
	local take: { [string]: number } = {}
	local short: { number } = table.create(#def.lots, 0)
	for _, i in payOrder(def.lots) do
		local lot = def.lots[i]
		-- what fits, commonest first
		local fits: { string } = {}
		for id, copies in profile.materials do
			if copies > 0 and Upgrades.fits(lot, id) then
				table.insert(fits, id)
			end
		end
		table.sort(fits, function(a, b)
			local ca, cb = Config.MATERIAL_BY_ID[a].decades, Config.MATERIAL_BY_ID[b].decades
			if ca ~= cb then
				return ca < cb
			end
			return a < b
		end)
		local need = lot.count
		-- spare copies first, then last ones
		for pass = 1, 2 do
			for _, id in fits do
				if need <= 0 then
					break
				end
				local left = profile.materials[id] - (take[id] or 0)
				local spare = if pass == 1 then left - 1 else left
				if spare > 0 then
					local n = math.min(spare, need)
					take[id] = (take[id] or 0) + n
					need -= n
				end
			end
		end
		short[i] = math.max(0, need)
	end
	local ok = true
	for _, n in short do
		if n > 0 then
			ok = false
		end
	end
	return { ok = ok, take = take, short = short }
end

-- Why an upgrade can't be bought now (nil: it can): "owned", "locked"
-- (an upgrade it needs isn't bought), "coins" or "materials".
function Upgrades.blocker(profile: Profile, def: UpgradeDef): string?
	if not Upgrades.enabled then
		return "off"
	end
	if Upgrades.owned(profile, def.id) then
		return "owned"
	end
	for _, need in def.needs or {} do
		if not Upgrades.owned(profile, need) then
			return "locked"
		end
	end
	if profile.coins < def.coins then
		return "coins"
	end
	if not Upgrades.plan(profile, def).ok then
		return "materials"
	end
	return nil
end

-- Buys an upgrade: takes its coins and materials and marks it owned.
-- Returns whether it was bought and, if not, why (Upgrades.blocker).
function Upgrades.buy(profile: Profile, id: string): (boolean, string?)
	local def = Config.UPGRADE_BY_ID[id]
	if not def then
		return false, "unknown"
	end
	local why = Upgrades.blocker(profile, def)
	if why then
		return false, why
	end
	local plan = Upgrades.plan(profile, def)
	profile.coins -= def.coins
	for materialId, n in plan.take do
		local left = (profile.materials[materialId] or 0) - n
		profile.materials[materialId] = if left > 0 then left else nil
	end
	profile.upgrades[def.id] = true
	-- a new shrine's theme shows at once
	if def.theme then
		profile.options.theme = def.theme
	end
	return true, nil
end

-- The themes a profile may pick: those of the shrines it owns.
function Upgrades.themes(profile: Profile): { string }
	local out = {}
	for _, def in Config.UPGRADES do
		if def.theme and Upgrades.owned(profile, def.id) then
			table.insert(out, def.theme)
		end
	end
	return out
end

-- The theme a profile shows: its choice, if it still owns it (nil: the
-- plain courtyard).
function Upgrades.theme(profile: Profile?): string?
	if not profile or not profile.options then
		return nil
	end
	local chosen = profile.options.theme
	if not chosen then
		return nil
	end
	for _, theme in Upgrades.themes(profile) do
		if theme == chosen then
			return chosen
		end
	end
	return nil
end

-- Upgrades in shop order: by stage, then as listed.
function Upgrades.list(): { UpgradeDef }
	local out = table.clone(Config.UPGRADES) :: { UpgradeDef }
	local at: { [string]: number } = {}
	for i, def in Config.UPGRADES do
		at[def.id] = i
	end
	table.sort(out, function(a, b)
		if a.stage ~= b.stage then
			return a.stage < b.stage
		end
		return at[a.id] < at[b.id]
	end)
	return out
end

return Upgrades
