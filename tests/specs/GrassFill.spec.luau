-- Roblox's terrain grass under the plaza: each block's top sits just under
-- the grass it grows through, the blocks fill whole terrain voxels, and
-- the grass stays clear of the water and of itself.
local roblox = require("@lune/roblox")
local Vector3 = roblox.Vector3

return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local GrassFill = T.requireSrc("shared/Logic/GrassFill")
	local PlazaData = T.requireSrc("shared/PlazaData")
	local PlazaLayout = T.requireSrc("shared/PlazaLayout")
	local ORIGIN = PlazaLayout.ORIGIN

	describe("GrassFill", function()
		it("lays each block just under its grass, the whole rectangle across", function()
			local r = { x0 = -8, x1 = 12, z0 = 4, z1 = 16, top = 0.12 }
			local block = GrassFill.blocks({ r }, ORIGIN)[1]
			local top = block.cf.Position.Y + block.size.Y / 2
			expect(top).toBeNear(r.top - GrassFill.SINK, 1e-6)
			expect(top).toBeLessThan(r.top)
			expect(block.size.X).toBeNear(20, 1e-6)
			expect(block.size.Z).toBeNear(12, 1e-6)
			expect(block.cf.Position.X).toBeNear(2 + ORIGIN.X, 1e-6)
			expect(block.cf.Position.Z).toBeNear(10 + ORIGIN.Z, 1e-6)
		end)

		it("tells a rectangle on the terrain's grid from one off it", function()
			expect(GrassFill.onGrid({ x0 = -8, x1 = 12, z0 = 4, z1 = 16, top = 0 }, ORIGIN)).toBe(
				true
			)
			expect(GrassFill.onGrid({ x0 = -8, x1 = 13, z0 = 4, z1 = 16, top = 0 }, ORIGIN)).toBe(
				false
			)
			expect(
				GrassFill.onGrid(
					{ x0 = -8, x1 = 12, z0 = 4, z1 = 16, top = 0 },
					Vector3.new(0, 0, 2)
				)
			).toBe(false)
		end)

		it("has grass on the plaza, every rectangle on the grid and none on another", function()
			local rects = PlazaData.grass
			expect(#rects).toBeGreaterThan(100)
			local area = 0
			for i, r in rects do
				assert(r.x1 > r.x0 and r.z1 > r.z0, `grass {i} is empty`)
				assert(GrassFill.onGrid(r, ORIGIN), `grass {i} is off the terrain's grid`)
				area += (r.x1 - r.x0) * (r.z1 - r.z0)
				for j = i + 1, #rects do
					local o = rects[j]
					local apart = r.x1 <= o.x0 or o.x1 <= r.x0 or r.z1 <= o.z0 or o.z1 <= r.z0
					assert(apart, `grass {i} lies on grass {j}`)
				end
			end
			expect(area).toBeGreaterThan(100000)
		end)

		it("keeps the grass out of the water", function()
			local layout = PlazaLayout.build()
			local boxes = {}
			for _, piece in layout.pieces do
				if piece.group == "Water" and not piece.hidden then
					local lo = Vector3.new(math.huge, 0, math.huge)
					local hi = -lo
					local h = piece.size / 2
					for _, sx in { -1, 1 } do
						for _, sy in { -1, 1 } do
							for _, sz in { -1, 1 } do
								local p = piece.cf * Vector3.new(sx * h.X, sy * h.Y, sz * h.Z)
								lo = lo:Min(p)
								hi = hi:Max(p)
							end
						end
					end
					table.insert(boxes, { lo = lo, hi = hi, name = piece.name })
				end
			end
			expect(#boxes).toBeGreaterThan(100)
			for i, r in PlazaData.grass do
				for _, b in boxes do
					local apart = r.x1 <= b.lo.X
						or b.hi.X <= r.x0
						or r.z1 <= b.lo.Z
						or b.hi.Z <= r.z0
					local below = b.hi.Y <= r.top - 4 or b.lo.Y >= r.top + 4
					assert(apart or below, `grass {i} grows in the {b.name}`)
				end
			end
		end)
	end)
end
