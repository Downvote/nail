return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local Config = T.requireSrc("shared/Config")
	local Upgrades = T.requireSrc("shared/Logic/Upgrades")
	local Loot = T.requireSrc("shared/Logic/Loot")
	local Run = T.requireSrc("shared/Logic/Run")

	local base = { power = 1, size = 1, speed = 1, combo = 1, stability = 1, coins = 1 }

	describe("cost", function()
		it("starts at the base cost and grows every level", function()
			for _, def in Config.UPGRADES do
				expect(Upgrades.cost(def.id, 0)).toBe(def.baseCost)
				local last = 0
				for level = 0, def.maxLevel - 1 do
					local cost = Upgrades.cost(def.id, level)
					expect(cost).toBeGreaterThan(last)
					last = cost
				end
			end
		end)

		it("has no price past the top level or for unknown upgrades", function()
			for _, def in Config.UPGRADES do
				expect(Upgrades.cost(def.id, def.maxLevel)).toBe(nil)
			end
			expect(Upgrades.cost("nope", 0)).toBe(nil)
		end)
	end)

	describe("apply", function()
		it("leaves stats alone with no upgrades", function()
			local stats = Upgrades.apply(base, {})
			for key, value in base do
				expect(stats[key]).toBe(value)
			end
		end)

		it("puts each upgrade on its own stat", function()
			local stats =
				Upgrades.apply(base, { precision = 2, strength = 1, technique = 3, efficiency = 4 })
			expect(stats.size).toBeNear(1 + 2 * Config.UPGRADE_BY_ID.precision.step)
			expect(stats.power).toBeNear(1 + Config.UPGRADE_BY_ID.strength.step)
			expect(stats.combo).toBeNear(1 + 3 * Config.UPGRADE_BY_ID.technique.step)
			expect(stats.coins).toBeNear(1 + 4 * Config.UPGRADE_BY_ID.efficiency.step)
			expect(stats.speed).toBe(1)
			expect(stats.stability).toBe(1)
		end)

		it("caps levels at the maximum", function()
			local def = Config.UPGRADE_BY_ID.strength
			local stats = Upgrades.apply(base, { strength = def.maxLevel + 50 })
			expect(stats.power).toBeNear(1 + def.maxLevel * def.step)
		end)
	end)

	describe("fortune", function()
		it("makes rare drops more common without changing what can drop", function()
			local chest = Config.CHEST_BY_ID.Gold
			local function share(luck: number): number
				local rng = T.seededRng(7)
				local rare = 0
				for _ = 1, 4000 do
					local rarity = Loot.rollRarity(chest, rng, luck)
					if not chest.rarityWeights[rarity] then
						error(`dropped {rarity}`)
					end
					if Config.RARITY_BY_ID[rarity].order >= 3 then
						rare += 1
					end
				end
				return rare
			end
			local luck = Upgrades.luck({ fortune = Config.UPGRADE_BY_ID.fortune.maxLevel })
			expect(luck).toBeGreaterThan(0)
			expect(share(luck)).toBeGreaterThan(share(0))
		end)
	end)

	describe("start material", function()
		it("starts a run on the chosen material", function()
			local state = Run.new(100, nil, 3)
			expect(state.materialIndex).toBe(3)
			expect(Run.new(100, nil).materialIndex).toBe(1)
		end)
	end)
end
