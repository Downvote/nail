--!strict
-- Boss fights: the pieces of a fight that don't depend on the strike itself.
-- Run.strike drives them (see Logic/Run).
--
-- A boss's slab has three nails, at -BOSS_NAIL_X, 0 and +BOSS_NAIL_X sway
-- units. The hammer sweeps across all three; whichever head is nearest when
-- it comes down is the one struck. A fight cycles its boss's phases:
--   target   one nail glows; a hit on it moves the glow to another nail
--            (drawn from the run's seed). A hit on any other nail bends it.
--   rising   the boss pulls the glowing nail up, faster every second. The
--            hammer stays over it and every tap drives it. If it comes all
--            the way out the fight is lost.
--   pattern  the nails flash in an order; hit them in that order and a
--            longer one flashes. A wrong nail bends and the pattern flashes
--            again, new.
-- The fight is won when any nail is driven home.

local Config = require(script.Parent.Parent.Config)
local Types = require(script.Parent.Parent.Types)
local Rng = require(script.Parent.Rng)

type BossState = Types.BossState
type BossDef = Types.BossDef
type BossPhase = Types.BossPhase

local Boss = {}

Boss.NAILS = 3

function Boss.def(boss: BossState): BossDef
	return Config.BOSS_BY_ID[boss.id] or Config.BOSSES[1]
end

function Boss.phaseKind(boss: BossState): BossPhase
	local phases = Boss.def(boss).phases
	return phases[((boss.phase - 1) % #phases) + 1]
end

-- Where nail i stands (sway units, before any bend).
function Boss.nailX(i: number): number
	return (i - 2) * Config.BOSS_NAIL_X
end

-- A nail from the run's seed, never `avoid` (when given).
function Boss.pick(boss: BossState, seed: number, avoid: number?): number
	boss.step += 1
	if avoid then
		local other = Rng.int(seed, Rng.BOSS, boss.step, Boss.NAILS - 1)
		return if other >= avoid then other + 1 else other
	end
	return Rng.int(seed, Rng.BOSS, boss.step, Boss.NAILS)
end

-- How many nails the next pattern has: one more for each done, up to the max.
function Boss.patternLength(boss: BossState): number
	return math.min(Config.BOSS_PATTERN_MAX, Config.BOSS_PATTERN_START + boss.progress)
end

function Boss.showTime(length: number): number
	return length * (Config.BOSS_FLASH + Config.BOSS_FLASH_GAP) + 0.2
end

-- A fresh pattern, flashing from `at`. No nail twice in a row.
function Boss.newPattern(boss: BossState, seed: number, at: number)
	local length = Boss.patternLength(boss)
	local pattern: { number } = {}
	local last: number? = nil
	for _ = 1, length do
		local nail = Boss.pick(boss, seed, last)
		table.insert(pattern, nail)
		last = nail
	end
	boss.pattern = pattern
	boss.patternPos = 0
	boss.showFrom = at
	boss.showUntil = at + Boss.showTime(length)
end

-- The nail flashing at t while a pattern shows (nil between flashes).
function Boss.flashAt(boss: BossState, t: number): number?
	if #boss.pattern == 0 or t < boss.showFrom or t >= boss.showUntil then
		return nil
	end
	local slot = Config.BOSS_FLASH + Config.BOSS_FLASH_GAP
	local i = math.floor((t - boss.showFrom) / slot) + 1
	if i > #boss.pattern or (t - boss.showFrom) - (i - 1) * slot > Config.BOSS_FLASH then
		return nil
	end
	return boss.pattern[i]
end

-- The nail the player should hit next (nil while a pattern shows).
function Boss.wanted(boss: BossState): number
	if Boss.phaseKind(boss) == "pattern" then
		return boss.pattern[boss.patternPos + 1] or boss.pattern[1] or 2
	end
	return boss.target
end

-- Sets up the current phase, starting at `at`.
function Boss.startPhase(boss: BossState, seed: number, at: number)
	local kind = Boss.phaseKind(boss)
	boss.progress = 0
	boss.pattern = {}
	boss.patternPos = 0
	boss.showFrom = 0
	boss.showUntil = 0
	if kind == "pattern" then
		Boss.newPattern(boss, seed, at)
	else
		boss.target = Boss.pick(boss, seed, nil)
	end
	if kind == "rising" then
		boss.riseStart = at
		boss.riseAt = at
		boss.riseFrom = boss.nails[boss.target].depth
	end
end

function Boss.new(id: string, seed: number, at: number): BossState
	local nails: { Types.BossNail } = {}
	for _ = 1, Boss.NAILS do
		table.insert(nails, { depth = Config.BOSS_START_DEPTH, bend = 0 })
	end
	local boss: BossState = {
		id = id,
		phase = 1,
		progress = 0,
		nails = nails,
		target = 2,
		pattern = {},
		patternPos = 0,
		showFrom = 0,
		showUntil = 0,
		riseFrom = 0,
		riseAt = 0,
		riseStart = 0,
		step = 0,
	}
	Boss.startPhase(boss, seed, at)
	return boss
end

-- Whether the phase's goal is met and the fight has another phase to go to.
function Boss.phaseDone(boss: BossState): boolean
	local goal = (Config.BOSS_PHASE_GOAL :: any)[Boss.phaseKind(boss)] :: number
	return #Boss.def(boss).phases > 1 and boss.progress >= goal
end

-- On to the next phase (round again after the last), starting at `at`.
function Boss.advance(boss: BossState, seed: number, at: number)
	boss.phase = (boss.phase % #Boss.def(boss).phases) + 1
	Boss.startPhase(boss, seed, at)
end

-- How far the pull has raised the target since riseAt, at clock time t.
local function risen(boss: BossState, t: number): number
	local a = math.max(0, boss.riseAt - boss.riseStart)
	local b = math.max(a, t - boss.riseStart)
	return Config.BOSS_RISE_SPEED * (b - a) + Config.BOSS_RISE_ACCEL / 2 * (b * b - a * a)
end

-- Nail i's depth at clock time t (the rising one is being pulled).
function Boss.depthAt(boss: BossState, i: number, t: number): number
	if Boss.phaseKind(boss) == "rising" and i == boss.target then
		return boss.riseFrom - risen(boss, t)
	end
	return boss.nails[i].depth
end

-- Records the rising nail's depth at t, so a tap can add to it.
function Boss.settle(boss: BossState, t: number)
	if Boss.phaseKind(boss) == "rising" then
		local depth = Boss.depthAt(boss, boss.target, t)
		boss.nails[boss.target].depth = depth
		boss.riseFrom = depth
		boss.riseAt = math.max(t, boss.riseStart)
	end
end

-- The rising nail's pull speed at t (depth per second), for the client.
function Boss.riseSpeed(boss: BossState, t: number): number
	return Config.BOSS_RISE_SPEED + Config.BOSS_RISE_ACCEL * math.max(0, t - boss.riseStart)
end

-- Moves every timer of the fight on by `shift` seconds (after a pause).
function Boss.shift(boss: BossState, shift: number)
	boss.showFrom += shift
	boss.showUntil += shift
	boss.riseAt += shift
	boss.riseStart += shift
end

-- How hard a strong player hits a boss's nails: x1 untrained, up to x2.
function Boss.power(strike: number): number
	return math.clamp(1 + 0.15 * math.log(math.max(strike, 1)), 1, 2)
end

return Boss
