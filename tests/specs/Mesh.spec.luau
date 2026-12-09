-- The traced courtyard mesh: triangle soup chunked under Roblox's limits,
-- the packed data unpacked exactly, and every surface and outline facing
-- the bench camera it was traced for.
local roblox = require("@lune/roblox")
local Vector3 = roblox.Vector3
local Vector2 = roblox.Vector2
local Color3 = roblox.Color3

local ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"

-- A plain base64 encoder, to check the decoder against.
local function encode(b: buffer): string
	local out = {}
	local n = buffer.len(b)
	for i = 0, n - 1, 3 do
		local x = buffer.readu8(b, i) * 65536
		local have = math.min(3, n - i)
		if have > 1 then
			x += buffer.readu8(b, i + 1) * 256
		end
		if have > 2 then
			x += buffer.readu8(b, i + 2)
		end
		local s = {}
		for k = 1, 4 do
			local sextet = (x // 64 ^ (4 - k)) % 64
			s[k] = if k <= have + 1 then string.sub(ALPHABET, sextet + 1, sextet + 1) else "="
		end
		table.insert(out, table.concat(s))
	end
	return table.concat(out)
end

-- The bench camera, relative to the data's origin (the nail point is
-- Courtyard.NAIL above it): see Client.Controllers.RunController.
local EYE = Vector3.new(0, 2.42 + 2.27, 12.1)

local function faces(a, b, c, eye): number
	return (b - a):Cross(c - a):Dot(eye - a)
end

