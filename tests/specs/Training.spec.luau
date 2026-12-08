return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local Config = T.requireSrc("shared/Config")
	local Hammers = T.requireSrc("shared/Logic/Hammers")
	local Training = T.requireSrc("shared/Logic/Training")

	local starter = Hammers.stats({ id = "h1", template = Config.STARTER_HAMMER, mutations = {} })

	describe("training", function()
		it("leaves an untrained player's strikes alone", function()
			expect(Training.multiplier(0)).toBe(1)
			expect(Training.apply(starter, 0).power).toBe(starter.power)
		end)

		it("strengthens strikes more with more power, each step a little less", function()
			expect(Training.multiplier(100)).toBeNear(1 + Config.TRAIN_MULT_SCALE * 10)
			local previous, previousStep = 1, math.huge
			for _, power in { 100, 200, 300, 400, 500 } do
				local mult = Training.multiplier(power)
				expect(mult).toBeGreaterThan(previous)
				expect(mult - previous).toBeLessThan(previousStep)
				previousStep = mult - previous
				previous = mult
			end
		end)

		it("only changes the hammer's power", function()
			local trained = Training.apply(starter, 400)
			expect(trained.power).toBeNear(starter.power * Training.multiplier(400))
			for _, key in { "size", "speed", "combo", "stability", "coins" } do
				expect(trained[key]).toBe(starter[key])
			end
			-- the hammer's own stats are untouched
			expect(Training.apply(starter, 400) ~= starter).toBe(true)
			expect(starter.power).toBe(
				Hammers.stats({ id = "x", template = Config.STARTER_HAMMER, mutations = {} }).power
			)
		end)

		it("shrugs off nonsense power values", function()
			expect(Training.multiplier(-5)).toBe(1)
			expect(Training.multiplier(0 / 0)).toBe(1)
			expect(Training.multiplier(math.huge)).toBe(1)
			expect(Training.multiplier(nil)).toBe(1)
		end)

		it("the starter hammer earns the base gain a blow", function()
			expect(Training.gainPerBlow(starter)).toBeNear(
				Config.TRAIN_BASE_GAIN * starter.power ^ Config.TRAIN_HAMMER_EXPONENT
			)
		end)

		it("better hammers train much faster: gain grows faster than hammer power", function()
			local strongest = starter
			for _, template in Config.HAMMERS do
				local stats = Hammers.stats({ id = "x", template = template.id, mutations = {} })
				if stats.power > strongest.power then
					strongest = stats
				end
			end
			expect(strongest.power).toBeGreaterThan(starter.power)
			local gainRatio = Training.gainPerBlow(strongest) / Training.gainPerBlow(starter)
			expect(gainRatio).toBeGreaterThan(strongest.power / starter.power)
			-- a stronger hammer never trains slower
			local byPower = {}
			for _, template in Config.HAMMERS do
				table.insert(
					byPower,
					Hammers.stats({ id = "x", template = template.id, mutations = {} })
				)
			end
			table.sort(byPower, function(a, b)
				return a.power < b.power
			end)
			for i = 2, #byPower do
				expect(Training.gainPerBlow(byPower[i]) >= Training.gainPerBlow(byPower[i - 1])).toBe(
					true
				)
			end
		end)
	end)
end
