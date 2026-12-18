-- Lower graphics: the scene's light (sun, outdoor ambient, lamps) dims only
-- when the slider is set low by hand, fully at the lowest levels, less on
-- the way up, never on Automatic.
return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local LowGraphics = T.requireSrc("shared/Logic/LowGraphics")
	local Config = T.requireSrc("shared/Config")

	local S = { full = 3, none = 6, sun = 0.5, outdoor = 0.8, lamps = 0.4 }

	describe("share", function()
		it("leaves Automatic alone", function()
			expect(LowGraphics.share(0, S)).toBe(0)
		end)

		it("dims fully up to the full level", function()
			for level = 1, 3 do
				expect(LowGraphics.share(level, S)).toBe(1)
			end
		end)

		it("dims less on the way up and not at all from the none level", function()
			expect(LowGraphics.share(4, S) > LowGraphics.share(5, S)).toBe(true)
			expect(LowGraphics.share(5, S) > 0).toBe(true)
			for level = 6, 10 do
				expect(LowGraphics.share(level, S)).toBe(0)
			end
		end)
	end)

	describe("scales", function()
		it("are the settings' own at the lowest level and 1 at high levels", function()
			local sun, outdoor, lamps = LowGraphics.scales(1, S)
			expect(sun).toBe(0.5)
			expect(outdoor).toBe(0.8)
			expect(lamps).toBe(0.4)
			sun, outdoor, lamps = LowGraphics.scales(10, S)
			expect(sun).toBe(1)
			expect(outdoor).toBe(1)
			expect(lamps).toBe(1)
		end)

		it("never brighten, and only ever dim as the level falls", function()
			local lastSun, lastOutdoor, lastLamps = 0, 0, 0
			for level = 1, 10 do
				local sun, outdoor, lamps = LowGraphics.scales(level)
				expect(sun >= lastSun and sun <= 1).toBe(true)
				expect(outdoor >= lastOutdoor and outdoor <= 1).toBe(true)
				expect(lamps >= lastLamps and lamps <= 1).toBe(true)
				lastSun, lastOutdoor, lastLamps = sun, outdoor, lamps
			end
		end)
	end)

	describe("bakeOffered", function()
		it(
			"offers the baked courtyard only with the live light, the switch on and both copies uploaded",
			function()
				local CourtyardAsset = T.requireSrc("shared/CourtyardAsset")
				local want = Config.COURTYARD_LIGHT == "future"
					and Config.COURTYARD_LOW_BAKE == true
					and CourtyardAsset.plainAssetId ~= 0
					and CourtyardAsset.future.assetId ~= 0
				expect(LowGraphics.bakeOffered()).toBe(want)
			end
		)
	end)

	describe("bakedLook", function()
		it("bakes below the none level with the slider set by hand", function()
			for level = 1, 5 do
				expect(LowGraphics.bakedLook(level, false, S)).toBe(true)
				expect(LowGraphics.bakedLook(level, true, S)).toBe(true)
			end
		end)

		it("keeps the live light from the none level up", function()
			for level = 6, 10 do
				expect(LowGraphics.bakedLook(level, false, S)).toBe(false)
				expect(LowGraphics.bakedLook(level, true, S)).toBe(false)
			end
		end)

		it("on Automatic bakes only on touch-only devices without bakeOnAutomatic", function()
			expect(LowGraphics.bakedLook(0, true, S)).toBe(true)
			expect(LowGraphics.bakedLook(0, false, S)).toBe(false)
		end)

		it("on Automatic bakes on every device with bakeOnAutomatic", function()
			local A = table.clone(S)
			A.bakeOnAutomatic = true
			expect(LowGraphics.bakedLook(0, true, A)).toBe(true)
			expect(LowGraphics.bakedLook(0, false, A)).toBe(true)
			-- set by hand, the slider still decides
			expect(LowGraphics.bakedLook(S.none, false, A)).toBe(false)
			expect(LowGraphics.bakedLook(S.none - 1, false, A)).toBe(true)
		end)

		it("the game's settings bake on Automatic on a desktop too", function()
			expect(Config.LOW_GRAPHICS.bakeOnAutomatic).toBe(true)
			expect(LowGraphics.bakedLook(0, false)).toBe(true)
		end)

		it("bakes exactly where the game's settings dim the live light", function()
			for level = 1, 10 do
				expect(LowGraphics.bakedLook(level, false)).toBe(LowGraphics.share(level) > 0)
			end
		end)
	end)

	describe("lightShadows", function()
		it("casts lamp shadows only where Roblox draws Future's shadows", function()
			for level = 1, 5 do
				expect(LowGraphics.lightShadows(level, false, S)).toBe(false)
			end
			for level = 6, 10 do
				expect(LowGraphics.lightShadows(level, false, S)).toBe(true)
				expect(LowGraphics.lightShadows(level, true, S)).toBe(true)
			end
		end)

		it("on Automatic casts them except on touch-only devices", function()
			expect(LowGraphics.lightShadows(0, false, S)).toBe(true)
			expect(LowGraphics.lightShadows(0, true, S)).toBe(false)
		end)

		it("never casts them where the baked courtyard shows", function()
			for level = 0, 10 do
				for _, touch in { false, true } do
					expect(LowGraphics.lightShadows(level, touch)).toBe(
						not LowGraphics.bakedLook(level, touch)
					)
				end
			end
		end)
	end)

	describe("benchLight", function()
		local B = { facing = 0.3, facingShare = 0.75 }

		it("mixes the faces toward the camera with the tops by how much of each shows", function()
			expect(math.abs(LowGraphics.benchLight(0.9, B) - (0.75 * 0.3 + 0.25 * 0.9)) < 1e-9).toBe(
				true
			)
		end)

		it(
			"is the paving's light with no faces toward the camera, theirs with only those",
			function()
				expect(LowGraphics.benchLight(0.9, { facing = 0.3, facingShare = 0 })).toBe(0.9)
				expect(LowGraphics.benchLight(0.9, { facing = 0.3, facingShare = 1 })).toBe(0.3)
			end
		)

		it("stays between the two however the share is set", function()
			for _, share in { -1, 0.5, 2 } do
				local light = LowGraphics.benchLight(0.9, { facing = 0.3, facingShare = share })
				expect(light >= 0.3 and light <= 0.9).toBe(true)
			end
		end)
	end)

	describe("the game's settings", function()
		it("dim, but never to dark", function()
			local G = Config.LOW_GRAPHICS
			expect(G.full >= 1 and G.full < G.none and G.none <= 10).toBe(true)
			expect(G.sun > 0.3 and G.sun < 1).toBe(true)
			expect(G.outdoor > 0.3 and G.outdoor < 1).toBe(true)
			expect(G.lamps > 0.2 and G.lamps < 1).toBe(true)
		end)

		it(
			"light the bench under the baked courtyard darker than the paving, as the highest graphics do",
			function()
				local CourtyardAsset = T.requireSrc("shared/CourtyardAsset")
				local B = Config.BAKED_BENCH
				expect(B.facing > 0 and B.facing < CourtyardAsset.future.bench).toBe(true)
				expect(B.facingShare > 0.5 and B.facingShare < 1).toBe(true)
				local light = LowGraphics.benchLight(CourtyardAsset.future.bench)
				expect(light > 0.35 and light < 0.65).toBe(true)
			end
		)

		it("dim at the levels the player found too bright, not at 7 and up", function()
			for level = 1, 6 do
				expect(LowGraphics.share(level)).toBe(1)
			end
			for level = 7, 10 do
				expect(LowGraphics.share(level)).toBe(0)
			end
		end)
	end)
end
