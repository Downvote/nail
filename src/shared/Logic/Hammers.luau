--!strict
-- Hammer lookups and stat math. A hammer is built from three parts (Logic/
-- Build); its stats always come from them, so a balance change in Config
-- applies to the hammers players already have.

local Config = require(script.Parent.Parent.Config)
local Types = require(script.Parent.Parent.Types)
local Build = require(script.Parent.Build)

type HammerData = Types.HammerData
type HammerStats = Types.HammerStats
type HammerTemplate = Types.HammerTemplate

local Hammers = {}

-- The player's hammer (Build.main: the starter's part in an empty slot).
function Hammers.equipped(profile: Types.Profile): HammerData
	return Build.main(profile)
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

-- How big it is drawn: a little bigger each rarity up, from 1 for Common
-- to 1.35 at the tenth rarity (Celestial) and every one past it. With 18
-- rarities, spread over all of them the steps would be half as big and
-- every hammer under the rarest drawn smaller than before; capped, they
-- stay about as big as they were with ten.
Hammers.SIZE_TOP = 10
function Hammers.size(data: HammerData): number
	return 1
		+ 0.35
			* math.min(Hammers.rarityOrder(data) - 1, Hammers.SIZE_TOP - 1)
			/ (Hammers.SIZE_TOP - 1)
end

-- The material's own hammer (the design its head and handle are drawn
-- from).
function Hammers.forMaterial(materialId: string): HammerTemplate?
	local material = Config.MATERIAL_BY_ID[materialId]
	return if material then Config.HAMMER_BY_ID[material.hammer] else nil
end

return Hammers
