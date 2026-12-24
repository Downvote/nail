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
local Augments = require(script.Parent.Augments)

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

-- As far as a nail bends with the Iron Will or Safety Pin augment (1 would
-- snap it).
Run.IRON_BEND = 0.9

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

-- What the Lucky Streak augment makes of the luck at the combo the bench
-- has: up to `streakLuck` times, all of it at `streakAt` hits in a row (1
-- without it).
function Run.streakLuck(state: RunState, stats: RunStats): number
	local effect = Augments.effect(stats.augment)
	local most = effect.streakLuck
	if not most or state.comboFill <= 0 then
		return 1
	end
	return 1 + (most - 1) * math.clamp(state.comboCount / (effect.streakAt or 1), 0, 1)
end

-- The luck at t: the hammer's own luck, the same on every nail (it doesn't
-- climb as you break more), times what the Lucky Streak augment adds.
function Run.luck(state: RunState, stats: RunStats, _t: number): number
	return math.max(1, stats.luck) * Run.streakLuck(state, stats)
end

-- The same as decades (Config.decades): what it is when the luck is
-- math.huge, past what a number holds (the loops).
function Run.luckDecades(state: RunState, stats: RunStats, t: number): number
	local luck = Run.luck(state, stats, t)
	if luck < math.huge then
		return Config.decades(luck)
	end
	return Config.decadesOr(math.max(1, stats.luck), stats.luckDecades)
		+ math.log10(Run.streakLuck(state, stats))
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

-- Pity's count after a nail of `materialId` (broken or lost) that came
-- after `dry` dry ones: none after one rarer than the socket, one more
-- after any other. An augment token leaves it as it is: it came by a draw
-- of its own, in a slab's place.
local function dryAfter(stats: RunStats, materialId: string, dry: number): number
	if Materials.token(materialId) then
		return dry
	end
	if pityRarer(stats, materialId) then
		return 0
	end
	return dry + 1
end

-- Pity: how many nails in a row with nothing rarer than the socket the
-- nail at `index` comes after (0: the one on the bench; i: upcoming[i]).
-- A rarer one starts the count again whether it is broken or lost, so the
-- queue knows this ahead (until the socket changes: Run.equip rolls again).
local function dryBefore(state: RunState, stats: RunStats, index: number): number
	local dry = state.pity or 0
	for i = 0, index - 1 do
		local id = if i == 0 then state.material else state.upcoming[i]
		dry = if id then dryAfter(stats, id, dry) else dry + 1
	end
	return dry
end

-- The augment token that comes in place of the slab at `level`, if one
-- does (Config.TOKENS): a draw of its own, each token exactly 1 in its
-- chance, whatever the luck, the hammer or pity. With `snow` (Christmas,
-- RunStats.snow) the Snow Token is one of them; it takes the end of the
-- draw, so the others come up on the same slabs with and without it.
function Run.tokenAt(seed: number, level: number, snow: boolean?): MaterialDef?
	local u = Rng.unit(seed, Rng.TOKEN, level)
	for i = #Config.TOKENS, 1, -1 do
		local token = Config.TOKENS[i]
		u -= 1 / token.chance
		if u <= 0 then
			return token
		end
	end
	local token = Config.SNOW_TOKEN
	return if snow and u <= 1 / token.chance then token else nil
end

-- What the wheel's potions make of the luck the slab at `level` is rolled
-- with: a Tide Potion's high or low tide (a draw of its own), and a Comet
-- Potion's lift on every Config.COMET_EVERY-th slab; and the Twelve Days
-- augment's on every 12th. 1 without them. The hammer's luck and AUTO's
-- reach stay as they are.
function Run.slabLuck(stats: RunStats, seed: number, level: number): number
	local mult = 1
	local tide = stats.tide
	if tide then
		mult = if Rng.unit(seed, Rng.TIDE, level) < 0.5 then 1 / tide else tide
	end
	if stats.comet and level % Config.COMET_EVERY == 0 then
		mult *= stats.comet
	end
	local effect = Augments.effect(stats.augment)
	if effect.giftEvery and level % effect.giftEvery == 0 then
		mult *= effect.giftLuck or 1
	end
	return mult
end