return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local MeshData = T.requireTool("MeshData")
	local Courtyard = T.requireTool("Courtyard")

	describe("MeshData", function()
		it("keeps a colour per corner, defaulting to the first", function()
			local data = MeshData.new()
			local g = MeshData.group(data, "Surfaces")
			local red, green, blue = Color3.new(1, 0, 0), Color3.new(0, 1, 0), Color3.new(0, 0, 1)
			local a, b, c = Vector3.new(0, 0, 0), Vector3.new(1, 0, 0), Vector3.new(0, 1, 0)
			local z = Vector2.zero
			expect(MeshData.tri(g, a, b, c, z, z, z, red, green, blue)).toBe(true)
			expect(MeshData.tri(g, a, b, c, z, z, z, red)).toBe(true)
			expect(#g.colors).toBe(6)
			expect(g.colors[2]).toBe(green)
			expect(g.colors[3]).toBe(blue)
			expect(g.colors[5]).toBe(red)
			expect(g.colors[6]).toBe(red)
			-- anticlockwise seen from +Z, so it faces +Z
			expect(g.normals[1].Z).toBeNear(1, 1e-9)
		end)

		it("skips degenerate triangles", function()
			local data = MeshData.new()
			local g = MeshData.group(data, "Lines")
			local p = Vector3.new(1, 2, 3)
			local z = Vector2.zero
			expect(MeshData.tri(g, p, p, Vector3.new(0, 0, 0), z, z, z, Color3.new(1, 1, 1))).toBe(
				false
			)
			expect(MeshData.count(g)).toBe(0)
		end)

		it("keeps every chunk under Roblox's triangle limit", function()
			local data = MeshData.new()
			local g = MeshData.group(data, "Surfaces")
			local c = Color3.new(1, 1, 1)
			for i = 1, 45000 do
				MeshData.tri(
					g,
					Vector3.new(i, 0, 0),
					Vector3.new(i + 1, 0, 0),
					Vector3.new(i, 1, 0),
					Vector2.zero,
					Vector2.zero,
					Vector2.zero,
					c
				)
			end
			local chunks = MeshData.chunks(g)
			expect(#chunks).toBe(3)
			local covered = 0
			for _, ch in chunks do
				expect(ch[2] - ch[1] + 1).toBeLessThan(20001)
				covered += ch[2] - ch[1] + 1
			end
			expect(covered).toBe(45000)
			local lo, hi = MeshData.bounds(g, chunks[2][1], chunks[2][2])
			expect(lo.X).toBe(chunks[2][1])
			expect(hi.X).toBe(chunks[2][2] + 1)
		end)
	end)

	describe("Courtyard.base64", function()
		it("decodes every length, padded or not", function()
			for n = 0, 7 do
				local b = buffer.create(n)
				for i = 0, n - 1 do
					buffer.writeu8(b, i, (i * 97 + 13) % 256)
				end
				local back = Courtyard.base64(encode(b))
				expect(buffer.len(back)).toBe(n)
				expect(buffer.tostring(back)).toBe(buffer.tostring(b))
			end
		end)
	end)

	describe("Courtyard.decode", function()
		it("unpacks a piece and a line exactly", function()
			-- one piece (material 2 = Wood) with 3 vertices and 1 triangle,
			-- then one line of 2 points
			local b = buffer.create(2 + (1 + 12 + 2 + 4 + 3 * 15 + 6) + 4 + (2 + 2 * 27))
			local o = 0
			local function u8(v)
				buffer.writeu8(b, o, v)
				o += 1
			end
			local function u16(v)
				buffer.writeu16(b, o, v)
				o += 2
			end
			local function u32(v)
				buffer.writeu32(b, o, v)
				o += 4
			end
			local function vec(x, y, z)
				for _, v in { x, y, z } do
					buffer.writef32(b, o, v)
					o += 4
				end
			end
			u16(1)
			u8(2)
			vec(0, 0, 1)
			u16(3)
			u32(1)
			vec(0, 0, -5)
			u8(255)
			u8(0)
			u8(0)
			vec(1, 0, -5)
			u8(0)
			u8(255)
			u8(0)
			vec(0, 1, -5)
			u8(0)
			u8(0)
			u8(255)
			u16(0)
			u16(1)
			u16(2)
			u32(1)
			u16(2)
			for k = 0, 1 do
				vec(k, 0.5, -4)
				vec(k, 0.25, -4)
				u8(10)
				u8(20)
				u8(30)
			end
			expect(o).toBe(buffer.len(b))

			local scene = Courtyard.decode(encode(b))
			expect(#scene.pieces).toBe(1)
			local piece = scene.pieces[1]
			expect(piece.material).toBe("Wood")
			expect(piece.normal.Z).toBe(1)
			expect(#piece.positions).toBe(3)
			expect(piece.positions[2].X).toBe(1)
			expect(piece.positions[3].Z).toBe(-5)
			expect(piece.colors[2].G).toBeNear(1, 1e-6)
			expect(piece.triangles[1]).toBe(1)
			expect(piece.triangles[3]).toBe(3)
			expect(#scene.lines).toBe(1)
			local line = scene.lines[1]
			expect(#line.lefts).toBe(2)
			expect(line.lefts[2].X).toBe(1)
			expect(line.rights[1].Y).toBe(0.25)
			expect(line.colors[1].B).toBeNear(30 / 255, 1e-6)

			-- one strip of a line is two triangles
			local data = Courtyard.build(scene)
			expect(MeshData.count(data.groups.Surfaces)).toBe(1)
			expect(MeshData.count(data.groups.Lines)).toBe(2)
		end)
	end)

	describe("tools/meshes/lib/CourtyardMesh", function()
		local scene = Courtyard.decode(T.requireTool("CourtyardMesh"))
		local data = Courtyard.build(scene)

		it("unpacks the traced courtyard", function()
			expect(#scene.pieces).toBeGreaterThan(10)
			expect(#scene.lines).toBeGreaterThan(1000)
			for _, piece in scene.pieces do
				expect(piece.material ~= nil).toBe(true)
				for _, i in piece.triangles do
					expect(piece.positions[i] ~= nil).toBe(true)
				end
			end
		end)

		it("fits in a few meshes under Roblox's limits", function()
			local meshes = 0
			for _, key in data.order do
				local g = data.groups[key]
				expect(#g.positions).toBe(MeshData.count(g) * 3)
				expect(#g.colors).toBe(MeshData.count(g) * 3)
				meshes += #MeshData.chunks(g)
			end
			expect(meshes).toBeLessThan(7)
		end)

		it("turns every surface and outline toward the bench camera", function()
			for _, key in data.order do
				local g = data.groups[key]
				local p = g.positions
				local away = 0
				for t = 1, MeshData.count(g) do
					local b = (t - 1) * 3
					local a = p[b + 1]
					if faces(a, p[b + 2], p[b + 3], EYE) <= 0 then
						away += 1
					end
					-- nothing behind the camera or out of reach
					expect(a.Z).toBeLessThan(EYE.Z)
					expect(a.Magnitude).toBeLessThan(200)
				end
				expect(away).toBe(0)
			end
		end)
	end)

	-- The game sizes and places the uploaded parts from Shared.CourtyardAsset,
	-- so it must describe the meshes this data builds: re-export and
	-- re-upload (tools/meshes/README.md) whenever the data changes.
	describe("Shared.CourtyardAsset", function()
		local CourtyardAsset = T.requireSrc("shared/CourtyardAsset")
		local data = Courtyard.build(Courtyard.decode(T.requireTool("CourtyardMesh")))

		it("has a real asset and the data's nail height", function()
			expect(CourtyardAsset.assetId).toBeGreaterThan(0)
			expect(CourtyardAsset.assetId % 1).toBe(0)
			expect((CourtyardAsset.NAIL - Courtyard.NAIL).Magnitude).toBeNear(0, 1e-6)
		end)

		it("lists the meshes the data builds, with their bounds", function()
			local k = 0
			for _, key in data.order do
				local g = data.groups[key]
				for _, run in MeshData.chunks(g) do
					k += 1
					local part = CourtyardAsset.parts[k]
					expect(part ~= nil).toBe(true)
					expect(part.name).toBe(`{key}{run[1]}`)
					expect(part.triangles).toBe(run[2] - run[1] + 1)
					local lo, hi = MeshData.bounds(g, run[1], run[2])
					expect((part.min - lo).Magnitude).toBeNear(0, 1e-4)
					expect((part.max - hi).Magnitude).toBeNear(0, 1e-4)
					expect(part.triangles).toBeLessThan(20001)
				end
			end
			expect(#CourtyardAsset.parts).toBe(k)
		end)
	end)
end
