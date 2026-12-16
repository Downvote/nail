-- The coins pill counts toward its new value: never past it, never slower
-- than its slowest rate, and a huge jump still lands within half a second.
return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local Tally = T.requireSrc("shared/Logic/Tally")

	local DT = 1 / 60

	local function run(from: number, to: number, seconds: number): (number, number)
		local value = from
		local frames = 0
		while value ~= to and frames < seconds / DT do
			local nextValue = Tally.step(value, to, DT)
			if to > from then
				expect(nextValue >= value).toBe(true)
				expect(nextValue <= to).toBe(true)
			else
				expect(nextValue <= value).toBe(true)
				expect(nextValue >= to).toBe(true)
			end
			value = nextValue
			frames += 1
		end
		return value, frames * DT
	end

	describe("Tally", function()
		it("counts up to the target and stops there", function()
			local value, took = run(100, 160, 3)
			expect(value).toBe(160)
			expect(took).toBeGreaterThan(0.1)
			expect(took).toBeLessThan(2.6)
		end)

		it("counts down when coins are spent", function()
			local value = run(5000, 1200, 3)
			expect(value).toBe(1200)
		end)

		it("lands a huge jump within about half a second", function()
			local value, took = run(0, 2500000, 3)
			expect(value).toBe(2500000)
			expect(took).toBeLessThan(2.3)
			-- most of the way there after half a second
			local at = 0
			for _ = 1, 30 do
				at = Tally.step(at, 2500000, DT)
			end
			expect(at / 2500000).toBeGreaterThan(0.95)
		end)

		it("closes a gap of one coin quickly", function()
			local _, took = run(41, 42, 1)
			expect(took).toBeLessThan(0.1)
		end)

		it("stays put without time or a gap", function()
			expect(Tally.step(10, 20, 0)).toBe(10)
			expect(Tally.step(20, 20, DT)).toBe(20)
		end)

		it("shows whole coins that never jump ahead", function()
			expect(Tally.shown(41.7, 50)).toBe(41)
			expect(Tally.shown(41.2, 30)).toBe(42)
			expect(Tally.shown(50, 50)).toBe(50)
		end)
	end)
end
