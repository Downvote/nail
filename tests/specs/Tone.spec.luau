-- Dimming the bench under the courtyard's even light: nothing changes
-- without it, every painted look is dimmed at least a little, brighter
-- looks more, and the brightest stays above the floor.
return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local Tone = T.requireSrc("shared/Logic/Tone")
	local LookTone = T.requireSrc("shared/LookTone")
	local Config = T.requireSrc("shared/Config")

	local tone = Config.BENCH_TONE

	describe("Tone", function()
		it("leaves the bench alone without the even light", function()
			expect(Tone.dim(1, 0.9)).toBe(1)
			expect(Tone.dim(0, 0.2)).toBe(1)
		end)

		it("dims brighter looks more, within its bounds", function()
			local last = math.huge
			for _, bright in { 0.01, 0.1, 0.2, 0.3, 0.45, 0.6, 0.8, 1 } do
				local dim = Tone.dim(tone.gain, bright)
				expect(dim <= last + 1e-9).toBe(true)
				expect(dim <= tone.most + 1e-9).toBe(true)
				expect(dim >= tone.least - 1e-9).toBe(true)
				last = dim
			end
		end)

		it("puts a mid look's bright end at the target", function()
			local bright = tone.target / (tone.gain * 0.5)
			expect(math.abs(Tone.dim(tone.gain, bright) * tone.gain * bright - tone.target) < 1e-6).toBe(
				true
			)
		end)

		it("has a measurement in range for every measured look", function()
			for _, values in { LookTone.slabs, LookTone.hammers } do
				for _, bright in values do
					expect(bright >= 0 and bright <= 1).toBe(true)
				end
			end
		end)

		it("reads endless levels as their base material", function()
			for id, bright in LookTone.slabs do
				expect(Tone.brightEnd("slab", `{id}+3`)).toBe(bright)
				break
			end
			expect(Tone.brightEnd("hammer", "no-such-hammer")).toBe(tone.unknown)
		end)

		it("gives a grey tint no brighter than white", function()
			local c = Tone.color(0.5)
			expect(c.R == c.G and c.G == c.B).toBe(true)
			expect(c.R > 0.5 and c.R < 1).toBe(true)
		end)
	end)
end
