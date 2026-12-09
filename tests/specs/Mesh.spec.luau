-- The courtyard's polygon meshes: cells triangulate without losing area,
-- insets stay inside, and tiles face the way their surface does.
local roblox = require("@lune/roblox")
local Vector3 = roblox.Vector3
local Vector2 = roblox.Vector2
local Color3 = roblox.Color3

return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local Polygon = T.requireSrc("shared/Mesh/Polygon")
	local MeshData = T.requireSrc("shared/Mesh/MeshData")
	local Tiles = T.requireSrc("shared/Mesh/Tiles")

	local function triArea(a, b, c)
		return math.abs((b.X - a.X) * (c.Y - a.Y) - (b.Y - a.Y) * (c.X - a.X)) / 2
	end

	describe("Polygon.triangulate", function()
		it("covers a concave polygon exactly", function()
			-- an L shape, anticlockwise, area 3
			local pts = {
				Vector2.new(0, 0),
				Vector2.new(2, 0),
				Vector2.new(2, 1),
				Vector2.new(1, 1),
				Vector2.new(1, 2),
				Vector2.new(0, 2),
			}
			local tris = Polygon.triangulate(pts)
			expect(#tris).toBe(4)
			local sum = 0
			for _, t in tris do
				sum += triArea(pts[t[1]], pts[t[2]], pts[t[3]])
			end
			expect(sum).toBeNear(3, 1e-9)
		end)
	end)

	describe("Polygon.inset", function()
		it("moves every corner of a square inward by the inset", function()
			local pts =
				{ Vector2.new(0, 0), Vector2.new(4, 0), Vector2.new(4, 4), Vector2.new(0, 4) }
			local inner = Polygon.inset(pts, 0.5, 2)
			expect((inner[1] - Vector2.new(0.5, 0.5)).Magnitude).toBeNear(0, 1e-6)
			expect((inner[3] - Vector2.new(3.5, 3.5)).Magnitude).toBeNear(0, 1e-6)
		end)
	end)

	describe("Tiles.tile", function()
		it("builds a bevelled tile whose faces all point out of the surface", function()
			local data = MeshData.new()
			local g = MeshData.group(data, "Stone")
			-- a square on the floor, wound clockwise seen from above
			local pts = {
				Vector3.new(0, 0, 0),
				Vector3.new(0, 0, 2),
				Vector3.new(2, 0, 2),
				Vector3.new(2, 0, 0),
			}
			local n = Tiles.tile(
				g,
				pts,
				Vector3.yAxis,
				0.1,
				0.05,
				Color3.new(1, 1, 1),
				Color3.new(1, 1, 1),
				4
			)
			-- 2 for the top, 2 per edge for the rim
			expect(n).toBe(10)
			for _, normal in g.normals do
				expect(normal.Y).toBeGreaterThan(0)
			end
			-- the top is lifted, the rim ends on the outline
			local lo, hi = MeshData.bounds(g, 1, n)
			expect(hi.Y).toBeNear(0.05, 1e-6)
			expect(lo.Y).toBeNear(0, 1e-6)
			expect(lo.X).toBeNear(0, 1e-6)
			expect(hi.X).toBeNear(2, 1e-6)
		end)
	end)

	describe("MeshData.chunks", function()
		it("keeps every chunk under Roblox's triangle limit", function()
			local data = MeshData.new()
			local g = MeshData.group(data, "Wood")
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
			for _, ch in chunks do
				expect(ch[2] - ch[1] + 1).toBeLessThan(20001)
			end
		end)
	end)
end
