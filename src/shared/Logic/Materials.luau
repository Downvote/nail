--!strict
-- Material lookup by run position. Past the last configured material the run
-- goes endless: the last material repeats, harder and richer each level.

local Config = require(script.Parent.Parent.Config)
local Types = require(script.Parent.Parent.Types)

type MaterialDef = Types.MaterialDef

local Materials = {}

local endlessCache: { [number]: MaterialDef } = {}

function Materials.count(): number
	return #Config.MATERIALS
end

function Materials.get(index: number): MaterialDef
	local list = Config.MATERIALS
	local i = math.max(1, math.floor(index))
	if i <= #list then
		return list[i]
	end

	local cached = endlessCache[i]
	if cached then
		return cached
	end

	local base = list[#list]
	local extra = i - #list
	local def: MaterialDef = {
		id = `{base.id}+{extra}`,
		name = `{base.name} +{extra}`,
		description = base.description,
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
		robloxMaterial = base.robloxMaterial,
		color = base.color,
		impact = base.impact,
		milestones = base.milestones,
	}
	table.freeze(def)
	endlessCache[i] = def
	return def
end

return Materials
