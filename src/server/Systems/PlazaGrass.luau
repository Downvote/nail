--!strict
-- Roblox's own terrain grass on the plaza's lawns, valley and meadow: Grass
-- terrain laid just under the plaza's grass (Shared.Logic.GrassFill, from
-- PlazaData.grass), so its swaying blades come up through the lawns while
-- the lawns keep their own look. The blades need the Terrain's Decoration
-- on (and GrassLength for their height), which scripts can't set: the
-- place sets them (default.project.json), and the grass's colour too, which
-- is set again here in case the place was synced without it. The wind that
-- sways them blows the same way as the plaza's leaves (Shared.Logic.Wind).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local GrassFill = require(Shared.Logic.GrassFill)
local PlazaData = require(Shared.PlazaData)
local PlazaLayout = require(Shared.PlazaLayout)
local Wind = require(Shared.Logic.Wind)

local PlazaGrass = {}

-- halfway between the lawns as drawn (texture under the baked light,
-- #8FA41E) and the leaves' middle greens (#529E34)
local COLOUR = Color3.fromHex("#70A129")
local WIND_SPEED = 9 -- studs a second
local BATCH = 100 -- blocks filled between yields

function PlazaGrass.start()
	local terrain = Workspace.Terrain
	terrain:SetMaterialColor(Enum.Material.Grass, COLOUR)
	Workspace.GlobalWind = Wind.DIRECTION * WIND_SPEED
	for i, block in GrassFill.blocks(PlazaData.grass, PlazaLayout.ORIGIN) do
		terrain:FillBlock(block.cf, block.size, Enum.Material.Grass)
		if i % BATCH == 0 then
			task.wait()
		end
	end
end

return PlazaGrass
