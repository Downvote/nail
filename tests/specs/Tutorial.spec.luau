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

		it("counts the steps", function()
			expect(Tutorial.counter(1)).toBe(`1 / {#Tutorial.STEPS}`)
			expect(Tutorial.counter(99)).toBe(`{#Tutorial.STEPS} / {#Tutorial.STEPS}`)
		end)
	end)
end
