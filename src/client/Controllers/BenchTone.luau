--!strict
-- Dims the painted slabs and hammers in the world while the courtyard's
-- even light draws them brighter than their paint (Config.BENCH_TONE):
-- each one's SurfaceAppearance.Color, by how bright its colour map is
-- (Shared.LookTone), so its texture reads instead of washing out.
--
-- A slab is a MeshPart with a SkinMaterial attribute (Shared.SlabSkin:
-- the server's blocks and this client's stand-ins and halves), and so is a
-- part of the basic hammer wearing a slab's look, with a ToneSlab one; a
-- hammer mesh has a ToneHammer attribute (Client.HammerModel); the nail's
-- head and shank have a ToneNail attribute (Client.Controllers.
-- StationRenderer). A mutated hammer part's ToneTint (a Color3) stays on
-- top of the dimming. Client.Controllers.CourtyardMesh sets Lighting's
-- BenchGain attribute while its light is on.
-- Menus draw in their own light (ViewportFrames, not the Workspace) and are
-- left as they are; so are bosses.

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Tone = require(ReplicatedStorage.Shared.Logic.Tone)

local BenchTone = {}

BenchTone.GAIN_ATTRIBUTE = "BenchGain"

-- each look worn in the world, how bright its paint is and its tint
type Entry = { brightEnd: number, tint: Color3 }
local tracked: { [SurfaceAppearance]: Entry } = setmetatable({} :: any, { __mode = "k" })

local function gain(): number
	local value = Lighting:GetAttribute(BenchTone.GAIN_ATTRIBUTE)
	return if type(value) == "number" then value else 1
end

local function shade(look: SurfaceAppearance, entry: Entry)
	local c = Tone.color(Tone.dim(gain(), entry.brightEnd))
	local t = entry.tint
	look.Color = Color3.new(c.R * t.R, c.G * t.G, c.B * t.B)
end

local function consider(inst: Instance)
	if not inst:IsA("SurfaceAppearance") then
		return
	end
	local part = inst.Parent
	if not part then
		return
	end
	local slab = part:GetAttribute("SkinMaterial") or part:GetAttribute("ToneSlab")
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
	local tint = part:GetAttribute("ToneTint")
	local entry = {
		brightEnd = brightEnd,
		tint = if typeof(tint) == "Color3" then tint else Color3.new(1, 1, 1),
	}
	tracked[inst] = entry
	shade(inst, entry)
end

local function reshade()
	for look, entry in tracked do
		if look.Parent then
			shade(look, entry)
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