-- The material of the nail at `level`, rolled at t with the luck the bench
-- has then. After `dry` nails
-- in a row with nothing rarer than the socket, pity may owe this one: then
-- its draw lands past the socket (Pity.owed). An augment token takes the
-- place of what would have come (pity's nail then waits for the next).
local function rollAt(
	state: RunState,
	stats: RunStats,
	t: number,
	level: number,
	dry: number?
): string
	local token = Run.tokenAt(state.seed, level, stats.snow)
	if token then
		return token.id
	end
	local u = Rng.unit(state.seed, Rng.MATERIAL, level)
	-- the Second Look augment: two draws, and the luckier counts
	if Augments.effect(stats.augment).secondLook then
		u = math.min(u, Rng.unit(state.seed, Rng.SECOND, level))
	end
	local lift = Run.slabLuck(stats, state.seed, level)
	local luck = math.max(1, Run.luck(state, stats, t) * lift)
	local luckDecades = if luck == math.huge
		then Run.luckDecades(state, stats, t) + math.log10(lift)
		else nil
	local socket = stats.socket
	if socket and dry and Pity.due(dry, stats.pityLimit) then
		return Pity.owed(u, luck, socket, luckDecades, stats.socketDecades).id
	end
	return Materials.roll(luck, u, luckDecades).id
end

-- Whose roll the nail at `index` has (0: the one on the bench; i:
-- upcoming[i]): its level's, or as many before it as nails were bought back
-- (they had theirs already).
local function rollLevel(state: RunState, index: number): number
	return state.level + index - (state.retries or 0)
end

-- How many slabs come before the next one a Comet Potion lifts: 0 when
-- it's the one on the bench.
function Run.cometIn(state: RunState): number
	return -rollLevel(state, 0) % Config.COMET_EVERY
end

-- The same for the next slab the Twelve Days augment lifts (nil without
-- it).
function Run.giftIn(state: RunState): number?
	local every = Augments.effect(state.augment).giftEvery
	return if every then -rollLevel(state, 0) % every else nil
end

-- What the Snowball augment multiplies coins by after the slabs broken in a
-- row so far (1 with none).
function Run.snowball(state: RunState): number
	local effect = Augments.effect(state.augment)
	local each = effect.snowball
	if not each then
		return 1
	end
	return math.min(effect.snowballTop or math.huge, 1 + each * (state.snowball or 0))
end

-- The material the nail at the state's current level is made of.
function Run.rollMaterial(state: RunState, stats: RunStats, t: number): string
	return rollAt(state, stats, t, rollLevel(state, 0), dryBefore(state, stats, 0))
end

-- Keeps Config.MATERIAL_QUEUE materials rolled ahead of the one on the
-- bench (`upcoming`, next first), so the client has their paint loaded
-- long before they drop in.
local function fillQueue(state: RunState, stats: RunStats, t: number)
	while #state.upcoming < Config.MATERIAL_QUEUE do
		local index = #state.upcoming + 1
		local dry = dryBefore(state, stats, index)
		table.insert(state.upcoming, rollAt(state, stats, t, rollLevel(state, index), dry))
	end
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
-- as common as the hammer or commoner, for a boss, and for an augment
-- token (the hammer's rarity is nothing to it).
function Run.gap(stats: RunStats, nail: NailDef): number
	if nail.material.boss or nail.material.token then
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
-- handle or commoner, for a boss and for an augment token.
function Run.handleGap(stats: RunStats, nail: NailDef): number
	if nail.material.boss or nail.material.token then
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
-- the commoner it is than the hammer's power (Run.ease). An augment
-- token's nail goes in by the same share for every hammer and combo
-- (Config.TOKEN_HITS Perfect hits).
local function hitDepth(nail: NailDef, stats: RunStats, strength: number): number
	if nail.material.token then
		return 1 / Config.TOKEN_HITS + 1e-6
	end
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
	local each = hitDepth(Run.nail(state), stats, strength) * bentPenalty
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
		offMax = Config.OFF_SNAP,
		auto = false,
	}
end

-- Each boss fight draws from its own stream of the run's seed.
local function bossSeed(state: RunState): number
	return state.seed + state.level * 7919
end

-- Starts the current level's nail at `at`: a boss's when its material has
-- one. The Head Start augment has it part way in already.
local function setUpNail(state: RunState, at: number)
	state.bend = 0
	state.nailStrikes = 0
	state.nailOffs = 0
	state.nailFlaw = nil
	local material = Materials.get(state.material)
	state.depth = if material.boss then 0 else Augments.effect(state.augment).headStart or 0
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
		augment = stats.augment,
	}
	state.material = Run.rollMaterial(state, stats, now)
	fillQueue(state, stats, now)
	local material = Materials.get(state.material)
	local start = now + Config.START_DELAY + (if material.boss then Config.BOSS_INTRO else 0)
	setUpNail(state, start)
	Run.retimeSway(state, start, 0)
	return state
