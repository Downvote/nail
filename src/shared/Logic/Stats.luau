--!strict
-- What the bench plays with. A built hammer's power (its head's) makes every
-- strike drive further, and its control (its handle's) widens the timing
-- windows, which nails rarer than its handle narrow again (Logic/Run); a
-- material's own hammer has no control of its own, and its power widens
-- them instead, with diminishing returns. Pure: the server builds
-- bench stats with these, and the client shows the same numbers and
-- predicts strikes with the same stats.

local Config = require(script.Parent.Parent.Config)
local Types = require(script.Parent.Parent.Types)
local Effects = require(script.Parent.Effects)
local Hammers = require(script.Parent.Hammers)

type HammerData = Types.HammerData
type HammerTemplate = Types.HammerTemplate
type RunStats = Types.RunStats

local Stats = {}

local function clean(power: number?): number
	local p = power or 0
	if p ~= p or p < 0 or p == math.huge then
		return 0
	end
	return p
end

-- Strike multiplier from power: x1 at none, growing with its square root
-- (100 is x1.5, 400 x2, 10,000 x6).
function Stats.multiplier(power: number?): number
	return 1 + Config.POWER_MULT_SCALE * math.sqrt(clean(power))
end

-- Timing window multiplier from power: x1 at none, a quarter wider for
-- every tenfold, up to WINDOW_MAX.
function Stats.window(power: number?): number
	return math.min(Config.WINDOW_MAX, 1 + Config.WINDOW_SCALE * math.log10(1 + clean(power) / 10))
end

-- What the bench plays with a hammer of this template: its power folded
-- into strike and window, effects flattened.
function Stats.forTemplate(template: HammerTemplate): RunStats
	return Stats.withPower(template, template.stats.power)
end

-- What the bench plays with an owned hammer.
function Stats.forHammer(data: HammerData): RunStats
	return Stats.forTemplate(Hammers.template(data))
end

-- The same with the hammer's power given outright (tests, previews).
function Stats.withPower(template: HammerTemplate, power: number): RunStats
	local stats = template.stats
	local total = clean(power)
	local flat = Effects.flatten(template.effects)
	return {
		strike = Stats.multiplier(total),
		window = if stats.control then math.max(1, stats.control) else Stats.window(total),
		luck = math.max(1, stats.luck),
		rank = math.max(1, template.rank or template.chance),
		handleRank = math.max(1, template.handleRank or template.rank or template.chance),
		comboGain = math.max(0, stats.comboGain),
		revives = flat.revives,
		reviveKeep = flat.reviveKeep,
		doubleTap = flat.doubleTap,
		frenzyEvery = flat.frenzyEvery,
		frenzyTime = flat.frenzyTime,
		frenzyPower = flat.frenzyPower,
		wideWindow = flat.wideWindow,
		doubleFind = flat.doubleFind,
		ironWill = flat.ironWill,
	}
end

return Stats
