-- Material cards show their rarity more the rarer they are (the mockups'
-- M2): glow behind the slab, a rim, a wash, a glow round the card, and for
-- the rarest a breath and a drifting rim.
return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local RarityAura = T.requireSrc("shared/Logic/RarityAura")
	local Config = T.requireSrc("shared/Config")

	local function aura(id: string)
		return RarityAura.of(Config.RARITIES, id)
	end

	describe("RarityAura.of", function()
		it("leaves Common and Uncommon cards plain", function()
			for _, id in { "Common", "Uncommon" } do
				local a = aura(id)
				expect(a.slabGlow).toBe(nil)
				expect(a.wash).toBe(nil)
				expect(a.outer).toBe(nil)
				expect(a.rimColors).toBe(nil)
				expect(a.pulse).toBe(false)
			end
		end)

		it("adds one thing at a time up the ladder", function()
			expect(aura("Rare").slabGlow ~= nil).toBe(true)
			expect(aura("Rare").rimColors ~= nil).toBe(true)
			expect(aura("Rare").wash).toBe(nil)
			expect(aura("Epic").wash ~= nil).toBe(true)
			expect(aura("Epic").outer).toBe(nil)
			expect(aura("Legendary").outer ~= nil).toBe(true)
			expect(aura("Legendary").pulse).toBe(false)
			expect(aura("Mythic").pulse).toBe(true)
			expect(aura("Mythic").drift).toBe(0)
			expect(aura("Cosmic").drift).toBe(12)
			expect(aura("Transcendent").drift).toBe(26)
		end)

		it("glows harder the rarer the material", function()
			local last = 0
			for _, r in Config.RARITIES do
				local a = aura(r.id)
				local g = a.slabGlow or 0
				expect(g >= last).toBe(true)
				last = g
			end
			expect(aura("Celestial").slabGlow).toBeNear(0.1 + 9 * 0.04)
			-- and stop growing there, so the rarest don't wash the card out
			expect(aura("Omnipotent").slabGlow).toBeNear(0.1 + 9 * 0.04)
			expect(aura("Omnipotent").wash).toBeNear(0.16 + 0.02 * 9)
		end)

		it("gives every rarity past Mythic a thicker rim of several colours", function()
			for _, r in Config.RARITIES do
				if r.order > 6 then
					local a = aura(r.id)
					expect(#(a.rimColors :: { string }) >= 3).toBe(true)
					expect(a.rimWidth).toBe(2.2)
				end
			end
			expect(aura("Omnipotent").drift).toBe(30)
			expect(aura("Eternal").drift).toBe(0)
			expect(#(aura("Mythic").rimColors :: { string })).toBe(1)
			expect(aura("Mythic").rimWidth).toBe(1.6)
		end)

		it("uses each rarity's own colour", function()
			for _, r in Config.RARITIES do
				expect(aura(r.id).color).toBe(r.color)
			end
		end)
	end)

	describe("RarityAura breathing", function()
		it("keeps the calm ones still", function()
			local a = aura("Legendary")
			expect(RarityAura.breath(a, 1.3, 0)).toBe(1)
			local outer, slab = RarityAura.glows(a, 0)
			expect(outer).toBe(1)
			expect(slab).toBe(1)
		end)

		it("breathes the rare ones between their bounds, once per period", function()
			local a = aura("Mythic")
			local lo, hi = 1, 0
			for i = 0, 240 do
				local p = RarityAura.breath(a, i * a.period / 240, 0.4)
				local outer, slab = RarityAura.glows(a, p)
				lo, hi = math.min(lo, outer), math.max(hi, outer)
				expect(slab >= 0.7 - 1e-9 and slab <= 1 + 1e-9).toBe(true)
			end
			expect(lo).toBeNear(0.55, 1e-3)
			expect(hi).toBeNear(1, 1e-3)
			expect(RarityAura.breath(a, 0.7, 0.4)).toBeNear(
				RarityAura.breath(a, 0.7 + a.period, 0.4)
			)
		end)

		it("sways the rim's hue within its drift and brightens it with the breath", function()
			local a = aura("Transcendent")
			for i = 0, 100 do
				local shift, bright = RarityAura.tone(a, i * 0.1, 1, 1)
				expect(math.abs(shift) <= 26 + 1e-9).toBe(true)
				expect(bright).toBeNear(1.18)
			end
			local shift, bright = RarityAura.tone(aura("Mythic"), 1, 0, 1)
			expect(shift).toBe(0)
			expect(bright).toBe(1)
		end)
	end)
end
