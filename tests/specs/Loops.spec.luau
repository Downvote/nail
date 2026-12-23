-- The loops past 1 in a quadrillion (Config.LOOP_*): the base track again
-- as "Transcendent Balsa" ... "Zenith The Final Final Nail", then
-- "Transcendent (2) Balsa", each loop a quadrillion times rarer. Endless
-- (request: "Make loops endless"): ten million loops, past what a number
-- holds from the 21st, where decades (Config.decades) say how rare.
return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local Config = T.requireSrc("shared/Config")
	local Materials = T.requireSrc("shared/Logic/Materials")
	local Parts = T.requireSrc("shared/Logic/Parts")
	local Build = T.requireSrc("shared/Logic/Build")
	local Stats = T.requireSrc("shared/Logic/Stats")
	local Run = T.requireSrc("shared/Logic/Run")
	local Pity = T.requireSrc("shared/Logic/Pity")
	local Market = T.requireSrc("shared/Logic/Market")
	local Offline = T.requireSrc("shared/Logic/Offline")
	local Leaderboard = T.requireSrc("shared/Logic/Leaderboard")
	local Format = T.requireSrc("shared/Logic/Format")

	local track = Config.LOOP_TRACK
	local first, last = track[1], track[#track]
	local MAX = Config.LOOP_MAX
	-- loops worth a look: the first, a round's turn, the last that fit a
	-- number, the first that don't, far out, and the very last
	local SAMPLE = { 1, 2, 12, 13, 19, 20, 21, 22, 100, 1000, 12345, 999999, MAX - 1, MAX }

	local function at(material: any, loop: number): any
		return Config.MATERIAL_BY_ID[`{material.id}+{loop}`]
	end

	describe("loop materials", function()
		it("are named by the loop's word, with its round from the second", function()
			expect(Config.loopWord(1)).toBe("Transcendent")
			expect(Config.loopWord(2)).toBe("Omnipotent")
			expect(Config.loopWord(12)).toBe("Zenith")
			expect(Config.loopWord(13)).toBe("Transcendent (2)")
			expect(Config.loopWord(14)).toBe("Omnipotent (2)")
			expect(#Config.LOOP_WORDS).toBe(12)
			local m = at(first, 1)
			expect(m.name).toBe("Transcendent " .. first.name)
			expect(at(last, 13).name).toBe("Transcendent (2) " .. last.name)
			-- ten million loops; the last is the 833,334th round's Empyrean
			expect(MAX).toBe(10000000)
			expect(Config.loopWord(MAX)).toBe("Empyrean (833334)")
			expect(at(last, MAX).name).toBe("Empyrean (833334) " .. last.name)
		end)

		it("are a quadrillion times rarer each loop, past what a number holds too", function()
			expect(Config.LOOP_SPAN).toBe(1e15)
			expect(Config.LOOP_DECADES).toBe(15)
			for _, loop in SAMPLE do
				local m = at(first, loop)
				expect(m.loop).toBe(loop)
				expect(m.base).toBe(first.id)
				expect(m.decades).toBeNear(first.decades + 15 * loop, 1e-6)
				if loop <= 19 then
					expect(m.chance).toBe(first.chance * 1e15 ^ loop)
				end
				if loop >= 21 then
					expect(m.chance).toBe(math.huge)
				end
				-- a loop starts rarer than the loop (or track) before it ends
				local before = if loop == 1 then last else at(last, loop - 1)
				expect(m.decades).toBeGreaterThan(before.decades)
				expect(Config.rarerThan(m.chance, m.decades, before.chance, before.decades)).toBeTruthy()
			end
			expect(Config.LOOP_TOP_DECADES).toBe(at(last, MAX).decades)
			expect(Config.LOOP_TOP_DECADES).toBe(150000015)
		end)

		it("have one spelling each, of a base-track material, up to the last loop", function()
			for _, id in
				{
					`{first.id}+0`,
					`{first.id}+01`,
					`{first.id}+{MAX + 1}`,
					`{first.id}+100000000000000000000`,
					`{first.id}+1+1`,
					`{first.id}+-1`,
					`{first.id}+1.5`,
					`{first.id}+`,
					"nope+1",
					"+1",
				}
			do
				expect(Config.MATERIAL_BY_ID[id]).toBe(nil)
				expect(Parts.parse(id)).toBe(nil)
			end
			for _, boss in Config.MATERIALS do
				if boss.boss then
					expect(Config.MATERIAL_BY_ID[boss.id .. "+1"]).toBe(nil)
				end
			end
			-- the same table each time, and a valid stash key
			local a = at(first, 3)
			expect(at(first, 3)).toBe(a)
			expect(Materials.exists(a.id)).toBeTruthy()
			expect(Parts.parse(a.id)).toBe(a)
			local top = at(last, MAX)
			expect(Parts.parse(top.id)).toBe(top)
		end)

		it("wear their base's looks and rarity colour, ordered after every base rarity", function()
			local m = at(first, 1)
			local baseRarity = Materials.rarity(first)
			local rarity = Materials.rarity(m)
			expect(rarity.id).toBe("Transcendent " .. baseRarity.id)
			expect(rarity.base).toBe(baseRarity.id)
			expect(rarity.color).toBe(baseRarity.color)
			expect(rarity.order).toBeGreaterThan(#Config.RARITIES)
			expect(Materials.rarityLook(rarity).id).toBe(baseRarity.id)
			expect(Materials.rarityLookId(rarity.id)).toBe(baseRarity.id)
			expect(Config.RARITY_BY_ID[rarity.id]).toBe(rarity)
			-- the round is in the id too
			local top = Materials.rarity(at(last, 13))
			expect(top.id).toBe("Transcendent (2) " .. Materials.rarity(last).id)
			expect(Config.RARITY_BY_ID[top.id]).toBe(top)
			expect(Config.RARITY_BY_ID["Transcendent Nope"]).toBe(nil)
			-- and the very last loop's, looked up by its id
			local final = Materials.rarity(at(last, MAX))
			expect(Config.RARITY_BY_ID[final.id]).toBe(final)
			expect(final.order).toBeGreaterThan(top.order)
			expect(Config.RARITY_BY_ID[`Empyrean ({833334 + 1}) {Materials.rarity(last).id}`]).toBe(
				nil
			)
			expect(Config.RARITY_BY_ID[`Empyrean (1) {Materials.rarity(last).id}`]).toBe(nil)
		end)

		it("have the same rarity by chance (or decades) as by material, in every loop", function()
			for _, loop in SAMPLE do
				for i = 1, #track, 97 do
					local m = at(track[i], loop)
					expect(Materials.rarityOf(m.chance, m.decades).id).toBe(Materials.rarity(m).id)
				end
			end
		end)
	end)

	describe("rolling into the loops", function()
		it("reaches the first loop just past the base track's top", function()
			-- reach is luck/u: whatever is rarest within it
			expect(Materials.roll(last.chance * 1.5, 1).id).toBe(last.id)
			expect(Materials.roll(first.chance * 1e15, 1).id).toBe(first.id .. "+1")
			expect(Materials.roll(first.chance * 1e30, 1).id).toBe(first.id .. "+2")
			expect(Materials.roll(0 / 0, 1).id).toBe(Materials.roll(1, 1).id)
		end)

		it("goes on past what a number holds, by the luck's decades", function()
			-- no decades: as lucky as can be, the last loop's rarest
			expect(Materials.roll(math.huge, 1).id).toBe(at(last, MAX).id)
			for _, loop in { 21, 22, 100, 1000, 12345, MAX } do
				local m = at(track[400], loop)
				local got = Materials.roll(math.huge, 1, m.decades)
				expect(got.id).toBe(m.id)
				-- a draw of a hundredth reaches two decades further
				local further = Materials.roll(math.huge, 0.01, m.decades)
				expect(further.decades <= m.decades + 2 + 1e-9).toBeTruthy()
				expect(further.decades).toBeGreaterThan(m.decades + 1.5)
			end
			-- a luck that fits a number and its decades agree
			local m = at(track[400], 19)
			expect(Materials.roll(m.chance, 1, m.decades).id).toBe(m.id)
		end)

		it("walks one material at a time through the loops (after)", function()
			expect(Materials.after(last).id).toBe(first.id .. "+1")
			expect(Materials.after(at(last, 1)).id).toBe(first.id .. "+2")
			expect(Materials.after(at(track[5], 4)).id).toBe(track[6].id .. "+4")
			expect(Materials.after(at(last, 20)).id).toBe(first.id .. "+21")
			expect(Materials.after(at(last, MAX - 1)).id).toBe(`{first.id}+{MAX}`)
			expect(Materials.after(at(last, MAX))).toBe(nil)
		end)

		it("finds the next rarer material past what a number holds", function()
			expect(Materials.nextRarer(last.chance).id).toBe(first.id .. "+1")
			expect(Materials.nextRarer(math.huge, Config.LOOP_TOP_DECADES)).toBe(nil)
			expect(Materials.nextRarer(math.huge)).toBe(nil)
			for _, loop in { 19, 20, 21, 1000, MAX - 1 } do
				local m = at(track[700], loop)
				expect(Materials.nextRarer(m.chance, m.decades)).toBe(Materials.after(m))
				local lastOne = at(last, loop)
				expect(Materials.nextRarer(lastOne.chance, lastOne.decades).id).toBe(
					`{first.id}+{loop + 1}`
				)
			end
			-- loop at: which loop a rarity is in
			expect(Materials.loopAtDecades(at(track[3], 5000).decades)).toBe(5000)
			expect(Materials.loopAtDecades(Config.LOOP_TOP_DECADES)).toBe(MAX)
			expect(Materials.loopAtDecades(last.decades)).toBe(0)
		end)

		it("has odds that sum to one inside the loops", function()
			for _, case in { { 3e20 }, { 1e100 }, { math.huge, 5000 }, { math.huge, 1e8 } } do
				local luck, luckDecades = case[1], case[2]
				local total = 0
				local m: any = Materials.roll(luck, 1, luckDecades)
				local n = 0
				while m and n < 20000 do
					total += Materials.odds(m, luck, luckDecades)
					m = Materials.after(m)
					n += 1
				end
				expect(total).toBeNear(1, 1e-9)
			end
		end)
	end)

	describe("stats in the loops", function()
		it("keep rising, with no cap on control", function()
			local loop1 = at(last, 1)
			local top = at(last, MAX)
			expect(Parts.baseControl(loop1.chance)).toBeGreaterThan(Parts.baseControl(last.chance))
			expect(Parts.baseControl(top.chance, top.decades)).toBeGreaterThan(
				Parts.baseControl(loop1.chance)
			)
			expect(Parts.baseControl(top.chance, top.decades) < math.huge).toBeTruthy()
			expect(Parts.luck(at(last, 19).id)).toBeGreaterThan(Parts.luck(loop1.id))
			-- power and luck past what a number holds: their decades
			local previous = 0
			for _, loop in SAMPLE do
				local id = at(last, loop).id
				local power, luck = Parts.powerDecades(id), Parts.luckDecades(id)
				expect(power < math.huge).toBeTruthy()
				expect(luck < math.huge).toBeTruthy()
				expect(power).toBeGreaterThan(previous)
				previous = power
				if Parts.power(id) < math.huge then
					expect(power).toBeNear(math.log10(Parts.power(id)), 1e-9)
				else
					expect(Parts.power(id)).toBe(math.huge)
				end
			end
		end)

		it("follow the same curves by decades as by number (to the rounding)", function()
			for _, loop in { 1, 10, 19 } do
				local m = at(track[900], loop)
				expect(Config.powerDecades(m.decades)).toBeNear(
					math.log10(Parts.basePower(m.chance)),
					1e-6
				)
				expect(Config.hammerLuckDecades(m.decades)).toBeNear(
					math.log10(Parts.baseLuck(m.chance)),
					1e-6
				)
				expect(Config.controlAtDecades(m.decades)).toBeNear(
					Config.controlAt(m.chance),
					1e-6
				)
				local nail = Materials.nail(m.id)
				expect(Materials.hardnessDecades(m.decades)).toBeNear(
					math.log10(nail.hardness),
					1e-6
				)
			end
		end)

		it("build a hammer named for its loop when all three parts match", function()
			local id = first.id .. "+2"
			local parts = { head = id, handle = id, socket = id }
			expect(Build.valid(parts)).toBeTruthy()
			local own = Config.HAMMER_BY_ID[first.hammer]
			local same = { head = first.id, handle = first.id, socket = first.id }
			expect(Build.name(same)).toBe(own.name)
			expect(Build.name(parts)).toBe(`Omnipotent {own.name}`)
		end)

		it("build hammers past what a number holds, as rare as their parts", function()
			for _, loop in { 21, 1000, MAX } do
				local id = at(last, loop).id
				local parts = { head = id, handle = id, socket = id }
				local template = Build.template(parts)
				expect(template.chance).toBe(math.huge)
				expect(template.decades).toBeNear(at(last, loop).decades, 1e-6)
				expect(template.rarity).toBe(Materials.rarity(at(last, loop)).id)
				expect(template.rankDecades < math.huge).toBeTruthy()
				expect(template.rankDecades).toBeGreaterThan(0)
				expect(template.stats.powerDecades).toBe(Parts.powerDecades(id))
				expect(template.stats.luckDecades).toBe(Parts.luckDecades(id))
				-- strike, luck and rank: numbers while they fit, decades past that
				local stats = Stats.withPower(template, template.stats.power)
				expect(Config.decadesOr(stats.strike, stats.strikeDecades) < math.huge).toBeTruthy()
				expect(Config.decadesOr(stats.luck, stats.luckDecades)).toBeNear(
					Parts.luckDecades(id),
					1e-6
				)
				expect(Config.decadesOr(stats.rank, stats.rankDecades)).toBeNear(
					template.rankDecades,
					1e-6
				)
				expect(stats.socketDecades).toBe(at(last, loop).decades)
				expect(stats.window > 0).toBeTruthy()
			end
		end)
	end)

	describe("the bench in the loops", function()
		-- strikes a full-combo hammer of `hammerLoop` needs on a nail of `nailLoop`
		local function strikes(material: any, hammerLoop: number, nailLoop: number): number
			local id = at(material, hammerLoop).id
			local template = Build.template({ head = id, handle = id, socket = id })
			local stats = Stats.withPower(template, template.stats.power)
			local state = Run.new(0, stats, 7)
			Run.forceMaterial(state, 0, at(material, nailLoop).id)
			return Run.strikesLeft(state, stats, 0)
		end

		it("takes as many strikes as on the base track for a hammer as rare as the nail", function()
			local m = track[600]
			local base = strikes(m, 19, 19)
			expect(base >= 1 and base < math.huge).toBeTruthy()
			for _, loop in { 21, 100, 1000, MAX } do
				local n = strikes(m, loop, loop)
				expect(n >= 1 and n < math.huge).toBeTruthy()
				expect(math.abs(n - base) <= 2).toBeTruthy()
			end
			-- an old hammer on a far rarer nail is hopeless
			expect(strikes(m, 21, 1000)).toBe(math.huge)
		end)

		it("narrows the windows' floor further each loop, never to nothing", function()
			local before = Run.windowFloor(last)
			for _, loop in { 1, 19, 21, 1000, MAX } do
				local floor = Run.windowFloor(at(last, loop))
				expect(floor > 0).toBeTruthy()
				expect(floor <= before).toBeTruthy()
				before = floor
			end
		end)

		it("lets AUTO reach and pity work past what a number holds", function()
			local id = at(track[500], 1000).id
			local template = Build.template({ head = id, handle = id, socket = id })
			local stats = Stats.withPower(template, template.stats.power)
			expect(Run.autoReach(stats)).toBe(math.huge)
			local reach = Run.autoReachDecades(stats)
			expect(reach < math.huge).toBeTruthy()
			expect(Run.autoTakes(at(track[1], 1000), math.huge, reach)).toBeTruthy()
			expect(Run.autoTakes(at(track[1], 1100), math.huge, reach)).toBeFalsy()
			expect(Run.autoTakes(last, math.huge, reach)).toBeTruthy()
			-- pity: a limit, and what it owes is rarer than the socket
			expect(stats.pityLimit ~= nil).toBeTruthy()
			local socket = at(track[500], 1000)
			local owed = Pity.owed(0.5, stats.luck, math.huge, stats.luckDecades, socket.decades)
			expect(owed.decades).toBeGreaterThan(socket.decades)
			expect(Pity.rarer(owed.chance, math.huge, owed.decades, socket.decades)).toBeTruthy()
		end)

		it("pays coins up to the cap and rolls offline finds", function()
			expect(Market.pay(math.huge)).toBe(Market.pay(Config.COIN_TOP))
			expect(Market.pay(math.huge) < math.huge).toBeTruthy()
			expect(Market.pay(math.huge, 2)).toBe(Market.pay(Config.COIN_TOP, 2))
			expect(Market.retryCredit({ revive = 1 }, math.huge)).toBe("revive")
			local m = at(track[300], 500)
			expect(Offline.roll(math.huge, 1, m.decades)).toBe(m)
		end)
	end)

	describe("leaderboard scores", function()
		it("name the same loop material again, to the very last loop", function()
			for _, loop in SAMPLE do
				for i = 1, #track, 211 do
					local id = `{track[i].id}+{loop}`
					local value = Leaderboard.encodeMaterial(id)
					expect(value < 2 ^ 53).toBeTruthy()
					local back, chance, decades = Leaderboard.decodeMaterial(value)
					expect(back).toBe(id)
					expect(chance).toBe(Config.MATERIAL_BY_ID[id].chance)
					expect(decades).toBe(Config.MATERIAL_BY_ID[id].decades)
				end
			end
			-- a base material still reads as itself
			expect((Leaderboard.decodeMaterial(Leaderboard.encodeMaterial(last.id)))).toBe(last.id)
			-- rarer is a higher score
			expect(Leaderboard.encodeMaterial(at(first, MAX).id)).toBeGreaterThan(
				Leaderboard.encodeMaterial(at(last, MAX - 1).id)
			)
		end)

		it("name a hammer of the same rarity, its loops split evenly", function()
			for _, loop in { 4, 19, 21, 100 } do
				local id = `{last.id}+{loop}`
				local parts = { head = id, handle = id, socket = id }
				local value = Leaderboard.encodeHammer(parts)
				expect(value < 2 ^ 53).toBeTruthy()
				local back, chance, decades = Leaderboard.decodeHammer(value)
				expect(back).toBeTruthy()
				expect((back :: any).head).toBe(id)
				expect((back :: any).handle).toBe(id)
				expect((back :: any).socket).toBe(id)
				expect(chance).toBe(Build.chance(parts))
				expect(decades).toBe(Build.decades(parts))
			end
		end)

		it("keep old hammer scores and fit every loop's hammer, rarer higher", function()
			-- exact steps to 1 in 10^800, as every score stored before
			for _, d in { 0, 1, 15, 300, 799.9999 } do
				expect(Leaderboard.hammerLevel(d)).toBe(Leaderboard.levelOf(d))
			end
			-- (far out a step spans many loops: the last two share one)
			local before = 0
			for _, loop in { 1, 2, 12, 13, 19, 20, 21, 22, 100, 1000, 12345, 999999, MAX } do
				local id = at(last, loop).id
				local value = Leaderboard.encodeHammer({ head = id, handle = id, socket = id })
				expect(value < 2 ^ 53).toBeTruthy()
				expect(value).toBeGreaterThan(before)
				before = value
			end
			-- the rarest says its rarity even when it can't name the hammer
			local id = at(last, MAX).id
			local _, _, decades = Leaderboard.decodeHammer(
				Leaderboard.encodeHammer({ head = id, handle = id, socket = id })
			)
			expect(math.abs(decades - Config.LOOP_TOP_DECADES) / Config.LOOP_TOP_DECADES < 1e-4).toBeTruthy()
		end)
	end)

	describe("numbers past the base track", function()
		it("are shown short, with names to Vg and a power of ten past it", function()
			expect(Format.chance(2500)).toBe("1 in 2,500")
			expect(Format.chance(1e15)).toBe("1 in 1,000,000,000,000,000")
			expect(Format.chance(2e30)).toBe("1 in 2No")
			expect(Format.short(1e63)).toBe("1Vg")
			expect(Format.short(4.2e75)).toBe("4.2e75")
			expect(Format.number(3e70)).toBe("3e70")
			expect(Format.grouped(1e20)).toBe("100,000,000,000,000,000,000")
		end)

		it("are written from their decades past what a number holds", function()
			expect(Format.decades(1234.6232)).toBe("4.2e1,234")
			expect(Format.decades(75.623)).toBe("4.2e75")
			expect(Format.decades(2.9999)).toBe("1e3")
			expect(Format.chance(math.huge, Config.LOOP_TOP_DECADES)).toBe("1 in 1e150,000,015")
			expect(Format.short(math.huge, 400.5)).toBe("3.16e400")
			expect(Format.times(math.huge, 400.5)).toBe("x3.16e400")
			expect(Format.number(math.huge, 1000)).toBe("1e1,000")
			expect(Format.reachCaption(math.huge, 40, 5000)).toBe("up to 1 in 1e5,000")
			expect(Format.reachCaption(math.huge, 13, 5000)).toBe("1 in 1e5,000")
			-- a number that fits is shown as before, decades or not
			expect(Format.chance(2e30, 30.30103)).toBe("1 in 2No")
		end)
	end)
end
