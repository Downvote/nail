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
-- Client.Controllers.CourtyardMesh's even light (either baked courtyard)
-- sets its own Brightness and OutdoorAmbient while it is on, and Lighting's
-- EvenLight attribute with them: this leaves the sun and ambient alone
-- meanwhile and applies again once it goes. The lamps dim either way.
--
-- It also says whether this client should show the courtyard with the
-- highest graphics' light baked in (bakedLook, Config.COURTYARD_LOW_BAKE),
-- and tells CourtyardMesh when the slider moves (onChange).

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local LowGraphicsLogic = require(ReplicatedStorage.Shared.Logic.LowGraphics)

local LowGraphics = {}

-- Lighting's attribute: what the courtyard's lamps' brightness is
-- multiplied by (1 when nothing dims)
LowGraphics.LAMP_ATTRIBUTE = "LampScale"
-- Lighting's attribute, true while CourtyardMesh's even light is on
LowGraphics.EVEN_ATTRIBUTE = "EvenLight"

-- What the lamps' brightness is multiplied by now.
function LowGraphics.lampScale(): number
	local value = Lighting:GetAttribute(LowGraphics.LAMP_ATTRIBUTE)
	return if type(value) == "number" then value else 1
end

-- the light as the place sets it (default.project.json)
local baseBrightness = Lighting.Brightness
local baseOutdoor = Lighting.OutdoorAmbient

local gameSettings: UserGameSettings? = nil
local listeners: { () -> () } = {}

local function settings(): UserGameSettings?
	if not gameSettings then
		local ok, found = pcall(function()
			return UserSettings():GetService("UserGameSettings")
		end)
		if ok and found then
			gameSettings = found
		end
	end
	return gameSettings
end

-- The graphics slider: 0 for Automatic, 1 to 10 set by hand.
function LowGraphics.level(): number
	local found = settings()
	if not found then
		return 0
	end
	local ok, value = pcall(function()
		return found.SavedQualityLevel.Value
	end)
	return if ok and type(value) == "number" then value else 0
end

-- Whether the courtyard should show with the highest graphics' light baked
-- in (when the server offers that copy).
function LowGraphics.bakedLook(): boolean
	local touchOnly = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
	return LowGraphicsLogic.bakedLook(LowGraphics.level(), touchOnly)
end

-- Whether lamps cast shadows and the forge wavers here (Roblox draws their
-- shadows finely).
function LowGraphics.lightShadows(): boolean
	local touchOnly = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
	return LowGraphicsLogic.lightShadows(LowGraphics.level(), touchOnly)
end

-- Calls `fn` whenever the graphics slider moves.
function LowGraphics.onChange(fn: () -> ())
	table.insert(listeners, fn)
end

-- The sun's brightness and the outdoor ambient this slider level gets.
-- `share` of the dimming, 1 when left out: the open field takes less of it
-- than the roofed courtyard (Client.Sandbox.Sky).
function LowGraphics.light(share: number?): (number, Color3)
	local sun, outdoor = LowGraphicsLogic.scales(LowGraphics.level())
	local part = share or 1
	sun = 1 + (sun - 1) * part
	outdoor = 1 + (outdoor - 1) * part
	return baseBrightness * sun,
		Color3.new(baseOutdoor.R * outdoor, baseOutdoor.G * outdoor, baseOutdoor.B * outdoor)
end

local function apply()
	local _, _, lamps = LowGraphicsLogic.scales(LowGraphics.level())
	Lighting:SetAttribute(LowGraphics.LAMP_ATTRIBUTE, lamps)
	if Lighting:GetAttribute(LowGraphics.EVEN_ATTRIBUTE) ~= nil then
		return -- the courtyard's even light is on and sets its own
	end
	Lighting.Brightness, Lighting.OutdoorAmbient = LowGraphics.light()
end

function LowGraphics.init()
	local found = settings()
	if found then
		pcall(function()
			found:GetPropertyChangedSignal("SavedQualityLevel"):Connect(function()
				apply()
				for _, fn in listeners do
					task.spawn(fn)
				end
			end)
		end)
	end
	Lighting:GetAttributeChangedSignal(LowGraphics.EVEN_ATTRIBUTE):Connect(apply)
	apply()
end

return LowGraphics
