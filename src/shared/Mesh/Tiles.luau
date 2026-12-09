--!strict
-- A flat cell of a surface as a low raised tile with a bevelled rim: the
-- courtyard's surfaces are cut into cells along the reference's outline
-- lines, and each cell's rim catches the light the way those outlines do.

local Polygon = require(script.Parent.Polygon)
local MeshData = require(script.Parent.MeshData)

local Tiles = {}

local function planar(p: Vector3, u: Vector3, v: Vector3, size: number): Vector2
	return Vector2.new(p:Dot(u) / size, p:Dot(v) / size)
end

-- Adds one tile. `points` is the cell's outline on its plane (any winding),
-- `n` the plane's unit normal on the side to be seen. The top sits
-- `height` above the plane, `bevel` in from the outline; the rim slopes
-- from it down to the outline itself, so neighbouring cells meet with no
-- gap. `tile` is how many studs the texture spans. Returns the number of
-- triangles added.
function Tiles.tile(
	g: MeshData.Group,
	points: { Vector3 },
	n: Vector3,
	bevel: number,
	height: number,
	color: Color3,
	rimColor: Color3,
	tile: number
): number
	local count = #points
	if count < 3 then
		return 0
	end
	local u, v = Polygon.basis(n)
	local flat = Polygon.flatten(points, u, v)
	if Polygon.signedArea2(flat) < 0 then
		local rev = table.create(count)
		local revFlat = table.create(count)
		for i = 1, count do
			rev[i] = points[count + 1 - i]
			revFlat[i] = flat[count + 1 - i]
		end
		points, flat = rev, revFlat
	end
	local depth = math.min(bevel, Polygon.inradius(flat) * 0.45)
	local inner = Polygon.inset(flat, depth, depth * 3)
	local lift = n * height
	local top = table.create(count)
	for i, q in inner do
		-- back from the plane's 2D coordinates to 3D, on the lifted plane
		local p = points[i]
		local shift = (q - flat[i])
		top[i] = p + u * shift.X + v * shift.Y + lift
	end
	local added = 0
	for _, t in Polygon.triangulate(inner) do
		local a, b, c = top[t[1]], top[t[2]], top[t[3]]
		if
			MeshData.tri(
				g,
				a,
				b,
				c,
				planar(a, u, v, tile),
				planar(b, u, v, tile),
				planar(c, u, v, tile),
				color
			)
		then
			added += 1
		end
	end
	for i = 1, count do
		local j = i % count + 1
		local a, b, c, d = points[i], points[j], top[j], top[i]
		local ua, ub, uc, ud =
			planar(a, u, v, tile),
			planar(b, u, v, tile),
			planar(c, u, v, tile),
			planar(d, u, v, tile)
		if MeshData.tri(g, a, b, c, ua, ub, uc, rimColor) then
			added += 1
		end
		if MeshData.tri(g, a, c, d, ua, uc, ud, rimColor) then
			added += 1
		end
	end
	return added
end

return Tiles
