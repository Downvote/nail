-- Studio's status line counts what changes the screen (request: "there is
-- a flickering shadow that appears every few seconds across all
-- graphics"), so a screenshot shows whether one of them keeps happening.
return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local StudioCount = T.requireSrc("client/StudioCount")

	describe("StudioCount", function()
		it("counts each name on its own", function()
			StudioCount.reset()
			StudioCount.bump("lighting", "Brightness")
			StudioCount.bump("lighting", "Ambient")
			StudioCount.bump("hammer")
			expect(StudioCount.get("lighting")).toBe(2)
			expect(StudioCount.get("hammer")).toBe(1)
			expect(StudioCount.get("courtyard")).toBe(0)
		end)

		it("says what changed last and how long ago", function()
			StudioCount.reset()
			StudioCount.bump("lighting", "Brightness")
			local now = os.clock() + 41.6
			expect(StudioCount.text({ "lighting" }, now)).toBe("lighting 1 (Brightness, 41s ago)")
		end)

		it(
			"leaves out the which when there isn't one, and shows a zero for what never happened",
			function()
				StudioCount.reset()
				StudioCount.bump("hammer")
				local now = os.clock() + 3.2
				expect(StudioCount.text({ "hammer", "courtyard" }, now)).toBe(
					"hammer 1 (3s ago) · courtyard 0"
				)
			end
		)
	end)
end
