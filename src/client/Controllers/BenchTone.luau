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
-- StationRenderer); the bench's wooden tray has a ToneTray one
-- (Server.Systems.BenchTray, its bright end in Shared.TrayAsset).
-- Client.Controllers.CourtyardMesh sets Lighting's BenchGain attribute
-- while its even light is on (not under the live light).
-- Menus draw in their own light (ViewportFrames, not the Workspace) and are
-- left as they are; so are bosses.
--
-- A material whose colour drifts (Shared.MaterialLive: opal, aurora,
-- nebula...) has the drift on top as well, moved 20 times a second.

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local MaterialLive = require(ReplicatedStorage.Shared.MaterialLive)
local TrayAsset = require(ReplicatedStorage.Shared.TrayAsset)
local Tone = require(ReplicatedStorage.Shared.Logic.Tone)

local BenchTone = {}

BenchTone.GAIN_ATTRIBUTE = "BenchGain"

-- each look worn in the world, how bright its paint is, and its material's
-- drift of colour
type Entry = { brightEnd: number, shift: MaterialLive.Shift?, phase: number }
local tracked: { [SurfaceAppearance]: Entry } = setmetatable({} :: any, { __mode = "k" })
-- the looks whose colour drifts
local shifting: { [SurfaceAppearance]: Entry } = {}
local SHIFT_RATE = 20

local function gain(): number
	local value = Lighting:GetAttribute(BenchTone.GAIN_ATTRIBUTE)
	return if type(value) == "number" then value else 1
end

local function shade(look: SurfaceAppearance, entry: Entry)
	local c = Tone.color(Tone.dim(gain(), entry.brightEnd))
	local r, g, b = 1, 1, 1
	local shift = entry.shift
	if shift then
		r, g, b = MaterialLive.tint(shift, os.clock(), entry.phase)
	end
	look.Color = Color3.new(c.R * r, c.G * g, c.B * b)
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
	local live: MaterialLive.Live? = nil
	if type(slab) == "string" then
		brightEnd = Tone.brightEnd("slab", slab)
		live = MaterialLive.get(slab)
	elseif type(hammer) == "string" then
		brightEnd = Tone.brightEnd("hammer", hammer)
	elseif part:GetAttribute("ToneNail") == true then
		brightEnd = Tone.brightEnd("nail", "nail")
	elseif part:GetAttribute("ToneTray") == true then
		brightEnd = TrayAsset.brightEnd
	else
		return
	end
	local entry: Entry = {
		brightEnd = brightEnd,
		shift = live and live.shift,
		phase = if type(slab) == "string" then MaterialLive.phase(slab) else 0,
	}
	tracked[inst] = entry
	if entry.shift then
		shifting[inst] = entry
	end
	shade(inst, entry)
end

-- the drifting colours, moved on
local function drift()
	for look, entry in shifting do
		if look.Parent then
			shade(look, entry)
		else
			shifting[look] = nil
		end
	end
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
	local acc = 0
	RunService.Heartbeat:Connect(function(dt: number)
		acc += dt
		if acc >= 1 / SHIFT_RATE then
			acc = 0
			drift()
		end
	end)
end

return BenchTone
