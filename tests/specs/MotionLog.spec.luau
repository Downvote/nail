-- Studio's status line names what moves across the view or comes into it
-- (request: a dark shape that sweeps across the screen every few seconds,
-- with the bench idle too), so a screenshot taken just after one names it.
return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local MotionLog = T.requireSrc("client/MotionLog")

	describe("MotionLog", function()
		it("counts a thing that keeps moving as one sweep", function()
			MotionLog.reset()
			expect(MotionLog.note("a", "Bench.Hammer", "moved", 10)).toBe(true)
			expect(MotionLog.note("a", "Bench.Hammer", "moved", 10.1)).toBe(false)
			expect(MotionLog.note("a", "Bench.Hammer", "moved", 10.2)).toBe(false)
			-- dated from when the sweep began
			expect(MotionLog.text(10.5)).toBe("Bench.Hammer moved 1x (0.5s ago)")
		end)

		it("counts a new sweep once the thing has stood still a while", function()
			MotionLog.reset()
			MotionLog.note("a", "Yard.Shape", "came into view", 0)
			expect(MotionLog.note("a", "Yard.Shape", "came into view", 0 + MotionLog.STILL + 0.1)).toBe(
				true
			)
			expect(MotionLog.text(2)).toBe("Yard.Shape came into view 2x (1.4s ago)")
		end)

		it("counts different things with the same name together", function()
			MotionLog.reset()
			MotionLog.note("a", "Bench.SlabHalf", "moved", 0)
			MotionLog.note("b", "Bench.SlabHalf", "moved", 0)
			expect(MotionLog.text(41.6)).toBe("Bench.SlabHalf moved 2x (41s ago)")
		end)

		it("shows the latest first, and only the latest few", function()
			MotionLog.reset()
			for i = 1, MotionLog.SHOWN + 1 do
				MotionLog.note(`id{i}`, `Thing{i}`, "moved", i)
			end
			local text = MotionLog.text(MotionLog.SHOWN + 1.3)
			local first = string.split(text, " · ")
			expect(#first).toBe(MotionLog.SHOWN)
			expect(first[1]).toBe(`Thing{MotionLog.SHOWN + 1} moved 1x (0.3s ago)`)
			expect(string.find(text, "Thing1 ", 1, true)).toBe(nil)
		end)

		it("says so when nothing has moved", function()
			MotionLog.reset()
			expect(MotionLog.text(5)).toBe("nothing has moved or come into view")
		end)

		it("forgets things not seen for a long while, but keeps their counts", function()
			MotionLog.reset()
			MotionLog.note("a", "Bench.Nail", "moved", 0)
			MotionLog.prune(1000)
			expect(MotionLog.tracked()).toBe(0)
			expect(MotionLog.text(1000)).toBe("Bench.Nail moved 1x (1000s ago)")
		end)
	end)
end
