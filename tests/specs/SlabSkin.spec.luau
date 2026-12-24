-- The painted slab meshes: each part goes back where it was exported round
-- the whole block's centre, whatever turn the import left its corners in,
-- and stretches with the block; the halves are the whole block's two ends.
local roblox = require("@lune/roblox")
local Vector3 = roblox.Vector3
local CFrame = roblox.CFrame

return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local SlabSkin = T.requireSrc("shared/SlabSkin")
	local SlabAsset = T.requireSrc("shared/SlabAsset")
	local BlockLooks = T.requireSrc("shared/BlockLooks")

	local function near(a: any, b: any): boolean
		return (a - b).Magnitude < 1e-4
	end

	local specs = {}
	for _, part in SlabAsset.parts do
		specs[part.name] = part
	end

	describe("SlabAsset", function()
		it("is the bench's block, whole and in two halves", function()
			expect(near(SlabAsset.size, BlockLooks.SIZE)).toBe(true)
			expect(specs.Block ~= nil and specs.BlockLeft ~= nil and specs.BlockRight ~= nil).toBe(
				true
			)
			expect(near(specs.Block.max - specs.Block.min, SlabAsset.size)).toBe(true)
			expect(near(specs.BlockLeft.min, specs.Block.min)).toBe(true)
			expect(near(specs.BlockRight.max, specs.Block.max)).toBe(true)
			-- the halves stop just short of the middle, one each side
			expect(specs.BlockLeft.max.X < 0 and specs.BlockLeft.max.X > -0.1).toBe(true)
			expect(specs.BlockRight.min.X > 0 and specs.BlockRight.min.X < 0.1).toBe(true)
		end)

		it("carries the textured nail, head and shank meeting at the nail's origin", function()
			local Config = T.requireSrc("shared/Config")
			local head, shank = specs.NailHead, specs.NailShank
			expect(head ~= nil and shank ~= nil).toBe(true)
			-- the head as wide across its flats as the part-built nail's
			local across = head.max - head.min
			expect(math.abs(across.X - 2 * Config.NAIL_HEAD_RADIUS) < 1e-3).toBe(true)
			expect(math.abs(across.Z - 2 * Config.NAIL_HEAD_RADIUS) < 1e-3).toBe(true)
			-- the head above the origin, the shank below it, round the same axis
			expect(math.abs(head.min.Y) < 1e-4 and head.max.Y > 0).toBe(true)
			expect(math.abs(shank.max.Y) < 1e-4 and shank.min.Y < -Config.NAIL_EXPOSED * 0.5).toBe(
				true
			)
			expect(near((head.min + head.max) * Vector3.new(1, 0, 1), Vector3.zero)).toBe(true)
			expect(near((shank.min + shank.max) * Vector3.new(1, 0, 1), Vector3.zero)).toBe(true)
			expect(shank.max.X < head.max.X).toBe(true)
		end)

		it("has a colour map for every material", function()
			local Config = T.requireSrc("shared/Config")
			for _, material in Config.MATERIALS do
				expect(SlabAsset.colorMaps[material.id] ~= nil).toBe(true)
			end
		end)
	end)

	describe("SlabSkin.place", function()
		it("puts an unturned part on its exported bounds", function()
			for name, spec in specs do
				local cf, size = SlabSkin.place(name, CFrame.identity, SlabAsset.size)
				expect(near(cf.Position, (spec.min + spec.max) / 2)).toBe(true)
				expect(near(size, spec.max - spec.min)).toBe(true)
			end
		end)

		it("sizes a turned part along its own axes", function()
			local turn = CFrame.Angles(0, math.pi / 2, 0)
			local cf, size = SlabSkin.place("Block", turn, SlabAsset.size)
			expect(near(size, Vector3.new(SlabAsset.size.Z, SlabAsset.size.Y, SlabAsset.size.X))).toBe(
				true
			)
			-- and the turned box still covers the block exactly
			local reach = cf:VectorToWorldSpace(size)
			expect(
				near(
					Vector3.new(math.abs(reach.X), math.abs(reach.Y), math.abs(reach.Z)),
					SlabAsset.size
				)
			).toBe(true)
		end)

		it("stretches with the block", function()
			local big = SlabAsset.size * Vector3.new(2, 1, 1.5)
			local cf, size = SlabSkin.place("BlockRight", CFrame.identity, big)
			local spec = specs.BlockRight
			expect(near(size, (spec.max - spec.min) * Vector3.new(2, 1, 1.5))).toBe(true)
			expect(near(cf.Position, (spec.min + spec.max) / 2 * Vector3.new(2, 1, 1.5))).toBe(true)
		end)
	end)

	describe("SlabSkin.length", function()
		it("is a share of the block's length, never longer", function()
			for id, share in SlabAsset.lengths do
				expect(type(id) == "string" and share > 0.2 and share < 1).toBe(true)
			end
		end)

		it("is the whole block for a material with no length of its own", function()
			expect(SlabSkin.length("no-such-material")).toBe(1)
			local size = SlabSkin.sized("no-such-material", SlabAsset.size)
			expect(near(size, SlabAsset.size)).toBe(true)
		end)

		it("narrows only the length, the same for endless levels", function()
			for id, share in SlabAsset.lengths do
				local size = SlabSkin.sized(id, SlabAsset.size)
				expect(math.abs(size.X - SlabAsset.size.X * share) < 1e-6).toBe(true)
				expect(size.Y == SlabAsset.size.Y and size.Z == SlabAsset.size.Z).toBe(true)
				expect(SlabSkin.length(id .. "+3")).toBe(share)
			end
		end)

		it("leaves the halves meeting in the middle of a shorter slab", function()
			for id in SlabAsset.lengths do
				local size = SlabSkin.sized(id, SlabAsset.size)
				local left = SlabSkin.place("BlockLeft", CFrame.identity, size)
				local right = SlabSkin.place("BlockRight", CFrame.identity, size)
				expect(math.abs(left.Position.X + right.Position.X) < 1e-4).toBe(true)
				expect(math.abs(right.Position.X - size.X / 4) < 0.05).toBe(true)
			end
		end)
	end)

	describe("the augment tokens", function()
		local Config = T.requireSrc("shared/Config")
		local TokenAsset = T.requireSrc("shared/TokenAsset")

		it("are round, each whole and in two halves", function()
			for _, token in Config.EVERY_TOKEN do
				local whole = SlabSkin.sized(token.id, SlabAsset.size)
				local cf, size = SlabSkin.place("Block", CFrame.identity, whole, token.id)
				expect(size.X).toBeNear(size.Z, 0.01)
				expect(near(cf.Position, Vector3.zero)).toBe(true)
				local left, leftSize = SlabSkin.place("BlockLeft", CFrame.identity, whole, token.id)
				local right, rightSize =
					SlabSkin.place("BlockRight", CFrame.identity, whole, token.id)
				-- the halves stop just short of the middle, one each side
				local gapL = left.Position.X + leftSize.X / 2
				local gapR = right.Position.X - rightSize.X / 2
				expect(gapL < 0 and gapL > -0.1).toBe(true)
				expect(gapR > 0 and gapR < 0.1).toBe(true)
				expect(left.Position.X - leftSize.X / 2).toBeNear(-size.X / 2, 0.01)
				expect(right.Position.X + rightSize.X / 2).toBeNear(size.X / 2, 0.01)
			end
		end)

		it("are as long as they are wide, and hold their nail", function()
			for _, token in Config.EVERY_TOKEN do
				local sized = SlabSkin.sized(token.id, SlabAsset.size)
				expect(sized.X).toBeNear(TokenAsset.size.X, 0.02)
				expect(SlabSkin.dip(token.id)).toBeGreaterThan(-1e-6)
				expect(SlabSkin.dip(token.id)).toBeLessThan(SlabAsset.size.Y / 2)
			end
			expect(SlabSkin.dip("oak")).toBe(0)
		end)

		it("have their paint, a banner style and a picture, as the augments do", function()
			local BannerStyles = T.requireSrc("client/BannerStyles")
			local order = TokenAsset.pictures.order
			for _, token in Config.EVERY_TOKEN do
				expect(TokenAsset.colorMaps[token.id] ~= nil).toBe(true)
				expect(BannerStyles.tokens[token.token] ~= nil).toBe(true)
				expect(table.find(order, token.id) ~= nil).toBe(true)
			end
			for _, augment in Config.EVERY_AUGMENT do
				expect(BannerStyles.tokens[augment.tier] ~= nil).toBe(true)
				expect(table.find(order, augment.id) ~= nil).toBe(true)
			end
			expect(#order).toBe(#Config.EVERY_TOKEN + #Config.EVERY_AUGMENT)
		end)
	end)

	describe("without the meshes loaded", function()
		it("makes nothing, so blocks keep their part-built look", function()
			local part = SlabSkin.make("Block", "oak", SlabAsset.size)
			expect(part).toBe(nil)
			expect(SlabSkin.ready("oak")).toBe(false)
		end)
	end)
end
