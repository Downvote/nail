--!strict
-- Hammer stat math. Stats are always derived from template + mutations so a
-- balance change in Config applies to hammers players already own.

local Config = require(script.Parent.Parent.Config)
local Types = require(script.Parent.Parent.Types)

type HammerData = Types.HammerData
type HammerStats = Types.HammerStats
type HammerTemplate = Types.HammerTemplate

local STAT_KEYS = table.freeze({ "power", "size", "speed", "combo", "stability", "coins" })

local Hammers = {}

Hammers.STAT_KEYS = STAT_KEYS

-- The profile's equipped hammer (falls back to the first one owned).
function Hammers.equipped(profile: Types.Profile): HammerData
	for _, hammer in profile.hammers do
		if hammer.id == profile.equipped then
			return hammer
		end
	end
	return profile.hammers[1]
end

function Hammers.template(data: HammerData): HammerTemplate
	return Config.HAMMER_BY_ID[data.template] or Config.HAMMER_BY_ID[Config.STARTER_HAMMER]
end

function Hammers.stats(data: HammerData): HammerStats
	local base = Hammers.template(data).stats
	local out: { [string]: number } = {}
	for _, key in STAT_KEYS do
		out[key] = (base :: any)[key]
	end
	for _, mutationId in data.mutations do
		local mutation = Config.MUTATION_BY_ID[mutationId]
		if mutation then
			for key, mult in mutation.mods :: any do
				if out[key] then
					out[key] *= mult
				end
			end
		end
	end
	return (out :: any) :: HammerStats
end

-- Swing speed keeps the combo going: a faster hammer holds the bar longer
-- before it starts draining (seconds), and drains it slower (fill per second).
function Hammers.comboGrace(stats: HammerStats): number
	return Config.COMBO_GRACE * math.max(stats.speed, 0.01)
end

function Hammers.comboDrain(stats: HammerStats): number
	return Config.COMBO_DRAIN / math.max(stats.speed, 0.01)
end

function Hammers.effectiveSize(stats: HammerStats): number
	return math.min(stats.size, Config.MAX_EFFECTIVE_SIZE)
end

function Hammers.rarityOrder(data: HammerData): number
	local rarity = Config.RARITY_BY_ID[Hammers.template(data).rarity]
	return if rarity then rarity.order else 0
end

function Hammers.scrapValue(data: HammerData): number
	local rarity = Config.RARITY_BY_ID[Hammers.template(data).rarity]
	local base = if rarity then rarity.scrapValue else 0
	return math.floor(base * (1 + 0.5 * #data.mutations))
end

-- Rough single number for sorting and "is this better?" hints.
function Hammers.rating(data: HammerData): number
	local s = Hammers.stats(data)
	return s.power * 2 + s.size + s.speed + s.combo + s.stability * 0.5 + s.coins * 0.5
end

-- Best first: rarity, then mutation count, then rating.
function Hammers.compare(a: HammerData, b: HammerData): boolean
	local ra, rb = Hammers.rarityOrder(a), Hammers.rarityOrder(b)
	if ra ~= rb then
		return ra > rb
	end
	if #a.mutations ~= #b.mutations then
		return #a.mutations > #b.mutations
	end
	local sa, sb = Hammers.rating(a), Hammers.rating(b)
	if sa ~= sb then
		return sa > sb
	end
	return a.id < b.id
end

return Hammers
