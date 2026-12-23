--!strict
-- What a sandbox block looks like (request: "simple 6 face cubes, and the
-- textures should seamlessly loop with each other like in minecraft"): a
-- plain cube whose every face wears its material's tile. Tiles sit sixteen
-- to a sheet (Shared.SandboxAsset, tools/sandbox/tiles.py), and each shape
-- was made once for each place on a sheet (tools/sandbox/block.py), so a
-- block is the shape for its tile's place with the sheet as its texture.
--
-- `look` names the tile a thing shows, `part` makes one to put in a cell.
-- Until the shapes are loaded (Server.Systems.SandboxMeshes), or if they
-- never are, a block is a plain part in its colour.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(script.Parent.Config)
local Rules = require(script.Parent.SandboxRules)
local Items = require(script.Parent.SandboxItems)
local SandboxAsset = require(script.Parent.SandboxAsset)

export type Shape = "Cube" | "Half" | "Stairs" | "Bar"

local Skin = {}

Skin.MESHES = "SandboxMeshes"
Skin.MESHES_ERROR = "SandboxMeshesError"

local C = Rules.CELL

-- look -> its sheet and place on it (1..side * side)
local spots: { [string]: { sheet: number, place: number } } = {}
for n, sheet in SandboxAsset.sheets do
	for place, name in string.split(sheet.looks, ",") do
		if name ~= "" then
			spots[name] = { sheet = n, place = place }
		end
	end
end

local GLASS = 0.45

local function baseId(id: string): string
	return string.match(id, "^([^+]+)") or id
end

-- The tile a cell shows: its material's (endless levels share their
-- base's), a crafted block's pattern in its dye, or the material it is
-- painted as. A raw block painted a plain colour goes plain.
function Skin.look(id: string, paint: string?): string
	if paint then
		if string.sub(paint, 1, 1) ~= "#" then
			return baseId(paint)
		end
		if not Items.isItem(id) then
			return "@plain" .. paint
		end
	end
	if not Items.isItem(id) then
		return baseId(id)
	end
	local pattern = if id == "@glass" then "@plain" elseif spots[id] then id else "@planks"
	return pattern .. (paint or "")
end

-- The sheet a look is on and its place there; nil if no sheet has it.
function Skin.spot(look: string): (string?, number?)
	local at = spots[look]
	if not at then
		return nil, nil
	end
	return SandboxAsset.sheets[at.sheet].image, at.place
end

-- The one colour nearest to a look, for a plain part and for flecks.
local PATTERN_COLORS = {
	["@planks"] = "#B96A3E",
	["@bricks"] = "#9896A0",
	["@tiles"] = "#B4463C",
	["@plating"] = "#A3B0C8",
	["@cloth"] = "#EEE2CC",
	["@plain"] = "#E1EEF5",
}
function Skin.color(look: string): Color3
	local pattern, dye = string.match(look, "^(@%a+)(#?%a*)$")
	if pattern then
		local found = Rules.DYE_BY_ID[dye]
		return Color3.fromHex(if found then found.color else PATTERN_COLORS[pattern] or "#FFFFFF")
	end
	local material = Config.MATERIAL_BY_ID[look]
	return Color3.fromHex(if material then material.color else "#FFFFFF")
end

-- The shape an item's block takes; nil for things with a model of their
-- own (Shared.SandboxModels).
function Skin.shape(id: string): Shape?
	local item = Items.get(id)
	if not item or item.kind == "block" then
		return "Cube"
	elseif id == "@half" then
		return "Half"
	elseif id == "@stairs" then
		return "Stairs"
	elseif id == "@fence" then
		return "Bar"
	end
	return nil
end

local function template(shape: Shape, place: number): MeshPart?
	local folder = ReplicatedStorage:FindFirstChild(Skin.MESHES)
	local part = folder and folder:FindFirstChild(string.format("%s_%02d", shape, place))
	return if part and part:IsA("MeshPart") then part else nil
end

local PLAIN = {
	Cube = { size = Vector3.new(C, C, C), at = Vector3.zero },
	Half = { size = Vector3.new(C, C / 2, C), at = Vector3.new(0, -C / 4, 0) },
	Stairs = { size = Vector3.new(C, C, C), at = Vector3.zero },
	Bar = { size = Vector3.new(C / 4, C, C / 4), at = Vector3.zero },
}

-- The shape a look is on, standing round a cell's middle at the origin.
-- Its own CFrame says how it sits there: a block in a cell goes at
-- `cell * part.CFrame`. The second result is false for a plain stand-in,
-- to be made again once the shapes are in.
function Skin.part(shape: Shape, look: string, clear: boolean?): (BasePart, boolean)
	local image, place = Skin.spot(look)
	local mesh = if image and image ~= "" and place then template(shape, place) else nil
	local part: BasePart
	if mesh then
		local clone = mesh:Clone()
		clone.TextureID = image :: string
		clone.Color = Skin.color(look) -- shows only until the sheet is in
		part = clone
	else
		local plain = PLAIN[shape]
		part = Instance.new(if shape == "Stairs" then "WedgePart" else "Part") :: BasePart
		part.Size = plain.size
		part.CFrame = CFrame.new(plain.at)
		part.Material = Enum.Material.SmoothPlastic
		part.Color = Skin.color(look)
		part.TopSurface = Enum.SurfaceType.Smooth
		part.BottomSurface = Enum.SurfaceType.Smooth
		part.Anchored = true
		part.CanTouch = false
	end
	if clear then
		part.Transparency = GLASS
		part.CastShadow = false
	end
	if shape == "Stairs" and mesh then
		-- walked up as a slope: two-stud steps would stop a short avatar
		part.CanCollide = false
		local ramp = Instance.new("WedgePart")
		ramp.Name = "Ramp"
		ramp.Size = PLAIN.Stairs.size
		ramp.Transparency = 1
		ramp.Anchored = true
		ramp.CanTouch = false
		ramp.CanQuery = false
		ramp.CastShadow = false
		ramp.Parent = part
	end
	return part, mesh ~= nil
end

-- Whether the shapes are in (or never will be).
function Skin.ready(): boolean
	return ReplicatedStorage:FindFirstChild(Skin.MESHES) ~= nil
		or ReplicatedStorage:GetAttribute(Skin.MESHES_ERROR) ~= nil
end

return Skin
