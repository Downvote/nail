return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local Config = T.requireSrc("shared/Config")
	local Stats = T.requireSrc("shared/Logic/Stats")
	local Hammers = T.requireSrc("shared/Logic/Hammers")
	local Parts = T.requireSrc("shared/Logic/Parts")

	local rusty = Config.HAMMER_BY_ID.rusty

	describe("power", function()
		it("leaves the starter at x1 strike and window", function()
			local stats = Stats.forTemplate(rusty)
			expect(stats.strike).toBe(1)
			expect(stats.window).toBe(1)
		end)

		it(
			"strengthens strikes AND widens windows with more power, each step a little less",
			function()
				expect(Stats.multiplier(100)).toBeNear(1 + Config.POWER_MULT_SCALE * 10)
				local prevStrike, prevWindow, prevStep = 1, 1, math.huge
				for _, power in { 100, 200, 300, 400, 500 } do
					local strike, window = Stats.multiplier(power), Stats.window(power)
					expect(strike).toBeGreaterThan(prevStrike)
					expect(window).toBeGreaterThan(prevWindow)
					expect(strike - prevStrike).toBeLessThan(prevStep)
					prevStep = strike - prevStrike
					prevStrike, prevWindow = strike, window
				end
				expect(Stats.window(1e12)).toBe(Config.WINDOW_MAX)
			end
		)

		it("plays a built hammer at its head's power and its handle's control", function()
			local owned = { id = "h1", head = "iron", handle = "bamboo", socket = "oak" }
			local stats = Stats.forHammer(owned)
			expect(stats.strike).toBeNear(Stats.multiplier(Parts.power("iron")))
			expect(stats.window).toBeNear(Parts.control("bamboo"))
			expect(stats.luck).toBe(Parts.luck("oak"))
			expect(Hammers.power(owned)).toBe(Parts.power("iron"))
			expect((Hammers :: any).level).toBe(nil)
		end)

		it("shrugs off nonsense power values", function()
			for _, bad in { -5, 0 / 0, math.huge } do
				expect(Stats.multiplier(bad)).toBe(1)
				expect(Stats.window(bad)).toBe(1)
			end
			expect(Stats.multiplier(nil)).toBe(1)
		end)
	end)

	describe("bench stats", function()
		it("flattens effects into numbers", function()
			local nebula = Stats.withPower(Config.HAMMER_BY_ID.nebula, 0)
			expect(nebula.revives).toBe(1)
			expect(nebula.frenzyEvery).toBe(30)
			expect(nebula.frenzyPower > 1).toBe(true)
			local plain = Stats.withPower(rusty, 0)
			expect(plain.revives).toBe(0)
			expect(plain.frenzyEvery).toBe(0)
			expect(plain.doubleTap).toBe(0)
		end)
	end)
end
