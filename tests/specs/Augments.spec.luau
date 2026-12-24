-- Augment tokens and augments: a token comes up at exactly its own odds
-- whatever the luck, takes the same hits from any hammer and never touches
-- pity; tokens are exchanged for augments, one worn at a time; and each
-- augment does what its line says at the bench.
return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local Config = T.requireSrc("shared/Config")
	local Augments = T.requireSrc("shared/Logic/Augments")
	local Materials = T.requireSrc("shared/Logic/Materials")
	local Run = T.requireSrc("shared/Logic/Run")
	local Stats = T.requireSrc("shared/Logic/Stats")
	local Build = T.requireSrc("shared/Logic/Build")
	local Parts = T.requireSrc("shared/Logic/Parts")
	local TokenAsset = T.requireSrc("shared/TokenAsset")

	local NOW = 1000
	local starter = Config.STARTER_BUILD

	local function profile(): any
		return { tokens = {}, augments = {}, augment = nil, pouch = 0 }
	end

	local function stats(augment: string?, parts: any?): any
		return Stats.withAugment(Stats.forTemplate(Build.template(parts or starter)), augment)
	end

	local function bench(s: any, seed: number?): any
		return Run.new(NOW, s, seed or 12345)
	end

	-- When the hammer next passes `off` from the nail's head, after the
	-- state may be struck again.
	local function timeAt(state: any, wanted: (number) -> boolean): number
		local t = math.max(state.swayStart, (state.lastStrike or 0) + 0.05) + 0.001
		for _ = 1, 40000 do
			local offset = Run.swayOffset(state, t) - Run.headOffset(state.depth, state.bend)
			if wanted(offset) and Run.canStrike(state, t) then
				return t
			end
			t += 0.0005
		end
		error("no such moment")
	end

	local function perfect(state: any, s: any, auto: boolean?)
		local t = timeAt(state, function(o)
			return math.abs(o) < 0.01
		end)
		return Run.strike(state, t, s, auto == true)
	end

	local function miss(state: any, s: any)
		local _, _, contact = Run.windows(s, Run.nail(state))
		local t = timeAt(state, function(o)
			return math.abs(o) > contact * 1.05
		end)
		return Run.strike(state, t, s, false)
	end

	-- a glancing hit on one side of the nail
	local function glance(state: any, s: any)
		local _, good, contact = Run.windows(s, Run.nail(state))
		local t = timeAt(state, function(o)
			return o > good + (contact - good) * 0.5 and o < contact * 0.98
		end)
		return Run.strike(state, t, s, false)
	end

	local function put(state: any, id: string)
		Run.forceMaterial(state, math.max(NOW, state.swayStart), id)
	end

	describe("tokens", function()
		it("are four, ten times rarer each, and aren't materials", function()
			local chances = {}
			for _, token in Config.TOKENS do
				table.insert(chances, token.chance)
				expect(Materials.exists(token.id)).toBe(false)
				expect(Materials.known(token.id)).toBe(true)
				expect(Materials.get(token.id)).toBe(token)
				expect(Parts.valid(token.id)).toBe(false)
				expect(Config.MATERIAL_BY_ID[token.id]).toBe(nil)
			end
			expect(table.concat(chances, " ")).toBe("100 1000 10000 100000")
		end)

		it("each have a mesh, its halves, a paint and a picture", function()
			local names = {}
			for _, part in TokenAsset.parts do
				names[part.name] = true
			end
			for _, token in Config.TOKENS do
				for _, half in { "", "Left", "Right" } do
					expect(names[`Token{token.token}{half}`]).toBe(true)
				end
				expect(TokenAsset.colorMaps[token.id] ~= nil).toBe(true)
				expect(table.find(TokenAsset.pictures.order, token.id) ~= nil).toBe(true)
			end
			for _, def in Config.AUGMENTS do
				expect(table.find(TokenAsset.pictures.order, def.id) ~= nil).toBe(true)
			end
		end)

		it("come up at their own odds, whatever the hammer", function()
			local counts = {}
			local slabs = 400000
			for level = 1, slabs do
				local token = Run.tokenAt(777, level)
				if token then
					counts[token.id] = (counts[token.id] or 0) + 1
				end
			end
			-- 4000, 400, 40 and 4 expected, within about four deviations
			expect(counts.tokenbronze).toBeNear(4000, 260)
			expect(counts.tokensilver).toBeNear(400, 80)
			expect(counts.tokengold).toBeNear(40, 26)
			expect((counts.tokenprismatic or 0) <= 14).toBe(true)

			-- the same levels turn up the same tokens on a far luckier hammer
			local rare = Config.MATERIALS[#Config.MATERIALS].id
			local a, b = stats(), stats(nil, { head = rare, handle = rare, socket = rare })
			local one, two = bench(a, 777), bench(b, 777)
			local seen = 0
			for level = 1, 3000 do
				one.level, two.level = level, level
				local x = Run.rollMaterial(one, a, NOW)
				local y = Run.rollMaterial(two, b, NOW)
				local token = Run.tokenAt(777, level)
				expect(Materials.token(x)).toBe(token)
				expect(Materials.token(y)).toBe(token)
				if token then
					seen += 1
				end
			end
			expect(seen > 10).toBe(true)
		end)

		it("take three Perfect hits from any hammer", function()
			local rare = Config.MATERIALS[#Config.MATERIALS].id
			for _, parts in { starter, { head = rare, handle = rare, socket = rare } } do
				for _, token in Config.TOKENS do
					local s = stats(nil, parts)
					local state = bench(s)
					put(state, token.id)
					local out
					for hit = 1, Config.TOKEN_HITS do
						out = perfect(state, s)
						expect(out.quality).toBe("Perfect")
						expect(out.nailCompleted).toBe(hit == Config.TOKEN_HITS)
					end
					expect(out.found[1]).toBe(token.id)
				end
			end
		end)

		it("leave pity's count as it was", function()
			local s = stats()
			local state = bench(s)
			state.pity = 3
			put(state, "tokenbronze")
			for _ = 1, Config.TOKEN_HITS do
				perfect(state, s)
			end
			expect(state.pity).toBe(3)
		end)

		it("can be lost, and brought back by a retry", function()
			local s = stats()
			local state = bench(s)
			put(state, "tokengold")
			local out
			for _ = 1, Config.OFF_SNAP do
				out = glance(state, s)
				if out.snapped then
					break
				end
			end
			expect(out.snapped).toBe(true)
			expect(state.lostMaterial).toBe("tokengold")
			expect(#out.found).toBe(0)
			expect(Run.retry(state, state.swayStart, "tokengold", s)).toBe(true)
			expect(state.material).toBe("tokengold")
		end)
	end)

	describe("exchanging", function()
		it("takes the tokens, keeps the augment, and wears the first", function()
			local p = profile()
			expect(next(Augments.ready(p, NOW))).toBe(nil)
			expect((Augments.exchange(p, "cushion", NOW))).toBe(false)
			for _ = 1, 4 do
				expect(Augments.gather(p, "tokenbronze")).toBe(true)
			end
			expect(Augments.gather(p, "oak")).toBe(false)
			expect(Augments.ready(p, NOW).cushion).toBe(true)
			expect(Augments.ready(p, NOW).ironwill).toBe(nil)
			expect((Augments.exchange(p, "cushion", NOW))).toBe(true)
			expect(p.tokens.tokenbronze).toBe(4 - Config.AUGMENT_BY_ID.cushion.cost.tokenbronze)
			expect(p.augment).toBe("cushion")
			local ok, why = Augments.exchange(p, "cushion", NOW)
			expect(ok).toBe(false)
			expect(why).toBe("owned")
			-- the next one is kept, but doesn't push the one worn off
			p.tokens.tokenbronze = 100
			expect((Augments.exchange(p, "longarm", NOW))).toBe(true)
			expect(p.augment).toBe("cushion")
		end)

		it("wears one of the player's own at a time", function()
			local p = profile()
			expect(Augments.equip(p, "domino")).toBe(false)
			p.augments = { domino = true, streak = true }
			expect(Augments.equip(p, "domino")).toBe(true)
			expect(Augments.equip(p, "domino")).toBe(false) -- no change
			expect(Augments.equip(p, "streak")).toBe(true)
			expect(Augments.equipped(p).id).toBe("streak")
			expect(Augments.equip(p, "nonsense")).toBe(false)
			expect(Augments.equip(p, "")).toBe(true)
			expect(Augments.equipped(p)).toBe(nil)
		end)

		it("Tip Jar comes before Long Arm and costs less", function()
			expect(Config.AUGMENTS[2].id).toBe("tipjar")
			expect(Config.AUGMENTS[3].id).toBe("longarm")
			expect(Config.AUGMENT_BY_ID.tipjar.cost.tokenbronze).toBe(5)
			expect(Config.AUGMENT_BY_ID.longarm.cost.tokenbronze).toBe(8)
		end)

		it("prices every augment in tokens that exist, its own tier among them", function()
			local tiers = {}
			for _, def in Config.AUGMENTS do
				tiers[def.tier] = (tiers[def.tier] or 0) + 1
				expect((def.cost[`token{string.lower(def.tier)}`] or 0) >= 1).toBe(true)
				for id, count in def.cost do
					expect(Config.TOKEN_BY_ID[id] ~= nil).toBe(true)
					expect(count >= 1 and count % 1 == 0).toBe(true)
				end
			end
			for _, token in Config.TOKENS do
				expect(tiers[token.token]).toBe(3)
			end
		end)
	end)

	describe("augments at the bench", function()
		it("Cushion: a miss halves the combo", function()
			for _, id in { "cushion", "" } do
				local s = stats(if id ~= "" then id else nil)
				local state = bench(s)
				put(state, "tokenprismatic")
				state.comboFill, state.comboCount = 0.8, 21
				expect(miss(state, s).quality).toBe("Miss")
				if id ~= "" then
					expect(state.comboCount).toBe(10)
					expect(state.comboFill).toBeNear(0.4, 1e-9)
				else
					expect(state.comboCount).toBe(0)
				end
			end
		end)

		it("Tip Jar: Perfect hits alone, your own", function()
			local s = stats("tipjar")
			local state = bench(s)
			local out
			put(state, "tokenbronze")
			for _ = 1, 3 do
				out = perfect(state, s)
			end
			expect(out.tip).toBe(3)
			put(state, "tokenbronze")
			perfect(state, s, true) -- one AUTO strike spoils it
			for _ = 1, 2 do
				out = perfect(state, s)
			end
			expect(out.nailCompleted).toBe(true)
			expect(out.tip).toBe(nil)
		end)

		it("Long Arm: AUTO reaches one and a half times as rare", function()
			expect(Run.autoReach(stats("longarm"))).toBeNear(1.5 * Run.autoReach(stats()), 1e-6)
		end)

		it("Long Arm adds to an Auto Reach potion: two and a half times as rare", function()
			local p = profile()
			p.hammer, p.active = {}, {}
			local plain = Run.autoReach(Stats.forProfile(p, 0))
			for tier = 1, #Config.POTION_TIERS do
				p.active = { reach = { tier = tier, ends = 100 } }
				p.augment = nil
				expect(Run.autoReach(Stats.forProfile(p, 0))).toBeNear(2 * plain, 1e-6)
				p.augments = { longarm = true }
				p.augment = "longarm"
				expect(Run.autoReach(Stats.forProfile(p, 0))).toBeNear(2.5 * plain, 1e-6)
				-- the potion runs out: the augment's own is left
				expect(Run.autoReach(Stats.forProfile(p, 101))).toBeNear(1.5 * plain, 1e-6)
			end
		end)

		it("Head Start: nails start a third of the way in", function()
			local s = stats("headstart")
			local state = bench(s)
			expect(state.depth).toBeNear(1 / 3, 1e-9)
			put(state, "tokensilver")
			expect(perfect(state, s).nailCompleted).toBe(false)
			expect(perfect(state, s).nailCompleted).toBe(true)
			expect(state.depth).toBeNear(1 / 3, 1e-9)
		end)

		it("Safety Pin: the fifth off-centre hit snaps a nail, not the third", function()
			for id, most in { [""] = Config.OFF_SNAP, safetypin = 5 } do
				local s = stats(if id ~= "" then id else nil)
				local state = bench(s)
				put(state, "tokenprismatic")
				for n = 1, most do
					state.depth, state.bend = 0, 0
					local out = glance(state, s)
					expect(out.snapped).toBe(n == most)
					expect(out.offs).toBe(n)
					expect(out.offMax).toBe(most)
				end
			end
		end)

		it("Safety Pin: a nail bent right over doesn't snap on its own", function()
			local s = stats("safetypin")
			local state = bench(s)
			put(state, "tokenprismatic")
			for side = -1, 1, 2 do
				state.nailOffs, state.bend = 0, side * 0.999
				expect(glance(state, s).snapped).toBe(false)
				expect(math.abs(state.bend) < 1).toBe(true)
			end
		end)

		it("Potion Pouch: a potion every hundred slabs", function()
			local p = profile()
			p.augments = { pouch = true, domino = true }
			p.augment = "pouch"
			local potions = 0
			for _ = 1, 250 do
				potions += Augments.fillPouch(p, 1)
			end
			expect(potions).toBe(2)
			expect(p.pouch).toBe(50)
			p.augment = "domino"
			expect(Augments.fillPouch(p, 500)).toBe(0)
			expect(p.pouch).toBe(50)
		end)

		it("Domino: about one Perfect break in three takes the next slab too", function()
			-- a socket past the middle of the climb: nearly every slab is
			-- commoner than it
			local id = Config.MATERIALS[#Config.MATERIALS // 2].id
			local s = stats("domino", { head = id, handle = id, socket = id })
			local state = bench(s, 99)
			local breaks, falls = 0, 0
			for _ = 1, 600 do
				put(state, "tokenbronze")
				state.depth = 0.99
				local level = state.level
				local out = perfect(state, s)
				expect(out.nailCompleted).toBe(true)
				breaks += 1
				if out.domino then
					falls += 1
					expect(#out.found).toBe(2)
					expect(out.found[2]).toBe(out.domino)
					expect(Materials.token(out.domino)).toBe(nil)
					expect(Materials.get(out.domino).chance <= s.socket).toBe(true)
					expect(state.level).toBe(level + 2)
				else
					expect(state.level).toBe(level + 1)
				end
			end
			expect(falls / breaks).toBeNear(1 / 3, 0.08)
		end)

		it("Domino with AUTO: the sweep is of the slab that was struck", function()
			local id = Config.MATERIALS[#Config.MATERIALS // 2].id
			local s = stats("domino", { head = id, handle = id, socket = id })
			s.quickSwap = true
			local state = bench(s, 99)
			local falls = 0
			for _ = 1, 60 do
				put(state, "tokenbronze")
				state.depth = 0.99
				local level = state.level
				local out = perfect(state, s, true)
				expect(out.quick).toBe(true)
				expect(state.swept).toBe(level)
				falls += if out.domino then 1 else 0
			end
			expect(falls).toBeGreaterThan(5)
		end)

		it("Haymaker: every fifth hit in a row drives the nail home", function()
			local s = stats("haymaker")
			local state = bench(s)
			put(state, "tokenprismatic")
			state.comboFill, state.comboCount = 0.5, 4
			local out = perfect(state, s)
			expect(out.haymaker).toBe(true)
			expect(out.nailCompleted).toBe(true)
			put(state, "tokenprismatic")
			expect(perfect(state, s).nailCompleted).toBe(false)
			-- AUTO never swings one
			state.comboFill, state.comboCount = 0.5, 4
			expect(perfect(state, s, true).haymaker).toBe(nil)
		end)

		it("Lucky Streak: up to 1.5x the luck at 50 hits", function()
			local s = stats("streak")
			local state = bench(s)
			local own = Run.luck(state, s, NOW)
			state.comboFill, state.comboCount = 1, 25
			expect(Run.luck(state, s, NOW)).toBeNear(own * 1.25, 1e-9)
			state.comboCount = 500
			expect(Run.luck(state, s, NOW)).toBeNear(own * 1.5, 1e-9)
			expect(Run.luck(state, stats(), NOW)).toBeNear(own, 1e-9)
			-- past what a number holds, its size still climbs
			s.luck, s.luckDecades = math.huge, 400
			expect(Run.luckDecades(state, s, NOW)).toBeNear(400 + math.log10(1.5), 1e-9)
		end)

		it("Second Look: twice as many rare slabs", function()
			local plain, lucky = stats(), stats("secondlook")
			local a, b = bench(plain, 4242), bench(lucky, 4242)
			local few, many = 0, 0
			for level = 1, 30000 do
				a.level, b.level = level, level
				local x = Materials.get(Run.rollMaterial(a, plain, NOW))
				local y = Materials.get(Run.rollMaterial(b, lucky, NOW))
				if not x.token then
					expect(y.chance >= x.chance).toBe(true)
					few += if x.chance > 150 then 1 else 0
					many += if y.chance > 150 then 1 else 0
				end
			end
			expect(few > 100).toBe(true)
			expect(many / few).toBeNear(2, 0.35)
		end)

		it("Iron Will: nails bend, but never snap", function()
			local s = stats("ironwill")
			local state = bench(s)
			put(state, "tokenprismatic")
			for _ = 1, 12 do
				state.depth = 0
				local out = glance(state, s)
				expect(out.snapped).toBe(false)
				expect(out.offs).toBe(0)
				expect(math.abs(state.bend) < 1).toBe(true)
			end
		end)

		it("Destiny: AUTO works on every material, and on tokens", function()
			local plain, s = stats(), stats("destiny")
			local state = bench(s)
			-- the rarest that comes up (a boss's doesn't while they are off)
			local rarest = ""
			for _, material in Config.MATERIALS do
				if not material.boss then
					rarest = material.id
				end
			end
			for _, id in { rarest, "tokenbronze", "tokenprismatic" } do
				put(state, id)
				expect(Run.canAuto(state, plain)).toBe(false)
				expect(Run.canAuto(state, s)).toBe(true)
			end
			-- however far into the loops
			expect(
				Run.autoTakes(
					{ chance = math.huge, decades = 1e6 } :: any,
					Run.autoReach(s),
					Run.autoReachDecades(s)
				)
			).toBe(true)
		end)

		it("Destiny leaves pity's count as it is without it", function()
			local s = stats("destiny")
			local state = bench(s)
			put(state, Config.MATERIALS[1].id)
			state.depth, state.pity = 0.99, 0
			expect(perfect(state, s).nailCompleted).toBe(true)
			expect(state.pity).toBe(1)
		end)

		it("Destiny is the last augment, for three of the rarest token", function()
			local last = Config.AUGMENTS[#Config.AUGMENTS]
			expect(last.id).toBe("destiny")
			expect(last.cost.tokenprismatic).toBe(3)
			local kinds = 0
			for _ in last.cost do
				kinds += 1
			end
			expect(kinds).toBe(1)
		end)

		it("one put on starts with the next slab", function()
			local plain = stats()
			local state = bench(plain)
			put(state, "tokenprismatic")
			local iron = stats("ironwill")
			Run.equip(state, iron, state.swayStart)
			expect(state.augment).toBe(nil)
			state.nailOffs = Config.OFF_SNAP - 1
			expect(glance(state, iron).snapped).toBe(true)
			expect(state.augment).toBe("ironwill")
		end)

		it(
			"one taken off or swapped stops at once, so Iron Will can't hold you to a slab",
			function()
				for _, after in { false, "cushion" } do
					local iron = stats("ironwill")
					local state = bench(iron)
					put(state, "tokenprismatic")
					expect(state.augment).toBe("ironwill")
					for _ = 1, 2 * Config.OFF_SNAP do
						expect(glance(state, iron).snapped).toBe(false)
					end
					local other = stats(after or nil)
					Run.equip(state, other, state.swayStart)
					expect(state.augment).toBe(nil)
					local snapped = false
					for _ = 1, Config.OFF_SNAP do
						snapped = snapped or glance(state, other).snapped
					end
					expect(snapped).toBe(true)
					expect(state.augment).toBe(after or nil)
				end
			end
		)

		it("another hammer leaves the slab its augment", function()
			local iron = stats("ironwill")
			local state = bench(iron)
			Run.equip(state, stats("ironwill"), state.swayStart)
			expect(state.augment).toBe("ironwill")
		end)
	end)
end
