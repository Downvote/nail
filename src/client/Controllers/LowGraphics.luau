--!strict
-- Dims the scene's light at low graphics (request: "at lower graphic
-- settings, everything looks too bright").
--
-- At low graphics Roblox draws no shadows and leaves out post effects, so
-- the courtyard under its roofs is lit by the whole sun and the outdoor
-- ambient, as if it stood in the open. While the player's graphics slider
-- is set by hand to a low level, this scales the sun (Lighting.Brightness)
-- and the outdoor ambient down (Shared.Logic.LowGraphics, by
-- Config.LOW_GRAPHICS), and puts them back when the slider goes up again.
-- On Automatic it does nothing: a LocalScript can't read the level Roblox
-- picks then.
--
-- Client.Controllers.CourtyardMesh's even light (the baked courtyard) sets
-- its own Brightness and OutdoorAmbient while it is on, and Lighting's
-- BenchGain attribute with them: this leaves the light alone meanwhile and
-- applies again once it goes.

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LowGraphicsLogic = require(ReplicatedStorage.Shared.Logic.LowGraphics)
local BenchTone = require(script.Parent.BenchTone)

local LowGraphics = {}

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
	if Lighting:GetAttribute(BenchTone.GAIN_ATTRIBUTE) ~= nil then
		return -- the courtyard's even light is on and sets its own
	end
	local sun, outdoor = LowGraphicsLogic.scales(level())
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
