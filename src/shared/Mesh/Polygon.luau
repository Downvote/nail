--!strict
-- Flat-polygon helpers for the mesh builder: lay a planar 3D polygon into
-- 2D, triangulate it (ear clipping, so concave cells work too) and inset it
-- (mitred, so its bevel runs an even width round every corner).

local Polygon = {}

-- Two unit axes spanning the plane with normal `n`; `n` must be a unit vector.
function Polygon.basis(n: Vector3): (Vector3, Vector3)
	local ref = if math.abs(n.Y) < 0.9 then Vector3.yAxis else Vector3.xAxis
	local u = ref:Cross(n).Unit
	local v = n:Cross(u)
	return u, v
end

function Polygon.flatten(points: { Vector3 }, u: Vector3, v: Vector3): { Vector2 }
	local out = table.create(#points)
	for i, p in points do
		out[i] = Vector2.new(p:Dot(u), p:Dot(v))
	end
	return out
end

-- Twice the signed area: positive when the points run anticlockwise.
function Polygon.signedArea2(points: { Vector2 }): number
	local sum = 0
	local n = #points
	for i = 1, n do
		local a, b = points[i], points[i % n + 1]
		sum += a.X * b.Y - b.X * a.Y
	end
	return sum
end

local function cross(o: Vector2, a: Vector2, b: Vector2): number
	return (a.X - o.X) * (b.Y - o.Y) - (a.Y - o.Y) * (b.X - o.X)
end

local function inTriangle(p: Vector2, a: Vector2, b: Vector2, c: Vector2): boolean
	return cross(a, b, p) >= -1e-9 and cross(b, c, p) >= -1e-9 and cross(c, a, p) >= -1e-9
end

-- Triangles (index triples into `points`) covering an anticlockwise simple
-- polygon. Degenerate leftovers are fanned rather than dropped.
function Polygon.triangulate(points: { Vector2 }): { { number } }
	local n = #points
	local tris: { { number } } = {}
	if n < 3 then
		return tris
	end
	local idx = table.create(n)
	for i = 1, n do
		idx[i] = i
	end
	local guard = 0
	while #idx > 3 and guard < n * n do
		guard += 1
		local m = #idx
		local clipped = false
		for k = 1, m do
			local ia, ib, ic = idx[(k - 2) % m + 1], idx[k], idx[k % m + 1]
			local a, b, c = points[ia], points[ib], points[ic]
			if cross(a, b, c) > 1e-9 then
				local ear = true
				for _, j in idx do
					if j ~= ia and j ~= ib and j ~= ic and inTriangle(points[j], a, b, c) then
						ear = false
						break
					end
				end
				if ear then
					table.insert(tris, { ia, ib, ic })
					table.remove(idx, k)
					clipped = true
					break
				end
			end
		end
		if not clipped then
			break
		end
	end
	for k = 2, #idx - 1 do
		table.insert(tris, { idx[1], idx[k], idx[k + 1] })
	end
	return tris
end

-- The anticlockwise polygon moved inward by `d` along every edge, each
-- corner mitred and its miter capped at `cap`.
function Polygon.inset(points: { Vector2 }, d: number, cap: number): { Vector2 }
	local n = #points
	local out = table.create(n)
	for i = 1, n do
		local prev, cur, nxt = points[(i - 2) % n + 1], points[i], points[i % n + 1]
		local e1, e2 = cur - prev, nxt - cur
		if e1.Magnitude < 1e-9 or e2.Magnitude < 1e-9 then
			out[i] = cur
			continue
		end
		e1, e2 = e1.Unit, e2.Unit
		local n1 = Vector2.new(-e1.Y, e1.X)
		local n2 = Vector2.new(-e2.Y, e2.X)
		local m = n1 + n2
		if m.Magnitude < 1e-6 then
			m = n1
		end
		m = m.Unit
		local along = d / math.max(m:Dot(n1), 0.25)
		out[i] = cur + m * math.min(along, cap)
	end
	return out
end

-- Roughly how far the polygon reaches in from its edges: the smallest
-- distance from its centroid to an edge.
function Polygon.inradius(points: { Vector2 }): number
	local n = #points
	local c = Vector2.zero
	for _, p in points do
		c += p
	end
	c /= n
	local best = math.huge
	for i = 1, n do
		local a, b = points[i], points[i % n + 1]
		local ab = b - a
		local len = ab.Magnitude
		if len > 1e-9 then
			best = math.min(best, math.abs(cross(a, b, c)) / len)
		end
	end
	return best
end

return Polygon
