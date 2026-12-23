--!strict
-- Materials, levels and the luck roll.
--
-- Every nail's material is rolled: one draw u in (0, 1] lands on the rarest
-- material whose chance is at most luck / u, so material X or anything
-- rarer comes up with probability luck / X exactly, however many materials
-- there are. How hard the nail is comes from its level in the run (the old
-- ladder, endless past it); the material makes it a little harder and pays
-- much more the rarer it is.
--
-- While bosses are switched off (Config.BOSSES_ENABLED), a boss's material
-- never comes up: a draw that would land on it lands on the material just
-- below it instead, so every other material keeps its "1 in X".
--
-- Past the base track come the loops (Config.LOOP_*): the track again,
-- LOOP_SPAN times rarer each time round ("Transcendent Balsa"). They aren't
-- listed; the roll, the odds and the order go on into them as if they were
-- (after the base track's rarest material in play, loop 1's commonest).
-- In the loops things are found by their decades (Config.decades), which
-- go on where a number stops (about 1 in 10^308, from the 21st loop): a
-- luck or a reach too big for a number comes with its decades
-- (`luckDecades`). The base track keeps its exact numbers.
--

local Config = require(script.Parent.Parent.Config)
local Types = require(script.Parent.Parent.Types)

type MaterialDef = Types.MaterialDef
type NailDef = Types.NailDef

local Materials = {}

-- Commonest first (Config lists them that way; checked by the specs).
local LIST = Config.MATERIALS

function Materials.count(): number
	return #LIST
end

function Materials.list(): { MaterialDef }
	return LIST
end

-- (An augment token too, Config.TOKENS: what the bench holds can be one.)
function Materials.get(id: string): MaterialDef
	return Config.MATERIAL_BY_ID[id] or Config.TOKEN_BY_ID[id] or LIST[1]
end

function Materials.exists(id: unknown): boolean
	return type(id) == "string" and Config.MATERIAL_BY_ID[id] ~= nil
end

-- An augment token's record, nil for anything else.
function Materials.token(id: unknown): MaterialDef?
	return if type(id) == "string" then Config.TOKEN_BY_ID[id] else nil
end

-- Whether a slab can be this on the bench: a material or a token.
function Materials.known(id: unknown): boolean
	return Materials.exists(id) or Materials.token(id) ~= nil
end

-- Loops (Config.LOOP_*): which time round a material is (0 for the base
-- track's), the base material it repeats (itself on the base track), and
-- the base material `baseId` in loop `loop` (nil past the last loop).
function Materials.loopOf(material: MaterialDef): number
	return material.loop or 0
end

function Materials.baseOf(material: MaterialDef): MaterialDef
	return if material.base then Materials.get(material.base) else material
end

function Materials.inLoop(baseId: string, loop: number): MaterialDef?
	if loop < 1 then
		return Config.MATERIAL_BY_ID[baseId]
	end
	return Config.MATERIAL_BY_ID[`{baseId}+{loop}`]
end

-- Whether bosses' materials can come up (Config.BOSSES_ENABLED; the specs
-- flip it here, since Config is frozen).
Materials.bosses = Config.BOSSES_ENABLED

-- Whether a roll can give this material (not a boss's while bosses are off).
function Materials.inPlay(material: MaterialDef): boolean
	return Materials.bosses or not material.boss
end

-- The materials a roll can give, commonest first (all of them with bosses on).
function Materials.playable(): { MaterialDef }
	if Materials.bosses then
		return LIST
	end
	local out = {}
	for _, material in LIST do
		if not material.boss then
			table.insert(out, material)
		end
	end
	return out
end

local TRACK = Config.LOOP_TRACK
local TRACK_INDEX: { [string]: number } = {}
for i, material in TRACK do
	TRACK_INDEX[material.id] = i
end
-- loop `loop`'s commonest material's decades
local FIRST_DECADES = TRACK[1].decades
local function loopStart(loop: number): number
	return Config.loopDecades(FIRST_DECADES, loop)
end

-- The playable list, kept while Materials.bosses stays as it was.
local playableFor: boolean? = nil
local playableList: { MaterialDef } = LIST
local function inPlayList(): { MaterialDef }
	if playableFor ~= Materials.bosses then
		playableFor = Materials.bosses
		playableList = Materials.playable()
	end
	return playableList
end

-- The loop a thing `decades` decades rare falls in (Config.decades): the
-- last whose commonest is no commoner than it (0 below loop 1).
function Materials.loopAtDecades(decades: number): number
	if decades ~= decades or decades < loopStart(1) then
		return 0
	end
	local loop =
		math.clamp(math.floor((decades - FIRST_DECADES) / Config.LOOP_DECADES), 1, Config.LOOP_MAX)
	-- the guess can be one off where float rounding meets a loop's start
	while loop < Config.LOOP_MAX and loopStart(loop + 1) <= decades do
		loop += 1
	end
	while loop > 1 and loopStart(loop) > decades do
		loop -= 1
	end
	return loop
end

-- The same for a 1-in-`chance` thing (`decades` when chance is math.huge).
function Materials.loopAt(chance: number, decades: number?): number
	return Materials.loopAtDecades(Config.decadesOr(chance, decades))
end

-- The rarest of loop `loop` no rarer than `decades` (its commonest if none).
local function rarestInLoop(loop: number, decades: number): MaterialDef
	local lo, hi = 1, #TRACK
	while lo < hi do
		local mid = (lo + hi + 1) // 2
		if Config.loopDecades(TRACK[mid].decades, loop) <= decades then
			lo = mid
		else
			hi = mid - 1
		end
	end
	return Config.MATERIAL_BY_ID[`{TRACK[lo].id}+{loop}`]
end

-- The material a draw `u` (0, 1] gives at `luck`: the rarest in play no
-- commoner than luck / u allows, on the base track or in the loops.
-- `luckDecades`: the luck's decades when luck is math.huge (past what a
-- number holds; without it, as far as the loops go).
function Materials.roll(luck: number, u: number, luckDecades: number?): MaterialDef
	local draw = math.clamp(u, 1e-300, 1)
	local reach = math.max(luck, 1) / draw
	if reach ~= reach then
		reach = 1
	end
	local decades = if reach < math.huge
		then Config.decades(reach)
		else Config.decadesOr(luck, luckDecades) - math.log10(draw)
	if decades ~= decades then
		decades = 0
	end
	local loop = Materials.loopAtDecades(decades)
	if loop > 0 then
		return rarestInLoop(loop, decades)
	end
	local list = inPlayList()
	if list[1].chance > reach then
		return list[1]
	end
	local lo, hi = 1, #list
	while lo < hi do
		local mid = (lo + hi + 1) // 2
		if list[mid].chance <= reach then
			lo = mid
		else
			hi = mid - 1
		end
	end
	return list[lo]
