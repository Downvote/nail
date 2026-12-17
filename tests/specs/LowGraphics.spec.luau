-- Lower graphics: the scene's light dims only when the slider is set low by
-- hand, fully at the lowest levels, less on the way up, never on Automatic.
return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local LowGraphics = T.requireSrc("shared/Logic/LowGraphics")
	local Config = T.requireSrc("shared/Config")

	local S = { full = 3, none = 6, sun = 0.5, outdoor = 0.8 }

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
			local sun, outdoor = LowGraphics.scales(1, S)
			expect(sun).toBe(0.5)
			expect(outdoor).toBe(0.8)
			sun, outdoor = LowGraphics.scales(10, S)
			expect(sun).toBe(1)
			expect(outdoor).toBe(1)
		end)

		it("never brighten, and only ever dim as the level falls", function()
			local lastSun, lastOutdoor = 0, 0
			for level = 1, 10 do
				local sun, outdoor = LowGraphics.scales(level)
				expect(sun >= lastSun and sun <= 1).toBe(true)
				expect(outdoor >= lastOutdoor and outdoor <= 1).toBe(true)
				lastSun, lastOutdoor = sun, outdoor
			end
		end)
	end)

	describe("the game's settings", function()
		it("dim, but never to dark", function()
			local G = Config.LOW_GRAPHICS
			expect(G.full >= 1 and G.full < G.none and G.none <= 10).toBe(true)
			expect(G.sun > 0.3 and G.sun < 1).toBe(true)
			expect(G.outdoor > 0.3 and G.outdoor < 1).toBe(true)
		end)
	end)
end
