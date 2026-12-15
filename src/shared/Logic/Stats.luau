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
local Potions = require(script.Parent.Potions)

type HammerData = Types.HammerData
type HammerTemplate = Types.HammerTemplate
type RunStats = Types.RunStats
type Boosts = Types.Boosts
type Profile = Types.Profile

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

-- What the bench plays with an owned hammer, with the potions working
-- and the passes owned (Logic/Potions.boosts), if any.
function Stats.forHammer(data: HammerData, boosts: Boosts?): RunStats
	local template = Hammers.template(data)
	return Stats.withPower(template, template.stats.power, boosts)
end

-- What the bench plays with for a profile at server time `now`: its
-- hammer, with its potions and passes.
function Stats.forProfile(profile: Profile, now: number): RunStats
	return Stats.forHammer(
		Hammers.equipped(profile),
		Potions.boosts(profile.active, now, profile.passes)
	)
end

-- The same with the hammer's power given outright (tests, previews).
-- Boosts multiply power before it becomes strike, and luck and the
-- windows after. A Wheel Elixir multiplies luck and power over a Luck or
-- Power potion, and a Blessing multiplies the luck all that comes to (the
-- final luck).
function Stats.withPower(template: HammerTemplate, power: number, boosts: Boosts?): RunStats
	local stats = template.stats
	local b = boosts or Potions.none()
	local elixir = math.max(1, b.elixir or 1)
	local total = clean(power) * math.max(1, b.power) * elixir
	local base = clean(power)
	local flat = Effects.flatten(template.effects)
	local window = if stats.control then math.max(1, stats.control) else Stats.window(base)
	return {
		strike = Stats.multiplier(total),
		window = window * math.max(1, b.control),
		luck = math.max(1, stats.luck) * math.max(1, b.luck) * elixir * math.max(
			1,
			b.blessing or 1
		),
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
		doubleFind = if b.twin > 0
			then 1 - (1 - flat.doubleFind) * (1 - math.clamp(b.twin, 0, 1))
			else flat.doubleFind,
		ironWill = flat.ironWill,
		swayMult = if b.haste > 1 then b.haste else nil,
		autoCapMult = if b.overdrive > 1 then b.overdrive else nil,
		autoOneShot = if b.sledge > 0 then true else nil,
		noSnap = if b.steady > 0 then true else nil,
	}
end

return Stats
