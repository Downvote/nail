-- The first-join tutorial: only new players get it, each step moves on
-- when the player does what it asks (or with Next when it only tells), and
-- it ends after the last step.
return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local Tutorial = T.requireSrc("shared/Logic/Tutorial")

	local function indexOf(id: string): number
		for i, step in Tutorial.STEPS do
			if step.id == id then
				return i
			end
		end
		error(`no step {id}`)
	end

	describe("Tutorial", function()
		it("runs for a new profile only", function()
			expect(Tutorial.shouldRun({ tutorialDone = false })).toBe(true)
			expect(Tutorial.shouldRun({ tutorialDone = true })).toBe(false)
			-- saved before the tutorial existed: they've played already
			expect(Tutorial.shouldRun({})).toBe(false)
			expect(Tutorial.shouldRun(nil)).toBe(false)
		end)

		it("starts with striking", function()
			expect(Tutorial.STEPS[1].waitFor).toBe("strike")
		end)

		it("moves on when the player does what a step asks", function()
			local strike = indexOf("strike")
			expect(Tutorial.advance(strike, "strike")).toBe(strike + 1)
			local drive = indexOf("drive")
			expect(Tutorial.advance(drive, "nail")).toBe(drive + 1)
		end)

		it("ignores anything else on a step that waits", function()
			local strike = indexOf("strike")
			expect(Tutorial.advance(strike, "next")).toBe(strike)
			expect(Tutorial.advance(strike, "nail")).toBe(strike)
			local drive = indexOf("drive")
			expect(Tutorial.advance(drive, "strike")).toBe(drive)
		end)

		it("waits for the right tab", function()
			local hammer = indexOf("hammer")
			expect(Tutorial.advance(hammer, "tab", "materials")).toBe(hammer)
			expect(Tutorial.advance(hammer, "tab", "hammer")).toBe(hammer + 1)
		end)

		it("moves a step that only tells on with Next", function()
			local find = indexOf("find")
			expect(Tutorial.advance(find, "strike")).toBe(find)
			expect(Tutorial.advance(find, "next")).toBe(find + 1)
		end)

		it("ends after the last step", function()
			local last = #Tutorial.STEPS
			expect(Tutorial.finished(last)).toBe(false)
			expect(Tutorial.finished(Tutorial.advance(last, "next"))).toBe(true)
			-- past the end nothing moves
			expect(Tutorial.advance(last + 1, "next")).toBe(last + 1)
		end)

		it("gives every step a title, words and a place", function()
			local seen = {}
			for _, step in Tutorial.STEPS do
				expect(#step.title > 0).toBe(true)
				expect(#step.text > 0).toBe(true)
				expect(step.where == "top" or step.where == "bottom").toBe(true)
				expect(seen[step.id]).toBe(nil)
				seen[step.id] = true
				if step.waitFor == "tab" then
					expect(type(step.tab)).toBe("string")
				end
			end
		end)

		it("keeps every line short", function()
			for _, step in Tutorial.STEPS do
				expect(#Tutorial.plain(step.text) <= 72).toBe(true)
				expect(#step.title <= 16).toBe(true)
			end
		end)

		it("picks out starred words in gold", function()
			expect(Tutorial.rich("Tap *STRIKE* now.", "FFD040")).toBe(
				'Tap <font color="#FFD040">STRIKE</font> now.'
			)
			expect(Tutorial.rich("*a* and *b*", "FFD040")).toBe(
				'<font color="#FFD040">a</font> and <font color="#FFD040">b</font>'
			)
			-- markup in the words stays plain text
			expect(Tutorial.rich("1 < 2 & *x*", "FFD040")).toBe(
				'1 &lt; 2 &amp; <font color="#FFD040">x</font>'
			)
			expect(Tutorial.plain("Tap *STRIKE* now.")).toBe("Tap STRIKE now.")
		end)

		it("shows the hit ring only on the steps that ask for strikes", function()
			for _, step in Tutorial.STEPS do
				local strikes = step.waitFor == "strike" or step.waitFor == "nail"
				expect(step.cue == true).toBe(strikes)
			end
		end)

		it("closes the ring on the nail as the hammer passes over it", function()
			local lead, flash, spread = Tutorial.CUE_LEAD, Tutorial.CUE_FLASH, Tutorial.CUE_SPREAD
			-- too early: nothing yet
			local early = Tutorial.cue(lead + 0.1)
			expect(early.ring).toBe(0)
			expect(early.lit).toBe(0)
			-- it shows full size and faint, and closes at an even speed
			local first = Tutorial.cue(lead)
			expect(first.scale).toBeNear(1 + spread, 1e-9)
			expect(first.ring).toBe(0)
			local half = Tutorial.cue(lead / 2)
			expect(half.scale).toBeNear(1 + spread / 2, 1e-9)
			-- the further from the head ring, the fainter
			expect(half.ring).toBeNear(0.5, 1e-9)
			expect(Tutorial.cue(lead * 0.9).ring).toBeLessThan(Tutorial.cue(lead * 0.1).ring)
			-- they meet with the head ring lit: strike now
			local now = Tutorial.cue(0)
			expect(now.scale).toBe(1)
			expect(now.ring).toBe(1)
			expect(now.lit).toBe(1)
			-- the light fades just after, then it's gone
			local after = Tutorial.cue(-flash / 2)
			expect(after.lit).toBeNear(0.5, 1e-9)
			expect(Tutorial.cue(-flash - 0.01).ring).toBe(0)
			-- always closing, never opening, on the way in
			local last = math.huge
			for i = 0, 60 do
				local cue = Tutorial.cue(lead * (1 - i / 60))
				expect(cue.scale <= last).toBe(true)
				last = cue.scale
			end
		end)
	end)
end
