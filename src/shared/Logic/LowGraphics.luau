--!strict
-- How much to dim the scene's light at the player's graphics level
-- (Config.LOW_GRAPHICS; Client.Controllers.LowGraphics applies it): the
-- sun, the outdoor ambient and the courtyard's lamps; and whether to show
-- the courtyard with the highest graphics' light baked in instead.
--
-- `level` is UserGameSettings.SavedQualityLevel's value: 0 for Automatic,
-- 1 to 10 for the slider set by hand.

local Config = require(script.Parent.Parent.Config)

local LowGraphics = {}

export type Settings = {
	full: number,
	none: number,
	sun: number,
	outdoor: number,
	lamps: number,
	bakeOnAutomatic: boolean?,
}

-- Whether the game offers the courtyard with the highest graphics' light
-- baked in: the live light is on (Config.COURTYARD_LIGHT "future"), the bake
-- is switched on (Config.COURTYARD_LOW_BAKE), and both the plain copy and
-- the baked one are uploaded. The server loads the baked copy only then
-- (Server.Systems.CourtyardAsset), and clients wait for it only then
-- (Client.Controllers.CourtyardMesh), so both ask here.
function LowGraphics.bakeOffered(): boolean
	local CourtyardAsset = require(script.Parent.Parent.CourtyardAsset) :: any
	return Config.COURTYARD_LIGHT == "future"
		and Config.COURTYARD_LOW_BAKE == true
		and CourtyardAsset.plainAssetId ~= 0
		and CourtyardAsset.future.assetId ~= 0
end

-- How much of the dimming applies at `level`: 1 at `full` and below, 0 at
-- `none` and above and for Automatic, a straight line between.
function LowGraphics.share(level: number, settings: Settings?): number
	local s = settings or Config.LOW_GRAPHICS
	if level <= 0 then
		return 0
	end
	if level <= s.full then
		return 1
	end
	if level >= s.none then
		return 0
	end
	return (s.none - level) / (s.none - s.full)
end

-- What the sun's brightness, the outdoor ambient and the lamps' brightness
-- are multiplied by at `level`.
function LowGraphics.scales(level: number, settings: Settings?): (number, number, number)
	local s = settings or Config.LOW_GRAPHICS
	local k = LowGraphics.share(level, s)
	return 1 - k * (1 - s.sun), 1 - k * (1 - s.outdoor), 1 - k * (1 - s.lamps)
end

-- Whether to show the courtyard with the highest graphics' light baked in
-- (Config.COURTYARD_LOW_BAKE) instead of the live light, at `level`: below
-- `none` with the slider set by hand (Roblox draws no Future shadows
-- there); on Automatic, whose level a LocalScript can't read, on every
-- device with `bakeOnAutomatic`, else only on a touch-only one (a phone or
-- tablet, which Automatic mostly puts low).
function LowGraphics.bakedLook(level: number, touchOnly: boolean, settings: Settings?): boolean
	local s = settings or Config.LOW_GRAPHICS
	if level <= 0 then
		return s.bakeOnAutomatic == true or touchOnly
	end
	return level < s.none
end

-- Whether the lamps and the key light over the bench cast shadows, and the
-- forge's light wavers, at `level`: only where Roblox draws Future's
-- shadows (where bakedLook doesn't bake). Below that it lights lamps the
-- coarse way, in blocks a few studs across: a shadow there jumps from
-- block to block with every sway of the hammer, and a wavering lamp
-- re-lights its blocks every frame.
function LowGraphics.lightShadows(level: number, touchOnly: boolean, settings: Settings?): boolean
	return not LowGraphics.bakedLook(level, touchOnly, settings)
end

export type Bench = { facing: number, facingShare: number }

-- The light the bench stands in under the baked courtyard, as a share of
-- white (Config.BAKED_BENCH): its faces turned to the camera at `facing`,
-- its tops at `paving`, the paving's light round it, mixed by how much of
-- each the camera sees.
function LowGraphics.benchLight(paving: number, bench: Bench?): number
	local b = bench or Config.BAKED_BENCH
	local share = math.clamp(b.facingShare, 0, 1)
	return share * b.facing + (1 - share) * paving
end

return LowGraphics
