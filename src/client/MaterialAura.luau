--!strict
-- A material's own small effects (Shared.MaterialFx) as ParticleEmitters:
-- round a slab on the bench, and on the head, handle and socket of a built
-- hammer. Particles don't show in ViewportFrames, so menu previews get none.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local MaterialFx = require(Shared.MaterialFx)
local TextureIds = require(Shared.TextureIds)

local MaterialAura = {}

-- no layers at all while the effects are switched off (MaterialFx.ON)
local NONE: { MaterialFx.Layer } = {}
local function layersOf(materialId: string): { MaterialFx.Layer }
	return if MaterialFx.ON then MaterialFx.layers(materialId) else NONE
end

-- the longest any layer's particles live, so a retired aura's last
-- particles can finish before it goes
local LONGEST = 6

export type Aura = {
	emitters: { ParticleEmitter },
	fields: { BasePart }, -- the slab's invisible emission boxes (none on a hammer)
}

local function sequence(curve: MaterialFx.Curve, k: number): NumberSequence
	local points = {}
	for _, p in curve do
		table.insert(points, NumberSequenceKeypoint.new(p[1], p[2] * k))
	end
	return NumberSequence.new(points)
end

local function emitter(
	preset: MaterialFx.Preset,
	layer: MaterialFx.Layer,
	size: number,
	rate: number
)
	local e = Instance.new("ParticleEmitter")
	e.Name = `MaterialFx_{layer.kind}`
	e.Texture = TextureIds[preset.texture] or ""
	local a = Color3.fromHex(layer.color)
	local b = if layer.color2 then Color3.fromHex(layer.color2) else a
	e.Color = ColorSequence.new(a, b)
	e.LightEmission = preset.light
	e.LightInfluence = 1 - preset.light
	e.Orientation = Enum.ParticleOrientation.FacingCamera
	e.Size = sequence(preset.size, size)
	e.Transparency = sequence(preset.transparency, 1)
	e.Lifetime = NumberRange.new(preset.lifetime[1], preset.lifetime[2])
	e.Rate = preset.rate * (layer.rate or 1) * rate
	e.Speed = NumberRange.new(preset.speed[1] * size, preset.speed[2] * size)
	e.SpreadAngle = Vector2.new(preset.spread, preset.spread)
	e.Acceleration = Vector3.new(preset.accel[1], preset.accel[2], preset.accel[3]) * size
	e.Drag = preset.drag
	e.Rotation = NumberRange.new(preset.rotation[1], preset.rotation[2])
	e.RotSpeed = NumberRange.new(preset.spin[1], preset.spin[2])
	e.LockedToPart = preset.locked == true
	e.EmissionDirection = Enum.NormalId.Top
	e.Shape = Enum.ParticleEmitterShape.Box
	return e
end

-- Effects on one part of a built hammer (head, handle or socket), sized to
-- the part. They leave from all over it, so it doesn't matter which way the
-- part's own axes point; rising kinds rise in the world.
function MaterialAura.onPart(part: BasePart, materialId: string): { ParticleEmitter }
	local out = {}
	local layers = layersOf(materialId)
	if #layers == 0 then
		return out
	end
	local size, rate = MaterialFx.scale(part.Size.X, part.Size.Y, part.Size.Z)
	for _, layer in layers do
		local preset = MaterialFx.KINDS[layer.kind]
		local e = emitter(preset, layer, size, rate)
		e.ShapeStyle = if preset.field == "around"
			then Enum.ParticleEmitterShapeStyle.Volume
			else Enum.ParticleEmitterShapeStyle.Surface
		e.SpreadAngle = Vector2.new(180, 180)
		e.Parent = part
		table.insert(out, e)
	end
	return out
end

local function field(name: string, size: Vector3, cf: CFrame, parent: Instance): BasePart
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cf
	p.Transparency = 1
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Parent = parent
	return p
end

-- Effects round a slab lying on the bench: invisible boxes over its top,
-- round it and on its skin, placed from the block, carry the emitters.
-- `parent` must be in the Workspace.
function MaterialAura.onSlab(block: BasePart, materialId: string, parent: Instance): Aura
	local aura: Aura = { emitters = {}, fields = {} }
	local layers = layersOf(materialId)
	if #layers == 0 then
		return aura
	end
	local sz = block.Size
	local size, rate = MaterialFx.scale(sz.X, sz.Y, sz.Z)
	local fields: { [MaterialFx.Field]: BasePart } = {}
	local function fieldFor(kind: MaterialFx.Field): BasePart
		local found = fields[kind]
		if found then
			return found
		end
		local made: BasePart
		if kind == "top" then
			-- a thin sheet over the top, a little in from its edges
			made = field(
				"AuraTop",
				Vector3.new(sz.X * 0.94, 0.04, sz.Z * 0.94),
				block.CFrame * CFrame.new(0, sz.Y / 2 + 0.02, 0),
				parent
			)
		elseif kind == "around" then
			made = field(
				"AuraAround",
				sz + Vector3.new(0.6, 0.8, 0.6),
				block.CFrame * CFrame.new(0, 0.3, 0),
				parent
			)
		else
			made = field("AuraSkin", sz * 1.01, block.CFrame, parent)
		end
		fields[kind] = made
		table.insert(aura.fields, made)
		return made
	end
	for _, layer in layers do
		local preset = MaterialFx.KINDS[layer.kind]
		local e = emitter(preset, layer, size, rate)
		e.ShapeStyle = if preset.field == "skin"
			then Enum.ParticleEmitterShapeStyle.Surface
			else Enum.ParticleEmitterShapeStyle.Volume
		e.Parent = fieldFor(preset.field)
		table.insert(aura.emitters, e)
	end
	return aura
end

function MaterialAura.setEnabled(aura: Aura?, enabled: boolean)
	if not aura then
		return
	end
	for _, e in aura.emitters do
		e.Enabled = enabled
	end
end

-- Stops an aura and takes it away once its last particles have gone.
function MaterialAura.retire(aura: Aura?)
	if not aura then
		return
	end
	MaterialAura.setEnabled(aura, false)
	local fields = aura.fields
	task.delay(LONGEST, function()
		for _, p in fields do
			p:Destroy()
		end
	end)
end

return MaterialAura
