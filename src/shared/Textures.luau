--!strict
-- The painted texture set (assets/textures, drawn from the reference sheet:
-- planks, bricks, flagstones, shingles, plates). Each surface texture
-- becomes a MaterialVariant once its image is uploaded and its id is listed
-- in Shared.TextureIds (tools/textures/upload.py writes it); a textured part
-- is then white (or a shade of grey) so the painted colours show as drawn.
-- Until then a part keeps the built-in material and colour it was given, so
-- the scene looks right either way. Decals work the same way: no image, no
-- decal.
--
-- Parts record what they ask for in attributes (Texture, TextureShade,
-- Decal<Face>) whether or not it is installed, so a later install (or a
-- preview) can find them.
local TextureIds = require(script.Parent.TextureIds)
local TextureSpecs = require(script.Parent.TextureSpecs)

local SURFACES = TextureSpecs.SURFACES

-- Materials newer than some clients' enums, and what stands in for them.
local FALLBACK: { [string]: Enum.Material } = {
	RoofShingles = Enum.Material.Slate,
	Brick = Enum.Material.Brick,
}

local function baseMaterial(name: string): Enum.Material
	local ok, item = pcall(function()
		return (Enum.Material :: any)[name]
	end)
	if ok and item then
		return item
	end
	return FALLBACK[name] or Enum.Material.SmoothPlastic
end

local Textures = {}

-- Whether `name` has an uploaded image.
function Textures.uploaded(name: string): boolean
	return TextureIds[name] ~= nil
end

-- Whether `name` is a surface texture with an uploaded image.
function Textures.installed(name: string): boolean
	return SURFACES[name] ~= nil and TextureIds[name] ~= nil
end

-- The uploaded image for `name` (an rbxassetid:// string), if there is one.
function Textures.image(name: string): string?
	return TextureIds[name]
end

-- Creates a MaterialVariant for every uploaded surface (server, once;
-- MaterialService replicates them). Safe to call again.
function Textures.install()
	local MaterialService = game:GetService("MaterialService")
	for name, spec in SURFACES do
		local id = TextureIds[name]
		if id and not MaterialService:FindFirstChild(name) then
			local variant = Instance.new("MaterialVariant")
			variant.Name = name
			variant.BaseMaterial = baseMaterial(spec.base)
			variant.ColorMap = id
			variant.StudsPerTile = spec.studs
			variant.MaterialPattern = if spec.organic
				then Enum.MaterialPattern.Organic
				else Enum.MaterialPattern.Regular
			variant.Parent = MaterialService
		end
	end
end

-- Asks for surface `name` on `part`, `shade` (0..1, default 1) darkening it.
-- Applied now if the texture is installed, else just recorded on the part.
function Textures.skin(part: BasePart, name: string, shade: number?)
	local s = shade or 1
	part:SetAttribute("Texture", name)
	part:SetAttribute("TextureShade", s)
	if Textures.installed(name) then
		part.Material = baseMaterial(SURFACES[name].base)
		part.MaterialVariant = name
		part.Color = Color3.new(s, s, s)
	end
end

-- Lays decal `name` on `face` of `part` if its image is uploaded, tinted by
-- `color` and faded by `transparency`. Returns the Decal, or nil until the
-- image is uploaded (the request stays on the part as Decal<Face>).
function Textures.decal(
	part: BasePart,
	face: Enum.NormalId,
	name: string,
	transparency: number?,
	color: Color3?
): Decal?
	part:SetAttribute(`Decal{face.Name}`, name)
	local id = TextureIds[name]
	if not id then
		return nil
	end
	local decal = Instance.new("Decal")
	decal.Name = name
	decal.Texture = id
	decal.Face = face
	decal.Transparency = transparency or 0
	decal.Color3 = color or Color3.new(1, 1, 1)
	decal.Parent = part
	return decal
end

return Textures
