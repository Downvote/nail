-- Config integrity: catches typos in content tables before they reach Studio.
return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local Config = T.requireSrc("shared/Config")
	local Hammers = T.requireSrc("shared/Logic/Hammers")
	local Format = T.requireSrc("shared/Logic/Format")

	local function isHex(s: string): boolean
		return s:match("^#%x%x%x%x%x%x$") ~= nil
	end

	describe("materials", function()
		it("get strictly harder and richer", function()
			for i = 2, #Config.MATERIALS do
				local prev, cur = Config.MATERIALS[i - 1], Config.MATERIALS[i]
				expect(cur.hardness).toBeGreaterThan(prev.hardness)
				expect(cur.coinsPerMm).toBeGreaterThan(prev.coinsPerMm)
				expect(cur.swayPeriod <= prev.swayPeriod).toBe(true)
				expect(cur.windowMult).toBeLessThan(prev.windowMult)
				expect(cur.bendFactor).toBeGreaterThan(prev.bendFactor)
			end
		end)

		it("have ordered milestones ending at full depth, with real chests", function()
			for _, material in Config.MATERIALS do
				local last = 0
				for _, milestone in material.milestones do
					expect(milestone.depth).toBeGreaterThan(last)
					expect(Config.CHEST_BY_ID[milestone.chest] ~= nil).toBe(true)
					last = milestone.depth
				end
				expect(last).toBe(1)
				expect(isHex(material.color)).toBe(true)
			end
		end)

		it("never hand out worse chests deeper in", function()
			local function order(chestId: string): number
				return Config.CHEST_BY_ID[chestId].order
			end
			local best = 0
			for _, material in Config.MATERIALS do
				local firstOrder = order(material.milestones[1].chest)
				expect(firstOrder >= best - 1).toBe(true)
				local prev = 0
				for _, milestone in material.milestones do
					expect(order(milestone.chest) >= prev).toBe(true)
					prev = order(milestone.chest)
				end
				best = math.max(best, prev)
			end
		end)
	end)

	describe("chests", function()
		it("reference real rarities, each of which has hammers", function()
			for _, chest in Config.CHESTS do
				expect(isHex(chest.color)).toBe(true)
				for rarity in chest.rarityWeights do
					expect(Config.RARITY_BY_ID[rarity] ~= nil).toBe(true)
					local found = false
					for _, hammer in Config.HAMMERS do
						if hammer.rarity == rarity then
							found = true
						end
					end
					expect(found).toBe(true)
				end
			end
		end)

		it("cost more as they get better", function()
			for i = 2, #Config.CHESTS do
				expect(Config.CHESTS[i].price).toBeGreaterThan(Config.CHESTS[i - 1].price)
			end
		end)
	end)

	describe("hammers", function()
		it("have valid rarities and colours", function()
			for _, hammer in Config.HAMMERS do
				expect(Config.RARITY_BY_ID[hammer.rarity] ~= nil).toBe(true)
				expect(isHex(hammer.headColor)).toBe(true)
				expect(isHex(hammer.handleColor)).toBe(true)
			end
		end)

		it("the starter hammer exists and is baseline", function()
			local starter = Config.HAMMER_BY_ID[Config.STARTER_HAMMER]
			expect(starter ~= nil).toBe(true)
			for _, key in Hammers.STAT_KEYS do
				expect(starter.stats[key]).toBe(1)
			end
		end)

		it("mutations multiply stats and unknown ones are ignored", function()
			local stats = Hammers.stats({
				id = "x",
				template = "rusty",
				mutations = { "heavy", "giant", "bogus" },
			})
			expect(stats.power).toBeNear(1.3)
			expect(stats.size).toBeNear(1.3)
			expect(stats.speed).toBe(1)
		end)

		it("unknown templates fall back to the starter", function()
			expect(Hammers.template({ id = "x", template = "missing", mutations = {} }).id).toBe(
				Config.STARTER_HAMMER
			)
		end)

		it("swing speed holds the combo longer and drains it slower", function()
			local stats = Hammers.stats({ id = "x", template = "rusty", mutations = { "swift" } })
			expect(Hammers.comboGrace(stats)).toBeNear(Config.COMBO_GRACE * 1.3)
			expect(Hammers.comboDrain(stats)).toBeNear(Config.COMBO_DRAIN / 1.3)
		end)

		it("sorts rarer and more mutated hammers first", function()
			local list = {
				{ id = "a", template = "rusty", mutations = {} },
				{ id = "b", template = "void", mutations = {} },
				{ id = "c", template = "rusty", mutations = { "heavy" } },
			}
			table.sort(list, Hammers.compare)
			expect(list[1].id).toBe("b")
			expect(list[2].id).toBe("c")
			expect(list[3].id).toBe("a")
		end)

		it("mutations raise scrap value", function()
			local plain = Hammers.scrapValue({ id = "a", template = "sledge", mutations = {} })
			local mutated =
				Hammers.scrapValue({ id = "b", template = "sledge", mutations = { "heavy" } })
			expect(mutated).toBeGreaterThan(plain)
		end)
	end)

	describe("format", function()
		it("formats numbers", function()
			expect(Format.number(0)).toBe("0")
			expect(Format.number(999)).toBe("999")
			expect(Format.number(1234)).toBe("1,234")
			expect(Format.number(99999)).toBe("99,999")
			expect(Format.number(123456)).toBe("123.46K")
			expect(Format.number(2000000)).toBe("2M")
			expect(Format.number(-1500)).toBe("-1,500")
		end)

		it("formats depth and percentages", function()
			expect(Format.depth(345)).toBe("345 mm")
			expect(Format.depth(1240)).toBe("1.24 m")
			expect(Format.percent(0.473)).toBe("47%")
			expect(Format.mult(1.3)).toBe("1.30x")
		end)
	end)
end
