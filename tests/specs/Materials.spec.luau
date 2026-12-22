return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local Config = T.requireSrc("shared/Config")
	local Materials = T.requireSrc("shared/Logic/Materials")
	local Rng = T.requireSrc("shared/Logic/Rng")
	local Run = T.requireSrc("shared/Logic/Run")
	local Stats = T.requireSrc("shared/Logic/Stats")

	describe("the catalogue", function()
		it("has 890 materials, commonest first, up to 1 in 3,000,000,000", function()
			-- seven hundred, less the ten removed (tools/removed.py), and the
			-- 200 past 1 in 400 million (tools/add_materials3.py)
			expect(#Config.MATERIALS).toBe(890)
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
			expect(playable[#playable].id).toBe("omegapoint")
			expect(playable[#playable].chance).toBe(3000000000)
			expect(Config.MATERIALS[#Config.MATERIALS].id).toBe("titanobsidian")
			expect(Config.MATERIALS[#Config.MATERIALS].chance).toBe(3750000000)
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
					-- the 200 past 1 in 400 million: each about 1% rarer
					-- (7.5 times over 200 steps; three, then four,
					-- significant figures)
					further += 1
					expect(b / a).toBeGreaterThan(1.006)
					expect(b / a).toBeLessThan(1.014)
				end
			end
			expect(past).toBe(365)
			expect(further).toBe(200)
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
			-- 18 rarities (request: "make more rarities in between the
			-- materials"): each past Mythic split in two, four more over
			-- the 200, every one past Mythic holding 40 to 51
			expect(#Config.RARITIES).toBe(18)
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
			for _, id in { "Primordial", "Infinite", "Absolute", "Omnipotent" } do
				expect(per[id]).toBe(50)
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
			expect(Materials.roll(1, 1e-10).id).toBe("titanobsidian")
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

		describe("past the socket", function()
			-- sockets from common to the top, and the luck each finds
			-- something rarer than itself with (Config.hammerLuck)
			local sockets = { 50, 3000, 2e5, 1e6, 3e7, 4e8 }
			local function luckOf(chance: number): number
				return math.max(1, Config.hammerLuck(chance))
			end
			local function rarest(): number
				return Config.MATERIALS[#Config.MATERIALS].chance
			end

			it("thins out finds past the socket at a falloff of 2.5", function()
				expect(Config.LUCK_FALLOFF).toBe(2.5)
				expect(Materials.falloff).toBe(Config.LUCK_FALLOFF)
			end)

			it("draws below the socket land just as without one", function()
				for _, socket in sockets do
					local luck = luckOf(socket)
					for step = 1, 400 do
						local u = Rng.unit(7, Rng.MATERIAL, step)
						if u >= luck / socket then
							expect(Materials.roll(luck, u, socket).id).toBe(
								Materials.roll(luck, u).id
							)
						end
					end
					-- and so does AUTO's cut (the commonest 80% of finds)
					local cut = 1 - Config.AUTO_SHARE
					expect(Materials.roll(luck, cut, socket).id).toBe(Materials.roll(luck, cut).id)
				end
			end)

			it("finds something at least as rare as the socket just as often", function()
				for _, socket in sockets do
					local luck = luckOf(socket)
					expect(Materials.reachChance(socket, luck, socket)).toBeNear(
						luck / socket,
						1e-12
					)
					expect(Materials.reachChance(socket, luck)).toBeNear(luck / socket, 1e-12)
				end
			end)

			it("finds k times past the socket k ^ -falloff as often, not 1 / k", function()
				for _, socket in sockets do
					local luck = luckOf(socket)
					local s = luck / socket
					for _, k in { 1.5, 2, 10, 100 } do
						local p = Materials.reachChance(socket * k, luck, socket)
						expect(p / s).toBeNear(k ^ -2.5, 1e-9)
						expect(Materials.reachChance(socket * k, luck) / s).toBeNear(1 / k, 1e-9)
					end
				end
			end)

			it("slightly better finds come up far more often, big jumps far less", function()
				for _, socket in sockets do
					local luck = luckOf(socket)
					local function share(lo: number, hi: number, pivot: number?): number
						return Materials.reachChance(socket * lo, luck, pivot)
							- Materials.reachChance(socket * hi, luck, pivot)
					end
					-- 1 to 2 times the socket's rarity: 1.65 times as often
					expect(share(1, 2, socket) / share(1, 2)).toBeNear(1.646, 0.01)
					-- 2 times or more: 2.8 times less often; 10 or more: 32 times less
					expect(share(2, 1e12) / share(2, 1e12, socket)).toBeNear(2.83, 0.01)
					expect(share(10, 1e12) / share(10, 1e12, socket)).toBeNear(31.6, 0.1)
				end
			end)

			it("each draw lands on the rarest material it reaches, and odds add up", function()
				for _, socket in sockets do
					local luck = luckOf(socket)
					local list = Materials.playable()
					for step = 1, 2000 do
						-- draws spread over the decades past the socket
						local u = (luck / socket) * 10 ^ (-6 * Rng.unit(11, Rng.MATERIAL, step))
						local got = Materials.roll(luck, u, socket)
						expect(got.chance > socket or got.chance <= luck / u).toBe(true)
						expect(Materials.reachChance(got.chance, luck, socket) >= u - 1e-15).toBe(
							true
						)
						for _, material in list do
							if material.chance > got.chance then
								if material.chance <= rarest() then
									expect(Materials.reachChance(material.chance, luck, socket) < u).toBe(
										true
									)
								end
								break
							end
						end
						-- a rarer draw never lands on a commoner material
						local rarer = Materials.roll(luck, u * 0.5, socket)
						expect(rarer.chance >= got.chance).toBe(true)
					end
					local total = 0
					for _, material in Config.MATERIALS do
						total += Materials.odds(material, luck, socket)
					end
					expect(total).toBeNear(1, 1e-9)
				end
			end)

			it("the roll's own frequencies match", function()
				local socket = 2e5
				local luck = luckOf(socket)
				local s = luck / socket
				local n = 400000
				local past, near, far = 0, 0, 0
				for step = 1, n do
					local chance =
						Materials.roll(luck, Rng.unit(5, Rng.MATERIAL, step), socket).chance
					if chance > socket then
						past += 1
						if chance < 2 * socket then
							near += 1
						elseif chance >= 10 * socket then
							far += 1
						end
					end
				end
				-- materials sit a few percent apart, so the first rarer one is
				-- a little past the socket itself
				local above = Materials.nextRarer(socket)
				assert(above)
				expect(past / n).toBeNear(Materials.reachChance(above.chance, luck, socket), 0.002)
				expect(near / past).toBeGreaterThan(0.75)
				expect(far / past).toBeLessThan(0.01)
				expect(past / n).toBeLessThan(s + 1e-9)
			end)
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
