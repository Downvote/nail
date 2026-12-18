--!strict
-- Dims the scene's light at low graphics (requests: "at lower graphic
-- settings, everything looks too bright", "starting at this graphic quality
-- [6] ... everything becomes too bright", "level 3 ... too bright too").
--
-- Below a graphics level Roblox stops drawing Future lighting: no shadows,
-- no post effects, and lamps lit the coarse way, reaching further and
-- brighter. The courtyard under its roofs is then lit by the whole sun and
-- the outdoor ambient, as if it stood in the open, and washed by its lamps.
-- While the player's graphics slider is set by hand to a low level, this
-- scales the sun (Lighting.Brightness) and the outdoor ambient down, and
-- tells the courtyard's lamps how far to dim (Lighting's LampScale
-- attribute, which Client.Controllers.CourtyardMesh follows), all by
-- Shared.Logic.LowGraphics and Config.LOW_GRAPHICS; it puts them back when
-- the slider goes up again. On Automatic it does nothing: a LocalScript
-- can't read the level Roblox picks then.
--
-- Client.Controllers.CourtyardMesh's even light (the baked courtyard) sets
-- its own Brightness and OutdoorAmbient while it is on, and Lighting's
-- BenchGain attribute with them: this leaves the sun and ambient alone
-- meanwhile and applies again once it goes. The lamps dim either way.

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LowGraphicsLogic = require(ReplicatedStorage.Shared.Logic.LowGraphics)
local BenchTone = require(script.Parent.BenchTone)

local LowGraphics = {}

-- Lighting's attribute: what the courtyard's lamps' brightness is
-- multiplied by (1 when nothing dims)
LowGraphics.LAMP_ATTRIBUTE = "LampScale"

-- What the lamps' brightness is multiplied by now.
function LowGraphics.lampScale(): number
	local value = Lighting:GetAttribute(LowGraphics.LAMP_ATTRIBUTE)
	return if type(value) == "number" then value else 1
end

-- the light as the place sets it (default.project.json)
local baseBrightness = Lighting.Brightness
local baseOutdoor = Lighting.OutdoorAmbient

local gameSettings: UserGameSettings? = nil

local function level(): number
	local settings = gameSettings
	if not settings then
		return 0
	end
	local ok, value = pcall(function()
		return settings.SavedQualityLevel.Value
	end)
	return if ok and type(value) == "number" then value else 0
end

local function apply()
	local sun, outdoor, lamps = LowGraphicsLogic.scales(level())
	Lighting:SetAttribute(LowGraphics.LAMP_ATTRIBUTE, lamps)
	if Lighting:GetAttribute(BenchTone.GAIN_ATTRIBUTE) ~= nil then
		return -- the courtyard's even light is on and sets its own
	end
	Lighting.Brightness = baseBrightness * sun
	Lighting.OutdoorAmbient =
		Color3.new(baseOutdoor.R * outdoor, baseOutdoor.G * outdoor, baseOutdoor.B * outdoor)
end

function LowGraphics.init()
	local ok, settings = pcall(function()
		return UserSettings():GetService("UserGameSettings")
	end)
	if ok and settings then
		gameSettings = settings
		pcall(function()
			settings:GetPropertyChangedSignal("SavedQualityLevel"):Connect(apply)
		end)
	end
	Lighting:GetAttributeChangedSignal(BenchTone.GAIN_ATTRIBUTE):Connect(apply)
	apply()
end

return LowGraphics
