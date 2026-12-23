--!strict
-- The bench as a pure state machine: numbers in, numbers out, no Roblox
-- APIs. There are no runs: a player's bench starts when they join and the
-- nail is always there to strike. A finished nail gives its material and
-- the next one comes; a snapped one is lost and the next one comes. The
-- server runs it authoritatively; the client runs the same code to predict
-- strikes so feedback is instant. Every random thing comes from the
-- bench's seed (Logic/Rng), so the prediction rolls the same materials and
-- boss moves the server does.
--
-- Positions are in "sway units": the hammer travels between -1 (left) and
-- +1 (right). One sway unit = Config.SWAY_HALF_WIDTH studs.

local Config = require(script.Parent.Parent.Config)
local Types = require(script.Parent.Parent.Types)
local Materials = require(script.Parent.Materials)
local Boss = require(script.Parent.Boss)
local Rng = require(script.Parent.Rng)
local Pity = require(script.Parent.Pity)

type RunState = Types.RunState
type RunStats = Types.RunStats
type NailDef = Types.NailDef
type MaterialDef = Types.MaterialDef
type StrikeOutcome = Types.StrikeOutcome
type Quality = Types.Quality

local TWO_PI = 2 * math.pi
local EPSILON = 1e-9

local Run = {}

-- A boss's death plays out before the next nail's breather starts.
Run.BOSS_OUTRO = 2.6

---------------------------------------------------------------------------
-- Clock, luck and materials
---------------------------------------------------------------------------

-- A held bench's clock (out in the plaza) stands still at the moment it
-- was held: the sway and a boss's pull read as they were then.
local function clock(state: RunState, t: number): number
	local paused = state.pausedAt
	return if paused and paused > 0 then math.min(t, paused) else t
end
Run.clock = clock

-- The luck at t: the hammer's own luck, the same on every nail (it doesn't
-- climb as you break more, and nothing adds to it).
function Run.luck(_state: RunState, stats: RunStats, _t: number): number
	return math.max(1, stats.luck)
end

-- The same as decades (Config.decades): what it is when the luck is
-- math.huge, past what a number holds (the loops).
function Run.luckDecades(state: RunState, stats: RunStats, t: number): number
	return Config.decadesOr(Run.luck(state, stats, t), stats.luckDecades)
end

-- The hammer's rarities as decades, however rare: its head's power's
-- (rank) and its handle's.
local function rankDecades(stats: RunStats): number
	return Config.decadesOr(stats.rank or 1, stats.rankDecades)
end
local function handleDecades(stats: RunStats): number
	if stats.handleRank then
		return Config.decadesOr(stats.handleRank, stats.handleDecades)
	end
	return rankDecades(stats)
end

-- Whether a material is rarer than the hammer's socket (Logic/Pity).
local function pityRarer(stats: RunStats, materialId: string): boolean
	local material = Materials.get(materialId)
	return Pity.rarer(material.chance, stats.socket, material.decades, stats.socketDecades)
end

-- Pity: how many nails in a row with nothing rarer than the socket the
-- nail at `index` comes after (0: the one on the bench; i: upcoming[i]).
-- A rarer one starts the count again whether it is broken or lost, so the
-- queue knows this ahead (until the socket changes: Run.equip rolls again).
local function dryBefore(state: RunState, stats: RunStats, index: number): number
	local dry = state.pity or 0
	for i = 0, index - 1 do
		local id = if i == 0 then state.material else state.upcoming[i]
		dry = if id and pityRarer(stats, id) then 0 else dry + (stats.pityStep or 1)
	end
	return dry
end

-- The material of the nail at `level`, rolled at t with the luck the bench
-- has then. After `dry` nails
-- in a row with nothing rarer than the socket, pity may owe this one: then
-- its draw lands past the socket (Pity.owed).
local function rollAt(
	state: RunState,
	stats: RunStats,
	t: number,
	level: number,
	dry: number?
): string
	local u = Rng.unit(state.seed, Rng.MATERIAL, level)
	local luck = Run.luck(state, stats, t)
	local socket = stats.socket
	if socket and dry and Pity.due(dry, stats.pityLimit) then
		return Pity.owed(u, luck, socket, stats.luckDecades, stats.socketDecades).id
	end
	return Materials.roll(luck, u, stats.luckDecades).id
end

-- The material the nail at the state's current level is made of.
function Run.rollMaterial(state: RunState, stats: RunStats, t: number): string
	return rollAt(state, stats, t, state.level, dryBefore(state, stats, 0))
end

