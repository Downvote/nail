--!strict
-- Hammer parts: what a material from the stash is worth in each slot of a
-- built hammer (Logic/Build).
--
--   head    Power   (depth per hit)
--   handle  Control (the timing windows' size)
--   socket  Luck
--
-- What a material gives grows with how rare it is, by the same curves the
-- materials' own hammers had: a power specialist head of a 1-in-X material
-- strikes like a 1-in-X hammer did. Each material specialises in one stat
-- (Config.MATERIALS' `specialty`) and gives Config.PART_OFF of it in the
-- others' slots (of the bonus over nothing, for control and luck).
--
-- A stash key names a part: a material id.

local Config = require(script.Parent.Parent.Config)
local Types = require(script.Parent.Parent.Types)

type MaterialDef = Types.MaterialDef
type Slot = Types.Slot
type Specialty = Types.Specialty

local Parts = {}

Parts.SLOTS = table.freeze({ "head", "handle", "socket" }) :: { Slot }
Parts.SLOT_NAMES =
	table.freeze({ head = "Head", handle = "Handle", socket = "Socket" }) :: { [Slot]: string }
-- The stat each slot is for.
Parts.SLOT_STAT =
	table.freeze({ head = "power", handle = "control", socket = "luck" }) :: { [Slot]: Specialty }
Parts.STAT_NAMES = table.freeze({
	power = "Power",
	control = "Control",
	luck = "Luck",
	all = "All-round",
}) :: { [Specialty]: string }

-- Two significant figures, so stats read cleanly.
local function round2(x: number): number
	if x <= 0 then
		return 0
	end
	local scale = 10 ^ (math.floor(math.log10(x)) - 1)
	return math.floor(x / scale + 0.5) * scale
end

-- The material a stash key names; nil for anything that isn't one.
function Parts.parse(key: unknown): MaterialDef?
	if type(key) ~= "string" or #key > 64 then
		return nil
	end
	return Config.MATERIAL_BY_ID[key]
end

function Parts.valid(key: unknown): boolean
	return (Parts.parse(key)) ~= nil
end

-- "Oak"
function Parts.name(key: string): string
	local material = Parts.parse(key)
	return if material then material.name else "?"
end

-- How rare the part is to come by: its material's 1 in chance.
function Parts.chance(key: string): number
	local material = Parts.parse(key)
	return if material then material.chance else 1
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

-- A handle's control: smaller than the window a material's own hammer's
-- power gave (Config.CONTROL_SCALE).
function Parts.baseControl(chance: number): number
	local power = Parts.basePower(chance)
	return math.min(Config.CONTROL_MAX, 1 + Config.CONTROL_SCALE * math.log10(1 + power / 10))
end

function Parts.baseLuck(chance: number): number
	return Config.hammerLuck(chance)
end

-- As a head: power.
function Parts.power(key: string): number
	local material = Parts.parse(key)
	if not material then
		return 0
	end
	return round2(Parts.basePower(material.chance) * share(material, "power"))
end

-- As a handle: the timing windows' multiplier (1 = no wider).
function Parts.control(key: string): number
	local material = Parts.parse(key)
	if not material then
		return 1
	end
	local bonus = (Parts.baseControl(material.chance) - 1) * share(material, "control")
	return math.min(Config.CONTROL_MAX, math.floor((1 + bonus) * 100 + 0.5) / 100)
end

-- As a socket: luck (1 = no bonus).
function Parts.luck(key: string): number
	local material = Parts.parse(key)
	if not material then
		return 1
	end
	local luck = 1 + (Parts.baseLuck(material.chance) - 1) * share(material, "luck")
	return math.max(1, round2(luck))
end

-- How good it is in a slot, to sort the stash by and for Auto Add: power
-- for a head, control for a handle and luck for a socket.
function Parts.score(key: string, slot: Slot): number
	if not Parts.valid(key) then
		return 0
	end
	if slot == "head" then
		return Parts.power(key)
	elseif slot == "handle" then
		return Parts.control(key)
	end
	return Parts.luck(key)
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