end

function Run.clone(state: RunState): RunState
	local copy = table.clone(state)
	copy.upcoming = table.clone(state.upcoming)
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
-- One that waits behind a nail bought back has been seen, so it stays.
local function reroll(state: RunState, stats: RunStats, t: number)
	for i = (state.waiting or 0) + 1, #state.upcoming do
		state.upcoming[i] = rollAt(state, stats, t, rollLevel(state, i), dryBefore(state, stats, i))
	end
	fillQueue(state, stats, t)
end

-- Another hammer (or augment) was equipped mid-bench. The nail on the
-- bench stays as it is; those queued behind it are rolled with the new
-- luck. An augment taken off stops working at once (or Iron Will would hold
-- you to a slab far too tough for your hammer); one put on starts with the
-- next slab.
function Run.equip(state: RunState, stats: RunStats, t: number)
	if state.augment ~= stats.augment then
		state.augment = nil
		state.snowball = nil
	end
	-- Haste starting or stopping: the sway carries on from where it is
	if (stats.swayMult or 1) ~= (state.swayMult or 1) then
		state.swayMult = stats.swayMult
		local at = math.max(clock(state, t), state.swayStart)
		Run.retimeSway(state, at, Run.swayPhase(state, at) % 1)
	end
	reroll(state, stats, t)
end

-- QA (the /boss and /material commands): make the current nail one of
-- `materialId` (or an augment token), swinging after its entrance. The
-- queue behind it stays.
function Run.forceMaterial(state: RunState, t: number, materialId: string)
	if not Materials.known(materialId) then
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
-- rarity with the Socket Lens), further with Auto Reach or Long Arm.
-- math.huge past what a number holds (then Run.autoReachDecades says how
-- far), and with Destiny, whose decades are math.huge as well: everything.
function Run.autoReach(stats: RunStats): number
	if stats.autoAll then
		return math.huge
	end
	local reach = Run.autoCap(stats).chance
	if stats.autoSocket and stats.socket then
		reach = math.max(reach, stats.socket)
	end
	return reach * (stats.autoCapMult or 1)
end

-- The same as decades (Config.decades), however far.
function Run.autoReachDecades(stats: RunStats): number
	if stats.autoAll then
		return math.huge
	end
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
function Run.canAuto(state: RunState, stats: RunStats): boolean
	if state.boss then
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
-- queue, and one more is rolled onto its end. The augment equipped goes
-- to work.
local function advance(state: RunState, stats: RunStats, t: number)
	state.level += 1
	state.augment = stats.augment
	state.material = table.remove(state.upcoming, 1) or Run.rollMaterial(state, stats, t)
	state.waiting = math.max(0, (state.waiting or 0) - 1)
	fillQueue(state, stats, t)
	state.boss = nil
end

