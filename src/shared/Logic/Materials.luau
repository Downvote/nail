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

function Materials.get(id: string): MaterialDef
	return Config.MATERIAL_BY_ID[id] or LIST[1]
end

function Materials.exists(id: unknown): boolean
	return type(id) == "string" and Config.MATERIAL_BY_ID[id] ~= nil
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
-- each loop's commonest chance
local LOOP_START: { number } = {}
for loop = 1, Config.LOOP_MAX do
	LOOP_START[loop] = Config.loopChance(TRACK[1].chance, loop)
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

-- The loop a 1-in-`chance` thing falls in: the last whose commonest is no
-- commoner than it (0 below loop 1).
function Materials.loopAt(chance: number): number
	local loop = 0
	for i = 1, Config.LOOP_MAX do
		if LOOP_START[i] > chance then
			break
		end
		loop = i
	end
	return loop
end

-- The rarest of loop `loop` no rarer than `reach` (its commonest if none).
local function rarestInLoop(loop: number, reach: number): MaterialDef
	local scale = Config.LOOP_SPAN ^ loop
	local lo, hi = 1, #TRACK
	while lo < hi do
		local mid = (lo + hi + 1) // 2
		if TRACK[mid].chance * scale <= reach then
			lo = mid
		else
			hi = mid - 1
		end
	end
	return Config.MATERIAL_BY_ID[`{TRACK[lo].id}+{loop}`]
end

-- The material a draw `u` (0, 1] gives at `luck`: the rarest in play no
-- commoner than luck / u allows, on the base track or in the loops.
function Materials.roll(luck: number, u: number): MaterialDef
	local reach = math.max(luck, 1) / math.clamp(u, 1e-300, 1)
	if reach ~= reach then
		reach = 1
	end
	local loop = Materials.loopAt(reach)
	if loop > 0 then
		return rarestInLoop(loop, reach)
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

-- The draws (u) that land on the material at `index`: (lo, hi]. The rarest
-- material whose chance luck / u meets is picked, so it takes u from
-- luck / (the next material's chance) up to luck / its own (1 for the
-- commonest). Empty for a material that can't come up.
local function band(material: MaterialDef, luck: number): (number, number)
	if not Materials.inPlay(material) then
		return 0, 0
	end
	local hi = if material == inPlayList()[1] then 1 else math.min(1, luck / material.chance)
	local nextOne = Materials.after(material)
	local lo = if nextOne then math.min(1, luck / nextOne.chance) else 0
	return math.min(lo, hi), hi
end

-- Probability that a roll at `luck` gives this material exactly.
function Materials.odds(material: MaterialDef, luck: number): number
	if Config.MATERIAL_BY_ID[material.id] ~= material then
		return 0
	end
	local lo, hi = band(material, math.max(luck, 1))
	return math.max(0, hi - lo)
end

-- The commonest material in play rarer than 1 in `chance`, nil if none is.
function Materials.nextRarer(chance: number): MaterialDef?
	for _, material in LIST do
		if material.chance > chance and Materials.inPlay(material) and not material.boss then
			return material
		end
	end
	for loop = 1, Config.LOOP_MAX do
		local scale = Config.LOOP_SPAN ^ loop
		if TRACK[#TRACK].chance * scale > chance then
			local lo, hi = 1, #TRACK
			while lo < hi do
				local mid = (lo + hi) // 2
				if TRACK[mid].chance * scale > chance then
					hi = mid
				else
					lo = mid + 1
				end
			end
			return Config.MATERIAL_BY_ID[`{TRACK[lo].id}+{loop}`]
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
function Materials.rarityOf(chance: number): Types.RarityDef
	local loop = Materials.loopAt(chance)
	if loop == 0 then
		return baseRarityOf(chance)
	end
	-- a hair over, so a loop chance that is a base one exactly stays its tier
	local base = baseRarityOf(chance / Config.LOOP_SPAN ^ loop * (1 + 1e-12))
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

-- A nail of a material. How hard it is depends on the material alone (see
-- Config.NAIL): never on how far into the run it is. Its timing window is
-- tighter the rarer it is (Config.WINDOW_PER_DECADE), before the hammer's
-- own rarity tightens it further (Run.windows).
function Materials.nail(materialId: string): NailDef
	local material = Materials.get(materialId)
	return {
		material = material,
		hardness = Materials.hardnessAt(material.chance),
		-- the same for every nail, whatever its rarity (Run.swayBase)
		swayPeriod = Config.NAIL.swayPeriod,
		-- a boss's fight keeps its own timing
		windowMult = if material.boss
			then Config.NAIL.windowMult
			else Config.NAIL.windowMult * Config.WINDOW_PER_DECADE ^ math.log10(
				math.max(material.chance, 1)
			),
		bendFactor = Config.NAIL.bendFactor,
	}
end

return Materials
