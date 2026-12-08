--!strict
-- Training: how much power a practice blow earns and what trained power does.
-- Pure: the server awards power with these numbers, and the client shows the
-- same numbers and predicts strikes with the same trained stats.

local Config = require(script.Parent.Parent.Config)
local Types = require(script.Parent.Parent.Types)

type HammerStats = Types.HammerStats

local Training = {}

local function clean(power: number?): number
	local p = power or 0
	if p ~= p or p < 0 or p == math.huge then
		return 0
	end
	return p
end

-- Strike power multiplier from trained power: x1 untrained, then growing
-- with the square root of power (each doubling helps a little less).
function Training.multiplier(power: number?): number
	return 1 + Config.TRAIN_MULT_SCALE * math.sqrt(clean(power))
end

-- A hammer's stats with the player's trained power on top. Only power changes.
function Training.apply(stats: HammerStats, power: number?): HammerStats
	local trained = table.clone(stats)
	trained.power = stats.power * Training.multiplier(power)
	return trained
end

-- Power one practice blow earns with a hammer (its own stats, untrained):
-- grows faster than the hammer's power, so better hammers train much faster.
function Training.gainPerBlow(stats: HammerStats): number
	return Config.TRAIN_BASE_GAIN * math.max(stats.power, 0) ^ Config.TRAIN_HAMMER_EXPONENT
end

return Training
