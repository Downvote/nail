--!strict
-- Turns the traced courtyard (Shared.CourtyardCells: every surface of the
-- reference cut into cells along its outline lines, each cell's corners in
-- studs from the bench's origin) into triangles, one group per material.
-- Pure: the client builds EditableMeshes from the result, and the tests and
-- preview tools run it as it is.

local MeshData = require(script.Parent.MeshData)
local Tiles = require(script.Parent.Tiles)

local Courtyard = {}

export type Material = {
	texture: string, -- name in Shared.TextureIds
	color: Color3,
	rim: number, -- how far each cell's rim is lightened toward white
	tile: number, -- studs the texture spans
	vary: number, -- how much cells' shades differ
}

export type Facet = {
	mat: string,
	n: { number },
	cells: { { number } }, -- bevel, height, then x, y, z per corner
}

Courtyard.MATERIALS = {
	Floor = {
		texture = "FloorFlags",
		color = Color3.fromRGB(176, 160, 172),
		rim = 0.35,
		tile = 8,
		vary = 0.08,
	},
	Stone = {
		texture = "StoneBrick",
		color = Color3.fromRGB(170, 156, 172),
		rim = 0.4,
		tile = 6,
		vary = 0.1,
	},
	Wood = {
		texture = "WoodGrain",
		color = Color3.fromRGB(196, 128, 78),
		rim = 0.35,
		tile = 5,
		vary = 0.08,
	},
	Crate = {
		texture = "WoodCrate",
		color = Color3.fromRGB(205, 140, 86),
		rim = 0.35,
		tile = 4,
		vary = 0.06,
	},
	Plank = {
		texture = "WoodPlanks",
		color = Color3.fromRGB(222, 160, 98),
		rim = 0.3,
		tile = 6,
		vary = 0.04,
	},
	Metal = {
		texture = "MetalIron",
		color = Color3.fromRGB(110, 104, 120),
		rim = 0.45,
		tile = 3,
		vary = 0.05,
	},
	Cloth = {
		texture = "ClothRed",
		color = Color3.fromRGB(200, 48, 52),
		rim = 0.25,
		tile = 4,
		vary = 0.02,
	},
} :: { [string]: Material }

-- A steady pseudo-random number in [0, 1) for cell `j` of facet `i`, so
-- every client shades the same cell the same way.
local function hash(i: number, j: number): number
	local h = (i * 73856093 + j * 19349663) % 1000003
	return (h * 0.618034) % 1
end

function Courtyard.build(facets: { Facet }): MeshData.MeshData
	local data = MeshData.new()
	for i, facet in facets do
		local mat = Courtyard.MATERIALS[facet.mat]
		if not mat then
			continue
		end
		local g = MeshData.group(data, facet.mat)
		local n = Vector3.new(facet.n[1], facet.n[2], facet.n[3])
		for j, cell in facet.cells do
			local points = {}
			for k = 3, #cell - 2, 3 do
				table.insert(points, Vector3.new(cell[k], cell[k + 1], cell[k + 2]))
			end
			local shade = 1 + (hash(i, j) - 0.5) * 2 * mat.vary
			local base = mat.color
			local color = Color3.new(
				math.clamp(base.R * shade, 0, 1),
				math.clamp(base.G * shade, 0, 1),
				math.clamp(base.B * shade, 0, 1)
			)
			local rim = color:Lerp(Color3.new(1, 1, 1), mat.rim)
			Tiles.tile(g, points, n, cell[1], cell[2], color, rim, mat.tile)
		end
	end
	return data
end

return Courtyard
