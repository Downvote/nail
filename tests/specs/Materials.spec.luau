return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local Config = T.requireSrc("shared/Config")
	local Materials = T.requireSrc("shared/Logic/Materials")
	local Rng = T.requireSrc("shared/Logic/Rng")
	local Run = T.requireSrc("shared/Logic/Run")
	local Training = T.requireSrc("shared/Logic/Training")

	describe("the catalogue", function()
		it("has two hundred materials, commonest first, up to 1 in 100,000,000", function()
			expect(#Config.MATERIALS).toBe(200)
			for i = 2, #Config.MATERIALS do
				expect(Config.MATERIALS[i].chance).toBeGreaterThan(Config.MATERIALS[i - 1].chance)
			end
			expect(Config.MATERIALS[#Config.MATERIALS].chance).toBe(100000000)
		end)

		it("keeps the old ladder in order among the commonest", function()
			local ladder = {
				"balsa",
				"pine",
				"oak",
				"brick",
				"concrete",
				"granite",
				"steel",
				"titanium",
				"obsidian",
				"adamantite",
			}
			local at = 0
			for _, id in ladder do
				local index = table.find(Config.MATERIALS, Config.MATERIAL_BY_ID[id])
				expect(index ~= nil and index > at).toBe(true)
				expect(index <= 20).toBe(true)
				at = index :: number
			end
			expect(Config.MATERIALS[1].id).toBe("balsa")
		end)

		it("gives every material its own hammer, of its rarity", function()
			local seen = {}
			for _, material in Config.MATERIALS do
				local hammer = Config.HAMMER_BY_ID[material.hammer]
				expect(hammer ~= nil).toBe(true)
				expect(hammer.material).toBe(material.id)
				expect(seen[material.hammer]).toBe(nil)
				seen[material.hammer] = true
				expect(hammer.rarity).toBe(Materials.rarity(material).id)
			end
		end)

		it("gives rarer hammers more of every stat", function()
			local previous = nil
			for _, material in Config.MATERIALS do
				local stats = Config.HAMMER_BY_ID[material.hammer].stats
				if previous then
					expect(stats.power >= previous.power).toBe(true)
					expect(stats.luck >= previous.luck).toBe(true)
					expect(stats.comboGain >= previous.comboGain).toBe(true)
				end
				previous = stats
			end
			local top = Config.HAMMER_BY_ID.titanobsidian.stats
			expect(top.luck).toBeGreaterThan(100)
		end)

		it("gives Epic hammers and up a special effect", function()
			for _, material in Config.MATERIALS do
				local hammer = Config.HAMMER_BY_ID[material.hammer]
				local order = Config.RARITY_BY_ID[hammer.rarity].order
				if order >= 4 then
					expect(#hammer.effects > 0).toBe(true)
				end
			end
		end)
	end)

	describe("the roll", function()
		it("lands on the rarest material within luck / u", function()
			expect(Materials.roll(1, 1).id).toBe("balsa")
			expect(Materials.roll(1, 0.5).id).toBe("balsa") -- reach 2
			expect(Materials.roll(1, 0.3).id).toBe("pine") -- reach 3.3
			expect(Materials.roll(10, 1).id).toBe("steel") -- reach 10
			local enabled = Materials.bosses
			Materials.bosses = true
			expect(Materials.roll(1, 1e-9).id).toBe("titanobsidian")
			Materials.bosses = enabled
		end)

		it("never gives a boss's material while bosses are off", function()
			local enabled = Materials.bosses
			Materials.bosses = false
			local playable = Materials.playable()
			expect(#playable).toBe(#Config.MATERIALS - #Config.BOSSES)
			for _, luck in { 1, 1e5, 1e7, 1e9, 1e12 } do
				for _, u in { 1, 0.5, 1e-3, 1e-6, 1e-9, 1e-12 } do
					expect(Materials.roll(luck, u).boss == nil).toBe(true)
				end
				local total = 0
				for _, material in Config.MATERIALS do
					local p = Materials.odds(material, luck)
					if material.boss then
						expect(p).toBe(0)
					end
					total += p
				end
				expect(total).toBeNear(1, 1e-9)
			end
			-- a draw that would have been the boss's lands just below it
			local below
			for _, material in Config.MATERIALS do
				if material.id == "titanobsidian" then
					break
				end
				if not material.boss then
					below = material
				end
			end
			expect(Materials.roll(1, 1e-300).id).toBe(below.id)
			Materials.bosses = enabled
		end)

		it("comes up 1 in X for material X or rarer, at luck 1", function()
			local hits = { oak = 0, steel = 0 }
			local n = 200000
			for step = 1, n do
				local u = Rng.unit(42, Rng.MATERIAL, step)
				local chance = Materials.roll(1, u).chance
				if chance >= 4 then
					hits.oak += 1
				end
				if chance >= 10 then
					hits.steel += 1
				end
			end
			expect(hits.oak / n).toBeNear(1 / 4, 0.01)
			expect(hits.steel / n).toBeNear(1 / 10, 0.005)
		end)

		it("odds of exactly each material add up to one", function()
			for _, luck in { 1, 7, 1000, 1e9 } do
				local total = 0
				for _, material in Config.MATERIALS do
					total += Materials.odds(material, luck)
				end
				expect(total).toBeNear(1)
			end
		end)

		it("with the starter, a run climbs the old ladder about a nail at a time", function()
			local stats = Training.runStats(Config.HAMMER_BY_ID.rusty)
			-- the median material at nail k
			local report = {}
			for _, nails in { 1, 5, 10, 20 } do
				local s = Run.new(0, stats, 1)
				s.nailsDriven = nails - 1
				local luck = Run.luck(s, stats, 0)
				local median = Materials.roll(luck, 0.5)
				table.insert(report, `nail {nails}: {median.name}`)
			end
			print("    starter medians: " .. table.concat(report, ", "))
			local s = Run.new(0, stats, 1)
			s.nailsDriven = 9
			expect(Materials.roll(Run.luck(s, stats, 0), 0.5).chance).toBeLessThan(25)
			expect(Materials.roll(Run.luck(s, stats, 0), 0.5).chance >= 15).toBe(true)
		end)
	end)

	describe("a boost", function()
		-- the share of a fine, even grid of draws that lands on each material
		local function shares(luck: number, boost: { string }?): { [string]: number }
			local n = 200000
			local hits: { [string]: number } = {}
			for i = 1, n do
				local id = Materials.roll(luck, (i - 0.5) / n, boost).id
				hits[id] = (hits[id] or 0) + 1
			end
			for id, count in hits do
				hits[id] = count / n
			end
			return hits
		end

		it("doubles a rare material's chance, and only the boosted ones'", function()
			local luck = 40
			local plain = shares(luck)
			local boosted = shares(luck, { "topaz", "jade" })
			for _, id in { "topaz", "jade" } do
				local before = Materials.odds(Config.MATERIAL_BY_ID[id], luck)
				expect(before).toBeGreaterThan(0)
				expect(boosted[id] or 0).toBeNear(2 * before, 0.1 * before)
				expect(plain[id] or 0).toBeNear(before, 0.1 * before)
			end
			-- the rest give up the same small share each (the first material
			-- rarer than the luck, the likeliest)
			local other = Config.MATERIALS[1]
			for _, material in Config.MATERIALS do
				if material.chance > luck then
					other = material
					break
				end
			end
			local ratio = (boosted[other.id] or 0) / (plain[other.id] or 1)
			expect(ratio).toBeLessThan(1)
			expect(ratio).toBeGreaterThan(0.95)
			expect(Materials.odds(other, luck, { "topaz" })).toBeLessThan(
				Materials.odds(other, luck)
			)
		end)

		it("doubles the odds of a common one: 2 in 3 becomes 4 in 5", function()
			local balsa = Config.MATERIAL_BY_ID.balsa
			local before = Materials.odds(balsa, 1)
			local after = Materials.odds(balsa, 1, { "balsa" })
			expect(after / (1 - after)).toBeNear(2 * before / (1 - before))
			expect(after).toBeLessThan(1)
			expect(shares(1, { "balsa" }).balsa).toBeNear(after, 0.002)
		end)

		it("keeps the odds adding up to one", function()
			for _, luck in { 1, 7, 1000, 1e6 } do
				local total = 0
				for _, material in Config.MATERIALS do
					total += Materials.odds(material, luck, { "topaz", "ruby" })
				end
				expect(total).toBeNear(1)
			end
		end)

		it("never brings up a material commoner than the luck reaches", function()
			-- at luck 1000, steel (1 in 10) can't come up, boosted or not
			expect(Materials.odds(Config.MATERIAL_BY_ID.steel, 1000, { "steel" })).toBe(0)
			expect(shares(1000, { "steel" }).steel).toBe(nil)
		end)

		it("is what a run rolls with", function()
			local stats = Training.runStats(Config.HAMMER_BY_ID.rusty)
			local a = Run.new(0, stats, 1, { "topaz" })
			expect(a.boost[1]).toBe("topaz")
			expect(Run.new(0, stats, 1).boost[1]).toBe(nil)
			-- over many seeds, the boosted run lands on its material more often
			local function count(boost: { string }?): number
				local hits = 0
				for seed = 1, 4000 do
					if Run.new(0, stats, seed, boost).material == "pine" then
						hits += 1
					end
				end
				return hits
			end
			expect(count({ "pine" })).toBeGreaterThan(count(nil))
		end)
	end)

	describe("rng", function()
		it("draws in (0, 1], the same for the same inputs, spread evenly", function()
			local sum, low = 0, 0
			for step = 1, 10000 do
				local u = Rng.unit(5, 1, step)
				expect(u > 0 and u <= 1).toBe(true)
				sum += u
				if u < 0.1 then
					low += 1
				end
			end
			expect(sum / 10000).toBeNear(0.5, 0.02)
			expect(low / 10000).toBeNear(0.1, 0.01)
			expect(Rng.unit(5, 1, 3)).toBe(Rng.unit(5, 1, 3))
			expect(Rng.unit(5, 1, 3) ~= Rng.unit(6, 1, 3)).toBe(true)
		end)
	end)
end
