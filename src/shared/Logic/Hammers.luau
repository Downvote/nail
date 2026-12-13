--!strict
-- Hammer lookups and stat math. A hammer is built from three parts (Logic/
-- Build); its stats always come from them, so a balance change in Config
-- applies to hammers players already own.

local Config = require(script.Parent.Parent.Config)
local Types = require(script.Parent.Parent.Types)
local Build = require(script.Parent.Build)

type HammerData = Types.HammerData
type HammerStats = Types.HammerStats
type HammerTemplate = Types.HammerTemplate

local Hammers = {}

-- The profile's equipped hammer (falls back to the first one owned).
function Hammers.equipped(profile: Types.Profile): HammerData
	for _, hammer in profile.hammers do
		if hammer.id == profile.equipped then
			return hammer
		end
	end
	return profile.hammers[1]
end

-- What the hammer is, as a template (Build.template).
function Hammers.template(data: HammerData): HammerTemplate
	return Build.template(Build.of(data))
end

function Hammers.stats(data: HammerData): HammerStats
	return Hammers.template(data).stats
end

-- Its power (its head's).
function Hammers.power(data: HammerData): number
	return Hammers.stats(data).power
end

function Hammers.rarity(data: HammerData): Types.RarityDef
	return Config.RARITY_BY_ID[Hammers.template(data).rarity] or Config.RARITIES[1]
end

function Hammers.rarityOrder(data: HammerData): number
	return Hammers.rarity(data).order
end

-- How big it is drawn: a little bigger each rarity up (1 for Common, 1.35
-- for Transcendent).
function Hammers.size(data: HammerData): number
	return 1 + 0.05 * (Hammers.rarityOrder(data) - 1)
end

-- What selling it brings: its rarity's base, more the rarer within it.
function Hammers.scrapValue(data: HammerData): number
	local template = Hammers.template(data)
	local base = Hammers.rarity(data).scrapValue
	return math.floor(base * math.max(1, template.chance) ^ 0.15)
end

-- Rough single number for sorting and "is this better?" hints.
function Hammers.rating(data: HammerData): number
	local s = Hammers.stats(data)
	return math.log10(1 + Hammers.power(data))
		+ 4 * ((s.control or 1) - 1)
		+ 2 * math.log10(s.luck)
		+ s.comboGain * 0.5
end

-- Best first: rarest material, then rating.
function Hammers.compare(a: HammerData, b: HammerData): boolean
	local ca, cb = Hammers.template(a).chance, Hammers.template(b).chance
	if ca ~= cb then
		return ca > cb
	end
	local sa, sb = Hammers.rating(a), Hammers.rating(b)
	if sa ~= sb then
		return sa > sb
	end
	return a.id < b.id
end

-- The material's own hammer (the design its head and handle are drawn
-- from).
function Hammers.forMaterial(materialId: string): HammerTemplate?
	local material = Config.MATERIAL_BY_ID[materialId]
	return if material then Config.HAMMER_BY_ID[material.hammer] else nil
end

return Hammers
