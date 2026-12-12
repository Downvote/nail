return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local Config = T.requireSrc("shared/Config")
	local Training = T.requireSrc("shared/Logic/Training")

	local rusty = Config.HAMMER_BY_ID.rusty

	describe("power", function()
		it("leaves an untrained player with the starter at x1 strike and window", function()
			local stats = Training.runStats(rusty, 0)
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

		it("adds the hammer's power to the trained power", function()
			local oak = Config.HAMMER_BY_ID.oak
			expect(Training.runStats(oak, 100).strike).toBeNear(
				Training.multiplier(100 + oak.stats.power)
			)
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

	describe("training", function()
		it("the starter earns the base gain a blow; stronger hammers more", function()
			expect(Training.gainPerBlow(rusty.stats)).toBeNear(Config.TRAIN_BASE_GAIN)
			local previous = 0
			for _, template in Config.HAMMERS do
				local gain = Training.gainPerBlow(template.stats)
				expect(gain >= previous).toBe(true)
				previous = gain
			end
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
