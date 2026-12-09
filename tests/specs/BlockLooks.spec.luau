-- Block looks: every material is dressed, in the family the sheet gives it,
-- and its detail stays on the block's faces, clear of the nail's lane and
-- standing off the faces it lies on.
local roblox = require("@lune/roblox")
local Vector3 = roblox.Vector3

return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local BlockLooks = T.requireSrc("shared/BlockLooks")
	local Materials = T.requireSrc("shared/Logic/Materials")
	local Bevel = T.requireSrc("shared/Bevel")

	local SIZE = Vector3.new(9.6, 0.72, 3.2) -- the bench's block
	local CHAMFER = Bevel.chamfer(SIZE, "X", 0.13, 0.03, 0.28)
	local FAMILY = {
		balsa = "wood",
		pine = "wood",
		oak = "wood",
		brick = "stone",
		concrete = "stone",
		granite = "stone",
		steel = "steel",
		titanium = "iron",
		obsidian = "obsidian",
		adamantite = "mythril",
	}

	local function corners(detail: any): { any }
		local list = {}
		local h = detail.size / 2
		for _, sx in { -1, 1 } do
			for _, sy in { -1, 1 } do
				for _, sz in { -1, 1 } do
					table.insert(list, detail.offset * Vector3.new(sx * h.X, sy * h.Y, sz * h.Z))
				end
			end
		end
		return list
	end

	-- How far the detail reaches along `normal` either side of its centre.
	local function reach(detail: any, normal: any): number
		local cf, h = detail.offset, detail.size / 2
		return math.abs(cf.XVector:Dot(normal)) * h.X
			+ math.abs(cf.YVector:Dot(normal)) * h.Y
			+ math.abs(cf.ZVector:Dot(normal)) * h.Z
	end

	local function onTop(detail: any): boolean
		return detail.offset.Position.Y > SIZE.Y / 2 - 0.1
	end

	describe("looks", function()
		it("gives every material the family the sheet does", function()
			for index = 1, Materials.count() do
				local material = Materials.get(index)
				local family = FAMILY[material.id]
				expect(family ~= nil).toBeTruthy()
				expect(BlockLooks.look(material).family).toBe(family)
			end
		end)

		it("gives each material a shade of its own", function()
			local seen = {}
			for index = 1, Materials.count() do
				local hex = BlockLooks.look(Materials.get(index)).color:ToHex()
				expect(seen[hex]).toBe(nil)
				seen[hex] = true
			end
		end)

		it("dresses endless levels as the material they repeat", function()
			local last = Materials.get(Materials.count())
			local endless = Materials.get(Materials.count() + 3)
			expect(BlockLooks.look(endless).id).toBe(BlockLooks.look(last).id)
			expect(#BlockLooks.details(endless, SIZE, CHAMFER)).toBe(
				#BlockLooks.details(last, SIZE, CHAMFER)
			)
		end)
	end)

	describe("detail", function()
		for index = 1, Materials.count() do
			local material = Materials.get(index)
			local details = BlockLooks.details(material, SIZE, CHAMFER)

			it(`{material.id} has some`, function()
				expect(#details).toBeGreaterThan(4)
			end)

			it(`{material.id} is the same every time`, function()
				local again = BlockLooks.details(material, SIZE, CHAMFER)
				expect(#again).toBe(#details)
				for i, detail in details do
					expect(again[i].offset == detail.offset).toBeTruthy()
					expect(again[i].size == detail.size).toBeTruthy()
				end
			end)

			it(`{material.id} stands off its face, sunk into the block`, function()
				for _, detail in details do
					local top = onTop(detail)
					local normal = if top then Vector3.new(0, 1, 0) else Vector3.new(0, 0, 1)
					local face = if top then SIZE.Y / 2 else SIZE.Z / 2
					local centre = detail.offset.Position:Dot(normal)
					local out = reach(detail, normal)
					expect(centre + out - face).toBeGreaterThan(0.02 - 1e-4)
					expect(centre - out).toBeLessThan(face)
				end
			end)

			it(`{material.id} stays on the flat of its face`, function()
				for _, detail in details do
					local top = onTop(detail)
					for _, corner in corners(detail) do
						expect(math.abs(corner.X)).toBeLessThan(SIZE.X / 2)
						if top then
							expect(math.abs(corner.Z)).toBeLessThan(SIZE.Z / 2 - CHAMFER + 1e-4)
						else
							expect(math.abs(corner.Y)).toBeLessThan(SIZE.Y / 2 - CHAMFER + 1e-4)
						end
					end
				end
			end)

			it(`{material.id} keeps out of the nail's lane`, function()
				for _, detail in details do
					if onTop(detail) then
						for _, corner in corners(detail) do
							expect(math.abs(corner.Z)).toBeGreaterThan(BlockLooks.LANE - 1e-4)
						end
					end
				end
			end)

			it(`{material.id} splits into halves that keep within them`, function()
				for _, side in { -1, 1 } do
					local lo = if side < 0 then -SIZE.X / 2 else 0.04
					local hi = if side < 0 then -0.04 else SIZE.X / 2
					for _, detail in BlockLooks.cut(details, lo, hi) do
						for _, corner in corners(detail) do
							expect(corner.X).toBeGreaterThan(lo - 1e-4)
							expect(corner.X).toBeLessThan(hi + 1e-4)
						end
					end
				end
			end)
		end
	end)
end
