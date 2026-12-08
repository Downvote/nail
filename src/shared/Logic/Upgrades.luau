--!strict
-- Workshop upgrades: what the next level costs, and what owned levels do.
-- Pure: the server prices and applies them, the client shows the same
-- numbers and predicts strikes with the same upgraded stats.

local Config = require(script.Parent.Parent.Config)
local Types = require(script.Parent.Parent.Types)

type HammerStats = Types.HammerStats
type UpgradeDef = Types.UpgradeDef

local Upgrades = {}

function Upgrades.level(levels: { [string]: number }?, id: string): number
	local level = levels and levels[id]
	return if type(level) == "number" then level else 0
end

-- Coins for the next level, or nil at the top level (or an unknown id).
function Upgrades.cost(id: string, level: number): number?
	local def: UpgradeDef? = Config.UPGRADE_BY_ID[id]
	if not def or level >= def.maxLevel then
		return nil
	end
	return math.floor(def.baseCost * def.costGrowth ^ level + 0.5)
end

-- The bonus at `level`, as a fraction (0.1 = +10%).
function Upgrades.bonus(id: string, level: number): number
	local def: UpgradeDef? = Config.UPGRADE_BY_ID[id]
	if not def then
		return 0
	end
	return def.step * math.clamp(level, 0, def.maxLevel)
end

-- A hammer's stats with the workshop upgrades on top: precision widens the
-- timing windows (via size), strength adds power, technique adds combo
-- bonus and efficiency adds coins. Fortune works on chest rolls instead.
function Upgrades.apply(stats: HammerStats, levels: { [string]: number }?): HammerStats
	local function mult(id: string): number
		return 1 + Upgrades.bonus(id, Upgrades.level(levels, id))
	end
	return {
		power = stats.power * mult("strength"),
		size = stats.size * mult("precision"),
		speed = stats.speed,
		combo = stats.combo * mult("technique"),
		stability = stats.stability,
		coins = stats.coins * mult("efficiency"),
	}
end

-- How much more likely each rarer drop becomes with Fortune: nothing for
-- the commonest rarity, the full bonus for the rarest.
function Upgrades.luck(levels: { [string]: number }?): number
	return Upgrades.bonus("fortune", Upgrades.level(levels, "fortune"))
end

return Upgrades
