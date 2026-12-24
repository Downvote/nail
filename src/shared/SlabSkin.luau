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
--
-- An augment token (Config.TOKENS) is a round slab with meshes of its own,
-- whole and in halves (Shared.TokenAsset), in a folder of their own
-- (SlabSkin.TOKEN_MESHES). Every function here that takes a material's id
-- takes a token's too and answers for the token's own shape.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(script.Parent.Config)
local SlabAsset = require(script.Parent.SlabAsset)
local TokenAsset = require(script.Parent.TokenAsset)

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
-- The same for the tokens' meshes.
SlabSkin.TOKEN_MESHES = "TokenMeshes"
SlabSkin.TOKEN_MESHES_ERROR = "TokenMeshesError"

local specs: { [string]: SlabAsset.Part } = {}
for _, part in SlabAsset.parts do
	specs[part.name] = part
end

-- Each token's mesh of each kind: "TokenGold", "TokenGoldLeft", ...
local TAILS: { [Kind]: string } = { Block = "", BlockLeft = "Left", BlockRight = "Right" }
local tokenSpecs: { [string]: { [Kind]: TokenAsset.Part } } = {}
do
	local byName: { [string]: TokenAsset.Part } = {}
	for _, part in TokenAsset.parts do
		byName[part.name] = part
	end
	for _, token in Config.EVERY_TOKEN do
		local own: { [Kind]: TokenAsset.Part } = {}
		for kind, tail in TAILS do
			own[kind] = byName[`Token{token.token}{tail}`]
		end
		tokenSpecs[token.id] = own
	end
end

local function baseId(id: string): string
	return string.match(id, "^([^+]+)") or id
end

local function absolute(v: Vector3): Vector3
	return Vector3.new(math.abs(v.X), math.abs(v.Y), math.abs(v.Z))
end

-- The fitted mesh of `kind` a material is worn on (a token has its own; the
-- rest, and no material at all, the block's), or nil while (or if) the
-- meshes aren't loaded.
function SlabSkin.template(kind: Kind, materialId: string?): MeshPart?
	local own = if materialId then tokenSpecs[materialId] else nil
	local folder =
		ReplicatedStorage:FindFirstChild(if own then SlabSkin.TOKEN_MESHES else SlabSkin.MESHES)
	local part = folder and folder:FindFirstChild(if own then own[kind].name else kind)
	return if part and part:IsA("MeshPart") then part else nil
end

-- Whether the server couldn't load the meshes a material is worn on (they
-- are never coming then).
function SlabSkin.failed(materialId: string): boolean
	local attribute = if tokenSpecs[materialId]
		then SlabSkin.TOKEN_MESHES_ERROR
		else SlabSkin.MESHES_ERROR
	return ReplicatedStorage:GetAttribute(attribute) ~= nil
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
-- levels share their base's. A token is as long as it is deep.
function SlabSkin.length(materialId: string): number
	if tokenSpecs[materialId] then
		return TokenAsset.size.X / SlabAsset.size.X
	end
	return SlabAsset.lengths[baseId(materialId)] or 1
end

-- A whole block of `size` as `materialId`'s slab: as long as its own
-- (SlabSkin.length), round the same middle, as deep and as high.
function SlabSkin.sized(materialId: string, size: Vector3): Vector3
	return Vector3.new(size.X * SlabSkin.length(materialId), size.Y, size.Z)
end

-- How far below the slab's top its face is where the nail goes in, in
-- studs: a token's face is dished under its rim, a slab's is flat.
function SlabSkin.dip(materialId: string): number
	return TokenAsset.dips[materialId] or 0
end

-- The colour map a material's slab wears where its SurfaceAppearance is
-- missing.
local function colorMap(materialId: string): string?
	return SlabAsset.colorMaps[baseId(materialId)] or TokenAsset.colorMaps[materialId]
end

-- Whether a material has a painted slab to wear.
function SlabSkin.painted(materialId: string): boolean
	return SlabSkin.look(materialId) ~= nil or colorMap(materialId) ~= nil
end

-- Whether blocks can be worn as meshes yet, in a material.
function SlabSkin.ready(materialId: string): boolean
	return SlabSkin.template("Block", materialId) ~= nil
		and SlabSkin.template("BlockLeft", materialId) ~= nil
		and SlabSkin.template("BlockRight", materialId) ~= nil
		and SlabSkin.painted(materialId)
end

-- Where a mesh of `kind` sits and how big it is, for a whole block of
-- `size` (the meshes were made for SlabAsset.size, a token's for
-- TokenAsset.size; they stretch to fit): the part's frame from the whole
-- block's centre, and its size. `turn` is the rotation the import left the
-- mesh's corners in (the template's). `materialId` picks a token's meshes.
function SlabSkin.place(
	kind: Kind,
	turn: CFrame,
	size: Vector3,
	materialId: string?
): (CFrame, Vector3)
	local own = if materialId then tokenSpecs[materialId] else nil
	local spec = if own then own[kind] else specs[kind]
	local k = size / (if own then TokenAsset.size else SlabAsset.size)
	local lo, hi = spec.min * k, spec.max * k
	return CFrame.new((lo + hi) / 2) * turn.Rotation, absolute(turn:VectorToObjectSpace(hi - lo))
end

-- A new MeshPart of `kind` in `materialId`'s paint, for a whole block of
-- `size`, anchored and out of the way of physics and queries, and its frame
-- from the whole block's centre; nil when the meshes aren't loaded or the
-- material has no paint.
function SlabSkin.make(kind: Kind, materialId: string, size: Vector3): (MeshPart?, CFrame)
	local template = SlabSkin.template(kind, materialId)
	if not template or not SlabSkin.painted(materialId) then
		return nil, CFrame.identity
	end
	local part = template:Clone()
	local offset, partSize = SlabSkin.place(kind, template.CFrame, size, materialId)
	part.Size = partSize
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Material = Enum.Material.SmoothPlastic
	local look = SlabSkin.look(materialId)
	-- while its look loads the part shows bare: its material's colour then,
	-- not white (the look's colour map covers it once in)
	local material = Config.MATERIAL_BY_ID[baseId(materialId)] or Config.TOKEN_BY_ID[materialId]
	part.Color = if look and material then Color3.fromHex(material.color) else Color3.new(1, 1, 1)
	if look then
		look:Clone().Parent = part
		part.TextureID = ""
	else
		-- no SurfaceAppearance in this place: at least its colour
		part.TextureID = colorMap(materialId) or ""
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
