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

		it("moves the first step on only with your own hit over the nail", function()
			expect(Tutorial.strikeCounts({ quality = "Perfect", auto = false })).toBe(true)
			expect(Tutorial.strikeCounts({ quality = "Good", auto = false })).toBe(true)
			-- a miss or an off-centre hit leaves the line up
			expect(Tutorial.strikeCounts({ quality = "Off", auto = false })).toBe(false)
			expect(Tutorial.strikeCounts({ quality = "Miss", auto = false })).toBe(false)
			-- AUTO's strikes aren't yours
			expect(Tutorial.strikeCounts({ quality = "Perfect", auto = true })).toBe(false)
		end)

		it("keeps each step up long enough to read", function()
			expect(Tutorial.READ_TIME >= 1.5).toBe(true)
			-- a strike before then doesn't count at all
			expect(Tutorial.timing("strike", 0)).toBe("drop")
			expect(Tutorial.timing("strike", Tutorial.READ_TIME - 0.1)).toBe("drop")
			expect(Tutorial.timing("strike", Tutorial.READ_TIME)).toBe("now")
			-- anything else counts once the time is up
			for _, event in { "nail", "auto", "tab", "combine" } do
				expect(Tutorial.timing(event :: any, 0.5)).toBe("later")
				expect(Tutorial.timing(event :: any, Tutorial.READ_TIME + 1)).toBe("now")
			end
			-- Next is a button you pressed: it counts at once
			expect(Tutorial.timing("next", 0)).toBe("now")
		end)

		it("says the user's lines, in order, with no titles", function()
			local lines = {
				"Tap strike when the hammer is directly above the nail!",
				"Breaking slabs gives you materials to upgrade your hammer and lets you earn coins.\nRarer slabs are harder to break.",
				"Press AUTO! It breaks materials which are common, based on your luck stat.",
				"Materials you break can be used to upgrade your hammer! The rarer they are, the better their stats. Click the hammer tab.",
				"For now, here are 3 materials you can use. Click Auto add to add them to your hammer, then click Combine!",
				"That's the main gameplay! You can also check the market and the wheel to buy or roll potions.\nYou get one roll every day, so be sure to check it out daily!",
			}
			expect(#Tutorial.STEPS).toBe(#lines)
			local seen = {}
			for i, step in Tutorial.STEPS do
				expect(Tutorial.plain(step.text)).toBe(lines[i])
				expect((step :: any).title).toBe(nil)
				expect(seen[step.id]).toBe(nil)
				seen[step.id] = true
			end
		end)

		it("moves on when the player does what a step asks", function()
			local strike = indexOf("strike")
			expect(Tutorial.advance(strike, "strike")).toBe(strike + 1)
			local slab = indexOf("break")
			expect(Tutorial.advance(slab, "nail")).toBe(slab + 1)
			local auto = indexOf("auto")
			expect(Tutorial.advance(auto, "auto")).toBe(auto + 1)
			local hammer = indexOf("hammer")
			expect(Tutorial.advance(hammer, "tab", "hammer")).toBe(hammer + 1)
			local build = indexOf("build")
			expect(Tutorial.advance(build, "combine")).toBe(build + 1)
		end)

		it("ignores anything else on a step that waits", function()
			local strike = indexOf("strike")
			expect(Tutorial.advance(strike, "next")).toBe(strike)
			expect(Tutorial.advance(strike, "nail")).toBe(strike)
			local slab = indexOf("break")
			expect(Tutorial.advance(slab, "strike")).toBe(slab)
			expect(Tutorial.advance(slab, "next")).toBe(slab)
			local build = indexOf("build")
			expect(Tutorial.advance(build, "next")).toBe(build)
			expect(Tutorial.advance(build, "tab", "hammer")).toBe(build)
			expect(Tutorial.hasNext(Tutorial.STEPS[build], "hammer")).toBe(false)
		end)

		it("lets the AUTO step go on with Next too", function()
			local auto = indexOf("auto")
			expect(Tutorial.advance(auto, "next")).toBe(auto + 1)
			expect(Tutorial.advance(auto, "strike")).toBe(auto)
			expect(Tutorial.hasNext(Tutorial.STEPS[auto], "work")).toBe(true)
		end)

		it("moves the Hammer step on as the Hammer tab opens, with no Next", function()
			local hammer = indexOf("hammer")
			local step = Tutorial.STEPS[hammer]
			expect(step.tab).toBe("hammer")
			expect(step.waitFor).toBe("tab")
			-- its ring goes round the Hammer tab
			expect(step.targets and step.targets[1]).toBe("tab:hammer")
			for _, tab in { "work", "materials", "hammer" } do
				expect(Tutorial.hasNext(step, tab)).toBe(false)
			end
			expect(Tutorial.advance(hammer, "next")).toBe(hammer)
			expect(Tutorial.advance(hammer, "tab", "materials")).toBe(hammer)
			expect(Tutorial.advance(hammer, "tab", "hammer")).toBe(hammer + 1)
		end)

		it("moves a step that only tells on with Next", function()
			local more = indexOf("more")
			expect(Tutorial.hasNext(Tutorial.STEPS[more], "hammer")).toBe(true)
			expect(Tutorial.advance(more, "strike")).toBe(more)
			expect(Tutorial.advance(more, "next")).toBe(more + 1)
		end)

		it("ends after the last step", function()
			local last = #Tutorial.STEPS
			expect(Tutorial.finished(last)).toBe(false)
			expect(Tutorial.finished(Tutorial.advance(last, "next"))).toBe(true)
			-- past the end nothing moves
			expect(Tutorial.advance(last + 1, "next")).toBe(last + 1)
		end)

		it("gives three materials on the build step, which Auto Add puts in", function()
			local Build = T.requireSrc("shared/Logic/Build")
			local Parts = T.requireSrc("shared/Logic/Parts")
			local Config = T.requireSrc("shared/Config")
			local gifts = 0
			for _, step in Tutorial.STEPS do
				if step.gift then
					gifts += 1
					expect(step.waitFor).toBe("combine")
					expect(step.tab).toBe("hammer")
				end
			end
			expect(gifts).toBe(1)
			expect(#Tutorial.GIFT).toBe(3)
			local stash = {}
			for _, key in Tutorial.GIFT do
				expect(Parts.valid(key)).toBe(true)
				stash[key] = 1
			end
			-- a new player's hammer: every slot empty (the starter's parts)
			local picks = Build.autoPicks({ hammer = {}, materials = stash } :: any)
			for i, slot in Parts.SLOTS do
				local key = Tutorial.GIFT[i]
				expect(picks[slot]).toBe(key)
				expect(Parts.score(key, slot)).toBeGreaterThan(
					Parts.score(Config.STARTER_BUILD[slot], slot)
				)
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
			-- a newline starts a new line
			expect(Tutorial.rich("One.\nTwo.", "FFD040")).toBe("One.<br />Two.")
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
