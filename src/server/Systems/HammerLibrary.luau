--!strict
-- Loads the Creator Store hammer models (see Shared.HammerAssets), keeps only
-- their geometry, finds the head, the striking face and the grip from their
-- shape, and publishes each one in hammer space to
-- ReplicatedStorage.HammerModels for the clients to draw.
--
-- How a model is read: it is set out far above the workshop, and the box
-- that fits it most tightly gives three axes. The longest is the handle, the
-- next runs through the head from face to back, the last is the head's
-- thickness. Rays cast across the model at stations down the handle find
-- where it is wide (the head) and where it is narrow (the handle); the
-- striking face is the taller end of the head. Where the shape can't tell
-- (a model whose collision is only a box), a Tool's grip and then the
-- asset's hints decide. A model that can't be loaded or read is skipped and
-- its hammer keeps its built-in design.

local AssetService = game:GetService("AssetService")
local InsertService = game:GetService("InsertService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local HammerAssets = require(Shared.HammerAssets)

type Asset = HammerAssets.Asset

-- One axis of the model's box: `dir` is a unit vector through the world
-- origin, `lo`/`hi` the box's extent along it (as dot products with dir).
type Axis = { dir: Vector3, lo: number, hi: number }

-- Where the head, face and grip turned out to be.
type Fit = {
	frame: CFrame, -- hammer space -> world, before scaling
	scale: number,
	faceOffset: number,
	backOffset: number,
	halfWidth: number,
	halfHeight: number,
	handleRadius: number,
	gripEnd: number,
	how: string,
}

local PROBE_AT = Vector3.new(0, 4000, 0) -- well out of sight of the benches
local PROBE_SPACING = 120
local MAX_PARTS = 200
local STATIONS = 28 -- width samples down the handle axis
local MAX_EMIT_RATE = 40
local SIGNS = { -1, 1 }

-- Instances worth keeping: geometry, its looks, and particle effects.
-- Scripts, sounds, lights, GUIs, joints, prompts and the rest go.
local KEEP = {
	"BasePart",
	"DataModelMesh",
	"SurfaceAppearance",
	"Decal",
	"Attachment",
	"ParticleEmitter",
	"Beam",
	"Trail",
}
local EFFECTS = { "ParticleEmitter", "Beam", "Trail" }

local HammerLibrary = {}

local folder: Folder? = nil

local function isAny(inst: Instance, classes: { string }): boolean
	for _, className in classes do
		if inst:IsA(className) then
			return true
		end
	end
	return false
end

local function median(values: { number }): number?
	if #values == 0 then
		return nil
	end
	table.sort(values)
	return values[math.floor((#values + 1) / 2)]
end

---------------------------------------------------------------------------
-- Loading and cleaning
---------------------------------------------------------------------------
-- Free Creator Store models load with AssetService once "Allow Loading Third
-- Party Assets" is on; InsertService covers models the place owner owns.
-- Either way they arrive sandboxed, and their scripts are removed anyway.
local function fetch(id: number): Instance?
	local ok, result = pcall(function()
		return (AssetService :: any):LoadAssetAsync(id)
	end)
	if ok and typeof(result) == "Instance" then
		return result
	end
	local insertOk, inserted = pcall(function()
		return InsertService:LoadAsset(id)
	end)
	if insertOk and typeof(inserted) == "Instance" then
		return inserted
	end
	warn(`[HammerLibrary] couldn't load asset {id}: {result} / {inserted}`)
	return nil
end

-- A part drawn by a SpecialMesh file mesh becomes a MeshPart of the mesh's
-- true size, so its box and collision match what you see. Roblox only allows
-- this for meshes it lets the place use; otherwise the part stays as it is.
local function meshPartFrom(part: BasePart, mesh: SpecialMesh): BasePart
	if mesh.MeshType ~= Enum.MeshType.FileMesh or mesh.MeshId == "" then
		return part
	end
	local ok, made = pcall(function()
		return (AssetService :: any):CreateMeshPartAsync(
			mesh.MeshId,
			{ CollisionFidelity = Enum.CollisionFidelity.Default }
		)
	end)
	if not ok or typeof(made) ~= "Instance" or not made:IsA("MeshPart") then
		return part
	end
	local meshPart = made :: MeshPart
	meshPart.Size = meshPart.MeshSize * mesh.Scale
	meshPart.CFrame = part.CFrame * CFrame.new(mesh.Offset)
	meshPart.TextureID = mesh.TextureId
	meshPart.Color = part.Color
	meshPart.Material = part.Material
	meshPart.Transparency = part.Transparency
	meshPart.Reflectance = part.Reflectance
	meshPart.CastShadow = part.CastShadow
	meshPart.Name = part.Name
	for _, child in part:GetChildren() do
		if child == mesh then
			continue
		end
		if child:IsA("Attachment") then
			child.CFrame = CFrame.new(-mesh.Offset) * child.CFrame
		end
		child.Parent = meshPart
	end
	meshPart.Parent = part.Parent
	part:Destroy()
	return meshPart
end

-- Moves every part of `root` into a fresh model and throws the rest away.
-- Returns the model, its visible parts, and where a Tool's grip was (the
-- hand holds the handle there, so the head is at the other end).
local function strip(root: Instance): (Model, { BasePart }, Vector3?)
	local model = Instance.new("Model")
	local all = root:GetDescendants()
	table.insert(all, root)
	local grip: Vector3? = nil
	local parts: { BasePart } = {}
	for _, inst in all do
		if inst:IsA("Tool") then
			local handle = inst:FindFirstChild("Handle")
			if not grip and handle and handle:IsA("BasePart") then
				grip = (handle.CFrame * inst.Grip).Position
			end
		elseif inst:IsA("BasePart") then
			table.insert(parts, inst)
		end
	end
	for _, part in parts do
		part.Parent = model
	end
	for _, inst in model:GetDescendants() do
		if inst.Parent and not isAny(inst, KEEP) then
			inst:Destroy()
		end
	end

	local visible: { BasePart } = {}
	for _, child in model:GetChildren() do
		if not child:IsA("BasePart") then
			continue
		end
		local part = child :: BasePart
		local mesh = part:FindFirstChildWhichIsA("SpecialMesh") :: SpecialMesh?
		if mesh then
			part = meshPartFrom(part, mesh)
		end
		part.Anchored = true
		part.CanCollide = false
		part.CanTouch = false
		part.CanQuery = true
		part.Locked = true
		local hasEffects = false
		for _, inst in part:GetDescendants() do
			if isAny(inst, EFFECTS) then
				hasEffects = true
				if inst:IsA("ParticleEmitter") then
					inst.Rate = math.min(inst.Rate, MAX_EMIT_RATE)
				end
			end
		end
		if part.Transparency < 0.95 then
			table.insert(visible, part)
		elseif hasEffects then
			-- an invisible carrier for the model's own particles
			part:SetAttribute("Fx", true)
			part.CanQuery = false
		else
			part:Destroy()
		end
	end
	return model, visible, grip
end

---------------------------------------------------------------------------
-- Reading the shape
---------------------------------------------------------------------------
-- The rotation whose box fits the parts most tightly, and that box's
-- corners in its own axes. Tried: the biggest parts' own rotations, the
-- model's pivots, and the world's.
local function tightestBox(parts: { BasePart }, pivots: { CFrame }): (CFrame, Vector3, Vector3)
	local corners: { Vector3 } = {}
	for _, part in parts do
		local half = part.Size / 2
		for _, sx in SIGNS do
			for _, sy in SIGNS do
				for _, sz in SIGNS do
					table.insert(
						corners,
						part.CFrame:PointToWorldSpace(
							Vector3.new(sx * half.X, sy * half.Y, sz * half.Z)
						)
					)
				end
			end
		end
	end
	local bySize = table.clone(parts)
	table.sort(bySize, function(a: BasePart, b: BasePart): boolean
		return a.Size.X * a.Size.Y * a.Size.Z > b.Size.X * b.Size.Y * b.Size.Z
	end)
	local candidates: { CFrame } = {}
	for i = 1, math.min(6, #bySize) do
		table.insert(candidates, bySize[i].CFrame.Rotation)
	end
	for _, pivot in pivots do
		table.insert(candidates, pivot.Rotation)
	end
	table.insert(candidates, CFrame.identity)

	local best, bestMin, bestMax, bestVolume =
		CFrame.identity, Vector3.zero, Vector3.zero, math.huge
	for _, rotation in candidates do
		local minV = Vector3.one * math.huge
		local maxV = -minV
		for _, corner in corners do
			local p = rotation:VectorToObjectSpace(corner)
			minV = minV:Min(p)
			maxV = maxV:Max(p)
		end
		local size = maxV - minV
		local volume = size.X * size.Y * size.Z
		if volume < bestVolume * 0.98 then
			best, bestMin, bestMax, bestVolume = rotation, minV, maxV, volume
		end
	end
	return best, bestMin, bestMax
end

local function at(h: Axis, s: Axis, t: Axis, uh: number, us: number, ut: number): Vector3
	return h.dir * uh + s.dir * us + t.dir * ut
end

-- Where a line through `through`, running along `axis`, first meets the
-- model from each side, as coordinates along the axis; nil if it misses.
local function span(through: Vector3, axis: Axis, params: RaycastParams): (number?, number?)
	local dir = axis.dir
	local base = through - dir * through:Dot(dir)
	local margin = 0.5 + (axis.hi - axis.lo) * 0.1
	local length = axis.hi - axis.lo + 2 * margin
	local fromLow = Workspace:Raycast(base + dir * (axis.lo - margin), dir * length, params)
	local fromHigh = Workspace:Raycast(base + dir * (axis.hi + margin), -dir * length, params)
	if not fromLow or not fromHigh then
		return nil, nil
	end
	local a, b = fromLow.Position:Dot(dir), fromHigh.Position:Dot(dir)
	if b <= a then
		return nil, nil
	end
	return a, b
end

local function fit(parts: { BasePart }, pivots: { CFrame }, grip: Vector3?, asset: Asset): Fit?
	local rotation, minV, maxV = tightestBox(parts, pivots)
	local axes: { Axis } = {
		{ dir = rotation.XVector, lo = minV.X, hi = maxV.X },
		{ dir = rotation.YVector, lo = minV.Y, hi = maxV.Y },
		{ dir = rotation.ZVector, lo = minV.Z, hi = maxV.Z },
	}
	table.sort(axes, function(a: Axis, b: Axis): boolean
		return a.hi - a.lo > b.hi - b.lo
	end)
	local h, s, t = axes[1], axes[2], axes[3]
	local length = h.hi - h.lo
	local headSpan = s.hi - s.lo
	if length < 0.05 or headSpan < 0.01 then
		return nil
	end
	local cs, ct = (s.lo + s.hi) / 2, (t.lo + t.hi) / 2

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = parts

	-- How wide the model is (face to back) at each station down the handle.
	local step = length / STATIONS
	local stations: { number } = {}
	local widths: { number } = {}
	local mids: { [number]: number } = {}
	local widest = 0
	for i = 1, STATIONS do
		local u = h.lo + (i - 0.5) * step
		stations[i] = u
		local a, b = span(at(h, s, t, u, cs, ct), s, params)
		if a and b then
			widths[i] = b - a
			mids[i] = (a + b) / 2
			widest = math.max(widest, b - a)
		else
			widths[i] = 0
		end
	end

	-- Which end is the head: where the width is (by shape), away from a
	-- Tool's grip, the asset's hint, or the top.
	local mid = (h.lo + h.hi) / 2
	local headSign: number? = nil
	local how = ""
	if widest > 0 then
		local sum, weight = 0, 0
		for i, w in widths do
			sum += w * w * stations[i]
			weight += w * w
		end
		local centroid = sum / weight
		if math.abs(centroid - mid) > 0.06 * length then
			headSign = if centroid > mid then 1 else -1
			how = "head by shape"
		end
	end
	if not headSign and grip then
		local g = grip:Dot(h.dir) - mid
		if math.abs(g) > 0.15 * length then
			headSign = if g > 0 then -1 else 1
			how = "head by grip"
		end
	end
	if not headSign and asset.headUp ~= nil and math.abs(h.dir.Y) > 0.3 then
		local up = if h.dir.Y > 0 then 1 else -1
		headSign = if asset.headUp then up else -up
		how = "head by hint"
	end
	if not headSign then
		headSign = if h.dir.Y >= 0 then 1 else -1
		how = "head guessed"
	end
	local sign: number = headSign :: number
	if asset.flip then
		sign = -sign
	end
	local headEnd = if sign > 0 then h.hi else h.lo
	local gripEnd = if sign > 0 then h.lo else h.hi
	local function fromGrip(u: number): number
		return math.abs(u - gripEnd) / length
	end

	-- The head: the run of wide stations round the widest one at the head end.
	local best = 0
	local bestWidth = -1
	for i, w in widths do
		if fromGrip(stations[i]) > 0.5 and w > bestWidth then
			best, bestWidth = i, w
		end
	end
	local headCenter: number, headHeight: number
	local first, last = best, best
	if best > 0 and bestWidth > 0 then
		while first > 1 and widths[first - 1] >= 0.55 * bestWidth do
			first -= 1
		end
		while last < STATIONS and widths[last + 1] >= 0.55 * bestWidth do
			last += 1
		end
	end
	local runLength = (last - first + 1) * step
	if best > 0 and bestWidth > 0 and runLength <= 0.45 * length then
		headCenter = (stations[first] + stations[last]) / 2
		headHeight = runLength
	else
		-- no clear head in the profile: take it to be about as tall as it is thick
		headHeight = math.clamp(t.hi - t.lo, 0.08 * length, 0.35 * length)
		headCenter = headEnd - sign * headHeight / 2
		how ..= ", head height from thickness"
	end

	-- The handle: its line and thickness, from stations along the grip half.
	local lineS: { number } = {}
	local lineT: { number } = {}
	local radii: { number } = {}
	for i, u in stations do
		local f = fromGrip(u)
		local ms = mids[i]
		if f < 0.15 or f > 0.5 or not ms then
			continue
		end
		local a, b = span(at(h, s, t, u, ms, ct), t, params)
		table.insert(lineS, ms)
		if a and b then
			table.insert(lineT, (a + b) / 2)
			table.insert(radii, math.min(widths[i], b - a) / 2)
		end
	end
	local handleS = median(lineS) or cs
	local handleT = median(lineT) or ct
	local handleRadius = math.clamp(median(radii) or 0.05 * length, 0.01 * length, 0.12 * length)

	-- The striking face: the taller end of the head (a claw or a peen tapers),
	-- else the end nearer the handle (they reach further back than the face).
	local inset = 0.12 * headSpan
	local function tallness(us: number): number
		local a, b = span(at(h, s, t, headCenter, us, ct), h, params)
		return if a and b then b - a else 0
	end
	local low, high = tallness(s.lo + inset), tallness(s.hi - inset)
	local faceSign: number
	if math.max(low, high) > 0 and math.abs(low - high) > 0.2 * math.max(low, high) then
		faceSign = if high > low then 1 else -1
		how ..= ", face by height"
	elseif math.abs((s.hi - handleS) - (handleS - s.lo)) > 0.1 * headSpan then
		faceSign = if s.hi - handleS < handleS - s.lo then 1 else -1
		how ..= ", face by reach"
	else
		faceSign = -1
		how ..= ", face either side"
	end
	if asset.flipFace then
		faceSign = -faceSign
	end
	local faceEnd = if faceSign > 0 then s.hi else s.lo
	local backEnd = if faceSign > 0 then s.lo else s.hi
	local faceOffset = math.max(math.abs(faceEnd - handleS), 0.15 * headSpan)
	local backOffset = math.max(math.abs(backEnd - handleS), 0.15 * headSpan)
	local ta, tb = span(at(h, s, t, headCenter, handleS, ct), t, params)
	local halfWidth = if ta and tb then (tb - ta) / 2 else (t.hi - t.lo) / 2

	local gripLength = math.abs(headCenter - gripEnd)
	if gripLength < 0.02 then
		return nil
	end
	local scale = HammerAssets.GRIP_END / gripLength
	if (faceOffset + backOffset) * scale > HammerAssets.MAX_HEAD then
		scale = HammerAssets.MAX_HEAD / (faceOffset + backOffset)
	end

	-- Hammer space: X from the face to the back, Z down the handle to the grip.
	local x = s.dir * -faceSign
	local z = h.dir * -sign
	local frame = CFrame.fromMatrix(at(h, s, t, headCenter, handleS, handleT), x, z:Cross(x), z)
	return {
		frame = frame,
		scale = scale,
		faceOffset = faceOffset,
		backOffset = backOffset,
		halfWidth = halfWidth,
		halfHeight = headHeight / 2,
		handleRadius = handleRadius,
		gripEnd = gripLength,
		how = how,
	}
end

---------------------------------------------------------------------------
-- Publishing
---------------------------------------------------------------------------
local function publish(templateId: string, asset: Asset, slot: number)
	local root = fetch(asset.id)
	if not root then
		return
	end
	local pivots: { CFrame } = {}
	if root:IsA("PVInstance") then
		table.insert(pivots, root:GetPivot())
	end
	for _, inst in root:GetChildren() do
		if inst:IsA("PVInstance") then
			table.insert(pivots, inst:GetPivot())
		end
	end
	local model, parts, grip = strip(root)
	root:Destroy()
	if #parts == 0 or #parts > MAX_PARTS then
		warn(`[HammerLibrary] {templateId}: asset {asset.id} has {#parts} visible parts; skipped`)
		model:Destroy()
		return
	end

	-- Set it out far above the workshop for the rays to measure.
	local boxCFrame = model:GetBoundingBox()
	local offset = PROBE_AT + Vector3.new(slot * PROBE_SPACING, 0, 0) - boxCFrame.Position
	for _, part in model:GetChildren() do
		if part:IsA("BasePart") then
			part.CFrame += offset
		end
	end
	if grip then
		grip += offset
	end
	for i, pivot in pivots do
		pivots[i] = pivot + offset
	end
	model.Parent = Workspace
	RunService.Heartbeat:Wait()
	local ok, result = pcall(fit, parts, pivots, grip, asset)
	model.Parent = nil
	if not ok or not result then
		warn(`[HammerLibrary] {templateId}: couldn't read asset {asset.id}: {result}`)
		model:Destroy()
		return
	end
	local found = result :: Fit

	-- Into hammer space, then to size.
	for _, part in model:GetChildren() do
		if part:IsA("BasePart") then
			part.CFrame = found.frame:ToObjectSpace(part.CFrame)
			part.CanQuery = false
			part.Massless = true
		end
	end
	model.WorldPivot = CFrame.identity
	local scaled, scaleError = pcall(function()
		model:ScaleTo(found.scale)
	end)
	if not scaled then
		warn(`[HammerLibrary] {templateId}: couldn't scale asset {asset.id}: {scaleError}`)
		model:Destroy()
		return
	end

	local k = found.scale
	model.Name = templateId
	model:SetAttribute("FaceOffset", found.faceOffset * k)
	model:SetAttribute("BackOffset", found.backOffset * k)
	model:SetAttribute("HalfWidth", found.halfWidth * k)
	model:SetAttribute("HalfHeight", found.halfHeight * k)
	model:SetAttribute("HandleRadius", found.handleRadius * k)
	model:SetAttribute("GripEnd", found.gripEnd * k)
	local partTotal = 0
	for _, inst in model:GetDescendants() do
		if inst:IsA("BasePart") then
			partTotal += 1
		end
	end
	model:SetAttribute("PartCount", partTotal)
	model:SetAttribute("AssetId", asset.id)
	model:SetAttribute("Creator", asset.creator)
	model.Parent = folder
	print(
		`[HammerLibrary] {templateId}: asset {asset.id} ({#parts} parts) {found.how}, scale {math.floor(
			k * 1000 + 0.5
		) / 1000}`
	)
end

function HammerLibrary.init()
	local existing = ReplicatedStorage:FindFirstChild(HammerAssets.FOLDER)
	if existing and existing:IsA("Folder") then
		folder = existing
	else
		local made = Instance.new("Folder")
		made.Name = HammerAssets.FOLDER
		made.Parent = ReplicatedStorage
		folder = made
	end
end

function HammerLibrary.start()
	-- Switched off: load nothing, so every hammer keeps its built-in design.
	if not HammerAssets.ENABLED then
		return
	end
	local slot = 0
	for _, template in Config.HAMMERS do
		local asset = HammerAssets.BY_TEMPLATE[template.id]
		if asset then
			slot += 1
			task.spawn(publish, template.id, asset, slot)
		end
	end
end

return HammerLibrary
