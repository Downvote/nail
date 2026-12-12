return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local Config = T.requireSrc("shared/Config")
	local Training = T.requireSrc("shared/Logic/Training")
	local Levels = T.requireSrc("shared/Logic/Levels")
	local Hammers = T.requireSrc("shared/Logic/Hammers")

	local rusty = Config.HAMMER_BY_ID.rusty

	describe("power", function()
		it("leaves the starter at level 1 at x1 strike and window", function()
			local stats = Training.runStats(rusty, 1)
			expect(stats.strike).toBe(1)
			expect(stats.window).toBe(1)
		end)

		it(
			"strengthens strikes AND widens windows with more power, each step a little less",
			function()
				expect(Training.multiplier(100)).toBeNear(1 + Config.TRAIN_MULT_SCALE * 10)
				expect(Training.multiplier(414)).toBeNear(2.02, 0.01) -- the training mockup's numbers
				local prevStrike, prevWindow, prevStep = 1, 1, math.huge
				for _, power in { 100, 200, 300, 400, 500 } do
					local strike, window = Training.multiplier(power), Training.window(power)
					expect(strike).toBeGreaterThan(prevStrike)
					expect(window).toBeGreaterThan(prevWindow)
					expect(strike - prevStrike).toBeLessThan(prevStep)
					prevStep = strike - prevStrike
					prevStrike, prevWindow = strike, window
				end
				expect(Training.window(1e12)).toBe(Config.WINDOW_MAX)
			end
		)

		it("plays a hammer at its level's power", function()
			local oak = Config.HAMMER_BY_ID.oak
			expect(Training.runStats(oak, 30).strike).toBeNear(
				Training.multiplier(Levels.power(oak.stats.power, 30))
			)
			local owned = { id = "h1", template = "oak", level = 30, exp = 5 }
			expect(Training.forHammer(owned).strike).toBeNear(Training.runStats(oak, 30).strike)
		end)

		it("shrugs off nonsense power values", function()
			for _, bad in { -5, 0 / 0, math.huge } do
				expect(Training.multiplier(bad)).toBe(1)
				expect(Training.window(bad)).toBe(1)
			end
			expect(Training.multiplier(nil)).toBe(1)
		end)

		it("marks the steps where strikes gain another x0.5", function()
			local low, high = Training.steps(414)
			expect(low).toBeNear(400)
			expect(high).toBeNear(900)
		end)
	end)

	describe("levels", function()
		it("needs more EXP, and so more time, every level up", function()
			local previous = 0
			for level = 1, Config.LEVEL_MAX - 1 do
				local need = Levels.need(level)
				expect(need).toBeGreaterThan(previous)
				expect(Levels.secondsToNext(level, 0)).toBeNear(
					need / Config.TRAIN_EXP_PER_BLOW * Config.TRAIN_INTERVAL
				)
				previous = need
			end
			expect(Levels.need(Config.LEVEL_MAX)).toBe(0)
			expect(Levels.secondsToNext(Config.LEVEL_MAX, 0)).toBe(0)
		end)

		it("adds power every level, to the starter as well", function()
			for _, template in { rusty, Config.HAMMER_BY_ID.oak, Config.HAMMER_BY_ID.void } do
				local previous = -1
				for level = 1, Config.LEVEL_MAX do
					local power = Levels.power(template.stats.power, level)
					expect(power).toBeGreaterThan(previous)
					previous = power
				end
			end
			expect(Levels.power(0, 1)).toBe(0)
			expect(Levels.power(100, 11)).toBeNear(100 * 1.4 + 50)
		end)

		it("carries EXP over level ups and stops at the top", function()
			local level, exp, ups = Levels.add(1, 0, Levels.need(1) + 3)
			expect(level).toBe(2)
			expect(exp).toBe(3)
			expect(ups).toBe(1)
			level, exp, ups = Levels.add(1, 0, Levels.total(5) + 1)
			expect(level).toBe(5)
			expect(exp).toBe(1)
			expect(ups).toBe(4)
			level, exp = Levels.add(Config.LEVEL_MAX - 1, 0, 1e9)
			expect(level).toBe(Config.LEVEL_MAX)
			expect(exp).toBe(0)
		end)

		it("shrugs off nonsense levels and EXP", function()
			for _, bad in { -5, 0 / 0, math.huge, 1e9, "7" :: any, nil :: any } do
				local level = Levels.clean(bad)
				expect(level >= 1 and level <= Config.LEVEL_MAX).toBe(true)
				expect(Levels.cleanExp(level, bad)).toBeLessThan(math.max(1, Levels.need(level)))
			end
			expect(Hammers.level({ id = "x", template = "rusty" })).toBe(1)
			expect(Hammers.power({ id = "x", template = "rusty" })).toBe(0)
		end)
	end)

	describe("run stats", function()
		it("flattens effects into numbers", function()
			local nebula = Training.runStats(Config.HAMMER_BY_ID.nebula, 0)
			expect(nebula.revives).toBe(1)
			expect(nebula.frenzyEvery).toBe(30)
			expect(nebula.frenzyLuck).toBe(4)
			local plain = Training.runStats(rusty, 0)
			expect(plain.revives).toBe(0)
			expect(plain.frenzyEvery).toBe(0)
			expect(plain.doubleTap).toBe(0)
		end)
	end)
end
