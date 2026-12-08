--!strict
-- The nailing run as a pure state machine: numbers in, numbers out, no
-- Roblox APIs. The server runs it authoritatively; the client runs the same
-- code to predict strikes so feedback is instant.
--
-- Positions are in "sway units": the hammer travels between -1 (left) and
-- +1 (right). One sway unit = Config.SWAY_HALF_WIDTH studs.

local Config = require(script.Parent.Parent.Config)
local Types = require(script.Parent.Parent.Types)
local Hammers = require(script.Parent.Hammers)
local Materials = require(script.Parent.Materials)

type RunState = Types.RunState
type HammerStats = Types.HammerStats
type MaterialDef = Types.MaterialDef
type StrikeOutcome = Types.StrikeOutcome
type Quality = Types.Quality
export type FrenzyPhase = "intro" | "on"

local TWO_PI = 2 * math.pi
local EPSILON = 1e-9

local Run = {}

function Run.new(now: number, stats: HammerStats?): RunState
	local material = Materials.get(1)
	local start = now + Config.START_DELAY
	return {
		active = true,
		materialIndex = 1,
		depth = 0,
		bend = 0,
		comboFill = 0,
		comboTime = start,
		comboCount = 0,
		comboGrace = if stats then Hammers.comboGrace(stats) else Config.COMBO_GRACE,
		comboDrain = if stats then Hammers.comboDrain(stats) else Config.COMBO_DRAIN,
		swayStart = start,
		swayPeriod = material.swayPeriod,
		swaySlowAt = 0,
		frenzyStart = 0,
		frenzyEnd = 0,
		lastStrike = 0,
		milestonesHit = 0,
		totalDepth = 0,
		nailsDriven = 0,
		coinsEarned = 0,
		chestsEarned = {},
		seq = 0,
	}
end

function Run.clone(state: RunState): RunState
	local copy = table.clone(state)
	copy.chestsEarned = table.clone(state.chestsEarned)
	return copy
end

-- Sway speed multiplier for a streak of clean hits: faster each hit, capped.
function Run.swaySpeed(streak: number): number
	return math.min(1 + math.max(streak, 0) * Config.COMBO_SWAY_STEP, Config.COMBO_SWAY_MAX)
end

-- Sway cycles completed since swayStart. The hammer swings at the streak's
-- speed until the combo runs dry (swaySlowAt), then at the material's base
-- speed, so it slows down the moment the bar empties.
function Run.swayPhase(state: RunState, t: number): number
	local elapsed = t - state.swayStart
	if elapsed <= 0 then
		return 0
	end
	local slowAt = state.swaySlowAt
	if slowAt <= 0 or t <= slowAt then
		return elapsed / state.swayPeriod
	end
	local fast = math.max(0, slowAt - state.swayStart)
	local basePeriod = Materials.get(state.materialIndex).swayPeriod
	return fast / state.swayPeriod + (elapsed - fast) / basePeriod
end

-- Where the nail head sits. Bending tilts the exposed part of the nail, so a
-- bent nail's head drifts sideways (less so the deeper it is).
function Run.headOffset(depth: number, bend: number): number
	local exposed = Config.NAIL_EXPOSED * (1 - math.clamp(depth, 0, 1))
	local tilt = math.clamp(bend, -1, 1) * Config.MAX_TILT
	return math.sin(tilt) * exposed / Config.SWAY_HALF_WIDTH
end

-- "intro" while the hammer spins into place, "on" while every hit is a
-- Perfect, nil otherwise.
function Run.frenzyPhase(state: RunState, t: number): FrenzyPhase?
	if state.frenzyEnd <= 0 or t >= state.frenzyEnd then
		return nil
	end
	if t >= state.frenzyStart then
		return "on"
	end
	if t >= state.frenzyStart - Config.FRENZY_INTRO then
		return "intro"
	end
	return nil
end

-- Hammer position at time t. Held at the far left until the sway starts, so
-- the first strike of a nail can never be a free centered hit. In a frenzy it
-- stops swaying and sits right over the nail head.
function Run.swayOffset(state: RunState, t: number): number
	if Run.frenzyPhase(state, t) then
		return Run.headOffset(state.depth, state.bend)
	end
	if t <= state.swayStart then
		return -1
	end
	return -math.cos(TWO_PI * Run.swayPhase(state, t))
end

