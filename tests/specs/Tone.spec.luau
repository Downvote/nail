-- Dimming the bench under the courtyard's even light: nothing changes
-- without it, dark looks are left alone, brighter looks are dimmed more,
-- and the brightest stays above the floor. Every material's slab and
-- every hammer is measured, and the levelled slabs sit in a band the
-- light can show (tools/maps/levels.py). With every colour map's blacks
-- lifted, no slab or hammer is measured near black.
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

		it("never dims a dark look", function()
			expect(Tone.dim(tone.gain, 0.05)).toBe(1)
			expect(tone.most).toBe(1)
		end)

		it("has a measurement for every material's slab and every hammer", function()
			for _, material in Config.MATERIALS do
				if not material.boss then
					expect(LookTone.slabs[material.id] ~= nil).toBe(true)
				end
			end
			for _, hammer in Config.HAMMERS do
				expect(LookTone.hammers[hammer.id] ~= nil).toBe(true)
			end
		end)

		it("keeps every slab between black and white", function()
			local low, high = math.huge, 0
			for _, bright in LookTone.slabs do
				low, high = math.min(low, bright), math.max(high, bright)
			end
			-- no slab is black or white: the slabs painted from the user's slab
			-- sheet keep the sheet's colours, dark and pale ones too, only their
			-- blacks lifted (tools/slabs/paint_slabs.py finish_colour)
			expect(low >= 0.05).toBe(true)
			expect(high <= 0.96).toBe(true)
			-- dark still reads darker than pale
			expect(high / low > 2).toBe(true)
		end)

		it("has no hammer whose look is near black", function()
			for _, bright in LookTone.hammers do
				expect(bright >= 0.15).toBe(true)
			end
		end)

		it("reads endless levels as their base material", function()
			for id, bright in LookTone.slabs do
				expect(Tone.brightEnd("slab", `{id}+3`)).toBe(bright)
				break
			end
			expect(Tone.brightEnd("hammer", "no-such-hammer")).toBe(tone.unknown)
		end)

		it("reads the nail's one look whatever the id", function()
			-- the painted nail (tools/slabs/nail.py): mid-grey steel, measured
			expect(LookTone.nail ~= nil).toBe(true)
			expect(Tone.brightEnd("nail", "nail")).toBe(LookTone.nail)
			expect(Tone.brightEnd("nail", "anything")).toBe(LookTone.nail)
			expect(LookTone.nail > 0.08 and LookTone.nail < 0.4).toBe(true)
		end)

		it("gives a grey tint no brighter than white", function()
			local c = Tone.color(0.5)
			expect(c.R == c.G and c.G == c.B).toBe(true)
			expect(c.R > 0.5 and c.R < 1).toBe(true)
		end)
	end)
end