-- The current nail is done: its material is found and the next one comes.
-- (Depth is the caller's.) Pity's count starts again on one rarer than
-- the socket, and goes on on any other.
local function breakNail(state: RunState, stats: RunStats, t: number, outcome: StrikeOutcome)
	table.insert(outcome.found, state.material)
	state.pity = dryAfter(stats, state.material, state.pity or 0)
	-- the Snowball augment: this slab counts, and pays with it
	if Augments.effect(state.augment).snowball then
		state.snowball = (state.snowball or 0) + 1
		outcome.snowball = Run.snowball(state)
	end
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

-- Whether the Domino augment takes the slab that just came up along with
-- the one before it: by a draw of its own (1 in 3), and only one no rarer
-- than the socket (never a boss's, never a token), so it can't cost a find
-- its moment.
local function dominoFalls(state: RunState, stats: RunStats, chance: number): boolean
	local material = Materials.get(state.material)
	if material.boss or material.token or not stats.socket or pityRarer(stats, material.id) then
		return false
	end
	return Rng.unit(state.seed, Rng.DOMINO, state.level) <= chance
end

-- Combo bookkeeping shared by every strike. Any hit that touches a nail
-- keeps the combo going; only a miss breaks it and empties the bar (the
-- Cushion augment keeps half of it). An AUTO strike leaves the combo just
-- as it was.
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
	if auto or quality ~= "Perfect" then
		state.nailFlaw = true
	end
	if auto then
		Run.retimeSway(state, t, phase)
		return
	end
	local kept = Augments.effect(state.augment).cushion
	if quality == "Miss" and kept then
		state.comboFill = fill * kept
		state.comboCount = math.floor(streak * kept)
		Run.retimeSway(state, t, phase)
		return
	end
	local gain = (Config.COMBO_GAIN :: any)[quality] :: number
	if gain > 0 then
		gain *= 1 + stats.comboGain
	end
	state.comboFill = math.clamp(fill + gain, 0, 1)
	state.comboCount = if quality == "Miss" then 0 else streak + 1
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
	state.snowball = nil
	state.pity = dryAfter(stats, state.material, state.pity or 0)
	advance(state, stats, t)
	nextNail(state, t, Config.SNAP_BREATHER)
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
	end
	local newBend = state.bend + bendDelta

	local outcome = blankOutcome(quality, hammerX)
	outcome.offset = offset
	outcome.strength = strength
	outcome.bendDelta = bendDelta

	-- Too many glancing hits on one nail snap it, however straight it
	-- stands.
	local offs = state.nailOffs + (if quality == "Off" then 1 else 0)
	local augment = Augments.effect(state.augment)
	local offMax = augment.offSnap or Config.OFF_SNAP
	if augment.noSnap or augment.offSnap then
		-- Iron Will and the Safety Pin: however hard it's knocked it only
		-- bends so far. With Iron Will nothing counts against it either.
		newBend = math.clamp(newBend, -Run.IRON_BEND, Run.IRON_BEND)
		bendDelta = newBend - state.bend
		outcome.bendDelta = bendDelta
		if augment.noSnap then
			offs = 0
		end
	end
	local snapping = math.abs(newBend) >= 1 or offs >= offMax
	state.nailOffs = offs
	outcome.offs = offs
	outcome.offMax = offMax

	-- Depth: a snapping strike drives nothing.
	local depthGained = 0
	if not snapping then
		local qualityFactor = (Config.QUALITY_DEPTH :: any)[quality] :: number
		local bentPenalty = 1 - Config.BENT_DEPTH_PENALTY * math.abs(state.bend)
		depthGained = hitDepth(nail, stats, strength) * qualityFactor * bentPenalty
		-- without the Anvil no blow drives more than half a nail
		if not stats.oneBlow then
			depthGained = math.min(depthGained, Config.HALF_BLOW)
		end
		-- Sledge: an AUTO strike drives its nail home
		if auto and stats.autoOneShot and quality ~= "Miss" then
			depthGained = 1
		end
		-- the Haymaker augment: every so many hits in a row, so does yours
		local every = augment.haymaker
		if every and not auto and quality ~= "Miss" and (streak + 1) % every == 0 then
			depthGained = 1
			outcome.haymaker = true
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
	-- short one when AUTO broke it and the Slab Chute is on, or your own
	-- hit with a Quicksilver Potion working).
	if state.depth >= 1 - EPSILON then
		local quick = if auto then stats.quickSwap == true else stats.quickHits == true
		if quick then
			-- the slab struck; Domino's goes with it
			outcome.quick = true
			state.swept = state.level
		end
		if augment.tip and not state.nailFlaw then
			outcome.tip = augment.tip
		end
		breakNail(state, stats, t, outcome)
		if
			augment.domino
			and quality == "Perfect"
			and dominoFalls(state, stats, augment.domino)
		then
			outcome.domino = state.material
			breakNail(state, stats, t, outcome)
		end
		nextNail(state, t, 0, quick)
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

-- A lost nail bought back: `materialId` goes on the bench again, fresh,
-- after its breather, and the nail that came instead waits at the front of
-- the queue. The augment equipped by then (`stats`) works on it. False in a
-- boss fight or for a boss's material.
function Run.retry(state: RunState, t: number, materialId: string, stats: RunStats?): boolean
	if state.boss or not Materials.known(materialId) or Materials.get(materialId).boss then
		return false
	end
	if stats then
		state.augment = stats.augment
	end
	table.insert(state.upcoming, 1, state.material)
	state.retries = (state.retries or 0) + 1
	state.waiting = (state.waiting or 0) + 1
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
