return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local Config = T.requireSrc("shared/Config")
	local Materials = T.requireSrc("shared/Logic/Materials")
	local Rng = T.requireSrc("shared/Logic/Rng")
	local Run = T.requireSrc("shared/Logic/Run")
	local Stats = T.requireSrc("shared/Logic/Stats")

	describe("the catalogue", function()
		it("has 2,185 materials, commonest first, up to 1 in 1,000,000,000,000,000", function()
			-- seven hundred, less the ten removed (tools/removed.py), the 200
			-- past 1 in 400 million (tools/add_materials3.py), the 350 past 1
			-- in 3 billion (tools/add_materials4.py), the 700 past 1 in
			-- 100 billion (tools/add_materials5.py) and the 245 past 1 in 100
			-- trillion (tools/add_materials6.py)
			expect(#Config.MATERIALS).toBe(2185)
			for _, id in
				{
					"mossstone",
					"coral",
					"blackopal",
					"frostbirch",
					"coldiron",
					"cluster",
					"wyvernscale",
					"serpentscale",
					"labradorite",
					"balllightning",
				}
			do
				expect(Config.MATERIAL_BY_ID[id]).toBe(nil)
			end
			for i = 2, #Config.MATERIALS do
				expect(Config.MATERIALS[i].chance).toBeGreaterThan(Config.MATERIALS[i - 1].chance)
			end
			-- the rarest one a roll gives, and the boss-only one past it
			local playable = Materials.playable()
			expect(playable[#playable].id).toBe("thefinalfinalnail")
			expect(playable[#playable].chance).toBe(1000000000000000)
			expect(Config.MATERIAL_BY_ID.theverylastnail.chance).toBe(100000000000000)
			expect(Config.MATERIAL_BY_ID.thelastnail.chance).toBe(100000000000)
			expect(Config.MATERIAL_BY_ID.omegapoint.chance).toBe(3000000000)
			expect(Config.MATERIALS[#Config.MATERIALS].id).toBe("titanobsidian")
			expect(Config.MATERIALS[#Config.MATERIALS].chance).toBe(1250000000000000)
		end)

		-- request: "could you spread out the materials more in terms of
		-- rarity? so that you get up to 1 in 400m"
		it("spreads the ones past 1 in a million evenly, each 1.7% rarer", function()
			local playable = Materials.playable()
			local past = 0
			local further = 0
			for i = 2, #playable do
				local a, b = playable[i - 1].chance, playable[i].chance
				if a >= 1000000 and b <= 400000000 then
					past += 1
					-- three significant figures: 1.0085 to 1.024 apart
					expect(b / a).toBeGreaterThan(1.008)
					expect(b / a).toBeLessThan(1.025)
				elseif a >= 400000000 then
					-- the 1,495 past 1 in 400 million: each about 1% rarer
					-- (7.5 times over 200 steps, 33.3 times over 350,
					-- 1,000 times over 700, then 10 times over 245; three,
					-- then four, significant figures)
					further += 1
					expect(b / a).toBeGreaterThan(1.006)
					expect(b / a).toBeLessThan(1.014)
				end
			end
			expect(past).toBe(365)
			expect(further).toBe(1495)
			-- 366 of them from 1 in a million to 1 in 400 million: every
			-- half decade holds about the same number
			local function count(lo: number, hi: number): number
				local n = 0
				for _, m in playable do
					if m.chance >= lo and m.chance < hi then
						n += 1
					end
				end
				return n
			end
			for _, lo in { 1e6, 10 ^ 6.5, 1e7, 10 ^ 7.5, 1e8 } do
				local n = count(lo, lo * 10 ^ 0.5)
				expect(n >= 68 and n <= 73).toBe(true)
			end
			-- 44 rarities (request: "make more rarities in between the
			-- materials"): each past Mythic split in two, four more over
			-- the 200, seven over the 350, fourteen over the 700 and five
			-- over the 245, every one past Mythic holding 40 to 51
			expect(#Config.RARITIES).toBe(44)
			local per: { [string]: number } = {}
			for _, m in playable do
				local id = Materials.rarity(m).id
				per[id] = (per[id] or 0) + 1
			end
			expect(per.Mythic).toBe(75)
			for _, r in Config.RARITIES do
				if r.order > 6 then
					expect(per[r.id] >= 40 and per[r.id] <= 51).toBe(true)
				end
			end
			for _, id in
				{
					"Primordial",
					"Infinite",
					"Absolute",
					"Omnipotent",
					"Sovereign",
					"Ineffable",
					"Boundless",
					"Paradox",
					"Unwritten",
					"Singular",
					"Beyond",
					"Unbound",
					"Timeless",
					"Skyborne",
					"Abyssal",
					"Colossal",
					"Radiant",
					"Mirrored",
					"Elder",
					"Genesis",
					"Worldforged",
					"Starforged",
					"Eclipse",
					"Apex",
					"Ultimate",
				}
			do
				expect(per[id]).toBe(50)
			end
			for _, id in { "Encore", "Afterglow", "Epilogue", "Evermore", "Omega" } do
				expect(per[id]).toBe(49)
			end
			-- every one of the 200 is past Eternal, every old one under it
			for _, m in playable do
				local order = Materials.rarity(m).order
				expect(order >= 15).toBe(m.chance > 400000000)
			end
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
	end)

	describe("the roll", function()
		it("lands on the rarest material within luck / u", function()
			expect(Materials.roll(1, 1).id).toBe("balsa")
			expect(Materials.roll(1, 0.5).id).toBe("balsa") -- reach 2
			expect(Materials.roll(1, 0.3).id).toBe("pine") -- reach 3.3
			expect(Materials.roll(10, 1).id).toBe("steel") -- reach 10
			local enabled = Materials.bosses
			Materials.bosses = true
			-- reach 1 in 1.3 quadrillion: past The Final Final Nail, short of
			-- the loops (Transcendent Balsa, 1 in 2 quadrillion)
			expect(Materials.roll(1, 1 / 1.3e15).id).toBe("titanobsidian")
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
				-- the rest is the loops' (Config.LOOP_*), from Transcendent Balsa
				local total = math.min(1, luck / Config.loopChance(Config.LOOP_TRACK[1].chance, 1))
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
			expect(Materials.roll(1, 1 / 1.3e15).id).toBe(below.id)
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

		it("with the starter, the median material is a common one on every nail", function()
			local stats = Stats.forTemplate(Config.HAMMER_BY_ID.rusty)
			for _, nails in { 1, 10, 200 } do
				local s = Run.new(0, stats, 1)
				s.nailsDriven, s.level = nails - 1, nails
				local median = Materials.roll(Run.luck(s, stats, 0), 0.5)
				expect(median.chance).toBeLessThan(Config.RARITIES[1].below)
			end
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
