-- What each part of the basic hammer wears: its material's own hammer look
-- (on the worn mesh), else the material's slab look, else its colour map as
-- a plain texture, else just its colour. The looks replicate a moment after
-- you join, so a hammer built before they are in wears a fallback; its key
-- records what each part wore, so the hammer is drawn again once the looks
-- arrive.
return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local HammerDress = T.requireSrc("shared/Logic/HammerDress")

	local function has(own: boolean, slab: boolean, map: boolean)
		return { material = true, own = own, slab = slab, map = map }
	end

	describe("HammerDress", function()
		it("prefers the hammer's own look, then the slab's, then the colour map", function()
			expect(HammerDress.paint(has(true, true, true))).toBe("own")
			expect(HammerDress.paint(has(false, true, true))).toBe("slab")
			expect(HammerDress.paint(has(false, false, true))).toBe("map")
			expect(HammerDress.paint(has(false, false, false))).toBe("plain")
		end)

		it("leaves an empty slot as it is", function()
			local none = { material = false, own = true, slab = true, map = true }
			expect(HammerDress.paint(none)).toBe("none")
		end)

		it("keys a hammer differently once a part's look arrives", function()
			-- at join: the looks aren't in yet, the colour maps are
			local early = HammerDress.key({
				HammerDress.paint(has(false, false, true)),
				HammerDress.paint(has(false, false, true)),
			})
			-- a moment later the head's own look is in
			local later = HammerDress.key({
				HammerDress.paint(has(true, true, true)),
				HammerDress.paint(has(false, false, true)),
			})
			expect(early == later).toBe(false)
			-- and nothing changing keeps the key
			local again = HammerDress.key({
				HammerDress.paint(has(true, true, true)),
				HammerDress.paint(has(false, false, true)),
			})
			expect(again).toBe(later)
		end)
	end)
end
