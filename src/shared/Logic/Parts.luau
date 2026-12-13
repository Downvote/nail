--!strict
-- Hammer parts: what a material from the stash is worth in each slot of a
-- built hammer (Logic/Build), and the mutations materials break with.
--
--   head    Power   (depth per hit)
--   handle  Control (the timing windows' size)
--   socket  Luck and Ability
--
-- What a material gives grows with how rare it is, by the same curves the
-- materials' own hammers had: a power specialist head of a 1-in-X material
-- strikes like a 1-in-X hammer did. Each material specialises in one stat
-- (Config.MATERIALS' `specialty`) and gives Config.PART_OFF of it in the
-- others' slots (of the bonus over nothing, for control and luck); a
-- socket works its material's ability at full strength only if the
-- material specialises in abilities (Config.ABILITY_OFF otherwise).
-- A mutation multiplies on top (Config.MUTATIONS).
--
-- A stash key names a part: a material id, or "<material>:<mutation>".

local Config = require(script.Parent.Parent.Config)
local Types = require(script.Parent.Parent.Types)
local Effects = require(script.Parent.Effects)

type MaterialDef = Types.MaterialDef
type MutationDef = Types.MutationDef
type EffectDef = Types.EffectDef
type Slot = Types.Slot
type Specialty = Types.Specialty

local Parts = {}

Parts.SLOTS = table.freeze({ "head", "handle", "socket" }) :: { Slot }
Parts.SLOT_NAMES =
	table.freeze({ head = "Head", handle = "Handle", socket = "Socket" }) :: { [Slot]: string }
-- The stat each slot is for (the socket's ability rides along with luck).
Parts.SLOT_STAT =
	table.freeze({ head = "power", handle = "control", socket = "luck" }) :: { [Slot]: Specialty }
Parts.STAT_NAMES = table.freeze({
	power = "Power",
	control = "Control",
	luck = "Luck",
	ability = "Ability",
	all = "All-round",
}) :: { [Specialty]: string }

-- Each mutation in the order a roll tries them: rarest first.
local ROLL_ORDER: { MutationDef } = table.clone(Config.MUTATIONS)
table.sort(ROLL_ORDER, function(a, b)
	return a.chance > b.chance
end)

-- Two significant figures, so stats read cleanly.
local function round2(x: number): number
	if x <= 0 then
		return 0
	end
	local scale = 10 ^ (math.floor(math.log10(x)) - 1)
	return math.floor(x / scale + 0.5) * scale
end

function Parts.key(materialId: string, mutationId: string?): string
	return if mutationId then `{materialId}:{mutationId}` else materialId
end

-- The material and mutation (if any) a stash key names; nil for anything
-- that isn't one.
function Parts.parse(key: unknown): (MaterialDef?, MutationDef?)
	if type(key) ~= "string" or #key > 64 then
		return nil, nil
	end
	local materialId, mutationId = string.match(key, "^([%w_]+):([%w_]+)$")
	if not materialId then
		local material = Config.MATERIAL_BY_ID[key]
		return material, nil
	end
	local material = Config.MATERIAL_BY_ID[materialId]
	local mutation = Config.MUTATION_BY_ID[mutationId :: string]
	if not material or not mutation then
		return nil, nil
	end
	return material, mutation
end

function Parts.valid(key: unknown): boolean
	return (Parts.parse(key)) ~= nil
end

-- "Gilded Oak"
function Parts.name(key: string): string
	local material, mutation = Parts.parse(key)
	if not material then
		return "?"
	end
	return if mutation then `{mutation.name} {material.name}` else material.name
end

-- How rare the part is to come by: its material's 1 in chance, times its
-- mutation's.
function Parts.chance(key: string): number
	local material, mutation = Parts.parse(key)
	if not material then
		return 1
	end
	return material.chance * (if mutation then mutation.chance else 1)
end

-- Its share of a stat: 1 if it specialises in it, PART_OFF if not.
local function share(material: MaterialDef, stat: Specialty): number
	if material.specialty == stat or material.specialty == "all" then
		return 1
	end
	return Config.PART_OFF
end

-- What a material of 1 in `chance` gives at full strength.
function Parts.basePower(chance: number): number
	return Config.HAMMER_POWER * math.max(1, chance) ^ Config.HAMMER_POWER_EXP
end

function Parts.baseControl(chance: number): number
	local power = Parts.basePower(chance)
	return math.min(Config.WINDOW_MAX, 1 + Config.WINDOW_SCALE * math.log10(1 + power / 10))
end

function Parts.baseLuck(chance: number): number
	local c = math.max(1, chance)
	local decades = math.max(math.log10(c), 1)
	return math.max(1, c / (Config.HAMMER_LUCK_NAILS * decades ^ Config.HAMMER_LUCK_EXP))
end

-- As a head: power.
function Parts.power(key: string): number
	local material, mutation = Parts.parse(key)
	if not material then
		return 0
	end
	local mult = if mutation then mutation.power else 1
	return round2(Parts.basePower(material.chance) * share(material, "power") * mult)
end

-- As a handle: the timing windows' multiplier (1 = no wider).
function Parts.control(key: string): number
	local material, mutation = Parts.parse(key)
	if not material then
		return 1
	end
	local mult = if mutation then mutation.control else 1
	local bonus = (Parts.baseControl(material.chance) - 1) * share(material, "control") * mult
	return math.min(Config.WINDOW_MAX, math.floor((1 + bonus) * 100 + 0.5) / 100)
end

-- As a socket: luck (1 = no bonus).
function Parts.luck(key: string): number
	local material, mutation = Parts.parse(key)
	if not material then
		return 1
	end
	local mult = if mutation then mutation.luck else 1
	local luck = (1 + (Parts.baseLuck(material.chance) - 1) * share(material, "luck")) * mult
	return math.max(1, round2(luck))
end

-- As a socket: how strongly it works its material's ability (1 = as the
-- material has it).
function Parts.abilityStrength(key: string): number
	local material, mutation = Parts.parse(key)
	if not material then
		return 0
	end
	local base = if material.specialty == "ability" or material.specialty == "all"
		then 1
		else Config.ABILITY_OFF
	return base * (if mutation then mutation.ability else 1)
end

-- As a socket: its ability, at its strength.
function Parts.effects(key: string): { EffectDef }
	local material = Parts.parse(key)
	if not material then
		return {}
	end
	return Effects.scaleAll(material.effects, Parts.abilityStrength(key))
end

-- How good it is in a slot, to sort the stash by and for Auto Add: power
-- for a head, control for a handle, and for a socket its luck with a
-- share more for its ability.
function Parts.score(key: string, slot: Slot): number
	if not Parts.valid(key) then
		return 0
	end
	if slot == "head" then
		return Parts.power(key)
	elseif slot == "handle" then
		return Parts.control(key)
	end
	local ability = if #Parts.effects(key) > 0 then Parts.abilityStrength(key) else 0
	return Parts.luck(key) * (1 + 0.6 * ability)
end

-- The mutation (if any) a material breaks with, for a draw u in [0, 1):
-- each comes up with 1 in its chance.
function Parts.rollMutation(u: number): MutationDef?
	local acc = 0
	for _, mutation in ROLL_ORDER do
		acc += 1 / mutation.chance
		if u < acc then
			return mutation
		end
	end
	return nil
end

-- The stash's keys that hold anything, best for `slot` first (or, with no
-- slot, rarest first), then by key.
function Parts.sorted(stash: { [string]: number }, slot: Slot?): { string }
	local keys: { string } = {}
	for key, count in stash do
		if count > 0 and Parts.valid(key) then
			table.insert(keys, key)
		end
	end
	local score: { [string]: number } = {}
	for _, key in keys do
		score[key] = if slot then Parts.score(key, slot) else Parts.chance(key)
	end
	table.sort(keys, function(a, b)
		if score[a] ~= score[b] then
			return score[a] > score[b]
		end
		return a < b
	end)
	return keys
end

return Parts
