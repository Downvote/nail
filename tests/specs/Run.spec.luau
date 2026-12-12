return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local Config = T.requireSrc("shared/Config")
	local Run = T.requireSrc("shared/Logic/Run")
	local Materials = T.requireSrc("shared/Logic/Materials")
	local Training = T.requireSrc("shared/Logic/Training")

	local NOW = 1000
	local SEED = 12345
	-- a hammer with `power` more than its own (what training used to add)
	local function statsFor(templateId: string, power: number?)
		local template = Config.HAMMER_BY_ID[templateId]
		return Training.statsWithPower(template, template.stats.power + (power or 0))
	end
	local starter = statsFor("rusty")
	local GAP = Config.MIN_STRIKE_GAP

	-- A run whose first nail is plain balsa, whatever the seed rolled.
	local function fresh(stats: any?, seed: number?)
		local s = Run.new(NOW, stats or starter, seed or SEED)
		if s.boss then
			s.boss = nil
		end
		s.material = "balsa"
		return s
	end

	-- Time (>= tMin) at which the hammer is exactly over x (sway units).
	local function nextAlignedTime(state, tMin: number, x: (() -> number)?): number
		local function f(t: number): number
			local target = if x then x() else Run.headOffset(state.depth, state.bend)
			return Run.swayOffset(state, t) - target
		end
		local a = math.max(tMin, state.swayStart + 1e-6)
		local fa = f(a)
		for _ = 1, 40000 do
			local b = a + 0.002
			local fb = f(b)
			if (fa < 0) ~= (fb < 0) then
				for _ = 1, 50 do
					local m = (a + b) / 2
					local fm = f(m)
					if (fa < 0) ~= (fm < 0) then
						b = m
					else
						a, fa = m, fm
					end
				end
				return b
			end
			a, fa = b, fb
		end
		error("hammer never lines up")
	end

	local function botStrikeTime(state): number
		return nextAlignedTime(state, math.max(state.swayStart, state.lastStrike + GAP))
	end

	local function firstCenterTime(state): number
		return state.swayStart + state.swayPeriod / 4
	end

	describe("sway", function()
		it("holds at the far left until the sway starts", function()
			local s = fresh()
			expect(Run.swayOffset(s, NOW)).toBe(-1)
			expect(Run.swayOffset(s, s.swayStart)).toBe(-1)
		end)

		it("crosses the centre a quarter period in and peaks right at half", function()
			local s = fresh()
			expect(Run.swayOffset(s, s.swayStart + s.swayPeriod / 4)).toBeNear(0)
			expect(Run.swayOffset(s, s.swayStart + s.swayPeriod / 2)).toBeNear(1)
		end)
	end)

	describe("headOffset", function()
		it("is centred when straight and follows the bend, less when deep", function()
			expect(Run.headOffset(0, 0)).toBe(0)
			expect(Run.headOffset(0, 0.5)).toBeGreaterThan(0)
			expect(Run.headOffset(0, -0.5)).toBeLessThan(0)
			expect(math.abs(Run.headOffset(0.8, 0.5))).toBeLessThan(
				math.abs(Run.headOffset(0.2, 0.5))
			)
		end)
	end)

	describe("canStrike", function()
		it("rejects strikes before the sway, replays and finished runs; no cooldown", function()
			local s = fresh()
			local ok, reason = Run.canStrike(s, NOW + 0.1)
			expect(ok).toBe(false)
			expect(reason).toBe("notStarted")
			local t = firstCenterTime(s)
			Run.strike(s, t, starter)
			expect((Run.canStrike(s, t + GAP))).toBe(true)
			local again, why = Run.canStrike(s, t)
			expect(again).toBe(false)
			expect(why).toBe("tooSoon")
			s.active = false
			expect((Run.canStrike(s, t + 1))).toBe(false)
		end)
	end)

	describe("strike", function()
		it("scores a centred hit as Perfect with base depth and no bend", function()
			local s = fresh()
			local outcome = Run.strike(s, firstCenterTime(s), starter)
			expect(outcome.quality).toBe("Perfect")
			expect(outcome.depthGained).toBeNear(Config.BASE_DEPTH / Run.nail(s).hardness)
			expect(s.bend).toBe(0)
		end)

		it("bends the head toward the side that was struck, back when struck opposite", function()
			local s = fresh()
			local t = s.swayStart + s.swayPeriod * 0.29 -- right of centre
			local outcome = Run.strike(s, t, starter)
			expect(outcome.quality ~= "Perfect").toBe(true)
			expect(s.bend).toBeGreaterThan(0)
		end)

		it("snaps the nail on repeated glancing blows and ends the run", function()
			local s = fresh()
			local t = s.swayStart
			local last
			for _ = 1, 40 do
				-- glance off the right of the head each time
				t = nextAlignedTime(s, t + GAP, function()
					return Run.headOffset(s.depth, s.bend) + 0.3
				end)
				last = Run.strike(s, t, starter)
				if last.snapped then
					break
				end
			end
			expect(last.snapped).toBe(true)
			expect(s.active).toBe(false)
		end)

		it("a clean miss drives nothing, bends nothing and breaks the combo", function()
			local s = fresh()
			Run.strike(s, firstCenterTime(s), starter)
			local t = s.swayStart + s.swayPeriod * 0.5 -- far right
			local outcome = Run.strike(s, t, starter)
			expect(outcome.quality).toBe("Miss")
			expect(outcome.depthGained).toBe(0)
			expect(s.comboCount).toBe(0)
		end)

		it("more power drives further and turns a Good into a Perfect", function()
			local weak, strong = fresh(), fresh(statsFor("rusty", 10000))
			local t = weak.swayStart + weak.swayPeriod * 0.282
			local a = Run.strike(weak, t, starter)
			local b = Run.strike(strong, t, statsFor("rusty", 10000))
			expect(a.quality).toBe("Good")
			expect(b.quality).toBe("Perfect")
			expect(b.depthGained).toBeGreaterThan(a.depthGained)
		end)
	end)

	describe("combo", function()
		it("holds during the grace period, then drains to zero", function()
			local s = fresh()
			local t = firstCenterTime(s)
			Run.strike(s, t, starter)
			local fill = s.comboFill
			expect(Run.comboFillAt(s, t + s.comboGrace * 0.9)).toBe(fill)
			expect(Run.comboFillAt(s, t + 60)).toBe(0)
		end)

		it("every hammer holds the bar as long; combo gain fills it faster", function()
			local fast = statsFor("titanobsidian")
			local s = Run.new(NOW, fast, SEED)
			expect(s.comboGrace).toBe(Config.COMBO_GRACE)
			expect(s.comboDrain).toBe(Config.COMBO_DRAIN)
			local a, b = fresh(), fresh(fast)
			b.boss = nil
			b.material = "balsa"
			Run.strike(a, firstCenterTime(a), starter)
			Run.strike(b, firstCenterTime(b), fast)
			expect(b.comboFill).toBeGreaterThan(a.comboFill)
		end)

		it("speeds the sway up with each clean hit, up to the cap", function()
			expect(Run.swaySpeed(0)).toBe(1)
			expect(Run.swaySpeed(100)).toBeNear(Config.COMBO_SWAY_MAX)
		end)

		it("every hammer sways at the same speed", function()
			local slow, fast = fresh(), fresh(statsFor("titanobsidian"))
			fast.boss = nil
			fast.material = slow.material
			Run.retimeSway(slow, NOW, 0)
			Run.retimeSway(fast, NOW, 0)
			expect(fast.swayPeriod).toBe(slow.swayPeriod)
			for _, hammer in Config.HAMMERS do
				for _, effect in hammer.effects do
					expect((effect.kind :: string) ~= "steady").toBe(true)
				end
			end
		end)
	end)

	describe("levels and materials", function()
		it("the nail's difficulty comes from its level; the material barely adds", function()
			local s = fresh()
			local balsa = Run.nail(s).hardness
			s.level = 5
			local deeper = Run.nail(s).hardness
			expect(deeper).toBeGreaterThan(balsa * 4)
			s.material = "titanobsidian"
			local rare = Run.nail(s).hardness
			expect(rare).toBeGreaterThan(deeper)
			expect(rare).toBeLessThan(deeper * 1.6)
		end)

		it("goes endless past the ladder", function()
			local last = Materials.level(#Config.LEVELS)
			local beyond = Materials.level(#Config.LEVELS + 3)
			expect(beyond.hardness).toBeNear(last.hardness * Config.ENDLESS_HARDNESS ^ 3)
		end)

		it("a driven nail is found, the level goes up and the next material is rolled", function()
			local s = fresh()
			local driven = nil
			for _ = 1, 200 do
				local outcome = Run.strike(s, botStrikeTime(s), starter)
				if outcome.nailCompleted then
					driven = outcome
					break
				end
			end
			expect(driven ~= nil).toBe(true)
			expect(driven.found[1]).toBe("balsa")
			expect(s.found[1]).toBe("balsa")
			expect(s.level).toBe(2)
			expect(Materials.exists(s.material)).toBe(true)
			expect(s.depth).toBe(0)
		end)

		it("rolls the same materials on the same seed (so the client predicts them)", function()
			local a, b = Run.new(NOW, starter, 99), Run.new(NOW, starter, 99)
			expect(a.material).toBe(b.material)
			a.level, b.level = 7, 7
			a.nailsDriven, b.nailsDriven = 6, 6
			expect(Run.rollMaterial(a, starter, NOW)).toBe(Run.rollMaterial(b, starter, NOW))
		end)

		it("each break adds the hammer's luck, so a luckier hammer climbs faster", function()
			local s = fresh()
			expect(Run.luck(s, starter, NOW)).toBe(1)
			s.nailsDriven = 9
			expect(Run.luck(s, starter, NOW)).toBeNear(1 + 9 * Config.LUCK_PER_BREAK)
			local lucky = statsFor("nebula")
			expect(Run.luck(s, lucky, NOW)).toBeGreaterThan(Run.luck(s, starter, NOW) * 10)
		end)

		it("the breather is longer for rarer reveals and a boss's entrance", function()
			local common = Run.breather(Materials.get("balsa"))
			local mythic = Run.breather(Materials.get("soulsteel"))
			expect(mythic).toBeGreaterThan(common)
			expect(Run.breather(Materials.get("dragonscale"))).toBe(Config.BOSS_INTRO)
		end)
	end)

	describe("one nail per strike", function()
		local strong = statsFor("titanobsidian", 1e6)

		it("even a blow that drives a whole nail finishes only that one", function()
			local s = fresh(strong)
			local outcome = Run.strike(s, firstCenterTime(s), strong)
			expect(outcome.nailCompleted).toBe(true)
			expect(outcome.nailsDriven).toBe(1)
			expect(#outcome.found).toBe(1)
			expect(s.level).toBe(2)
			expect(s.depth).toBe(0)
		end)

		it("a hammer's first strike drives only part of a nail", function()
			local s = fresh()
			local outcome = Run.strike(s, firstCenterTime(s), starter)
			expect(outcome.nailsDriven).toBe(0)
			expect(s.depth).toBeLessThan(1)
		end)
	end)

	describe("effects", function()
		it("a revive saves a snapping nail once", function()
			local s = fresh(statsFor("livingwood"))
			local stats = statsFor("livingwood")
			s.revives = 1
			s.bend = 0.99
			local t = nextAlignedTime(s, s.swayStart, function()
				return Run.headOffset(s.depth, s.bend) + 0.35
			end)
			local outcome = Run.strike(s, t, stats)
			expect(outcome.quality ~= "Miss").toBe(true)
			expect(outcome.revived).toBe(true)
			expect(outcome.snapped).toBe(false)
			expect(s.active).toBe(true)
			expect(s.revives).toBe(0)
			expect(s.bend).toBe(0)
		end)

		it("a double tap lands twice, then waits its time", function()
			local stats = statsFor("void")
			local a, b = fresh(), fresh(stats)
			local one = Run.strike(a, firstCenterTime(a), starter)
			local tb = firstCenterTime(b)
			local two = Run.strike(b, tb, stats)
			expect(two.doubleTap).toBe(true)
			expect(b.doubleTapAt).toBeNear(tb + stats.doubleTap)
			-- (the void hammer is stronger too, so compare with its single hit)
			local c = fresh(stats)
			c.doubleTapAt = math.huge
			local single = Run.strike(c, firstCenterTime(c), stats)
			expect(two.depthGained).toBeNear(math.min(1, single.depthGained * 2))
			expect(one.doubleTap).toBe(false)
		end)

		it("a frenzy starts every so many combo hits and adds luck and strength", function()
			local stats = statsFor("celestial")
			local s = fresh(stats)
			s.comboCount = stats.frenzyEvery - 1
			s.comboFill = 0.5
			s.comboTime = s.swayStart
			local t = firstCenterTime(s)
			local outcome = Run.strike(s, t, stats)
			expect(outcome.frenzy).toBe(true)
			expect(Run.inFrenzy(s, t + 1)).toBe(true)
			expect(Run.luck(s, stats, t + 1)).toBeNear(
				Run.luck(s, stats, t + stats.frenzyTime + 1) * stats.frenzyLuck
			)
		end)

		it("lucky perfects add luck", function()
			local stats = statsFor("aether")
			local s = fresh(stats)
			Run.strike(s, firstCenterTime(s), stats)
			expect(s.luckBonus).toBeNear(stats.luckyPerfect * stats.luck)
		end)
	end)

	describe("pause", function()
		it("stops the hammer and the bar, takes no strikes, resumes from the far left", function()
			local s = fresh()
			local t = firstCenterTime(s)
			Run.strike(s, t, starter)
			local fill = Run.comboFillAt(s, t + 0.1)
			expect(Run.pause(s, t + 0.1)).toBe(true)
			expect(Run.pause(s, t + 0.2)).toBe(false)
			expect((Run.canStrike(s, t + 0.5))).toBe(false)
			expect(Run.comboFillAt(s, t + 30)).toBe(fill)
			expect(Run.resume(s, t + 5)).toBe(true)
			expect(s.swayStart).toBeNear(t + 5 + Config.RESUME_DELAY)
			expect(Run.swayOffset(s, t + 5.5)).toBe(-1)
		end)
	end)

	describe("tuning sanity (perfect-play bot)", function()
		local function strikesToDrive(stats, level: number): number
			local s = fresh(stats)
			s.level = level
			Run.retimeSway(s, s.swayStart, 0)
			local strikes = 0
			while s.level == level and strikes < 2000 do
				local outcome = Run.strike(s, botStrikeTime(s), stats)
				assert(outcome.quality == "Perfect", "bot should always hit perfect")
				strikes += 1
			end
			return strikes
		end

		it("the first nail takes a handful of perfect strikes with the starter hammer", function()
			local n = strikesToDrive(starter, 1)
			expect(n).toBeGreaterThan(4)
			expect(n).toBeLessThan(13)
		end)

		it("deeper levels always take at least as many strikes", function()
			local previous = 0
			local report = {}
			for level = 1, #Config.LEVELS do
				local n = strikesToDrive(starter, level)
				table.insert(report, `{level}={n}`)
				expect(n >= previous).toBe(true)
				previous = n
			end
			print("    starter, perfect strikes per level: " .. table.concat(report, " "))
		end)
	end)

	describe("a hammer against its own rarity", function()
		-- a hammer of `chance`, unupgraded, and a material of each rarity
		local function hammerOf(lo: number, hi: number)
			for _, template in Config.HAMMERS do
				if
					template.chance >= lo
					and template.chance < hi
					and not Materials.get(template.id).boss
				then
					return template
				end
			end
			error(`no hammer between 1 in {lo} and 1 in {hi}`)
		end
		local function materialOf(lo: number, hi: number)
			for _, material in Materials.list() do
				if material.chance >= lo and material.chance < hi and not material.boss then
					return material
				end
			end
			error(`no material between 1 in {lo} and 1 in {hi}`)
		end
		local hammer = hammerOf(1000, 3000)
		local stats = Training.statsWithPower(hammer, hammer.stats.power)

		it("knows its own rarity", function()
			expect(stats.rank).toBe(hammer.chance)
			expect(starter.rank).toBe(1)
		end)

		it("leaves nails as rare as it, or rarer, exactly as hard", function()
			for _, normal in { 0.001, 0.01, 0.2 } do
				expect(Run.ease(normal, 1000, 1000)).toBe(normal)
				expect(Run.ease(normal, 1000, 1e5)).toBe(normal)
				expect(Run.ease(normal, 1, 1)).toBe(normal)
			end
		end)

		it("drives a nail a decade commoner in EASE_STRIKES perfect hits", function()
			for _, normal in { 1e-5, 1e-3, 0.05 } do
				local depth = Run.ease(normal, 1000, 100)
				expect(depth >= 1 / Config.EASE_STRIKES - 1e-9).toBe(true)
				-- and more the commoner it is
				expect(Run.ease(normal, 1000, 10) > depth).toBe(true)
				expect(Run.ease(normal, 1000, 1) > Run.ease(normal, 1000, 10)).toBe(true)
			end
		end)

		it("never drives a nail in fewer than EASE_MIN_STRIKES perfect hits", function()
			local most = 1 / Config.EASE_MIN_STRIKES
			for _, normal in { 1e-5, 1e-3, 0.05 } do
				for _, rank in { 1e3, 1e6, 1e9 } do
					for _, chance in { 1, 10, 100 } do
						expect(Run.ease(normal, rank, chance) <= most + 1e-12).toBe(true)
					end
				end
			end
			expect(math.abs(Run.ease(1e-3, 1e9, 1) - most) < 1e-12).toBe(true)
			-- a strong enough hammer still drives a nail by its own power
			expect(Run.ease(0.5, 1e9, 1)).toBe(0.5)
		end)

		it("eases in smoothly below its own rarity, never harder than before", function()
			local normal = 0.002
			local last = normal
			for k = 0, 40 do
				local chance = 1000 / 10 ^ (k / 20) -- from its own rarity down two decades
				local depth = Run.ease(normal, 1000, chance)
				expect(depth >= last - 1e-12).toBe(true)
				expect(depth >= normal).toBe(true)
				last = depth
			end
			expect(math.abs(Run.ease(normal, 1000, 999.999) - normal) < 1e-4).toBe(true)
		end)

		it("on a deep nail: commoner materials come easy, rarer ones as before", function()
			local s = fresh(stats)
			s.level = 12
			for _, common in
				{ materialOf(1, 11), materialOf(hammer.chance / 100, hammer.chance / 10) }
			do
				-- a decade or more commoner
				s.material = common.id
				local left = Run.strikesLeft(s, stats, s.swayStart)
				expect(left >= Config.EASE_MIN_STRIKES and left <= Config.EASE_STRIKES).toBe(true)
			end
			local rare = materialOf(hammer.chance, hammer.chance * 100)
			s.material = rare.id
			local plain = table.clone(stats)
			plain.rank = 1
			expect(Run.strikesLeft(s, stats, s.swayStart)).toBe(
				Run.strikesLeft(s, plain, s.swayStart)
			)
			expect(Run.strikesLeft(s, stats, s.swayStart)).toBeGreaterThan(Config.EASE_STRIKES * 10)
		end)

		it("still takes several hits on the commonest nail, whatever the hammer", function()
			local s = fresh(stats)
			s.level = 12
			s.material = materialOf(1, 11).id
			local legend = table.clone(stats)
			legend.rank = 1e9
			expect(Run.strikesLeft(s, legend, s.swayStart)).toBe(Config.EASE_MIN_STRIKES)
		end)

		it("doesn't let easy nails make the next ones harder", function()
			local s = fresh(stats)
			s.level, s.eased = 9, 6
			expect(Run.hardLevel(s)).toBe(3)
			expect(Run.nail(s).hardness).toBe(Materials.nail(3, s.material).hardness)
		end)

		it("climbs through commoner materials as fast as ever, up to its knee", function()
			local s = fresh(stats)
			expect(Run.luck(s, stats, NOW)).toBe(1)
			local knee = Run.luckKnee(hammer.chance)
			expect(knee < hammer.chance / 10).toBe(true)
			for n = 1, Config.LUCK_REACH_BREAKS do
				s.nailsDriven = n
				local fast = (Config.LUCK_REACH * hammer.chance) ^ (n / Config.LUCK_REACH_BREAKS)
				expect(Run.luck(s, stats, NOW) >= math.min(knee, fast) - 1e-6).toBe(true)
			end
			-- the starter has no rarity to reach for
			expect(Run.luck(s, starter, NOW)).toBeNear(1 + s.nailsDriven * Config.LUCK_PER_BREAK)
		end)

		-- materials broken, on average, before the first one rarer than it
		local function wait(template): number
			local st = Training.statsWithPower(template, template.stats.power)
			local s = fresh(st)
			local above = math.huge
			for _, material in Materials.playable() do
				if material.chance > template.chance then
					above = material.chance
					break
				end
			end
			local alive, total = 1, 0
			for n = 0, 20000 do
				s.nailsDriven = n
				total += alive
				alive *= 1 - math.min(1, Run.luck(s, st, NOW) / above)
				if alive < 1e-6 then
					break
				end
			end
			return total
		end

		it("takes quite a few materials to find one rarer than itself", function()
			expect(wait(hammerOf(80, 130))).toBeGreaterThan(9)
			expect(wait(hammerOf(1000, 3000))).toBeGreaterThan(20)
			expect(wait(hammerOf(10000, 30000))).toBeGreaterThan(40)
			expect(wait(hammerOf(100000, 300000))).toBeGreaterThan(65)
		end)

		it("takes longer the rarer the hammer", function()
			local last = 0
			for _, band in { { 80, 130 }, { 1000, 3000 }, { 10000, 30000 }, { 100000, 300000 } } do
				local w = wait(hammerOf(band[1], band[2]))
				expect(w).toBeGreaterThan(last)
				last = w
			end
		end)

		it("never climbs slower than a plain hammer", function()
			for _, template in Config.HAMMERS do
				local st = Training.statsWithPower(template, template.stats.power)
				local s = fresh(st)
				for _, n in { 0, 1, 5, 20, 100, 1000 } do
					s.nailsDriven = n
					expect(Run.luck(s, st, NOW) >= 1 + n * Config.LUCK_PER_BREAK - 1e-9).toBe(true)
				end
			end
		end)
	end)
end
