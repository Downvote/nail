--!strict
-- How far behind the nail a boss stands: as close as its fight lets it
-- (Config.BOSS_CLEAR, Shared.BossReach).

local Config = require(script.Parent.Parent.Config)
local BossReach = require(script.Parent.Parent.BossReach)

local BossSpot = {}

function BossSpot.distance(id: string): number
	local reach = BossReach.bosses[id]
	if not reach then
		return Config.BOSS_DISTANCE
	end
	return math.max(Config.BOSS_CLEAR.low + reach.low, Config.BOSS_CLEAR.high + reach.high)
end

return BossSpot
