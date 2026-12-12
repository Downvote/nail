--!strict
-- Where Roblox's terrain grass goes under the plaza (Server.Systems.
-- PlazaGrass): a block of Grass terrain under each of PlazaData.grass's
-- rectangles, its top SINK under the grass it grows up through, so the
-- terrain itself stays hidden under the plaza's own grass and only its
-- blades show. The rectangles lie on terrain's 4-stud grid in plaza space,
-- and the plaza's origin is on that grid too, so each block fills whole
-- voxels across and the blades stop where the rectangle does.

local GrassFill = {}

GrassFill.GRID = 4 -- terrain's voxel
GrassFill.SINK = 0.2 -- studs between the terrain's top and the grass above it
GrassFill.DEPTH = 4 -- how deep each block reaches below its top

export type Rect = { x0: number, x1: number, z0: number, z1: number, top: number }
export type Block = { cf: CFrame, size: Vector3 }

-- The terrain blocks for `rects` with the plaza at `origin` (in the world).
function GrassFill.blocks(rects: { Rect }, origin: Vector3): { Block }
	local out: { Block } = {}
	for _, r in rects do
		local top = r.top - GrassFill.SINK
		local centre = Vector3.new((r.x0 + r.x1) / 2, top - GrassFill.DEPTH / 2, (r.z0 + r.z1) / 2)
		table.insert(out, {
			cf = CFrame.new(origin + centre),
			size = Vector3.new(r.x1 - r.x0, GrassFill.DEPTH, r.z1 - r.z0),
		})
	end
	return out
end

-- Whether a rectangle lies on the terrain's grid with the plaza at `origin`.
function GrassFill.onGrid(r: Rect, origin: Vector3): boolean
	local function on(v: number): boolean
		return math.abs(v / GrassFill.GRID - math.round(v / GrassFill.GRID)) < 1e-6
	end
	return on(r.x0 + origin.X)
		and on(r.x1 + origin.X)
		and on(r.z0 + origin.Z)
		and on(r.z1 + origin.Z)
end

return GrassFill
