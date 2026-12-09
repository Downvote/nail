--!strict
-- The courtyard as traced from the reference: every surface cut into cells
-- along the reference's outline lines and coloured corner by corner from
-- its painting, and every outline line as a thin strip lying on the
-- surface under it. CourtyardMesh, next to this, holds it packed;
-- decode() unpacks it and build() turns it into triangles. Pure: the tools
-- export the result for upload (meshdump.luau, export_fbx.py) and draw it,
-- and the tests check it. The game itself only loads the uploaded meshes
-- (Shared.CourtyardAsset).
--
-- Packed layout (little-endian), base64:
--   u16 piece count, then per piece (one plane of one material):
--     u8 material (index into MATERIALS, from 0), f32 normal x y z,
--     u16 vertex count, u32 triangle count,
--     per vertex: f32 x y z, u8 r g b; per triangle: u16 a b c (from 0)
--   u32 line count, then per line:
--     u16 point count, per point: f32 left x y z, f32 right x y z, u8 r g b
-- Positions are in studs from the bench's origin; triangles wind
-- anticlockwise seen from the camera.

local MeshData = require(script.Parent.MeshData)

local Courtyard = {}

Courtyard.MATERIALS = { "Floor", "Stone", "Wood", "Crate", "Plank", "Metal", "Cloth" }

export type Piece = {
	material: string,
	normal: Vector3,
	positions: { Vector3 },
	colors: { Color3 },
	triangles: { number }, -- three vertex indices (from 1) per triangle
}

export type Line = {
	lefts: { Vector3 },
	rights: { Vector3 },
	colors: { Color3 },
}

export type Scene = {
	pieces: { Piece },
	lines: { Line },
}

local ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local SEXTET: { [number]: number } = {}
for i = 1, #ALPHABET do
	SEXTET[string.byte(ALPHABET, i)] = i - 1
end

function Courtyard.base64(text: string): buffer
	local n = #text
	local pad = 0
	if string.sub(text, n, n) == "=" then
		pad += 1
	end
	if string.sub(text, n - 1, n - 1) == "=" then
		pad += 1
	end
	local size = n // 4 * 3 - pad
	local out = buffer.create(size)
	local o = 0
	for i = 1, n, 4 do
		local a, b, c, d = string.byte(text, i, i + 3)
		local v = SEXTET[a] * 262144
			+ SEXTET[b] * 4096
			+ (SEXTET[c or 61] or 0) * 64
			+ (SEXTET[d or 61] or 0)
		buffer.writeu8(out, o, v // 65536)
		if o + 1 < size then
			buffer.writeu8(out, o + 1, (v // 256) % 256)
		end
		if o + 2 < size then
			buffer.writeu8(out, o + 2, v % 256)
		end
		o += 3
	end
	return out
end

function Courtyard.decode(text: string): Scene
	local b = Courtyard.base64(text)
	local o = 0
	local function f32(): number
		local v = buffer.readf32(b, o)
		o += 4
		return v
	end
	local function vec(): Vector3
		local x = f32()
		local y = f32()
		return Vector3.new(x, y, f32())
	end
	local function rgb(): Color3
		local c =
			Color3.fromRGB(buffer.readu8(b, o), buffer.readu8(b, o + 1), buffer.readu8(b, o + 2))
		o += 3
		return c
	end

	local pieces: { Piece } = {}
	local pieceCount = buffer.readu16(b, o)
	o += 2
	for _ = 1, pieceCount do
		local material = Courtyard.MATERIALS[buffer.readu8(b, o) + 1]
		o += 1
		local normal = vec()
		local vertexCount = buffer.readu16(b, o)
		local triangleCount = buffer.readu32(b, o + 2)
		o += 6
		local positions = table.create(vertexCount)
		local colors = table.create(vertexCount)
		for i = 1, vertexCount do
			positions[i] = vec()
			colors[i] = rgb()
		end
		local triangles = table.create(triangleCount * 3)
		for i = 1, triangleCount * 3 do
			triangles[i] = buffer.readu16(b, o) + 1
			o += 2
		end
		table.insert(pieces, {
			material = material,
			normal = normal,
			positions = positions,
			colors = colors,
			triangles = triangles,
		})
	end

	local lines: { Line } = {}
	local lineCount = buffer.readu32(b, o)
	o += 4
	for _ = 1, lineCount do
		local count = buffer.readu16(b, o)
		o += 2
		local lefts, rights, colors = table.create(count), table.create(count), table.create(count)
		for i = 1, count do
			lefts[i] = vec()
			rights[i] = vec()
			colors[i] = rgb()
		end
		table.insert(lines, { lefts = lefts, rights = rights, colors = colors })
	end
	assert(o == buffer.len(b), "courtyard mesh data has trailing bytes")
	return { pieces = pieces, lines = lines }
end

-- Texture coordinates: surfaces tile a texture every TILE studs across
-- their own plane; outline strips run along u and across v.
local TILE = 6

local function planar(p: Vector3, u: Vector3, v: Vector3): Vector2
	return Vector2.new(p:Dot(u) / TILE, p:Dot(v) / TILE)
end

local function axes(n: Vector3): (Vector3, Vector3)
	local ref = if math.abs(n.Y) < 0.9 then Vector3.yAxis else Vector3.xAxis
	local u = ref:Cross(n).Unit
	return u, n:Cross(u)
end

-- Where the data's origin sits: the nail point (top centre of the plank)
-- is this far above it.
Courtyard.NAIL = Vector3.new(0, 2.42, 0)

-- All surfaces go in one "Surfaces" group (their colours are in the
-- vertices, so they share one look) and the outlines in "Lines", so the
-- whole courtyard is only a few meshes.
function Courtyard.build(scene: Scene): MeshData.MeshData
	local data = MeshData.new()
	for _, piece in scene.pieces do
		local g = MeshData.group(data, "Surfaces")
		local u, v = axes(piece.normal)
		local p, c, t = piece.positions, piece.colors, piece.triangles
		for i = 1, #t, 3 do
			local a, b, d = p[t[i]], p[t[i + 1]], p[t[i + 2]]
			MeshData.tri(
				g,
				a,
				b,
				d,
				planar(a, u, v),
				planar(b, u, v),
				planar(d, u, v),
				c[t[i]],
				c[t[i + 1]],
				c[t[i + 2]]
			)
		end
	end
	local g = MeshData.group(data, "Lines")
	for _, line in scene.lines do
		local L, R, c = line.lefts, line.rights, line.colors
		for k = 1, #L - 1 do
			local u1, u2 = (k - 1) / 4, k / 4
			MeshData.tri(
				g,
				L[k],
				R[k],
				R[k + 1],
				Vector2.new(u1, 0),
				Vector2.new(u1, 1),
				Vector2.new(u2, 1),
				c[k],
				c[k],
				c[k + 1]
			)
			MeshData.tri(
				g,
				L[k],
				R[k + 1],
				L[k + 1],
				Vector2.new(u1, 0),
				Vector2.new(u2, 1),
				Vector2.new(u2, 0),
				c[k],
				c[k + 1],
				c[k + 1]
			)
		end
	end
	return data
end

return Courtyard
