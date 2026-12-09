--!strict
-- The painted texture set (assets/textures, drawn from the reference sheet:
-- planks, bricks, flagstones, shingles, plates).
--
-- Surfaces are MaterialVariants in MaterialService. Scripts may not set a
-- variant's image (only plugins can), so the variants are built into the
-- place by Rojo from assets/materials, which tools/textures/upload.py writes
-- with the uploaded image ids. A textured part is white (or a shade of
-- grey) so the painted colours show as drawn. A part whose variant isn't in
-- the place keeps the built-in material and colour it was given, so the
-- scene looks right either way.
--
-- Decals are made at runtime from Shared.TextureIds (a Decal's image can be
-- set from scripts); no image, no decal.
--
-- Parts record what they ask for in attributes (Texture, TextureShade,
-- Decal<Face>) whether or not it is available, so a preview can find them.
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

-- The MaterialVariants the place was built with, looked up once.
local variants: { [string]: boolean }? = nil
local function builtVariants(): { [string]: boolean }
	local found = variants
	if found == nil then
		found = {}
		local ok, service = pcall(function()
			return game:GetService("MaterialService")
		end)
		if ok and service then
			for _, child in service:GetChildren() do
				if child:IsA("MaterialVariant") then
					found[child.Name] = true
				end
			end
		end
		variants = found
	end
	return found
end

local Textures = {}

-- Whether `name` has an uploaded image.
function Textures.uploaded(name: string): boolean
	return TextureIds[name] ~= nil
end

-- Whether `name` is a surface texture the place has a MaterialVariant for.
function Textures.installed(name: string): boolean
	return SURFACES[name] ~= nil and builtVariants()[name] == true
end

-- The uploaded image for `name` (an rbxassetid:// string), if there is one.
function Textures.image(name: string): string?
	return TextureIds[name]
end

-- Asks for surface `name` on `part`, `shade` (0..1, default 1) darkening it.
-- Applied now if the place has the texture's variant, else just recorded.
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
