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
-- A boost (the materials of the one recipe the player has boosted, see
-- Logic/Crafting) doubles the odds of those materials coming up: a rare one
-- comes up twice as often (one that already comes up most of the time can
-- only go so far: 2 in 3 becomes 4 in 5). Every other material gives up the
-- same share of its own chance to make room.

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

-- The material a draw `u` (0, 1] gives at `luck`, with no boost.
local function plainRoll(luck: number, u: number): MaterialDef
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

local INDEX: { [string]: number } = {}
for i, material in LIST do
	INDEX[material.id] = i
end

-- The draws (u) that land on the material at `index`: (lo, hi]. The rarest
-- material whose chance luck / u meets is picked, so it takes u from
-- luck / (the next material's chance) up to luck / its own (1 for the
-- commonest). Empty for a material that can't come up.
local function band(index: number, luck: number): (number, number)
	local material = LIST[index]
	if not Materials.inPlay(material) then
		return 0, 0
	end
	local hi = if index == 1 then 1 else math.min(1, luck / material.chance)
	local lo = 0
	for j = index + 1, #LIST do
		local nextOne = LIST[j]
		if Materials.inPlay(nextOne) then
			lo = math.min(1, luck / nextOne.chance)
			break
		end
	end
	return math.min(lo, hi), hi
end

type Band = { lo: number, hi: number, material: MaterialDef }

-- The boosted materials' bands at `luck` (commonest last: lowest u first),
-- their plain chance together, and the share of draws they take boosted:
-- their odds doubled, t / (1 - t) to 2t / (1 - t).
local function boosted(luck: number, boost: { string }): ({ Band }, number, number)
	local bands: { Band } = {}
	local total = 0
	for _, id in boost do
		local index = INDEX[id]
		if index then
			local lo, hi = band(index, luck)
			if hi > lo then
				table.insert(bands, { lo = lo, hi = hi, material = LIST[index] })
				total += hi - lo
			end
		end
	end
	table.sort(bands, function(a, b)
		return a.lo < b.lo
	end)
	total = math.min(total, 1)
	return bands, total, 2 * total / (1 + total)
end

-- The material a draw `u` (0, 1] gives at `luck`, with the materials in
-- `boost` (ids) twice as likely.
function Materials.roll(luck: number, u: number, boost: { string }?): MaterialDef
	if not boost or #boost == 0 then
		return plainRoll(luck, u)
	end
	luck = math.max(luck, 1)
	u = math.clamp(u, 1e-300, 1)
	local bands, total, share = boosted(luck, boost)
	if total <= 0 then
		return plainRoll(luck, u)
	elseif u <= share or total >= 1 then
		-- the boosted share: each boosted material in proportion to its band
		local at = u / share * total
		for _, b in bands do
			at -= b.hi - b.lo
			if at <= 0 then
				return b.material
			end
		end
		return bands[#bands].material
	end
	-- the rest: the plain roll over every other material, its draw spread
	-- over the draws the boosted ones don't take
	local s = (u - share) / (1 - share) * (1 - total)
	for _, b in bands do
		if s > b.lo then
			s += b.hi - b.lo
		end
	end
	return plainRoll(luck, math.min(s, 1))
end

-- Probability that a roll at `luck` gives this material exactly (with the
-- materials in `boost` twice as likely).
function Materials.odds(material: MaterialDef, luck: number, boost: { string }?): number
	local index = INDEX[material.id]
	if not index or LIST[index] ~= material then
		return 0
	end
	local lo, hi = band(index, luck)
	local plain = math.max(0, hi - lo)
	if not boost or #boost == 0 then
		return plain
	end
	local _, total, share = boosted(math.max(luck, 1), boost)
	if total <= 0 then
		return plain
	elseif table.find(boost, material.id) then
		return plain / total * share
	elseif total >= 1 then
		return 0
	end
	return plain / (1 - total) * (1 - share)
end

-- The rarity tier of a 1-in-`chance` thing (a material, or a hammer of 1 in
-- its rank).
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
-- (HAMMER_POWER * chance ^ HAMMER_POWER_EXP) as Training.multiplier makes it.
local function freshStrike(chance: number): number
	local power = Config.HAMMER_POWER * math.max(chance, 1) ^ Config.HAMMER_POWER_EXP
	return 1 + Config.TRAIN_MULT_SCALE * math.sqrt(power)
end

-- A nail of a material. How hard it is depends on the material alone (see
-- Config.NAIL): never on how far into the run it is. Its timing window is
-- tighter the rarer it is (Config.WINDOW_PER_DECADE), before the hammer's
-- own rarity tightens it further (Run.windows).
function Materials.nail(materialId: string): NailDef
	local material = Materials.get(materialId)
	return {
		material = material,
		hardness = freshStrike(material.chance) / freshStrike(1),
		-- the same for every nail; a hammer sways faster over one rarer
		-- than itself (Run.swayBase)
		swayPeriod = Config.NAIL.swayPeriod,
		-- a boss's fight keeps its own timing
		windowMult = if material.boss
			then Config.NAIL.windowMult
			else Config.NAIL.windowMult * Config.WINDOW_PER_DECADE ^ math.log10(
				math.max(material.chance, 1)
			),
		bendFactor = Config.NAIL.bendFactor,
		coinsPerMm = Config.NAIL.coinsPerMm * material.chance ^ Config.MATERIAL_COINS,
	}
end

return Materials
