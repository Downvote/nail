--!strict
-- Dims the painted slabs and hammers in the world while the courtyard's
-- even light draws them brighter than their paint (Config.BENCH_TONE):
-- each one's SurfaceAppearance.Color, by how bright its colour map is
-- (Shared.LookTone), so its texture reads instead of washing out.
--
-- A slab is a MeshPart with a SkinMaterial attribute (Shared.SlabSkin:
-- the server's blocks and this client's stand-ins and halves); a hammer is
-- one with a ToneHammer attribute (Client.HammerModel); the nail's head and
-- shank have a ToneNail attribute (Client.Controllers.StationRenderer).
-- Client.Controllers.
-- CourtyardMesh sets Lighting's BenchGain attribute while its light is on.
-- Menus draw in their own light (ViewportFrames, not the Workspace) and are
-- left as they are; so are bosses.

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Tone = require(ReplicatedStorage.Shared.Logic.Tone)

local BenchTone = {}

BenchTone.GAIN_ATTRIBUTE = "BenchGain"

-- each look worn in the world, and how bright its paint is
local tracked: { [SurfaceAppearance]: number } = setmetatable({} :: any, { __mode = "k" })

local function gain(): number
	local value = Lighting:GetAttribute(BenchTone.GAIN_ATTRIBUTE)
	return if type(value) == "number" then value else 1
end

local function shade(look: SurfaceAppearance, brightEnd: number)
	look.Color = Tone.color(Tone.dim(gain(), brightEnd))
end

local function consider(inst: Instance)
	if not inst:IsA("SurfaceAppearance") then
		return
	end
	local part = inst.Parent
	if not part then
		return
	end
	local slab = part:GetAttribute("SkinMaterial")
	local hammer = part:GetAttribute("ToneHammer")
	local brightEnd: number
	if type(slab) == "string" then
		brightEnd = Tone.brightEnd("slab", slab)
	elseif type(hammer) == "string" then
		brightEnd = Tone.brightEnd("hammer", hammer)
	elseif part:GetAttribute("ToneNail") == true then
		brightEnd = Tone.brightEnd("nail", "nail")
	else
		return
	end
	tracked[inst] = brightEnd
	shade(inst, brightEnd)
end

local function reshade()
	for look, brightEnd in tracked do
		if look.Parent then
			shade(look, brightEnd)
		else
			tracked[look] = nil
		end
	end
end

function BenchTone.start()
	Workspace.DescendantAdded:Connect(consider)
	for _, inst in Workspace:GetDescendants() do
		consider(inst)
	end
	Lighting:GetAttributeChangedSignal(BenchTone.GAIN_ATTRIBUTE):Connect(reshade)
end

return BenchTone
