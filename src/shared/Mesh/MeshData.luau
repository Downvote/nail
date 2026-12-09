--!strict
-- Triangle soup gathered per group (one group per texture), ready to be
-- turned into EditableMeshes in chunks small enough for Roblox's limits.
-- Each triangle keeps its own corners (no shared vertices), one flat
-- normal, and a UV and a colour per corner.

local MeshData = {}

export type Group = {
	key: string,
	positions: { Vector3 }, -- three per triangle
	uvs: { Vector2 }, -- three per triangle
	normals: { Vector3 }, -- one per triangle
	colors: { Color3 }, -- three per triangle
}

export type MeshData = {
	groups: { [string]: Group },
	order: { string },
}

-- Roblox allows 20,000 triangles and 60,000 vertices in one EditableMesh;
-- every triangle here has three vertices of its own.
MeshData.MAX_TRIANGLES = 19000

function MeshData.new(): MeshData
	return { groups = {}, order = {} }
end

function MeshData.group(data: MeshData, key: string): Group
	local g = data.groups[key]
	if not g then
		g = { key = key, positions = {}, uvs = {}, normals = {}, colors = {} }
		data.groups[key] = g
		table.insert(data.order, key)
	end
	return g
end

-- Adds triangle a, b, c (anticlockwise seen from its front), coloured ca,
-- cb, cc at its corners (cb and cc default to ca). Returns false for a
-- degenerate triangle, which is skipped.
function MeshData.tri(
	g: Group,
	a: Vector3,
	b: Vector3,
	c: Vector3,
	ua: Vector2,
	ub: Vector2,
	uc: Vector2,
	ca: Color3,
	cb: Color3?,
	cc: Color3?
): boolean
	local n = (b - a):Cross(c - a)
	if n.Magnitude < 1e-9 then
		return false
	end
	local p, u = g.positions, g.uvs
	p[#p + 1], p[#p + 2], p[#p + 3] = a, b, c
	u[#u + 1], u[#u + 2], u[#u + 3] = ua, ub, uc
	table.insert(g.normals, n.Unit)
	local k = g.colors
	k[#k + 1], k[#k + 2], k[#k + 3] = ca, cb or ca, cc or ca
	return true
end

function MeshData.count(g: Group): number
	return #g.normals
end

-- The triangles [first, last] of a group, and the middle of their bounds.
function MeshData.bounds(g: Group, first: number, last: number): (Vector3, Vector3)
	local lo = Vector3.one * math.huge
	local hi = -lo
	for i = (first - 1) * 3 + 1, last * 3 do
		local p = g.positions[i]
		lo = lo:Min(p)
		hi = hi:Max(p)
	end
	return lo, hi
end

-- Splits a group's triangles into runs of at most MAX_TRIANGLES.
function MeshData.chunks(g: Group): { { number } }
	local out = {}
	local n = MeshData.count(g)
	local first = 1
	while first <= n do
		local last = math.min(first + MeshData.MAX_TRIANGLES - 1, n)
		table.insert(out, { first, last })
		first = last + 1
	end
	return out
end

return MeshData