end

local INDEX: { [string]: number } = {}
for i, material in LIST do
	INDEX[material.id] = i
end

-- The next material up from `material` in play: the next on the base track
-- (loop 1's commonest after its rarest), the next of its loop, the next
-- loop's commonest after a loop's rarest; nil after the last loop's.
function Materials.after(material: MaterialDef): MaterialDef?
	local loop = material.loop
	if loop then
		local t = TRACK_INDEX[material.base :: string]
		if not t then
			return nil
		end
		if t < #TRACK then
			return Config.MATERIAL_BY_ID[`{TRACK[t + 1].id}+{loop}`]
		end
		return if loop < Config.LOOP_MAX
			then Config.MATERIAL_BY_ID[`{TRACK[1].id}+{loop + 1}`]
			else nil
	end
	local index = INDEX[material.id]
	if not index then
		return nil
	end
	for j = index + 1, #LIST do
		if Materials.inPlay(LIST[j]) then
			return LIST[j]
		end
	end
	return if Config.LOOP_MAX >= 1 then Config.MATERIAL_BY_ID[`{TRACK[1].id}+1`] else nil
end

-- luck / a material's chance, at most 1: by the numbers while both fit,
-- else by their decades.
local function reaches(luck: number, luckDecades: number, material: MaterialDef): number
	if luck < math.huge and material.chance < math.huge then
		return math.min(1, luck / material.chance)
	end
	return math.min(1, 10 ^ (luckDecades - material.decades))
end

-- The draws (u) that land on the material at `index`: (lo, hi]. The rarest
-- material whose chance luck / u meets is picked, so it takes u from
-- luck / (the next material's chance) up to luck / its own (1 for the
-- commonest). Empty for a material that can't come up.
local function band(material: MaterialDef, luck: number, luckDecades: number): (number, number)
	if not Materials.inPlay(material) then
		return 0, 0
	end
	local hi = if material == inPlayList()[1] then 1 else reaches(luck, luckDecades, material)
	local nextOne = Materials.after(material)
	local lo = if nextOne then reaches(luck, luckDecades, nextOne) else 0
	return math.min(lo, hi), hi
end

-- Probability that a roll at `luck` gives this material exactly
-- (`luckDecades` as Materials.roll takes it).
function Materials.odds(material: MaterialDef, luck: number, luckDecades: number?): number
	if Config.MATERIAL_BY_ID[material.id] ~= material then
		return 0
	end
	local at = math.max(luck, 1)
	local lo, hi = band(material, at, Config.decadesOr(at, luckDecades))
	return math.max(0, hi - lo)
end

-- The commonest material in play rarer than 1 in `chance`, nil if none is
-- (`decades`: how rare, when chance is math.huge).
function Materials.nextRarer(chance: number, decades: number?): MaterialDef?
	if chance < math.huge then
		for _, material in LIST do
			if material.chance > chance and Materials.inPlay(material) and not material.boss then
				return material
			end
		end
	end
	local d = Config.decadesOr(chance, decades)
	if d ~= d then
		return nil
	end
	local loop = math.max(Materials.loopAtDecades(d), 1)
	for at = loop, math.min(loop + 1, Config.LOOP_MAX) do
		local function rarer(i: number): boolean
			local material = TRACK[i]
			-- by the numbers while they fit, as on the base track
			local own = Config.loopChance(material.chance, at)
			if own < math.huge and chance < math.huge then
				return own > chance
			end
			return Config.loopDecades(material.decades, at) > d
		end
		if rarer(#TRACK) then
			local lo, hi = 1, #TRACK
			while lo < hi do
				local mid = (lo + hi) // 2
				if rarer(mid) then
					hi = mid
				else
					lo = mid + 1
				end
			end
			return Config.MATERIAL_BY_ID[`{TRACK[lo].id}+{at}`]
		end
	end
	return nil
end

local function baseRarityOf(chance: number): Types.RarityDef
	for _, rarity in Config.RARITIES do
		if chance < rarity.below then
			return rarity
		end
	end
	return Config.RARITIES[#Config.RARITIES]
end

-- The rarity tier of a 1-in-`chance` thing (a material, or a hammer of 1 in
-- its rank): in a loop (Config.LOOP_*), the tier its chance would have on
-- the base track, under the loop's word ("Transcendent Common").
-- `decades`: how rare, when chance is math.huge (past what a number holds).
function Materials.rarityOf(chance: number, decades: number?): Types.RarityDef
	local d = Config.decadesOr(chance, decades)
	local loop = Materials.loopAtDecades(d)
	if loop == 0 then
		return baseRarityOf(chance)
	end
	local scale = Config.LOOP_SPAN ^ loop
	-- a hair over, so a loop chance that is a base one exactly stays its tier
	local base = if chance < math.huge and scale < math.huge
		then baseRarityOf(chance / scale * (1 + 1e-12))
		else baseRarityOf(10 ^ (d - Config.LOOP_DECADES * loop + 1e-9))
	return Config.loopRarity(base, loop)
end

function Materials.rarity(material: MaterialDef): Types.RarityDef
	if material.loop then
		return Config.loopRarity(baseRarityOf(Materials.baseOf(material).chance), material.loop)
	end
	return baseRarityOf(material.chance)
end

-- The base rarity a rarity is worn like: its own for the base track's,
-- the one it repeats for a loop's ("Transcendent Common": Common). For
-- everything keyed on a rarity's id or order: colours, banners, auras.
function Materials.rarityLook(rarity: Types.RarityDef): Types.RarityDef
	if rarity.base then
		return Config.RARITY_BY_ID[rarity.base] or rarity
	end
	return rarity
end

-- The id of the base rarity a rarity id is worn like.
function Materials.rarityLookId(id: string): string
	local rarity = Config.RARITY_BY_ID[id]
	return if rarity and rarity.base then rarity.base else id
end

-- The strike of a fresh hammer from a 1-in-`chance` material: its power
-- (HAMMER_POWER * chance ^ HAMMER_POWER_EXP) as Stats.multiplier makes it.
local function freshStrike(chance: number): number
	local power = Config.HAMMER_POWER * math.max(chance, 1) ^ Config.HAMMER_POWER_EXP
	return 1 + Config.POWER_MULT_SCALE * math.sqrt(power)
end

-- How hard a nail of a 1-in-`chance` material is (Config.NAIL), for any
-- chance: Run asks it of the rarity a hammer's power stands at.
function Materials.hardnessAt(chance: number): number
	return freshStrike(chance) / freshStrike(1)
end

-- The same as decades, for a material `decades` decades rare (past what a
-- number holds as well): log10 of the hardness.
function Materials.hardnessDecades(decades: number): number
	local function strike(d: number): number
		-- log10(1 + POWER_MULT_SCALE * sqrt(power))
		return Config.log10OnePlus(math.log10(Config.POWER_MULT_SCALE) + Config.powerDecades(d) / 2)
	end
	return strike(decades) - strike(0)
end

-- A nail of a material. How hard it is depends on the material alone (see
-- Config.NAIL): never on how far into the run it is. Its timing window is
-- tighter the rarer it is (Config.WINDOW_PER_DECADE), before the hammer's
-- own rarity tightens it further (Run.windows).
function Materials.nail(materialId: string): NailDef
	local material = Materials.get(materialId)
	local huge = material.chance == math.huge
	return {
		material = material,
		-- past what a number holds (the loops), from the decades
		hardness = if huge
			then 10 ^ Materials.hardnessDecades(material.decades)
			else Materials.hardnessAt(material.chance),
		hardnessDecades = if huge then Materials.hardnessDecades(material.decades) else nil,
		-- the same for every nail, whatever its rarity (Run.swayBase)
		swayPeriod = Config.NAIL.swayPeriod,
		-- a boss's fight keeps its own timing
		windowMult = if material.boss
			then Config.NAIL.windowMult
			else Config.NAIL.windowMult * Config.WINDOW_PER_DECADE ^ (if huge
				then material.decades
				else math.log10(math.max(material.chance, 1))),
		bendFactor = Config.NAIL.bendFactor,
	}
end

return Materials
