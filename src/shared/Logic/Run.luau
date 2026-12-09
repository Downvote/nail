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

local TWO_PI = 2 * math.pi
local EPSILON = 1e-9

local Run = {}

-- A fresh run, on the first material.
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
		lastStrike = 0,
		pausedAt = 0,
		nailStrikes = 0,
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

-- A paused run's clock stands still at the moment it was paused: the sway
-- and the combo bar read as they were then. (`pausedAt` may be missing on
-- states built by hand, which never pause.)
local function clock(state: RunState, t: number): number
	local paused = state.pausedAt
	return if paused and paused > 0 then math.min(t, paused) else t
end

-- Sway cycles completed since swayStart. The hammer swings at the streak's
-- speed until the combo runs dry (swaySlowAt), then at the material's base
-- speed, so it slows down the moment the bar empties.
function Run.swayPhase(state: RunState, t: number): number
	t = clock(state, t)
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

-- Hammer position at time t. Held at the far left until the sway starts, so
-- the first strike of a nail can never be a free centered hit.
function Run.swayOffset(state: RunState, t: number): number
	t = clock(state, t)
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
	local idle = clock(state, t) - state.comboTime - state.comboGrace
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

-- Perfect strikes still needed to finish the current nail, at the combo
-- the bar holds at t (it falls as the combo builds).
function Run.strikesLeft(state: RunState, stats: HammerStats, t: number): number
	local material = Materials.get(state.materialIndex)
	local strength = Run.strength(Run.comboFillAt(state, t), stats)
	local bentPenalty = 1 - Config.BENT_DEPTH_PENALTY * math.abs(state.bend)
	local each = Config.BASE_DEPTH * stats.power * strength * bentPenalty / material.hardness
	if each <= 0 then
		return math.huge
	end
	return math.max(0, math.ceil((1 - state.depth) / each - 1e-6))
end

-- Whether BREAK_THROUGH_HITS perfect hits at `strength` would drive a fresh
-- nail into `material`. A nail's first strike goes straight through such a
-- material, and on through each next one that is just as weak against it.
function Run.breaksThrough(material: MaterialDef, stats: HammerStats, strength: number): boolean
	local perfect = (Config.QUALITY_DEPTH :: any).Perfect :: number
	local each = Config.BASE_DEPTH * stats.power * strength * perfect / material.hardness
	return each * Config.BREAK_THROUGH_HITS >= 1 - EPSILON
end

-- There is no cooldown: strike as often as you like. Each strike must just be
-- a moment later than the last (see MIN_STRIKE_GAP).
function Run.canStrike(state: RunState, t: number): (boolean, string?)
	if not state.active then
		return false, "inactive"
	end
	if state.pausedAt > 0 then
		return false, "paused"
	end
	if t < state.swayStart then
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

-- Resolve a strike at time t. Mutates `state` and returns what happened.
-- Callers must check Run.canStrike first.
function Run.strike(state: RunState, t: number, stats: HammerStats): StrikeOutcome
	local material = Materials.get(state.materialIndex)
	local hammerX = Run.swayOffset(state, t)
	local phase = Run.swayPhase(state, t) % 1
	local streak = Run.comboCountAt(state, t) -- a drained bar has no streak left
	local headX = Run.headOffset(state.depth, state.bend)
	local offset = hammerX - headX
	local distance = math.abs(offset)

	local perfect, good, contact = Run.windows(stats, material)
	local quality = Run.classify(distance, perfect, good, contact)

	local fill = Run.comboFillAt(state, t)
	local strength = Run.strength(fill, stats)

	-- A nail's first strike breaks straight through a material this blow
	-- could drive in a few perfect hits: no bend, the whole nail at once.
	local breakThrough = state.nailStrikes == 0
		and quality ~= "Miss"
		and Run.breaksThrough(material, stats, strength)

	-- Bend: perfect hits straighten a little; glancing hits knock the head
	-- toward the side that was struck, harder the further off and the harder
	-- the swing, however deep the nail already is. Hitting the opposite side
	-- bends it back.
	local bendDelta = 0
	if breakThrough then
		bendDelta = 0 -- straight through: the nail has no time to bend
	elseif quality == "Perfect" then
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
	if breakThrough then
		depthGained = 1 - state.depth
	elseif not snapped then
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

	-- Combo bar and the streak that speeds up the sway. Any hit that touches
	-- the nail keeps the combo going, glancing ones included; only a miss
	-- breaks it and empties the bar. A full bar stays full and hits hardest.
	local gain = (Config.COMBO_GAIN :: any)[quality] :: number
	state.comboFill = math.clamp(fill + gain, 0, 1)
	state.comboTime = t
	state.comboCount = if quality == "Miss" then 0 else streak + 1
	Run.retimeSway(state, t, phase)
	state.lastStrike = t
	state.nailStrikes += 1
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
		nailsDriven = 0,
		brokeThrough = breakThrough,
		snapped = snapped,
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
		outcome.nailsDriven = 1
		state.nailsDriven += 1
		state.materialIndex += 1
		-- A break-through carries on through every next material just as
		-- weak against this blow, paying for each in full, until one holds.
		if breakThrough then
			while outcome.nailsDriven < Config.BREAK_THROUGH_MAX do
				local nextMaterial = Materials.get(state.materialIndex)
				if not Run.breaksThrough(nextMaterial, stats, strength) then
					break
				end
				local nailCoins = Config.NAIL_LENGTH_MM * nextMaterial.coinsPerMm * stats.coins
				outcome.coins += nailCoins
				state.coinsEarned += nailCoins
				state.totalDepth += Config.NAIL_LENGTH_MM
				for _, milestone in nextMaterial.milestones do
					table.insert(outcome.chests, milestone.chest)
					table.insert(state.chestsEarned, milestone.chest)
				end
				outcome.nailsDriven += 1
				state.nailsDriven += 1
				state.materialIndex += 1
			end
		end
		state.depth = 0
		state.bend = 0
		state.milestonesHit = 0
		state.nailStrikes = 0
		local nextNail = t + Config.NAIL_TRANSITION
		state.comboTime = nextNail -- the bar doesn't drain during the breather
		Run.retimeSway(state, nextNail, 0) -- new nail, same streak speed
	end

	return outcome
end

-- Pause the run at time t: the hammer stops where it is and the combo bar
-- stops draining. False if it is over or already paused.
function Run.pause(state: RunState, t: number): boolean
	if not state.active or state.pausedAt > 0 then
		return false
	end
	state.pausedAt = t
	return true
end

-- Carry on after a pause. The bar keeps the fill (and whatever hold time)
-- it had when paused, and the hammer starts again from the far left after
-- RESUME_DELAY, as it does for every new nail, so a pause can never be
-- used to line up a free centred hit. False if the run wasn't paused.
function Run.resume(state: RunState, t: number): boolean
	local pausedAt = state.pausedAt
	if pausedAt <= 0 then
		return false
	end
	local fill = Run.comboFillAt(state, pausedAt)
	local holdLeft = math.max(0, state.comboTime + state.comboGrace - pausedAt)
	state.pausedAt = 0
	local restart = math.max(t, pausedAt) + Config.RESUME_DELAY
	state.comboFill = fill
	state.comboTime = restart - state.comboGrace + holdLeft
	if fill <= 0 then
		state.comboCount = 0
	end
	Run.retimeSway(state, restart, 0)
	return true
end

return Run
