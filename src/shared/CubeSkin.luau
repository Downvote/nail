--!strict
-- The cube the menus show each material as (tools/slabs/cube.py): one
-- MeshPart named Cube in the block's model (Shared.SlabAsset), which the
-- server loads with the block's meshes into ReplicatedStorage[SlabSkin.MESHES]
-- (Server.Systems.SlabMeshes), sized and turned to put its corners where
-- they were exported. Each material's cube maps (tools/slabs/cubepaint.py)
-- are a SurfaceAppearance Rojo builds into ReplicatedStorage[CubeSkin.LOOKS].
-- Until the mesh is there (or if it never loads), `make` gives nil and the
-- menus build a plain cube (Client.Forge).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(script.Parent.Config)
local CubeAsset = require(script.Parent.CubeAsset)
local SlabAsset = require(script.Parent.SlabAsset)
local SlabSkin = require(script.Parent.SlabSkin)

local CubeSkin = {}

CubeSkin.NAME = "Cube"
CubeSkin.LOOKS = "CubeLooks"

local spec: SlabAsset.Part? = nil
for _, part in SlabAsset.parts do
	if part.name == CubeSkin.NAME then
		spec = part
	end
end

local function baseId(id: string): string
	return string.match(id, "^([^+]+)") or id
end

local function absolute(v: Vector3): Vector3
	return Vector3.new(math.abs(v.X), math.abs(v.Y), math.abs(v.Z))
end

-- The fitted cube mesh, or nil while (or if) the meshes aren't loaded.
function CubeSkin.template(): MeshPart?
	local folder = ReplicatedStorage:FindFirstChild(SlabSkin.MESHES)
	local part = folder and folder:FindFirstChild(CubeSkin.NAME)
	return if part and part:IsA("MeshPart") then part else nil
end

-- The SurfaceAppearance painted for a material's cube (endless levels
-- share their base's), or nil.
function CubeSkin.look(materialId: string): SurfaceAppearance?
	local folder = ReplicatedStorage:FindFirstChild(CubeSkin.LOOKS)
	local look = folder and folder:FindFirstChild(baseId(materialId))
	return if look and look:IsA("SurfaceAppearance") then look else nil
end

-- Whether a material has a painted cube to wear.
function CubeSkin.painted(materialId: string): boolean
	local id = baseId(materialId)
	return CubeSkin.look(id) ~= nil or CubeAsset.colorMaps[id] ~= nil
end

-- Where the cube sits and how big it is for a cube `side` studs across: the
-- part's frame from the cube's centre, and its size. `turn` is the rotation
-- the import left the mesh's corners in (the template's).
function CubeSkin.place(turn: CFrame, side: number): (CFrame, Vector3)
	local lo, hi = -Vector3.one * side / 2, Vector3.one * side / 2
	if spec then
		local k = side / (spec.max.X - spec.min.X)
		lo, hi = spec.min * k, spec.max * k
	end
	return CFrame.new((lo + hi) / 2) * turn.Rotation, absolute(turn:VectorToObjectSpace(hi - lo))
end

-- A new MeshPart of the cube in `materialId`'s paint, `side` studs across,
-- anchored and out of the way of physics and queries, and its frame from
-- the cube's centre; nil when the mesh isn't loaded or the material has no
-- painted cube.
function CubeSkin.make(materialId: string, side: number): (MeshPart?, CFrame)
	local template = CubeSkin.template()
	if not template or not CubeSkin.painted(materialId) then
		return nil, CFrame.identity
	end
	local part = template:Clone()
	local offset, size = CubeSkin.place(template.CFrame, side)
	part.Size = size
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Material = Enum.Material.SmoothPlastic
	local look = CubeSkin.look(materialId)
	-- while its look loads the part shows bare: its material's colour then
	local material = Config.MATERIAL_BY_ID[baseId(materialId)]
	part.Color = if look and material then Color3.fromHex(material.color) else Color3.new(1, 1, 1)
	if look then
		look:Clone().Parent = part
		part.TextureID = ""
	else
		part.TextureID = CubeAsset.colorMaps[baseId(materialId)] or ""
	end
	part:SetAttribute("SkinMaterial", baseId(materialId))
	return part, offset
end

return CubeSkin