-- Half-widths (sway units) of the perfect window, good window, and the zone
-- where the hammer face touches the nail head at all.
function Run.windows(stats: HammerStats, material: MaterialDef): (number, number, number)
	local size = Hammers.effectiveSize(stats)
	local perfect = Config.PERFECT_HALF * size * material.windowMult / Config.SWAY_HALF_WIDTH
	local good = Config.GOOD_HALF * size * material.windowMult / Config.SWAY_HALF_WIDTH
	local contact = (Config.NAIL_HEAD_RADIUS + Config.HAMMER_FACE_HALF * size)
		/ Config.SWAY_HALF_WIDTH
	return perfect, good, math.max(good, contact)
end

function Run.classify(distance: number, perfect: number, good: number, contact: number): Quality
	if distance <= perfect then
		return "Perfect"
	elseif distance <= good then
		return "Good"
	elseif distance <= contact then
		return "Off"
	end
	return "Miss"
end

-- Combo bar fill at time t: holds for a moment after the last strike, then
-- drains (both set by the hammer's swing speed).
function Run.comboFillAt(state: RunState, t: number): number
	local idle = t - state.comboTime - state.comboGrace
	if idle <= 0 then
		return state.comboFill
	end
	return math.max(0, state.comboFill - idle * state.comboDrain)
end

function Run.comboCountAt(state: RunState, t: number): number
	return if Run.comboFillAt(state, t) > 0 then state.comboCount else 0
end

-- When the bar (as last recorded) drains to empty.
function Run.comboEndsAt(state: RunState): number
	if state.comboFill <= 0 then
		return state.comboTime
	end
	return state.comboTime + state.comboGrace + state.comboFill / state.comboDrain
end

-- Set the sway speed from the current streak. The hammer is at `phase`
-- (cycles, 0..1) at time `at` and carries on from there, so a speed change
-- never makes it jump.
function Run.retimeSway(state: RunState, at: number, phase: number)
	local basePeriod = Materials.get(state.materialIndex).swayPeriod
	local speed = Run.swaySpeed(state.comboCount)
	state.swayPeriod = basePeriod / speed
	state.swayStart = at - phase * state.swayPeriod
	state.swaySlowAt = if speed > 1 then Run.comboEndsAt(state) else 0
end

-- Strike strength multiplier from the bar: 1x empty, up to 1 + COMBO_BONUS x
-- (times the hammer's combo stat) when full.
function Run.strength(fill: number, stats: HammerStats): number
	return 1 + fill * Config.COMBO_BONUS * stats.combo
end

-- There is no cooldown: strike as often as you like. Each strike must just be
-- a moment later than the last (see MIN_STRIKE_GAP).
function Run.canStrike(state: RunState, t: number): (boolean, string?)
	if not state.active then
		return false, "inactive"
	end
	local frenzy = Run.frenzyPhase(state, t)
	if frenzy == "intro" then
		return false, "frenzyIntro"
	end
	if not frenzy and t < state.swayStart then
		return false, "notStarted"
	end
	if t < state.lastStrike + Config.MIN_STRIKE_GAP - 1e-6 then
		return false, "tooSoon"
	end
	return true, nil
end

local function sign(x: number): number
	return if x >= 0 then 1 else -1
end

-- Start a frenzy whose spin-in ends at `at`. The bar and streak are spent, and
-- the sway is set to pick up from the centre, at base speed, when it's over.
local function startFrenzy(state: RunState, at: number)
	state.frenzyStart = at
	state.frenzyEnd = at + Config.FRENZY_TIME
	state.comboFill = 0
	state.comboTime = state.frenzyEnd
	state.comboCount = 0
	Run.retimeSway(state, state.frenzyEnd, 0.25)
end

-- Resolve a strike at time t. Mutates `state` and returns what happened.
-- Callers must check Run.canStrike first.
function Run.strike(state: RunState, t: number, stats: HammerStats): StrikeOutcome
	local material = Materials.get(state.materialIndex)
	local inFrenzy = Run.frenzyPhase(state, t) == "on"
	local hammerX = Run.swayOffset(state, t)
	local phase = Run.swayPhase(state, t) % 1
	local streak = Run.comboCountAt(state, t) -- a drained bar has no streak left
	local headX = Run.headOffset(state.depth, state.bend)
	local offset = hammerX - headX
	local distance = math.abs(offset)

	local perfect, good, contact = Run.windows(stats, material)
	local quality = if inFrenzy then "Perfect" else Run.classify(distance, perfect, good, contact)

	local fill = Run.comboFillAt(state, t)
	local strength = Run.strength(if inFrenzy then 1 else fill, stats) -- a frenzy hits at full power

	-- Bend: perfect hits straighten a little; glancing hits knock the head
	-- toward the side that was struck, harder the further off and the harder
	-- the swing. Hitting the opposite side bends it back.
	local bendDelta = 0
	if quality == "Perfect" then
		bendDelta = -sign(state.bend) * math.min(math.abs(state.bend), Config.PERFECT_STRAIGHTEN)
	elseif quality == "Good" or quality == "Off" then
		local excess = distance - perfect
		bendDelta = sign(offset)
			* excess
			* Config.BEND_PER_OFFSET
			* material.bendFactor
			/ math.max(stats.stability, 0.01)
			* (0.75 + 0.25 * strength)
	end
	local newBend = state.bend + bendDelta
	local snapped = math.abs(newBend) >= 1

	-- Depth: a snapping strike drives nothing.
	local depthGained = 0
	if not snapped then
		local qualityFactor = (Config.QUALITY_DEPTH :: any)[quality] :: number
		local bentPenalty = 1 - Config.BENT_DEPTH_PENALTY * math.abs(state.bend)
		depthGained = Config.BASE_DEPTH
			* stats.power
			* strength
			* qualityFactor
			* bentPenalty
			/ material.hardness
		depthGained = math.clamp(depthGained, 0, 1 - state.depth)
	end

	-- Combo bar (a miss empties it), and the streak that speeds up the sway.
	-- Frenzy hits leave both alone: the bar was spent to start the frenzy.
	local barFilled = false
	if not inFrenzy then
		local gain = (Config.COMBO_GAIN :: any)[quality] :: number
		state.comboFill = math.clamp(fill + gain, 0, 1)
		state.comboTime = t
		if quality == "Perfect" or quality == "Good" then
			state.comboCount = streak + 1
		else
			state.comboCount = 0
		end
		barFilled = gain > 0 and state.comboFill >= 1 - EPSILON
		Run.retimeSway(state, t, phase)
	end
	state.lastStrike = t
	state.seq += 1

	local coins = depthGained * Config.NAIL_LENGTH_MM * material.coinsPerMm * stats.coins
	state.coinsEarned += coins
	state.totalDepth += depthGained * Config.NAIL_LENGTH_MM

	local outcome: StrikeOutcome = {
		quality = quality,
		hammerX = hammerX,
		offset = offset,
		strength = strength,
		depthGained = depthGained,
		bendDelta = bendDelta,
		coins = coins,
		chests = {},
		nailCompleted = false,
		snapped = snapped,
		frenzy = inFrenzy,
		frenzyStarted = false,
	}

	if snapped then
		state.bend = math.clamp(newBend, -1, 1)
		state.active = false
		return outcome
	end

	state.bend = newBend
	state.depth = math.min(1, state.depth + depthGained)

	-- Milestones (a single big strike can pass several)
	local milestones = material.milestones
	while state.milestonesHit < #milestones do
		local nextMilestone = milestones[state.milestonesHit + 1]
		if state.depth + EPSILON < nextMilestone.depth then
			break
		end
		state.milestonesHit += 1
		table.insert(outcome.chests, nextMilestone.chest)
		table.insert(state.chestsEarned, nextMilestone.chest)
	end

	-- Fully driven: next nail, harder material, short breather.
	if state.depth >= 1 - EPSILON then
		outcome.nailCompleted = true
		state.nailsDriven += 1
		state.materialIndex += 1
		state.depth = 0
		state.bend = 0
		state.milestonesHit = 0
		local nextNail = t + Config.NAIL_TRANSITION
		if inFrenzy then
			-- the rest of the frenzy carries over to the next nail
			local left = state.frenzyEnd - t
			state.frenzyStart = nextNail
			state.frenzyEnd = nextNail + left
			state.comboTime = state.frenzyEnd
			Run.retimeSway(state, state.frenzyEnd, 0.25)
		else
			state.comboTime = nextNail -- the bar doesn't drain during the breather
			Run.retimeSway(state, nextNail, 0) -- new nail, same streak speed
		end
	end

	-- A full bar sets off a frenzy (once the next nail is in, if this hit
	-- finished one).
	if barFilled then
		outcome.frenzyStarted = true
		local readyAt = if outcome.nailCompleted
			then t + Config.NAIL_TRANSITION
			else t + Config.FRENZY_INTRO
		startFrenzy(state, readyAt)
	end

	return outcome
end

return Run
