-- The menus' material cube: it goes back where it was exported round its
-- centre, whatever turn the import left its corners in, and scales to the
-- size asked for; every material has cube maps once they are uploaded.
local roblox = require("@lune/roblox")
local Vector3 = roblox.Vector3
local CFrame = roblox.CFrame

return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local CubeSkin = T.requireSrc("shared/CubeSkin")
	local CubeAsset = T.requireSrc("shared/CubeAsset")
	local SlabAsset = T.requireSrc("shared/SlabAsset")

	local function near(a: any, b: any): boolean
		return (a - b).Magnitude < 1e-4
	end

	local spec = nil
	for _, part in SlabAsset.parts do
		if part.name == CubeSkin.NAME then
			spec = part
		end
	end

	describe("CubeSkin.place", function()
		it("centres an unturned cube on its exported bounds, at the size asked", function()
			local cf, size = CubeSkin.place(CFrame.identity, 3)
			expect(near(size, Vector3.new(3, 3, 3))).toBe(true)
			if spec then
				local k = 3 / (spec.max.X - spec.min.X)
				expect(near(cf.Position, (spec.min + spec.max) / 2 * k)).toBe(true)
			else
				expect(near(cf.Position, Vector3.zero)).toBe(true)
			end
		end)

		it("keeps the import's turn of the mesh's corners", function()
			local turn = CFrame.Angles(0, math.pi / 2, 0)
			local cf, size = CubeSkin.place(turn, 2)
			expect(near(cf.LookVector, turn.LookVector)).toBe(true)
			expect(near(size, Vector3.new(2, 2, 2))).toBe(true)
		end)
	end)

	describe("CubeAsset", function()
		it("has a cube colour map for every material, once any are uploaded", function()
			if next(CubeAsset.colorMaps) == nil then
				return -- not uploaded yet: the menus show plain cubes
			end
			local Config = T.requireSrc("shared/Config")
			for _, material in Config.MATERIALS do
				expect(CubeAsset.colorMaps[material.id] ~= nil).toBe(true)
			end
		end)
	end)

	describe("without the meshes loaded", function()
		it("makes nothing, so the menus build a plain cube", function()
			local part = CubeSkin.make("oak", 2)
			expect(part).toBe(nil)
		end)
	end)
end
