--!strict
-- The block the nail goes into, worn as painted meshes: the whole block
-- (Block) and the two halves it splits into (BlockLeft, BlockRight), all on
-- one UV layout, in each material's painted maps (Shared.SlabAsset). The
-- server loads the uploaded meshes into ReplicatedStorage[SlabSkin.MESHES]
-- (Server.Systems.SlabMeshes), each part sized and turned to put its
-- corners where they were exported round the whole block's centre; the
-- materials' SurfaceAppearances are built by Rojo into
-- ReplicatedStorage[SlabSkin.LOOKS]. Until the meshes are there (or if they
-- never load), `make` gives nil and callers keep the part-built block.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(script.Parent.Config)
local SlabAsset = require(script.Parent.SlabAsset)

export type Kind = "Block" | "BlockLeft" | "BlockRight"

local SlabSkin = {}

SlabSkin.MESHES = "SlabMeshes"
SlabSkin.LOOKS = "SlabLooks"
-- The basic hammer's own looks (tools/slabs/wornhammer.py), for materials
-- whose hammer is zoomed out further than their slab and worn at its own
-- edges; worn on the hammer's worn meshes (WornHead, WornCup, ...), which
-- come with the others in SlabSkin.MESHES.
SlabSkin.PART_LOOKS = "PartLooks"
-- The MeshPart a server block wears, inside it.
SlabSkin.SKIN = "Skin"
-- ReplicatedStorage's attribute saying why the server couldn't load the
-- meshes (Server.Systems.SlabMeshes): set, they are never coming.
SlabSkin.MESHES_ERROR = "SlabMeshesError"

local specs: { [string]: SlabAsset.Part } = {}
for _, part in SlabAsset.parts do
	specs[part.name] = part
end

local function baseId(id: string): string
	return string.match(id, "^([^+]+)") or id
end

local function absolute(v: Vector3): Vector3
	return Vector3.new(math.abs(v.X), math.abs(v.Y), math.abs(v.Z))
end

-- The fitted mesh of `kind`, or nil while (or if) the meshes aren't loaded.
function SlabSkin.template(kind: Kind): MeshPart?
	local folder = ReplicatedStorage:FindFirstChild(SlabSkin.MESHES)
	local part = folder and folder:FindFirstChild(kind)
	return if part and part:IsA("MeshPart") then part else nil
end

-- The SurfaceAppearance painted for a material (endless levels share
-- their base's), or nil.
function SlabSkin.look(materialId: string): SurfaceAppearance?
	local folder = ReplicatedStorage:FindFirstChild(SlabSkin.LOOKS)
	local look = folder and folder:FindFirstChild(baseId(materialId))
	return if look and look:IsA("SurfaceAppearance") then look else nil
end

-- The basic hammer's own look for a material, or nil if its hammer wears
-- its slab look.
function SlabSkin.partLook(materialId: string): SurfaceAppearance?
	local folder = ReplicatedStorage:FindFirstChild(SlabSkin.PART_LOOKS)
	local look = folder and folder:FindFirstChild(baseId(materialId))
	return if look and look:IsA("SurfaceAppearance") then look else nil
end

-- A material's slab length as a share of the block's: shorter for a slab
-- painted from its Meshy slab, which keeps that slab's proportions (its
-- depth the block's; tools/slabs/meshy_looks.py), 1 for the rest. Endless
-- levels share their base's.
function SlabSkin.length(materialId: string): number
	return SlabAsset.lengths[baseId(materialId)] or 1
end

-- A whole block of `size` as `materialId`'s slab: as long as its own
-- (SlabSkin.length), round the same middle, as deep and as high.
function SlabSkin.sized(materialId: string, size: Vector3): Vector3
	return Vector3.new(size.X * SlabSkin.length(materialId), size.Y, size.Z)
end

-- Whether a material has a painted slab to wear.
function SlabSkin.painted(materialId: string): boolean
	local id = baseId(materialId)
	return SlabSkin.look(id) ~= nil or SlabAsset.colorMaps[id] ~= nil
end

-- Whether blocks can be worn as meshes yet, in a material.
function SlabSkin.ready(materialId: string): boolean
	return SlabSkin.template("Block") ~= nil
		and SlabSkin.template("BlockLeft") ~= nil
		and SlabSkin.template("BlockRight") ~= nil
		and SlabSkin.painted(materialId)
end

-- Where a mesh of `kind` sits and how big it is, for a whole block of
-- `size` (the meshes were made for SlabAsset.size; they stretch to fit):
-- the part's frame from the whole block's centre, and its size. `turn` is
-- the rotation the import left the mesh's corners in (the template's).
function SlabSkin.place(kind: Kind, turn: CFrame, size: Vector3): (CFrame, Vector3)
	local spec = specs[kind]
	local k = size / SlabAsset.size
	local lo, hi = spec.min * k, spec.max * k
	return CFrame.new((lo + hi) / 2) * turn.Rotation, absolute(turn:VectorToObjectSpace(hi - lo))
end

-- A new MeshPart of `kind` in `materialId`'s paint, for a whole block of
-- `size`, anchored and out of the way of physics and queries, and its frame
-- from the whole block's centre; nil when the meshes aren't loaded or the
-- material has no paint.
function SlabSkin.make(kind: Kind, materialId: string, size: Vector3): (MeshPart?, CFrame)
	local template = SlabSkin.template(kind)
	if not template or not SlabSkin.painted(materialId) then
		return nil, CFrame.identity
	end
	local part = template:Clone()
	local offset, partSize = SlabSkin.place(kind, template.CFrame, size)
	part.Size = partSize
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Material = Enum.Material.SmoothPlastic
	local look = SlabSkin.look(materialId)
	-- while its look loads the part shows bare: its material's colour then,
	-- not white (the look's colour map covers it once in)
	local material = Config.MATERIAL_BY_ID[baseId(materialId)]
	part.Color = if look and material then Color3.fromHex(material.color) else Color3.new(1, 1, 1)
	if look then
		look:Clone().Parent = part
		part.TextureID = ""
	else
		-- no SurfaceAppearance in this place: at least its colour
		part.TextureID = SlabAsset.colorMaps[baseId(materialId)] or ""
	end
	part:SetAttribute("SkinMaterial", baseId(materialId))
	-- its length's share of the block's, so its live look is sized as a
	-- whole slab's (Client.LiveLook)
	part:SetAttribute("LengthShare", SlabSkin.length(materialId))
	return part, offset
end

-- The mesh a server block wears, if it wears one.
function SlabSkin.worn(block: Instance): MeshPart?
	local skin = block:FindFirstChild(SlabSkin.SKIN)
	return if skin and skin:IsA("MeshPart") then skin else nil
end

return SlabSkin
