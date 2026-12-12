--!strict
-- Power, the one stat, and training. Trained power plus the hammer's own
-- power makes every strike drive further AND widens the timing windows,
-- both with diminishing returns. Pure: the server awards power with these
-- numbers, and the client shows the same numbers and predicts strikes with
-- the same run stats.

local Config = require(script.Parent.Parent.Config)
local Types = require(script.Parent.Parent.Types)
local Effects = require(script.Parent.Effects)

type HammerStats = Types.HammerStats
type HammerTemplate = Types.HammerTemplate
type RunStats = Types.RunStats

local Training = {}

local function clean(power: number?): number
	local p = power or 0
	if p ~= p or p < 0 or p == math.huge then
		return 0
	end
	return p
end

-- Strike multiplier from power: x1 at none, growing with its square root
-- (100 is x1.5, 400 x2, 10,000 x6).
function Training.multiplier(power: number?): number
	return 1 + Config.TRAIN_MULT_SCALE * math.sqrt(clean(power))
end

-- Timing window multiplier from power: x1 at none, a quarter wider for
-- every tenfold, up to WINDOW_MAX.
function Training.window(power: number?): number
	return math.min(Config.WINDOW_MAX, 1 + Config.WINDOW_SCALE * math.log10(1 + clean(power) / 10))
end

-- Trained power plus the hammer's.
function Training.total(stats: HammerStats, trained: number?): number
	return clean(trained) + clean(stats.power)
end

-- What a run plays with: power folded into strike and window, effects flattened.
function Training.runStats(template: HammerTemplate, trained: number?): RunStats
	local stats = template.stats
	local total = Training.total(stats, trained)
	local flat = Effects.flatten(template.effects)
	return {
		strike = Training.multiplier(total),
		window = Training.window(total),
		luck = math.max(1, stats.luck),
		comboSpeed = math.max(0, stats.comboSpeed),
		comboGain = math.max(0, stats.comboGain),
		revives = flat.revives,
		reviveKeep = flat.reviveKeep,
		steady = flat.steady,
		doubleTap = flat.doubleTap,
		frenzyEvery = flat.frenzyEvery,
		frenzyTime = flat.frenzyTime,
		frenzyPower = flat.frenzyPower,
		frenzyLuck = flat.frenzyLuck,
		luckyPerfect = flat.luckyPerfect,
		wideWindow = flat.wideWindow,
		coinBonus = flat.coinBonus,
		ironWill = flat.ironWill,
	}
end

-- Power one practice blow earns with a hammer: 1 with the starter, more the
-- stronger the hammer.
function Training.gainPerBlow(stats: HammerStats): number
	return Config.TRAIN_BASE_GAIN * (1 + math.sqrt(clean(stats.power) / 100))
end

-- The next power at which strikes get another x0.5 (100, 400, 900...), for
-- the training screen's bar: (the step below, the step above).
function Training.steps(power: number?): (number, number)
	local p = clean(power)
	local per = 0.5 / Config.TRAIN_MULT_SCALE -- sqrt(power) per half step
	local n = math.floor(math.sqrt(p) / per)
	return (n * per) ^ 2, ((n + 1) * per) ^ 2
end

return Training
