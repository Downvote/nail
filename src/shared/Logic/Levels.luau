--!strict
-- Hammer levels. Every hammer starts at level 1 and gains EXP while it
-- trains (Server.Systems.Training: one blow every TRAIN_INTERVAL seconds,
-- TRAIN_EXP_PER_BLOW EXP a blow). Each level needs more EXP than the last,
-- so higher levels take longer, and each level adds power:
--   power(L) = base * (1 + LEVEL_POWER_PCT * (L - 1)) + LEVEL_POWER_FLAT * (L - 1)
--   need(L)  = round(LEVEL_EXP_BASE * L ^ LEVEL_EXP_EXP)   EXP from L to L + 1
-- Pure: numbers in, numbers out; the server levels hammers with these and
-- the client shows the same numbers.

local Config = require(script.Parent.Parent.Config)

local Levels = {}

local function finite(x: unknown, fallback: number): number
	if type(x) ~= "number" or x ~= x or x == math.huge or x == -math.huge then
		return fallback
	end
	return x
end

-- A level that can be trusted: a whole number from 1 to LEVEL_MAX.
function Levels.clean(level: unknown): number
	return math.clamp(math.floor(finite(level, 1)), 1, Config.LEVEL_MAX)
end

-- EXP that can be trusted at this level: whole, from 0 up to (not
-- reaching) what the level needs; always 0 at the top level.
function Levels.cleanExp(level: number, exp: unknown): number
	local need = Levels.need(level)
	if need <= 0 then
		return 0
	end
	return math.clamp(math.floor(finite(exp, 0)), 0, need - 1)
end

-- EXP from `level` to the next (0 at the top level).
function Levels.need(level: number): number
	local l = Levels.clean(level)
	if l >= Config.LEVEL_MAX then
		return 0
	end
	return math.max(1, math.floor(Config.LEVEL_EXP_BASE * l ^ Config.LEVEL_EXP_EXP + 0.5))
end

-- EXP from level 1 to reach `level`.
function Levels.total(level: number): number
	local sum = 0
	for l = 1, Levels.clean(level) - 1 do
		sum += Levels.need(l)
	end
	return sum
end

-- A hammer's power at a level, from its own (level 1) power.
function Levels.power(base: number, level: number): number
	local b = math.max(0, finite(base, 0))
	local steps = Levels.clean(level) - 1
	return b * (1 + Config.LEVEL_POWER_PCT * steps) + Config.LEVEL_POWER_FLAT * steps
end

-- `gain` EXP added at (level, exp): the new level and EXP, and how many
-- levels it rose. EXP past the top level is dropped.
function Levels.add(level: number, exp: number, gain: number): (number, number, number)
	local l = Levels.clean(level)
	local e = Levels.cleanExp(l, exp) + math.max(0, math.floor(finite(gain, 0)))
	local from = l
	while l < Config.LEVEL_MAX and e >= Levels.need(l) do
		e -= Levels.need(l)
		l += 1
	end
	if l >= Config.LEVEL_MAX then
		e = 0
	end
	return l, e, l - from
end

-- Seconds of training from (level, exp) to the next level (0 at the top).
function Levels.secondsToNext(level: number, exp: number): number
	local need = Levels.need(level)
	if need <= 0 then
		return 0
	end
	local blows = math.ceil((need - Levels.cleanExp(level, exp)) / Config.TRAIN_EXP_PER_BLOW)
	return blows * Config.TRAIN_INTERVAL
end

-- Progress through the level, 0..1 (1 at the top level).
function Levels.progress(level: number, exp: number): number
	local need = Levels.need(level)
	if need <= 0 then
		return 1
	end
	return Levels.cleanExp(level, exp) / need
end

return Levels