-- Keeps Config.MATERIAL_QUEUE materials rolled ahead of the one on the
-- bench (`upcoming`, next first), so the client has their paint loaded
-- long before they drop in.
local function fillQueue(state: RunState, stats: RunStats, t: number)
	while #state.upcoming < Config.MATERIAL_QUEUE do
		local level = state.level + #state.upcoming + 1
		local dry = dryBefore(state, stats, #state.upcoming + 1)
		table.insert(state.upcoming, rollAt(state, stats, t, level, dry))
	end
end

-- Two Slabs (Growth Rings): the other slab offered at `level`, rolled from
-- its own draws with `stats.slabs` times the luck, but never rarer than the
-- socket: what is past it still comes only as often as the hammer's luck
-- says. Nil without a socket.
local function rollOther(state: RunState, stats: RunStats, t: number, level: number): string?
	local socket = stats.socket
	if not socket then
		return nil
	end
	local u = Rng.unit(state.seed, Rng.SECOND, level)
	local decades = Run.luckDecades(state, stats, t) + math.log10(math.max(stats.slabs or 1, 1))
	local socketDecades = Config.decadesOr(socket, stats.socketDecades)
	if decades >= socketDecades then
		return Materials.roll(socket, 1, socketDecades).id
	end
	-- (1 in luck / u is within the socket's from u = luck / socket up)
	local least = 10 ^ (decades - socketDecades)
	return Materials.roll(10 ^ decades, least + u * (1 - least), decades).id
end

-- Keeps the other slabs beside the queue while Two Slabs is on, and none
-- while it is off. The nail on the bench keeps what it was offered.
local function fillOthers(state: RunState, stats: RunStats, t: number, again: boolean?)
	if not stats.slabs or not stats.socket then
		state.other, state.others = nil, nil
		return
	end
	local others = if again then {} else state.others or {}
	while #others < #state.upcoming do
		local id = rollOther(state, stats, t, state.level + #others + 1)
		if not id then
			break
		end
		table.insert(others, id)
	end
	state.others = others
end

function Run.nail(state: RunState): NailDef
	return Materials.nail(state.material)
end

-- How deep a perfect hit with no combo drives a nail of a 1-in-`chance`
-- material with a hammer whose power stands at 1-in-`rank`, given
-- `normal`, how deep its strength drives that nail, and `own`, how deep
-- it drives a nail of its power's own rarity. A nail as rare as the power
-- or rarer: just as its strength does. A commoner one goes deeper the
-- commoner it is (request: "buff power's effectiveness, but only scaling
-- based on how common the slab is compared to the player's power, such
-- that common slabs get broken in one hit"): the hits fall evenly in log
-- terms from those of the power's own rarity to one at
-- Config.ONE_HIT_DECADES commoner, and never more than its strength alone
-- would take.
-- `rankDecades` and `chanceDecades`: how rare, when rank or chance is
-- math.huge (past what a number holds).
function Run.ease(
	normal: number,
	own: number,
	rank: number,
	chance: number,
	rankDecades: number?,
	chanceDecades: number?
): number
	local commoner: number
	if rank < math.huge and chance < math.huge then
		if chance >= rank then
			return normal
		end
		commoner = math.log10(rank / math.max(chance, 1))
	else
		commoner = Config.decadesOr(rank, rankDecades) - Config.decadesOr(chance, chanceDecades)
		if commoner <= 0 then
			return normal
		end
	end
	if commoner >= Config.ONE_HIT_DECADES then
		return math.max(normal, 1)
	end
	local least = math.clamp(own, 0, 1) ^ (1 - commoner / Config.ONE_HIT_DECADES)
	return math.max(normal, least)
end

-- Seconds between finishing a nail and the next one swinging: the same for
-- every material (its banner shows while it drops in), but a boss takes its
-- entrance.
function Run.breather(material: MaterialDef): number
	if material.boss then
		return Config.BOSS_INTRO
	end
	return Config.NAIL_TRANSITION
end

---------------------------------------------------------------------------
-- Sway and windows
---------------------------------------------------------------------------

-- Sway speed multiplier for a streak of clean hits: faster each hit, capped.
-- The same for every hammer.
function Run.swaySpeed(streak: number): number
	return math.min(1 + math.max(streak, 0) * Config.COMBO_SWAY_STEP, Config.COMBO_SWAY_MAX)
end

-- How many decades a material is rarer than a hammer of 1 in `rank`
-- (`rankDecades` when that is math.huge; 0 if it is not rarer).
local function decadesPast(material: MaterialDef, rank: number, rankDecades: number): number
	if material.chance < math.huge and rank < math.huge then
		return math.max(0, math.log10(math.max(material.chance, 1) / math.max(rank, 1)))
	end
	return math.max(0, material.decades - rankDecades)
end

-- The current nail's sway period before the combo: the same for every
-- material, whatever its rarity against the hammer's.
function Run.swayBase(state: RunState): number
	return Run.nail(state).swayPeriod
end

-- Sway cycles completed since swayStart, at the streak's speed (set by
-- Run.retimeSway on every strike).
function Run.swayPhase(state: RunState, t: number): number
	local elapsed = clock(state, t) - state.swayStart
	if elapsed <= 0 then
		return 0
	end
	return elapsed / state.swayPeriod
end

-- Where a nail's head sits. Bending tilts the exposed part of the nail, so a
-- bent nail's head drifts sideways (less so the deeper it is).
function Run.headOffset(depth: number, bend: number): number
	local exposed = Config.NAIL_EXPOSED * (1 - math.clamp(depth, 0, 1))
	local tilt = math.clamp(bend, -1, 1) * Config.MAX_TILT
	return math.sin(tilt) * exposed / Config.SWAY_HALF_WIDTH
end

-- Where boss nail i's head is at t.
function Run.bossHead(state: RunState, i: number, t: number): number
	local boss = state.boss :: Types.BossState
	local nail = boss.nails[i]
	return Boss.nailX(i) + Run.headOffset(Boss.depthAt(boss, i, clock(state, t)), nail.bend)
end

-- Hammer position at time t. Held at the far left until the sway starts, so
-- the first strike of a nail can never be a free centred hit. While a boss
-- pulls a nail up, the hammer stays over that nail.
function Run.swayOffset(state: RunState, t: number): number
	local c = clock(state, t)
	if c <= state.swayStart then
		return -1
	end
	local boss = state.boss
	if boss and Boss.phaseKind(boss) == "rising" then
		return Run.bossHead(state, boss.target, c)
	end
	return -math.cos(TWO_PI * Run.swayPhase(state, c))
end

-- How many decades a nail's material is rarer than the hammer: 0 for one
-- as common as the hammer or commoner, and for a boss.
function Run.gap(stats: RunStats, nail: NailDef): number
	if nail.material.boss then
		return 0
	end
	return decadesPast(nail.material, stats.rank or 1, rankDecades(stats))
end

-- A gap as the penalties count it: eased in, so a nail just past the
-- rarity is barely harder and the penalty grows toward one decade less
-- than the gap (Config.GAP_EASE).
local function eased(gap: number): number
	if gap <= 0 then
		return 0
	end
	return gap * gap / (gap + Config.GAP_EASE)
end

-- The decades past the hammer (its head's power) as the depth and the bend
-- count them.
function Run.past(stats: RunStats, nail: NailDef): number
	return eased(Run.gap(stats, nail))
end

-- How many decades a nail's material is rarer than the hammer's handle
-- (a material's own hammer: than the hammer): 0 for one as common as the
-- handle or commoner, and for a boss.
function Run.handleGap(stats: RunStats, nail: NailDef): number
	if nail.material.boss then
		return 0
	end
	return decadesPast(nail.material, stats.handleRank or stats.rank or 1, handleDecades(stats))
end

-- The decades past the handle as the timing windows count them.
function Run.handlePast(stats: RunStats, nail: NailDef): number
	return eased(Run.handleGap(stats, nail))
end

-- The narrowest a nail's material lets the timing windows get: Config.
-- WINDOW_MIN of the base. In the loops (Config.LOOP_*), where a handle's
-- control keeps growing with no cap, it is narrower by as much
-- as a handle of the nail's own material out-controls the base track's
-- rarest. So a loop nail with a handle as rare as itself has windows as
-- wide as the narrowest the base track's rarest handle ever gets (WINDOW_MIN
-- times its control), while an older handle falls further behind the
-- rarer the loop nail is.
local TRACK_TOP = Config.LOOP_TRACK[#Config.LOOP_TRACK].chance
local CONTROL_TOP = Config.controlAt(TRACK_TOP)
function Run.windowFloor(material: MaterialDef): number
	if material.chance <= TRACK_TOP then
		return Config.WINDOW_MIN
	end
	local control = if material.chance < math.huge
		then Config.controlAt(material.chance)
		else Config.controlAtDecades(material.decades)
	return Config.WINDOW_MIN * CONTROL_TOP / control
end

-- How much a nail's material narrows the timing windows for this hammer:
-- the material's own tightening (rarer is tighter), and more for each
-- decade the material is rarer than the hammer's handle (Config.
-- WINDOW_PER_GAP, as Run.handlePast counts them), whatever the head,
-- never under Run.windowFloor.
function Run.windowMult(stats: RunStats, nail: NailDef): number
	if nail.material.boss then
		return nail.windowMult
	end
	local mult = nail.windowMult * Config.WINDOW_PER_GAP ^ Run.handlePast(stats, nail)
	return math.max(mult, Run.windowFloor(nail.material))
end

-- Half-widths (sway units) of the perfect window, good window, and the zone
-- where the hammer face touches the nail head at all. Control (or a
-- material hammer's power) widens the first two, the
-- material (and how far it is past the handle's rarity) narrows them; nothing about the combo touches them.
-- The contact zone is the hammer's face and the nail's head.
function Run.windows(stats: RunStats, nail: NailDef): (number, number, number)
	local widen = stats.window * Run.windowMult(stats, nail)
	local perfect = Config.PERFECT_HALF * widen / Config.SWAY_HALF_WIDTH
	local good = Config.GOOD_HALF * widen / Config.SWAY_HALF_WIDTH
	local contact = (Config.NAIL_HEAD_RADIUS + Config.HAMMER_FACE_HALF) / Config.SWAY_HALF_WIDTH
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

---------------------------------------------------------------------------
-- Combo
---------------------------------------------------------------------------

-- Combo bar fill at time t. There's no timer: the bar holds whatever it
-- has until a miss (or a lost nail) empties it. (t is kept so callers read
-- it like the other timed values.)
function Run.comboFillAt(state: RunState, _t: number): number
	return state.comboFill
end

function Run.comboCountAt(state: RunState, _t: number): number
	return if state.comboFill > 0 then state.comboCount else 0
end

-- Set the sway speed from the current streak. The hammer is at `phase`
-- (cycles, 0..1) at time `at` and carries on from there, so a speed change
-- never makes it jump.
function Run.retimeSway(state: RunState, at: number, phase: number)
	local basePeriod = Run.swayBase(state)
	local speed = Run.swaySpeed(state.comboCount) * (state.swayMult or 1)
	state.swayPeriod = basePeriod / speed
	state.swayStart = at - phase * state.swayPeriod
end

-- Strike strength multiplier from the bar: 1x empty, 1 + COMBO_BONUS full.
function Run.strength(fill: number): number
	return 1 + fill * Config.COMBO_BONUS
end

-- Depth one hit drives, before its quality and bend: less for each decade
-- the nail is rarer than the hammer (Config.DEPTH_PER_GAP, Run.past), more
-- the commoner it is than the hammer's power (Run.ease).
local function hitDepth(nail: NailDef, stats: RunStats, strength: number): number
	local rank = stats.rank or 1
	local normal, own
	if stats.strike < math.huge and nail.hardness < math.huge and rank < math.huge then
		normal = Config.BASE_DEPTH * stats.strike / nail.hardness
		own = Config.BASE_DEPTH * stats.strike / Materials.hardnessAt(rank)
	else
		-- past what a number holds (the loops): strike over hardness by decades
		local strike = Config.decadesOr(stats.strike, stats.strikeDecades)
		local hardness = nail.hardnessDecades or Config.decades(nail.hardness)
		normal = Config.BASE_DEPTH * 10 ^ (strike - hardness)
		own = Config.BASE_DEPTH * 10 ^ (strike - Materials.hardnessDecades(rankDecades(stats)))
	end
	local past = Config.DEPTH_PER_GAP ^ Run.past(stats, nail)
	return Run.ease(
		normal,
		own,
		rank,
		nail.material.chance,
		rankDecades(stats),
		nail.material.decades
	) * past * strength
end

-- Perfect strikes still needed to finish the current nail, at the combo
-- the bar holds at t (it falls as the combo builds).
function Run.strikesLeft(state: RunState, stats: RunStats, t: number): number
	if state.boss then
		return math.huge
	end
	local strength = Run.strength(Run.comboFillAt(state, t))
	local bentPenalty = 1 - Config.BENT_DEPTH_PENALTY * math.abs(state.bend)
	local each = hitDepth(Run.nail(state), stats, strength) * bentPenalty * (stats.glass or 1)
	if not stats.oneBlow then
		each = math.min(each, Config.HALF_BLOW)
	end
	if each <= 0 then
		return math.huge
	end
	return math.max(0, math.ceil((1 - state.depth) / each - 1e-6))
end

---------------------------------------------------------------------------
-- A run
---------------------------------------------------------------------------

local function blankOutcome(quality: Quality, hammerX: number): StrikeOutcome
	return {
		quality = quality,
		hammerX = hammerX,
		offset = 0,
		strength = 1,
		depthGained = 0,
		bendDelta = 0,
		nail = 1,
		wrongNail = false,
		found = {},
		nailCompleted = false,
		nailsDriven = 0,
		bossWon = false,
		phaseChanged = false,
		patternDone = false,
		tornOut = false,
		snapped = false,
		offs = 0,
		auto = false,
	}
end

-- Each boss fight draws from its own stream of the run's seed.
local function bossSeed(state: RunState): number
	return state.seed + state.level * 7919
end

-- Starts the current level's nail at `at`: a boss's when its material has one.
local function setUpNail(state: RunState, at: number)
	state.depth = 0
	state.bend = 0
	state.nailStrikes = 0
	state.nailOffs = 0
	state.carry = nil
	local material = Materials.get(state.material)
	state.boss = if material.boss then Boss.new(material.boss, bossSeed(state), at) else nil
end

-- A fresh bench starting now, its first nail rolled from `seed`; `pity`
-- carries on a count from an earlier bench (Logic/Pity).
function Run.new(now: number, stats: RunStats, seed: number, pity: number?): RunState
	local state: RunState = {
		active = true,
		seed = seed,
		level = 1,
		material = Config.MATERIALS[1].id,
		depth = 0,
		bend = 0,
		comboFill = 0,
		comboCount = 0,
		swayStart = 0,
		swayPeriod = 1,
		lastStrike = 0,
		pausedAt = 0,
		nailStrikes = 0,
		nailOffs = 0,
		totalDepth = 0,
		nailsDriven = 0,
		lost = 0,
		boss = nil,
		seq = 0,
		upcoming = {},
		swayMult = stats.swayMult,
		pity = math.max(0, math.floor(pity or 0)),
	}
	state.material = Run.rollMaterial(state, stats, now)
	fillQueue(state, stats, now)
	fillOthers(state, stats, now)
	local material = Materials.get(state.material)
	local start = now + Config.START_DELAY + (if material.boss then Config.BOSS_INTRO else 0)
	setUpNail(state, start)
	Run.retimeSway(state, start, 0)
	return state
end

function Run.clone(state: RunState): RunState
	local copy = table.clone(state)
	copy.upcoming = table.clone(state.upcoming)
	copy.others = if state.others then table.clone(state.others) else nil
	local boss = state.boss
	if boss then
		local bossCopy = table.clone(boss)
		bossCopy.nails = {}
		for i, nail in boss.nails do
			bossCopy.nails[i] = table.clone(nail)
		end
		bossCopy.pattern = table.clone(boss.pattern)
		copy.boss = bossCopy
	end
	return copy
end

-- Rolls the queue behind the current nail again, from the same draws, with
-- the luck (and the socket, for pity) the bench has now (after an equip).
local function reroll(state: RunState, stats: RunStats, t: number)
	for i in state.upcoming do
		state.upcoming[i] = rollAt(state, stats, t, state.level + i, dryBefore(state, stats, i))
	end
	fillQueue(state, stats, t)
	fillOthers(state, stats, t, true)
end

-- Another hammer was equipped (or levelled up) mid-bench. The nail on the
-- bench stays as it is; those queued behind it are rolled with the new
-- hammer's luck.
function Run.equip(state: RunState, stats: RunStats, t: number)
	-- Haste starting or stopping: the sway carries on from where it is
	if (stats.swayMult or 1) ~= (state.swayMult or 1) then
		state.swayMult = stats.swayMult
		local at = math.max(clock(state, t), state.swayStart)
		Run.retimeSway(state, at, Run.swayPhase(state, at) % 1)
	end
	reroll(state, stats, t)
end

-- QA (the /boss and /material commands): make the current nail one of
-- `materialId`, swinging after its entrance. The queue behind it stays.
function Run.forceMaterial(state: RunState, t: number, materialId: string)
	if not Materials.exists(materialId) then
		return
	end
	state.material = materialId
	local start = t + Run.breather(Materials.get(materialId))
	setUpNail(state, start)
	Run.retimeSway(state, start, 0)
end

-- There is no cooldown: strike as often as you like. Each strike must just be
-- a moment later than the last (see MIN_STRIKE_GAP). Not while a boss's
-- pattern is flashing.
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
	local boss = state.boss
	if boss and Boss.phaseKind(boss) == "pattern" and t < boss.showUntil then
		return false, "watching"
	end
	return true, nil
end

---------------------------------------------------------------------------
-- AUTO
---------------------------------------------------------------------------

-- The rarest material AUTO hammers for this hammer: the one the commonest
-- Config.AUTO_SHARE of what its luck finds lies within (the roll at
-- u = 1 - AUTO_SHARE), so at least that share of the nails it meets can be
-- auto-hammered, and a luckier hammer auto-hammers rarer ones.
function Run.autoCap(stats: RunStats): MaterialDef
	return Materials.roll(math.max(1, stats.luck), 1 - Config.AUTO_SHARE, stats.luckDecades)
end

-- The rarest (1 in this) AUTO hammers: its cap (at least the socket's
-- rarity with the Socket Lens), further with Auto Reach. math.huge past
-- what a number holds (then Run.autoReachDecades says how far).
function Run.autoReach(stats: RunStats): number
	local reach = Run.autoCap(stats).chance
	if stats.autoSocket and stats.socket then
		reach = math.max(reach, stats.socket)
	end
	return reach * (stats.autoCapMult or 1)
end

-- The same as decades (Config.decades), however far.
function Run.autoReachDecades(stats: RunStats): number
	local reach = Run.autoReach(stats)
	if reach < math.huge then
		return Config.decades(reach)
	end
	local decades = Run.autoCap(stats).decades
	if stats.autoSocket and stats.socket then
		decades = math.max(decades, Config.decadesOr(stats.socket, stats.socketDecades))
	end
	return decades + math.log10(stats.autoCapMult or 1)
end

-- Whether AUTO with this reach (1 in `reach`, `reachDecades` when that is
-- math.huge) takes a material.
function Run.autoTakes(material: MaterialDef, reach: number, reachDecades: number?): boolean
	if material.chance < math.huge and reach < math.huge then
		return material.chance <= reach
	end
	return material.decades <= Config.decadesOr(reach, reachDecades) + 1e-9
end

-- AUTO can hammer the nail on the bench (never a boss's).
-- Follow-Through (Growth Rings) is played by hand.
function Run.canAuto(state: RunState, stats: RunStats): boolean
	if state.boss or stats.follow then
		return false
	end
	local material = Materials.get(state.material)
	if material.boss then
		return false
	end
	local reach = Run.autoReach(stats)
	return Run.autoTakes(
		material,
		reach,
		if reach == math.huge then Run.autoReachDecades(stats) else nil
	)
end

-- The first moment after `from` that the hammer is right over the nail's
-- head, where an AUTO strike lands (a Perfect). Nil while the bench is
-- held or in a boss fight.
function Run.nextCentre(state: RunState, from: number): number?
	if state.boss or state.pausedAt > 0 then
		return nil
	end
	local head = math.clamp(Run.headOffset(state.depth, state.bend), -1, 1)
	-- the sway is -cos(2 pi phase): over the head at these phases each cycle
	local rising = math.acos(-head) / TWO_PI
	local start = math.max(from, state.swayStart)
	local phase = (start - state.swayStart) / state.swayPeriod
	local cycle = math.floor(phase)
	for _, at in { cycle + rising, cycle + 1 - rising, cycle + 1 + rising } do
		if at > phase + EPSILON then
			return state.swayStart + at * state.swayPeriod
		end
	end
	return nil
end

local function sign(x: number): number
	return if x >= 0 then 1 else -1
end

-- On to the next nail: the level goes up, the next material comes off the
-- queue, and one more is rolled onto its end.
local function advance(state: RunState, stats: RunStats, t: number)
	state.level += 1
	state.material = table.remove(state.upcoming, 1) or Run.rollMaterial(state, stats, t)
	fillQueue(state, stats, t)
	state.other = if state.others then table.remove(state.others, 1) else nil
	fillOthers(state, stats, t)
	state.boss = nil
end

-- Pity's count after the nail on the bench is broken or lost.
local function countDry(state: RunState, stats: RunStats)
	state.pity = if pityRarer(stats, state.material)
		then 0
		else (state.pity or 0) + (stats.pityStep or 1)
end

-- The current nail is done: its material is found and the next one comes.
-- (Depth is the caller's.) Pity's count starts again on one rarer than
-- the socket, and goes on on any other.
local function breakNail(state: RunState, stats: RunStats, t: number, outcome: StrikeOutcome)
	table.insert(outcome.found, state.material)
	countDry(state, stats)
	outcome.nailCompleted = true
	outcome.nailsDriven += 1
	state.nailsDriven += 1
	advance(state, stats, t)
end

-- After the last nail a strike finished: the next one starts after its
-- breather (plus `extra`), at the same streak speed. `quick`: the Slab
-- Chute swept the last one off, so an ordinary nail swings almost at once.
local function nextNail(state: RunState, t: number, extra: number, quick: boolean?)
	local material = Materials.get(state.material)
	local breather = if quick and not material.boss
		then Config.QUICK_SWAP
		else Run.breather(material)
	local start = t + extra + breather
	setUpNail(state, start)
	Run.retimeSway(state, start, 0)
end

-- Combo bookkeeping shared by every strike. Any hit that touches a nail
-- keeps the combo going; only a miss breaks it and empties the bar. An
-- AUTO strike leaves the combo just as it was.
local function updateCombo(
	state: RunState,
	stats: RunStats,
	t: number,
	quality: Quality,
	fill: number,
	streak: number,
	phase: number,
	auto: boolean
)
	state.lastStrike = t
	state.nailStrikes += 1
	state.seq += 1
	if auto then
		Run.retimeSway(state, t, phase)
		return
	end
	local gain = (Config.COMBO_GAIN :: any)[quality] :: number
	if gain > 0 then
		gain *= (1 + stats.comboGain) * (stats.comboMult or 1)
	end
	state.comboFill = math.clamp(fill + gain, 0, 1)
	state.comboCount = if quality == "Miss" then 0 else streak + 1
	-- Growth Rings: a miss leaves part of the combo
	if quality == "Miss" and stats.comboKeep then
		state.comboFill = fill * stats.comboKeep
		state.comboCount = math.floor(streak * stats.comboKeep)
	end
	Run.retimeSway(state, t, phase)
end

-- The current nail snapped (or a boss tore it out): it's lost, with
-- nothing found. The combo goes with it, and the next nail comes after the snapped one has been seen to go.
--
-- Pity counts a lost nail as it would a broken one: one rarer than the
-- socket came, so its count starts again; any other goes on. (Pity owes a
-- rarer nail, not the skill to break it: were a lost one to count as dry,
-- each snapped find would come back as one more chance at it.)
local function loseNail(state: RunState, stats: RunStats, t: number, outcome: StrikeOutcome)
	outcome.snapped = true
	state.comboFill = 0
	state.comboCount = 0
	state.lost = state.level
	state.lostMaterial = state.material
	countDry(state, stats)
	advance(state, stats, t)
	nextNail(state, t, Config.SNAP_BREATHER)
end

-- How many off-centre hits snap a nail: Config.OFF_SNAP, or one with
-- Glass Nail (Growth Rings).
function Run.offSnap(stats: RunStats?): number
	return if stats and stats.glass then 1 else Config.OFF_SNAP
end

-- Follow-Through: starts the nail on the bench as deep as the force left
-- for it (`carry`, in blows) drives it, never past Config.RINGS.followMost.
local function carryIn(state: RunState, stats: RunStats)
	local carry = state.carry
	if not carry or carry <= 0 or state.boss then
		return
	end
	local depth = hitDepth(Run.nail(state), stats, Run.strength(state.comboFill)) * carry
	state.depth = math.clamp(depth, 0, Config.RINGS.followMost)
end

---------------------------------------------------------------------------
-- A strike on an ordinary nail
---------------------------------------------------------------------------
local function strikeNail(state: RunState, t: number, stats: RunStats, auto: boolean): StrikeOutcome
	local nail = Run.nail(state)
	local hammerX = Run.swayOffset(state, t)
	local phase = Run.swayPhase(state, t) % 1
	local streak = Run.comboCountAt(state, t) -- a drained bar has no streak left
	local headX = Run.headOffset(state.depth, state.bend)
	local offset = hammerX - headX
	local distance = math.abs(offset)

	local perfect, good, contact = Run.windows(stats, nail)
	local quality = Run.classify(distance, perfect, good, contact)

	local fill = Run.comboFillAt(state, t)
	local strength = Run.strength(fill)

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
			* nail.bendFactor
			* Config.BEND_PER_GAP ^ Run.past(stats, nail)
			* (0.75 + 0.25 * strength)
			* (stats.bendMult or 1)
	end
	local newBend = state.bend + bendDelta

	local outcome = blankOutcome(quality, hammerX)
	outcome.offset = offset
	outcome.strength = strength
	outcome.bendDelta = bendDelta

	-- Too many glancing hits on one nail snap it, however straight it
	-- stands.
	local offs = state.nailOffs + (if quality == "Off" then 1 else 0)
	local snapping = math.abs(newBend) >= 1 or offs >= Run.offSnap(stats)
	state.nailOffs = offs
	outcome.offs = offs

	-- Depth: a snapping strike drives nothing.
	local depthGained = 0
	local blow = 0 -- how deep it would go in a nail with no end
	if not snapping then
		local qualityFactor = (Config.QUALITY_DEPTH :: any)[quality] :: number
		local bentPenalty = 1 - Config.BENT_DEPTH_PENALTY * math.abs(state.bend)
		depthGained = hitDepth(nail, stats, strength) * qualityFactor * bentPenalty
		if quality == "Perfect" and stats.glass then
			depthGained *= stats.glass
		end
		blow = depthGained
		-- without the Anvil no blow drives more than half a nail
		if not stats.oneBlow then
			depthGained = math.min(depthGained, Config.HALF_BLOW)
		end
		-- Sledge: an AUTO strike drives its nail home
		if auto and stats.autoOneShot and quality ~= "Miss" then
			depthGained = 1
		end
		depthGained = math.clamp(depthGained, 0, 1 - state.depth)
	end

	updateCombo(state, stats, t, quality, fill, streak, phase, auto)

	state.totalDepth += depthGained * Config.NAIL_LENGTH_MM
	outcome.depthGained = depthGained

	if snapping then
		loseNail(state, stats, t, outcome)
		return outcome
	end

	state.bend = newBend
	state.depth = math.min(1, state.depth + depthGained)

	-- Fully driven: next nail, a fresh material, a short breather (a very
	-- short one when AUTO broke it and the Slab Chute is on).
	if state.depth >= 1 - EPSILON then
		-- Follow-Through brings the next one as fast, and what the blow had
		-- left goes into it.
		local quick = auto and stats.quickSwap == true or stats.follow ~= nil
		local finished = state.level
		breakNail(state, stats, t, outcome)
		if quick then
			outcome.quick = true
			state.swept = finished
		end
		nextNail(state, t, 0, quick)
		if stats.follow then
			local spare = if blow == math.huge
				then 1
				elseif blow > 0 then math.clamp(1 - depthGained / blow, 0, 1)
				else 0
			state.carry = spare * stats.follow
			carryIn(state, stats)
			outcome.carried = state.depth
		end
	end

	return outcome
end

---------------------------------------------------------------------------
-- A strike in a boss fight
---------------------------------------------------------------------------
local function strikeBoss(state: RunState, t: number, stats: RunStats, auto: boolean): StrikeOutcome
	local boss = state.boss :: Types.BossState
	local kind = Boss.phaseKind(boss)
	local nail = Run.nail(state)
	local c = clock(state, t)
	Boss.settle(boss, c)

	local hammerX = Run.swayOffset(state, t)
	local phase = Run.swayPhase(state, t) % 1
	local streak = Run.comboCountAt(state, t)
	local fill = Run.comboFillAt(state, t)
	local strength = Run.strength(fill)

	-- The nearest head is the one struck.
	local struck, offset = 1, math.huge
	for i = 1, Boss.NAILS do
		local o = hammerX - Run.bossHead(state, i, t)
		if math.abs(o) < math.abs(offset) then
			struck, offset = i, o
		end
	end
	local distance = math.abs(offset)
	local perfect, good, contact = Run.windows(stats, nail)
	local quality = if kind == "rising"
		then "Perfect"
		else Run.classify(distance, perfect, good, contact)

	local outcome = blankOutcome(quality, hammerX)
	outcome.offset = offset
	outcome.strength = strength
	outcome.nail = struck

	local target = boss.nails[struck]
	local wanted = Boss.wanted(boss)
	local newBend = target.bend
	local depthGained = 0

	-- (A miss touches nothing: the combo breaks, the fight carries on.)
	if quality == "Miss" then
		outcome.bendDelta = 0
	elseif struck ~= wanted then
		-- The wrong nail: an off-centre blow that bends it.
		outcome.wrongNail = true
		outcome.quality = "Off"
		quality = "Off"
		local bendDelta = sign(offset) * Config.BOSS_WRONG_BEND
		newBend += bendDelta
		outcome.bendDelta = bendDelta
		if kind == "pattern" then
			Boss.newPattern(boss, bossSeed(state), t + 0.5)
		end
	else
		local bentPenalty = 1 - Config.BENT_DEPTH_PENALTY * math.abs(target.bend)
		local power = Boss.power(stats.strike) * math.sqrt(strength)
		if kind == "rising" then
			depthGained = Config.BOSS_RISE_TAP * power * bentPenalty
		else
			local qualityFactor = (Config.QUALITY_DEPTH :: any)[quality] :: number
			depthGained = Config.BOSS_DEPTH * power * qualityFactor * bentPenalty
			local bendDelta = 0
			if quality == "Perfect" then
				bendDelta = -sign(target.bend)
					* math.min(math.abs(target.bend), Config.PERFECT_STRAIGHTEN)
			else
				bendDelta = sign(offset)
					* (distance - perfect)
					* Config.BEND_PER_OFFSET
					* nail.bendFactor
			end
			newBend += bendDelta
			outcome.bendDelta = bendDelta
		end
		depthGained = math.clamp(depthGained, 0, 1 - target.depth)

		if kind == "target" then
			boss.progress += 1
			boss.target = Boss.pick(boss, bossSeed(state), boss.target)
		elseif kind == "rising" then
			boss.progress += 1
		else
			boss.patternPos += 1
			if boss.patternPos >= #boss.pattern then
				boss.progress += 1
				outcome.patternDone = true
				Boss.newPattern(boss, bossSeed(state), t + 0.45)
			end
		end
	end

	local snapping = math.abs(newBend) >= 1

	updateCombo(state, stats, t, quality, fill, streak, phase, auto)

	if snapping then
		loseNail(state, stats, t, outcome)
		return outcome
	end

	target.bend = newBend
	target.depth = math.min(1, target.depth + depthGained)
	if kind == "rising" and struck == boss.target then
		boss.riseFrom = target.depth
		boss.riseAt = math.max(c, boss.riseStart)
	end

	state.totalDepth += depthGained * Config.NAIL_LENGTH_MM
	outcome.depthGained = depthGained

	-- Won: any nail home. The boss falls and the run goes on.
	if target.depth >= 1 - EPSILON then
		outcome.bossWon = true
		breakNail(state, stats, t, outcome)
		nextNail(state, t, Run.BOSS_OUTRO)
		return outcome
	end

	-- On to the next phase after a breather, the hammer from the far left.
	if Boss.phaseDone(boss) then
		local start = t + Config.BOSS_PHASE_GAP
		Boss.advance(boss, bossSeed(state), start)
		outcome.phaseChanged = true
		Run.retimeSway(state, start, 0)
	end

	return outcome
end

-- Resolve a strike at time t. Mutates `state` and returns what happened.
---------------------------------------------------------------------------
-- Potions and retries
---------------------------------------------------------------------------

-- The nail on the bench driven home now, its material found, and the next
-- one comes after its breather; the combo stays as it was. Nil in a boss
-- fight or while the bench is held. No potion does this any more (Instant
-- Drive is gone); the specs use it to move the bench along.
function Run.driveNow(state: RunState, t: number, stats: RunStats): StrikeOutcome?
	if state.boss or state.pausedAt > 0 then
		return nil
	end
	local outcome = blankOutcome("Perfect", Run.swayOffset(state, t))
	local gained = math.max(0, 1 - state.depth)
	outcome.depthGained = gained
	state.totalDepth += gained * Config.NAIL_LENGTH_MM
	state.depth = 1
	state.seq += 1
	breakNail(state, stats, t, outcome)
	nextNail(state, math.max(t, state.swayStart), 0)
	return outcome
end

-- Two Slabs (Growth Rings): whether the slab on the bench can still be
-- swapped for the other one: until its first hit.
function Run.canSwap(state: RunState): boolean
	return state.other ~= nil
		and state.other ~= state.material
		and state.active
		and state.boss == nil
		and state.pausedAt == 0
		and state.nailStrikes == 0
end

-- Swaps them. The nail starts fresh (what Follow-Through left goes into it
-- instead), and the hammer swings again once the slab is in place. The
-- queue is rolled again, for pity counts by the slab on the bench.
function Run.swap(state: RunState, stats: RunStats, t: number): boolean
	local other = state.other
	if not other or not Run.canSwap(state) then
		return false
	end
	local carry = state.carry
	state.other = state.material
	state.material = other
	local start = math.max(t + Config.QUICK_SWAP, state.swayStart)
	setUpNail(state, start)
	state.carry = carry
	carryIn(state, stats)
	Run.retimeSway(state, start, 0)
	reroll(state, stats, t)
	return true
end

-- A lost nail bought back: `materialId` goes on the bench again, fresh,
-- after its breather, and the nail that came instead waits at the front of
-- the queue. False in a boss fight or for a boss's material.
function Run.retry(state: RunState, t: number, materialId: string): boolean
	if state.boss or not Materials.exists(materialId) or Materials.get(materialId).boss then
		return false
	end
	table.insert(state.upcoming, 1, state.material)
	-- (and the slab offered beside it waits with it)
	if state.others and state.other then
		table.insert(state.others, 1, state.other)
	end
	state.other = nil
	state.material = materialId
	local start = math.max(t, state.swayStart) + Run.breather(Materials.get(materialId))
	setUpNail(state, start)
	Run.retimeSway(state, start, 0)
	return true
end

-- Callers must check Run.canStrike first (and Run.canAuto for an AUTO
-- strike, which leaves the combo as it is).
function Run.strike(state: RunState, t: number, stats: RunStats, auto: boolean?): StrikeOutcome
	local outcome = if state.boss
		then strikeBoss(state, t, stats, auto == true)
		else strikeNail(state, t, stats, auto == true)
	outcome.auto = auto == true
	return outcome
end

-- When a boss pulls a nail all the way out, it's lost like a snapped one.
-- The server calls this as time passes; nil when nothing happened.
function Run.expire(state: RunState, t: number, stats: RunStats): StrikeOutcome?
	local boss = state.boss
	if not state.active or state.pausedAt > 0 or not boss or Boss.phaseKind(boss) ~= "rising" then
		return nil
	end
	if Boss.depthAt(boss, boss.target, t) > 0 then
		return nil
	end
	local outcome = blankOutcome("Miss", Run.swayOffset(state, t))
	outcome.nail = boss.target
	outcome.tornOut = true
	loseNail(state, stats, t, outcome)
	return outcome
end

-- When a rising nail would come out if nobody taps (math.huge if none is
-- being pulled). The server waits for this.
function Run.tearOutAt(state: RunState): number
	local boss = state.boss
	if not state.active or not boss or Boss.phaseKind(boss) ~= "rising" then
		return math.huge
	end
	-- riseFrom = speed (b - a) + accel/2 (b^2 - a^2) in b, from a.
	local a = math.max(0, boss.riseAt - boss.riseStart)
	local accel, speed = Config.BOSS_RISE_ACCEL, Config.BOSS_RISE_SPEED
	local cTerm = -(boss.riseFrom + speed * a + accel / 2 * a * a)
	local b = (-speed + math.sqrt(speed * speed - 2 * accel * cTerm)) / accel
	return boss.riseStart + b
end

-- Hold the bench at time t (out in the plaza): the hammer stops where it
-- is and a boss stops pulling. False if it is already held.
function Run.pause(state: RunState, t: number): boolean
	if not state.active or state.pausedAt > 0 then
		return false
	end
	state.pausedAt = t
	return true
end

-- Carry on after a hold. The bar keeps its fill, and the hammer starts
-- again from the far left after
-- RESUME_DELAY, as it does for every new nail, so a pause can never be
-- used to line up a free centred hit. A boss's timers move on with it.
-- False if the bench wasn't held.
function Run.resume(state: RunState, t: number): boolean
	local pausedAt = state.pausedAt
	if pausedAt <= 0 then
		return false
	end
	state.pausedAt = 0
	local restart = math.max(t, pausedAt) + Config.RESUME_DELAY
	local shift = restart - pausedAt
	local boss = state.boss
	if boss then
		Boss.shift(boss, shift)
	end
	Run.retimeSway(state, restart, 0)
	return true
end

return Run
