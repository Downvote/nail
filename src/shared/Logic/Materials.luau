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

local Config = require(script.Parent.Parent.Config)
local Types = require(script.Parent.Parent.Types)

type MaterialDef = Types.MaterialDef
type LevelDef = Types.LevelDef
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

-- The material a draw `u` (0, 1] gives at `luck`.
function Materials.roll(luck: number, u: number): MaterialDef
	local reach = math.max(luck, 1) / math.clamp(u, 1e-300, 1)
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

-- Probability that a roll at `luck` gives this material exactly.
function Materials.odds(material: MaterialDef, luck: number): number
	local index = table.find(LIST, material)
	if not index or not Materials.inPlay(material) then
		return 0
	end
	local atLeast = if index == 1 then 1 else math.min(1, luck / material.chance)
	local beyond = 0
	for j = index + 1, #LIST do
		local nextOne = LIST[j]
		if Materials.inPlay(nextOne) then
			beyond = math.min(1, luck / nextOne.chance)
			break
		end
	end
	return math.max(0, atLeast - beyond)
end

function Materials.rarity(material: MaterialDef): Types.RarityDef
	for _, rarity in Config.RARITIES do
		if material.chance < rarity.below then
			return rarity
		end
	end
	return Config.RARITIES[#Config.RARITIES]
end

local levelCache: { [number]: LevelDef } = {}

-- How hard the nail at `level` is. Past the ladder each level scales the last.
function Materials.level(level: number): LevelDef
	local ladder = Config.LEVELS
	local i = math.max(1, math.floor(level))
	if i <= #ladder then
		return ladder[i]
	end
	local cached = levelCache[i]
	if cached then
		return cached
	end
	local base = ladder[#ladder]
	local extra = i - #ladder
	local def: LevelDef = {
		hardness = base.hardness * Config.ENDLESS_HARDNESS ^ extra,
		swayPeriod = math.max(
			Config.ENDLESS_MIN_SWAY,
			base.swayPeriod * Config.ENDLESS_SWAY ^ extra
		),
		windowMult = math.max(
			Config.ENDLESS_MIN_WINDOW,
			base.windowMult * Config.ENDLESS_WINDOW ^ extra
		),
		bendFactor = math.min(
			Config.ENDLESS_MAX_BEND,
			base.bendFactor * Config.ENDLESS_BEND ^ extra
		),
		coinsPerMm = math.floor(base.coinsPerMm * Config.ENDLESS_COINS ^ extra),
	}
	table.freeze(def)
	levelCache[i] = def
	return def
end

-- The nail at `level` in `materialId`.
function Materials.nail(level: number, materialId: string): NailDef
	local material = Materials.get(materialId)
	local base = Materials.level(level)
	local decades = math.log10(math.max(material.chance, 1))
	return {
		level = level,
		material = material,
		hardness = base.hardness * (1 + Config.MATERIAL_HARDNESS * decades),
		swayPeriod = base.swayPeriod,
		windowMult = base.windowMult,
		bendFactor = base.bendFactor,
		coinsPerMm = base.coinsPerMm * material.chance ^ Config.MATERIAL_COINS,
	}
end

return Materials
