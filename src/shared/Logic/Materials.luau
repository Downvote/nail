--!strict
-- Materials, levels and the luck roll.
--
-- Every nail's material is rolled: one draw u in (0, 1] lands on the rarest
-- material whose chance is at most luck / u, so material X or anything
-- rarer comes up with probability luck / X exactly, however many materials
-- there are. With the hammer's socket given (1 in S), finds past it are
-- drawn closer (Config.LUCK_FALLOFF): one at least as rare as the socket
-- still comes up luck / S of the time, but one k times rarer than the
-- socket only (luck / S) * k ^ -falloff of the time, not (luck / S) / k, so
-- most of them land just past the socket and few far past it. Draws that
-- land below the socket are unchanged. How hard the nail is comes from its level in the run (the old
-- ladder, endless past it); the material makes it a little harder and pays
-- much more the rarer it is.
--
-- While bosses are switched off (Config.BOSSES_ENABLED), a boss's material
-- never comes up: a draw that would land on it lands on the material just
-- below it instead, so every other material keeps its "1 in X".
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

-- How steeply finds past the socket thin out (Config.LUCK_FALLOFF; the
-- specs and simulations swap it, since Config is frozen). 1: as luck / u.
Materials.falloff = Config.LUCK_FALLOFF

-- The share of draws that reach a 1-in-`pivot` socket at `luck`, if finds
-- past it are drawn closer (nil: no socket, or luck reaches past it anyway).
local function nearShare(luck: number, pivot: number?): number?
	if pivot == nil or pivot <= 1 or luck >= pivot then
		return nil
	end
	return luck / pivot
end

-- How far a draw `u` (0, 1] reaches at `luck` (1 in this, at most), with a
-- socket of 1 in `pivot`: luck / u, but past the socket, pivot * k with
-- (luck / pivot) * k ^ -falloff of the draws instead of (luck / pivot) / k.
function Materials.reach(luck: number, u: number, pivot: number?): number
	local l = math.max(luck, 1)
	local v = math.clamp(u, 1e-300, 1)
	local s = nearShare(l, pivot)
	if s and pivot and v < s then
		return pivot * (s / v) ^ (1 / math.max(1, Materials.falloff))
	end
	return l / v
end

-- The chance a draw at `luck` (with a socket of 1 in `pivot`) reaches
-- 1 in `chance` or rarer.
function Materials.reachChance(chance: number, luck: number, pivot: number?): number
	local l = math.max(luck, 1)
	local c = math.max(chance, 1e-300)
	local s = nearShare(l, pivot)
	if s and pivot and c > pivot then
		return s * (pivot / c) ^ math.max(1, Materials.falloff)
	end
	return math.min(1, l / c)
end

-- The material a draw `u` (0, 1] gives at `luck`, with the hammer's socket
-- (1 in `pivot`), past which finds are drawn closer (above).
function Materials.roll(luck: number, u: number, pivot: number?): MaterialDef
	local reach = Materials.reach(luck, u, pivot)
	local picked = LIST[1]
	for _, material in LIST do
		if material.chance > reach then
			break
		end
		if Materials.inPlay(material) then
			picked = material
		end
	end
	return picked
end

local INDEX: { [string]: number } = {}
for i, material in LIST do
	INDEX[material.id] = i
end

-- The draws (u) that land on the material at `index`: (lo, hi]. The rarest
-- material the draw's reach meets is picked, so it takes the draws that
-- reach it but not the next material (all of them for the commonest).
-- Empty for a material that can't come up.
local function band(index: number, luck: number, pivot: number?): (number, number)
	local material = LIST[index]
	if not Materials.inPlay(material) then
		return 0, 0
	end
	local hi = if index == 1 then 1 else Materials.reachChance(material.chance, luck, pivot)
	local lo = 0
	for j = index + 1, #LIST do
		local nextOne = LIST[j]
		if Materials.inPlay(nextOne) then
			lo = Materials.reachChance(nextOne.chance, luck, pivot)
			break
		end
	end
	return math.min(lo, hi), hi
end

-- Probability that a roll at `luck` (with a socket of 1 in `pivot`) gives
-- this material exactly.
function Materials.odds(material: MaterialDef, luck: number, pivot: number?): number
	local index = INDEX[material.id]
	if not index or LIST[index] ~= material then
		return 0
	end
	local lo, hi = band(index, luck, pivot)
	return math.max(0, hi - lo)
end

-- The rarity tier of a 1-in-`chance` thing (a material, or a hammer of 1 in
-- its rank).
-- The commonest material in play rarer than 1 in `chance`, nil if none is.
function Materials.nextRarer(chance: number): MaterialDef?
	for _, material in LIST do
		if material.chance > chance and Materials.inPlay(material) and not material.boss then
			return material
		end
	end
	return nil
end

function Materials.rarityOf(chance: number): Types.RarityDef
	for _, rarity in Config.RARITIES do
		if chance < rarity.below then
			return rarity
		end
	end
	return Config.RARITIES[#Config.RARITIES]
end

function Materials.rarity(material: MaterialDef): Types.RarityDef
	return Materials.rarityOf(material.chance)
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
