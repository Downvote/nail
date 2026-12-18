--!strict
-- How much to dim the scene's light at the player's graphics level
-- (Config.LOW_GRAPHICS; Client.Controllers.LowGraphics applies it): the
-- sun, the outdoor ambient and the courtyard's lamps.
--
-- `level` is UserGameSettings.SavedQualityLevel's value: 0 for Automatic,
-- 1 to 10 for the slider set by hand.

local Config = require(script.Parent.Parent.Config)

local LowGraphics = {}

export type Settings = { full: number, none: number, sun: number, outdoor: number, lamps: number }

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

return LowGraphics
