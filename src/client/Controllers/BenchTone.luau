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
-- while its even light is on over the painted bake (not under the live
-- light). Over the bake of the highest graphics' light it sets BenchScale
-- instead: every look on the bench dims by that same share, so they show
-- as bright as the sun and sky light them at the highest graphics, and so
-- do the bench's stone stack and offcut (Server.Systems.Stations), by
-- their Color.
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
BenchTone.SCALE_ATTRIBUTE = "BenchScale"

-- each look worn in the world, how bright its paint is, and its material's
-- drift of colour. Held strongly: Roblox can collect an Instance's Lua
-- handle while the Instance is still in the world, so a weak key dropped
-- looks still on the bench, and those worn before the courtyard's light
-- came were never dimmed (Studio's status line read "0 looks"). Looks that
-- leave the world are let go every few seconds (prune) and on reshade.
type Entry = { brightEnd: number, shift: MaterialLive.Shift?, phase: number }
local tracked: { [SurfaceAppearance]: Entry } = {}
local PRUNE_EVERY = 5
-- the looks whose colour drifts
local shifting: { [SurfaceAppearance]: Entry } = {}
local SHIFT_RATE = 20
-- the bench's own parts (and their bevels, "Trim"), each with its colour
-- as the server gave it (held strongly: a weak key could drop a part still
-- in the world, which would then keep its dimmed colour; reshade lets go
-- of parts that have left it)
local BENCH_PARTS = { BenchTop = true, BenchBase = true, Offcut = true }
local plain: { [BasePart]: Color3 } = {}

local function gain(): number
	local value = Lighting:GetAttribute(BenchTone.GAIN_ATTRIBUTE)
	return if type(value) == "number" then value else 1
end

-- what every look is dimmed by on top (linear light)
local function scale(): number
	local value = Lighting:GetAttribute(BenchTone.SCALE_ATTRIBUTE)
	return if type(value) == "number" then math.clamp(value, 0, 1) else 1
end

local function benchPart(part: BasePart): boolean
	if BENCH_PARTS[part.Name] then
		return true
	end
	local parent = part.Parent
	return part.Name == "Trim" and parent ~= nil and BENCH_PARTS[parent.Name] == true
end

local function dimPlain(part: BasePart, base: Color3)
	local k = Tone.color(scale()).R
	part.Color = Color3.new(base.R * k, base.G * k, base.B * k)
end

local function shade(look: SurfaceAppearance, entry: Entry)
	local c = Tone.color(Tone.dim(gain(), entry.brightEnd) * scale())
	local r, g, b = 1, 1, 1
	local shift = entry.shift
	if shift then
		r, g, b = MaterialLive.tint(shift, os.clock(), entry.phase)
	end
	look.Color = Color3.new(c.R * r, c.G * g, c.B * b)
end

local function consider(inst: Instance)
	if inst:IsA("BasePart") then
		if not plain[inst] and benchPart(inst) then
			plain[inst] = inst.Color
			if scale() < 1 then
				dimPlain(inst, inst.Color)
			end
		end
		return
	end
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

-- Whether a look is still worn in the world.
local function inWorld(look: SurfaceAppearance): boolean
	return look.Parent ~= nil and look:IsDescendantOf(Workspace)
end

-- Lets go of the looks and parts that have left the world.
local function prune()
	for look in tracked do
		if not inWorld(look) then
			tracked[look] = nil
			shifting[look] = nil
		end
	end
	for part in plain do
		if not part:IsDescendantOf(Workspace) then
			plain[part] = nil
		end
	end
end

local function reshade()
	for look, entry in tracked do
		if inWorld(look) then
			shade(look, entry)
		else
			tracked[look] = nil
			shifting[look] = nil
		end
	end
	for part, base in plain do
		if part.Parent then
			dimPlain(part, base)
		else
			plain[part] = nil
		end
	end
end

-- How many looks in the world it is dimming now (Studio's status line,
-- Client.Controllers.CourtyardMesh).
function BenchTone.count(): number
	local n = 0
	for look in tracked do
		if inWorld(look) then
			n += 1
		end
	end
	return n
end

function BenchTone.start()
	Workspace.DescendantAdded:Connect(consider)
	for _, inst in Workspace:GetDescendants() do
		consider(inst)
	end
	Lighting:GetAttributeChangedSignal(BenchTone.GAIN_ATTRIBUTE):Connect(reshade)
	Lighting:GetAttributeChangedSignal(BenchTone.SCALE_ATTRIBUTE):Connect(reshade)
	local acc = 0
	local sincePrune = 0
	RunService.Heartbeat:Connect(function(dt: number)
		acc += dt
		sincePrune += dt
		if acc >= 1 / SHIFT_RATE then
			acc = 0
			drift()
		end
		if sincePrune >= PRUNE_EVERY then
			sincePrune = 0
			prune()
		end
	end)
end

return BenchTone
