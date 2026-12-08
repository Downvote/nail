return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local Config = T.requireSrc("shared/Config")
	local Loot = T.requireSrc("shared/Logic/Loot")

	local function rarityOf(templateId: string): string
		return Config.HAMMER_BY_ID[templateId].rarity
	end

	describe("rollChest", function()
		it("returns nothing for an unknown chest", function()
			local template = Loot.rollChest("Nope", T.seededRng(1))
			expect(template).toBe(nil)
		end)

		it("is deterministic for a given rng", function()
			local a1, m1 = Loot.rollChest("Gold", T.seededRng(42))
			local a2, m2 = Loot.rollChest("Gold", T.seededRng(42))
			expect(a1).toBe(a2)
			expect(#m1).toBe(#m2)
		end)

		it("only drops rarities the chest lists", function()
			for _, chest in Config.CHESTS do
				local rng = T.seededRng(chest.order * 977)
				for _ = 1, 3000 do
					local template = Loot.rollChest(chest.id, rng)
					local rarity = rarityOf(template)
					if not chest.rarityWeights[rarity] then
						error(`{chest.id} dropped {rarity}`)
					end
				end
			end
		end)

		it("matches the configured rarity weights", function()
			local chest = Config.CHEST_BY_ID.Iron
			local rng = T.seededRng(7)
			local counts = {}
			local N = 20000
			for _ = 1, N do
				local r = Loot.rollRarity(chest, rng)
				counts[r] = (counts[r] or 0) + 1
			end
			local total = 0
			for _, w in chest.rarityWeights do
				total += w
			end
			for rarity, w in chest.rarityWeights do
				expect((counts[rarity] or 0) / N).toBeNear(w / total, 0.015)
			end
		end)
	end)

	describe("rollMutations", function()
		it("never repeats a mutation or exceeds the chest's mutation slots", function()
			for _, chest in Config.CHESTS do
				local rng = T.seededRng(chest.order * 31 + 5)
				for _ = 1, 3000 do
					local mutations = Loot.rollMutations(chest, rng)
					expect(#mutations <= #chest.mutationChances).toBe(true)
					local seen = {}
					for _, id in mutations do
						expect(seen[id]).toBe(nil)
						expect(Config.MUTATION_BY_ID[id] ~= nil).toBe(true)
						seen[id] = true
					end
				end
			end
		end)

		it("better chests mutate more often", function()
			local function rate(chestId: string): number
				local rng = T.seededRng(99)
				local hits = 0
				for _ = 1, 5000 do
					if #Loot.rollMutations(Config.CHEST_BY_ID[chestId], rng) > 0 then
						hits += 1
					end
				end
				return hits / 5000
			end
			expect(rate("Cosmic")).toBeGreaterThan(rate("Gold"))
			expect(rate("Gold")).toBeGreaterThan(rate("Wooden"))
		end)
	end)

	describe("pickWeighted", function()
		it("never picks zero-weight entries", function()
			local rng = T.seededRng(3)
			for _ = 1, 1000 do
				local picked = Loot.pickWeighted({ "a", "b", "c" }, function(x)
					return if x == "b" then 1 else 0
				end, rng)
				expect(picked).toBe("b")
			end
		end)

		it("returns nil when every weight is zero", function()
			expect(Loot.pickWeighted({ "a" }, function()
				return 0
			end, T.seededRng(1))).toBe(nil)
		end)
	end)
end
