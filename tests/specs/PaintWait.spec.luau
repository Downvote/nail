-- Holding things on your bench back until their paint is in: the block
-- there when you join waits up to its own deadline, however the sway
-- stands, while the next block after a split waits only as long as it can
-- still land before the hammer swings; a new hammer goes on once it is the
-- final one and painted, or at its deadline whatever.
return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local PaintWait = T.requireSrc("shared/Logic/PaintWait")

	describe("PaintWait", function()
		it("lets the next block wait only until it can still land before the swing", function()
			-- swinging in 2 s, a 0.5 s fall: it must go by 1.5 s from now
			expect(PaintWait.latestDrop(10, 0, 2, 0.5)).toBe(11.5)
		end)

		it("lets the block there when you join wait until its own deadline", function()
			-- the sway has long started when you join: the swing gives it no time
			expect(PaintWait.latestDrop(10, 20, -30, 0.5)).toBe(20)
			expect(PaintWait.latestDrop(10, 20, -30, 0.5) > 10).toBe(true)
		end)

		it("puts a painted final hammer on at once", function()
			expect(PaintWait.hammerGoes(true, true, 10, 20)).toBe(true)
		end)

		it("keeps an unpainted hammer back until its deadline", function()
			expect(PaintWait.hammerGoes(true, false, 10, 20)).toBe(false)
			expect(PaintWait.hammerGoes(true, false, 20, 20)).toBe(true)
		end)

		it("keeps a stand-in hammer back until its deadline, painted or not", function()
			expect(PaintWait.hammerGoes(false, true, 10, 20)).toBe(false)
			expect(PaintWait.hammerGoes(false, true, 21, 20)).toBe(true)
		end)
	end)
end
