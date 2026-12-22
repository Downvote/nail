return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local Config = T.requireSrc("shared/Config")
	local Run = T.requireSrc("shared/Logic/Run")
	local Materials = T.requireSrc("shared/Logic/Materials")
	local Stats = T.requireSrc("shared/Logic/Stats")
	local Build = T.requireSrc("shared/Logic/Build")
	local Parts = T.requireSrc("shared/Logic/Parts")

	local NOW = 1000
	local SEED = 12345
	-- a hammer with `power` more than its own (what training used to add)
	local function statsFor(templateId: string, power: number?)
		local template = Config.HAMMER_BY_ID[templateId]
		return Stats.withPower(template, template.stats.power + (power or 0))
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
		it("rejects strikes before the sway, replays and a held bench; no cooldown", function()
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
			Run.pause(s, t + 0.5)
			local held, because = Run.canStrike(s, t + 1)
			expect(held).toBe(false)
			expect(because).toBe("paused")
		end)
	end)

	describe("strike", function()
		it("scores a centred hit as Perfect with base depth and no bend", function()
			local s = fresh()
			local outcome = Run.strike(s, firstCenterTime(s), starter)
			expect(outcome.quality).toBe("Perfect")
			local nail = Run.nail(s)
			expect(outcome.depthGained).toBeNear(
				Config.BASE_DEPTH / nail.hardness * Config.DEPTH_PER_GAP ^ Run.past(starter, nail)
			)
			expect(s.bend).toBe(0)
		end)

		it("bends the head toward the side that was struck, back when struck opposite", function()
			local s = fresh()
			local t = s.swayStart + s.swayPeriod * 0.29 -- right of centre
			local outcome = Run.strike(s, t, starter)
			expect(outcome.quality ~= "Perfect").toBe(true)
			expect(s.bend).toBeGreaterThan(0)
		end)

		it("snaps the nail on repeated glancing blows, and it's lost", function()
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
			expect(#last.found).toBe(0)
			expect(last.nailCompleted).toBe(false)
		end)

		it("a lost nail gives nothing; the next one comes after a breather", function()
			local s = fresh()
			local queued = s.upcoming[1]
			s.nailOffs = Config.OFF_SNAP - 1
			local t = s.swayStart
			local outcome
			for _ = 1, 20 do
				outcome, t = (function()
					local _, good, contact = Run.windows(starter, Run.nail(s))
					local at = nextAlignedTime(s, t + GAP, function()
						return Run.headOffset(s.depth, s.bend) + (good + contact) / 2
					end)
					return Run.strike(s, at, starter), at
				end)()
				if outcome.snapped then
					break
				end
			end
			expect(outcome.snapped).toBe(true)
			expect(s.active).toBe(true)
			expect(s.lost).toBe(1)
			expect(s.level).toBe(2)
			expect(s.nailsDriven).toBe(0)
			expect(s.material).toBe(queued)
			expect(#s.upcoming).toBe(Config.MATERIAL_QUEUE)
			expect(s.depth).toBe(0)
			expect(s.bend).toBe(0)
			expect(s.nailOffs).toBe(0)
			expect(s.comboCount).toBe(0)
			expect(Run.comboFillAt(s, t)).toBe(0)
			expect(s.swayStart >= t + Config.SNAP_BREATHER).toBe(true)
			expect((Run.canStrike(s, s.swayStart + 0.01))).toBe(true)
		end)

		-- Glance off alternate sides of the head, so the nail stays nearly straight.
		local function glance(state, t: number, side: number, stats: any?)
			local _, good, contact = Run.windows(stats or starter, Run.nail(state))
			local off = (good + contact) / 2
			local at = nextAlignedTime(state, t + GAP, function()
				return Run.headOffset(state.depth, state.bend) + side * off
			end)
			return Run.strike(state, at, stats or starter), at
		end

		it("snaps the nail on its third off-centre hit, however straight it stands", function()
			local s = fresh()
			local t = s.swayStart
			local outcome
			for n = 1, Config.OFF_SNAP do
				outcome, t = glance(s, t, if n % 2 == 1 then 1 else -1)
				expect(outcome.quality).toBe("Off")
				expect(outcome.offs).toBe(n)
				expect(math.abs(s.bend) < 1).toBe(true)
				expect(outcome.snapped).toBe(n == Config.OFF_SNAP)
			end
			expect(s.lost).toBe(1)
			expect(outcome.depthGained).toBe(0)
		end)

		it("counts only off-centre hits, and each nail's afresh", function()
			local s = fresh()
			local t = firstCenterTime(s)
			local outcome = Run.strike(s, t, starter)
			expect(outcome.quality).toBe("Perfect")
			expect(outcome.offs).toBe(0)
			outcome, t = glance(s, t, 1)
			expect(s.nailOffs).toBe(1)
			-- the next nail starts with none
			s.depth = 0.999
			local driven = false
			for _ = 1, 50 do
				outcome = Run.strike(s, botStrikeTime(s), starter)
				if outcome.nailCompleted then
					driven = true
					break
				end
			end
			expect(driven).toBe(true)
			expect(s.nailOffs).toBe(0)
		end)

		it("the last off-centre hit snaps the nail, with nothing to save it", function()
			local s = fresh()
			s.nailOffs = Config.OFF_SNAP - 1
			local outcome = glance(s, s.swayStart, 1)
			expect(outcome.quality).toBe("Off")
			expect(outcome.snapped).toBe(true)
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
		it("has no timer: the bar holds until a miss empties it", function()
			local s = fresh()
			local t = firstCenterTime(s)
			Run.strike(s, t, starter)
			local fill, count = s.comboFill, s.comboCount
			expect(fill).toBeGreaterThan(0)
			expect(Run.comboFillAt(s, t + 3600)).toBe(fill)
			expect(Run.comboCountAt(s, t + 3600)).toBe(count)
			local miss = Run.strike(s, t + 3600 + s.swayPeriod * 0.25, starter)
			expect(miss.quality).toBe("Miss")
			expect(Run.comboFillAt(s, t + 3601)).toBe(0)
			expect(Run.comboCountAt(s, t + 3601)).toBe(0)
		end)

		it("combo gain fills the bar faster", function()
			local fast = statsFor("titanobsidian")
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

		it(
			"sways at the same base speed over every material, whatever its rarity against the hammer's",
			function()
				local function period(id: string, rank: number, streak: number?)
					local stats = table.clone(starter)
					stats.rank = rank
					local s = fresh(stats)
					s.material = id
					s.comboCount = streak or 0
					Run.retimeSway(s, NOW, 0)
					return s.swayPeriod
				end
				local base = Config.NAIL.swayPeriod
				local seen = {}
				for _, material in Materials.list() do
					if not material.boss then
						seen[Materials.rarity(material).id] = true
						for _, rank in { 1, 50, 1e3, 1e7 } do
							expect(period(material.id, rank)).toBeNear(base)
						end
					end
				end
				for _, tier in { "Common", "Uncommon", "Rare", "Epic", "Legendary", "Mythic" } do
					assert(seen[tier], `no {tier} material`)
				end
				-- only the combo speeds it up
				expect(period("gold", 1, 5)).toBeNear(base / Run.swaySpeed(5))
			end
		)

		it("slows back to the base speed after a miss", function()
			local stats = table.clone(starter)
			stats.rank = 1
			local s = fresh(stats)
			s.material = "gold"
			s.comboCount, s.comboFill = 5, 0.5
			Run.retimeSway(s, s.swayStart, 0)
			local base = Config.NAIL.swayPeriod
			expect(Run.swayBase(s)).toBeNear(base)
			expect(s.swayPeriod).toBeNear(base / Run.swaySpeed(5))
			-- still fast an hour later: nothing runs dry by itself
			local later = s.swayStart + 3600
			local a, b = Run.swayPhase(s, later), Run.swayPhase(s, later + 1)
			expect(b - a).toBeNear(Run.swaySpeed(5) / base)
			local t = s.swayStart + s.swayPeriod * 2.5 -- far right: a miss
			expect(Run.strike(s, t, stats).quality).toBe("Miss")
			expect(s.swayPeriod).toBeNear(base)
		end)

		it("keeps a boss's own timing", function()
			for _, material in Materials.list() do
				if material.boss then
					local s = fresh()
					s.material = material.id
					expect(Run.swayBase(s)).toBe(Config.NAIL.swayPeriod)
				end
			end
		end)

		it("no hammer sways faster by a stat of its own", function()
			local strong = statsFor("titanobsidian")
			local plain = table.clone(starter)
			plain.rank = strong.rank
			local slow, fast = fresh(plain), fresh(strong)
			fast.boss = nil
			fast.material = slow.material
			Run.retimeSway(slow, NOW, 0)
			Run.retimeSway(fast, NOW, 0)
			expect(fast.swayPeriod).toBe(slow.swayPeriod)
		end)
	end)

	describe("levels and materials", function()
		it(
			"the nail's difficulty comes from its material, never from how far into the run",
			function()
				local s = fresh()
				local first = Run.nail(s)
				s.level, s.nailsDriven = 40, 39
				local later = Run.nail(s)
				expect(later.hardness).toBe(first.hardness)
				expect(later.swayPeriod).toBe(first.swayPeriod)
				expect(later.windowMult).toBe(first.windowMult)
				expect(later.bendFactor).toBe(first.bendFactor)
				s.material = "gold"
				expect(Run.nail(s).hardness).toBeGreaterThan(first.hardness)
			end
		)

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
			expect(s.level).toBe(2)
			expect(s.lost).toBe(0)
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

		it("the luck is the hammer's own, the same however many nails are broken", function()
			local s = fresh()
			expect(Run.luck(s, starter, NOW)).toBe(1)
			s.nailsDriven, s.level = 500, 501
			expect(Run.luck(s, starter, NOW)).toBe(1)
			local lucky = statsFor("nebula")
			expect(Run.luck(s, lucky, NOW)).toBeNear(lucky.luck)
			s.nailsDriven, s.level = 0, 1
			expect(Run.luck(s, lucky, NOW)).toBeNear(lucky.luck)
			expect(lucky.luck).toBeGreaterThan(10)
		end)

		it("the breather is the same for every material; a boss takes its entrance", function()
			local common = Run.breather(Materials.get("balsa"))
			local mythic = Run.breather(Materials.get("soulsteel"))
			expect(common).toBe(Config.NAIL_TRANSITION)
			expect(mythic).toBe(Config.NAIL_TRANSITION)
			expect(Run.breather(Materials.get("dragonscale"))).toBe(Config.BOSS_INTRO)
		end)
	end)

	describe("one nail per strike", function()
		-- huge power and no rarity: nothing is commoner than it, so nothing caps a blow
		local strong = table.clone(statsFor("titanobsidian", 1e6))
		strong.rank = 1
		-- strong enough for one blow to drive any nail, however far past it
		strong.strike *= 1e4
		-- and an Anvil, so nothing caps a blow at half a nail
		strong.oneBlow = true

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

	describe("material queue", function()
		local strong = table.clone(statsFor("titanobsidian", 1e6))
		strong.rank = 1
		strong.strike *= 1e4 -- one blow drives any nail
		strong.oneBlow = true -- with the Anvil

		it("keeps MATERIAL_QUEUE materials rolled ahead of the one on the bench", function()
			local s = Run.new(NOW, starter, 77)
			expect(#s.upcoming).toBe(Config.MATERIAL_QUEUE)
			for _, id in s.upcoming do
				expect(Materials.exists(id)).toBe(true)
			end
		end)

		it("rolls each one from its own level's draw", function()
			local s = Run.new(NOW, starter, 77)
			for i, id in s.upcoming do
				local later = Run.clone(s)
				later.level += i
				later.nailsDriven += i
				expect(id).toBe(Run.rollMaterial(later, starter, NOW))
			end
		end)

		it(
			"puts the queue's first on the bench when a nail is driven, and rolls one more",
			function()
				local s = Run.new(NOW, strong, 77)
				s.boss = nil
				for _ = 1, 3 do
					local before = table.clone(s.upcoming)
					local outcome = Run.strike(s, firstCenterTime(s), strong)
					expect(outcome.nailCompleted).toBe(true)
					expect(s.material).toBe(before[1])
					expect(#s.upcoming).toBe(Config.MATERIAL_QUEUE)
					for i = 1, Config.MATERIAL_QUEUE - 1 do
						expect(s.upcoming[i]).toBe(before[i + 1])
					end
				end
			end
		)

		it("gives a clone its own queue", function()
			local s = Run.new(NOW, starter, 77)
			local copy = Run.clone(s)
			table.remove(copy.upcoming, 1)
			expect(#s.upcoming).toBe(Config.MATERIAL_QUEUE)
		end)
	end)

	describe("no abilities", function()
		it("a strike lands once, sets nothing off and saves nothing", function()
			local stats = statsFor("void")
			local s = fresh(stats)
			s.comboCount, s.comboFill = 29, 0.9
			local outcome = Run.strike(s, firstCenterTime(s), stats) :: any
			expect(outcome.doubleTap).toBe(nil)
			expect(outcome.frenzy).toBe(nil)
			expect(outcome.revived).toBe(nil)
			expect(s.comboCount).toBe(30)
			local state = s :: any
			expect(state.revives).toBe(nil)
			expect(state.frenzyUntil).toBe(nil)
			expect(state.doubleTapAt).toBe(nil)
		end)

		it("nothing adds luck: Perfects, combos and misses leave it as the hammer's", function()
			local stats = statsFor("aether")
			local s = fresh(stats)
			s.comboCount, s.comboFill = 1, 0.1
			for _ = 1, 50 do
				Run.strike(s, Run.nextCentre(s, s.lastStrike + GAP) :: number, stats)
				expect(Run.luck(s, stats, s.lastStrike)).toBe(math.max(1, stats.luck))
			end
		end)
	end)

	describe("auto", function()
		it("hammers the commonest AUTO_SHARE of what the hammer's luck finds", function()
			for _, id in { "rusty", "nebula", "aether", "celestial" } do
				local stats = statsFor(id)
				local cap = Run.autoCap(stats)
				local auto = 0
				for _, material in Materials.playable() do
					if material.chance <= cap.chance then
						auto += Materials.odds(material, stats.luck, stats.socket)
					end
				end
				expect(auto >= Config.AUTO_SHARE - 1e-9).toBe(true)
				-- and not much more: the cap is the last material it takes to get there
				-- (or the one whose odds start exactly at the share: a luck of 1,400
				-- puts the cut right at a 1 in 14,000 material's edge)
				expect(
					auto - Materials.odds(cap, stats.luck, stats.socket) < Config.AUTO_SHARE + 1e-9
				).toBe(true)
			end
			expect(Run.autoCap(statsFor("nebula")).chance).toBeGreaterThan(
				Run.autoCap(starter).chance
			)
		end)

		it("only on nails no rarer than its cap", function()
			local s = fresh()
			local cap = Run.autoCap(starter)
			s.material = cap.id
			expect(Run.canAuto(s, starter)).toBe(true)
			for _, material in Materials.playable() do
				if material.chance > cap.chance then
					s.material = material.id
					break
				end
			end
			expect(Run.canAuto(s, starter)).toBe(false)
		end)

		it("lands right over the head: a Perfect", function()
			local s = fresh()
			local t = s.swayStart
			for _ = 1, 6 do
				t = Run.nextCentre(s, math.max(t, s.lastStrike) + GAP) :: number
				local outcome = Run.strike(s, t, starter, true)
				expect(outcome.quality).toBe("Perfect")
				if outcome.nailCompleted then
					break
				end
			end
			expect(Run.nextCentre(s, t) :: number).toBeGreaterThan(t)
			Run.pause(s, t + 0.01)
			expect(Run.nextCentre(s, t + 0.02)).toBe(nil)
		end)

		it("leaves the combo just as it was, and drives the nail", function()
			local stats = statsFor("aether")
			local s = fresh(stats)
			s.comboCount, s.comboFill = 3, 0.4
			Run.retimeSway(s, s.swayStart, 0)
			local period = s.swayPeriod
			local t = Run.nextCentre(s, s.swayStart) :: number
			local outcome = Run.strike(s, t, stats, true)
			expect(outcome.quality).toBe("Perfect")
			expect(outcome.depthGained).toBeGreaterThan(0)
			expect(s.comboCount).toBe(3)
			expect(s.comboFill).toBe(0.4)
			expect(s.swayPeriod).toBeNear(period)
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
		local function strikesToDrive(stats, materialId: string, level: number?): number
			local s = fresh(stats)
			s.material = materialId
			s.level = level or 1
			local start = s.nailsDriven
			Run.retimeSway(s, s.swayStart, 0)
			local strikes = 0
			while s.nailsDriven == start and strikes < 5000 do
				local outcome = Run.strike(s, botStrikeTime(s), stats)
				assert(outcome.quality == "Perfect", "bot should always hit perfect")
				strikes += 1
			end
			return strikes
		end

		it("the first nail takes a handful of perfect strikes with the starter hammer", function()
			local n = strikesToDrive(starter, "balsa")
			expect(n).toBeGreaterThan(4)
			expect(n).toBeLessThan(13)
		end)

		it("a nail takes as many strikes after many nails as on the first", function()
			for _, id in { "balsa", "steel", "gold", "topaz" } do
				expect(strikesToDrive(starter, id, 60)).toBe(strikesToDrive(starter, id, 1))
			end
		end)

		it("rarer materials always take at least as many strikes", function()
			local previous = 0
			local report = {}
			for _, id in
				{ "balsa", "steel", "adamantite", "quartz", "gold", "fossil", "sapphire", "topaz" }
			do
				local n = strikesToDrive(starter, id)
				table.insert(report, `{id}={n}`)
				expect(n >= previous).toBe(true)
				previous = n
			end
			print("    starter, perfect strikes per material: " .. table.concat(report, " "))
		end)

		it(
			"a fresh hammer takes about as many strikes on its own material, whatever its rarity",
			function()
				local counts = {}
				for _, template in Config.HAMMERS do
					local own = Materials.get(template.id)
					if not own.boss and template.chance >= 10 and #counts < 400 then
						local stats = Stats.withPower(template, template.stats.power)
						table.insert(counts, strikesToDrive(stats, template.id))
					end
				end
				table.sort(counts)
				expect(counts[#counts] - counts[1] <= 3).toBe(true)
				print(
					`    a fresh hammer on its own material: {counts[1]} to {counts[#counts]} strikes`
				)
			end
		)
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
		local stats = Stats.withPower(hammer, hammer.stats.power)

		it("knows its own rarity", function()
			expect(stats.rank).toBe(hammer.chance)
			expect(starter.rank).toBe(1)
		end)

		it("leaves nails as rare as its power, or rarer, exactly as hard", function()
			for _, normal in { 0.001, 0.01, 0.2 } do
				expect(Run.ease(normal, 0.08, 1000, 1000)).toBe(normal)
				expect(Run.ease(normal, 0.08, 1000, 1e5)).toBe(normal)
				expect(Run.ease(normal, 0.08, 1, 1)).toBe(normal)
			end
		end)

		it(
			"drives a commoner nail deeper the commoner it is, in one hit from ONE_HIT_DECADES",
			function()
				local D = Config.ONE_HIT_DECADES
				for _, own in { 0.02, 0.08, 0.3 } do
					for _, rank in { 1e3, 1e6, 1e9 } do
						-- just commoner than the power: as its own rarity
						expect(Run.ease(0, own, rank, rank * 0.9999)).toBeNear(own, 1e-3)
						-- the hits fall evenly in log terms
						local half = Run.ease(0, own, rank, rank / 10 ^ (D / 2))
						expect(half).toBeNear(math.sqrt(own), 1e-9)
						local last = 0
						for _, commoner in { 0.1, 0.4, 0.8, 1.2, D - 0.01 } do
							local depth = Run.ease(0, own, rank, rank / 10 ^ commoner)
							expect(depth > last).toBe(true)
							expect(depth < 1).toBe(true)
							last = depth
						end
						-- one hit at ONE_HIT_DECADES commoner and beyond
						expect(Run.ease(0, own, rank, rank / 10 ^ D)).toBe(1)
						expect(Run.ease(0, own, rank, 1)).toBe(1)
					end
				end
				-- never shallower than its strength alone drives it
				expect(Run.ease(0.5, 0.01, 1e6, 1e5)).toBe(0.5)
				-- a power so strong it drives its own rarity in one hit drives
				-- every commoner nail in one too
				expect(Run.ease(0, 2, 1e6, 1e5)).toBe(1)
			end
		)

		it("drives commoner nails in fewer hits than its own, rarer ones in more", function()
			local s = fresh(stats)
			local function left(material)
				s.material = material.id
				return Run.strikesLeft(s, stats, s.swayStart)
			end
			local own = left(Materials.get(hammer.id))
			local commoner = left(materialOf(hammer.chance / 100, hammer.chance / 10))
			local rarer = left(materialOf(hammer.chance * 10, hammer.chance * 100))
			expect(commoner < own).toBe(true)
			expect(rarer > own).toBe(true)
			-- and a hammer of no rarity takes more still on the same nail
			local plain = table.clone(stats)
			plain.rank = 1
			s.material = materialOf(hammer.chance * 10, hammer.chance * 100).id
			expect(Run.strikesLeft(s, plain, s.swayStart) > Run.strikesLeft(s, stats, s.swayStart)).toBe(
				true
			)
		end)

		it("takes more hits past its own rarity, the further past the more", function()
			-- the same strike with its power as rare as the nail: no gap to
			-- pay for, and nothing commoner to ease
			local function level(chance: number)
				local with = table.clone(stats)
				with.rank = chance
				return with
			end
			local s = fresh(stats)
			local function hits(material, with)
				s.material = material.id
				return Run.strikesLeft(s, with, s.swayStart)
			end
			local own = Materials.get(hammer.id)
			expect(hits(own, stats)).toBe(hits(own, level(own.chance)))
			local last = 1
			for _, material in
				{
					materialOf(hammer.chance * 3, hammer.chance * 10),
					materialOf(hammer.chance * 10, hammer.chance * 100),
					materialOf(hammer.chance * 100, hammer.chance * 1000),
				}
			do
				local gap = math.log10(material.chance / hammer.chance)
				local nail = Materials.nail(material.id)
				expect(Run.gap(stats, nail)).toBeNear(gap)
				expect(Run.past(stats, nail)).toBeNear(gap * gap / (gap + Config.GAP_EASE))
				local past = Config.DEPTH_PER_GAP ^ Run.past(stats, nail)
				local mine, easy = hits(material, stats), hits(material, level(material.chance))
				-- strikesLeft rounds up, so within a hit of the exact share
				expect(mine >= (easy - 1) / past).toBe(true)
				expect(mine <= math.ceil(easy / past)).toBe(true)
				expect(mine / easy > last).toBe(true)
				last = mine / easy
			end
			-- it eases in: half a decade past costs under a fifth more hits,
			-- a decade under twice as many, three decades still over five times
			local function cost(gap: number): number
				return 1 / Config.DEPTH_PER_GAP ^ (gap * gap / (gap + Config.GAP_EASE))
			end
			expect(cost(0.5) < 1.2).toBe(true)
			expect(cost(1) < 2).toBe(true)
			expect(cost(3) > 5).toBe(true)
		end)

		it("bends further on a glancing hit past its own rarity", function()
			local above = table.clone(stats)
			above.rank = 1e12
			local material = materialOf(hammer.chance * 10, hammer.chance * 100)
			local nail = Materials.nail(material.id)
			local function bend(with)
				local s = fresh(with)
				s.material = material.id
				local _, _, contact = Run.windows(with, nail)
				local off = contact * 0.9
				local at = nextAlignedTime(s, s.swayStart + GAP, function()
					return Run.headOffset(s.depth, s.bend) + off
				end)
				local outcome = Run.strike(s, at, with)
				local perfect = Run.windows(with, nail)
				return outcome.bendDelta / (off - perfect)
			end
			local past = Run.past(stats, nail)
			expect(bend(stats) / bend(above)).toBeNear(Config.BEND_PER_GAP ^ past, 1e-3)
			expect(bend(stats) > bend(above)).toBe(true)
		end)

		it("has a tighter timing window on rarer materials", function()
			local function perfect(material)
				return (Run.windows(stats, Materials.nail(material.id)))
			end
			local own = Materials.get(hammer.id)
			local commoner = materialOf(hammer.chance / 100, hammer.chance / 10)
			expect(perfect(commoner) > perfect(own)).toBe(true)
			for _, material in Materials.list() do
				local expected = if material.boss
					then Config.NAIL.windowMult
					else Config.NAIL.windowMult * Config.WINDOW_PER_DECADE ^ math.log10(
						math.max(material.chance, 1)
					)
				expect(Materials.nail(material.id).windowMult).toBeNear(expected)
			end
		end)

		it("is tighter still past its handle's rarity, the further past the tighter", function()
			local above = table.clone(stats)
			above.handleRank = 1e12 -- rarer than every material
			local function ratio(material)
				local nail = Materials.nail(material.id)
				return Run.windowMult(stats, nail) / Run.windowMult(above, nail)
			end
			local ten = materialOf(hammer.chance * 10, hammer.chance * 100)
			local hundred = materialOf(hammer.chance * 100, hammer.chance * 1000)
			expect(ratio(Materials.get(hammer.id))).toBeNear(1)
			expect(ratio(ten)).toBeNear(
				Config.WINDOW_PER_GAP ^ Run.handlePast(stats, Materials.nail(ten.id))
			)
			expect(ratio(hundred)).toBeNear(
				Config.WINDOW_PER_GAP ^ Run.handlePast(stats, Materials.nail(hundred.id))
			)
			expect(ratio(hundred) < ratio(ten)).toBe(true)
			expect(ratio(ten) < 1).toBe(true)
			-- the starter on a one-in-tens-of-thousands nail is down at the floor
			local far = Materials.nail(materialOf(1e4, 1e5).id)
			expect(Run.windowMult(starter, far)).toBe(Config.WINDOW_MIN)
		end)

		it("leaves commoner nails only their material's tightening", function()
			for _, material in Materials.list() do
				if material.chance <= hammer.chance and not material.boss then
					local nail = Materials.nail(material.id)
					expect(Run.windowMult(stats, nail)).toBe(nail.windowMult)
				end
			end
		end)

		it("narrows the windows on nails rarer than its handle, whatever its head", function()
			local strong = table.clone(stats)
			strong.rank = 1e12 -- a head rarer than every material
			strong.handleRank = 1e12
			local weak = table.clone(strong)
			weak.handleRank = 1 -- the commonest handle
			local far = Materials.nail(materialOf(1e4, 1e5).id)
			expect(Run.windowMult(strong, far)).toBe(far.windowMult)
			expect(Run.windowMult(weak, far)).toBe(Config.WINDOW_MIN)
			-- a handle two decades under the nail: x0.44
			local mid = table.clone(strong)
			mid.handleRank = far.material.chance / 100
			expect(Run.handleGap(mid, far)).toBeNear(2)
			expect(Run.handlePast(mid, far)).toBeNear(4 / (2 + Config.GAP_EASE))
			expect(Run.windowMult(mid, far) / Run.windowMult(strong, far)).toBeNear(
				Config.WINDOW_PER_GAP ^ Run.handlePast(mid, far)
			)
			-- the head's rarity no longer touches them
			expect(Run.past(weak, far)).toBe(0)
		end)

		it(
			"leaves the windows to a handle as rare as the nail, or rarer, whatever its head",
			function()
				local commonHead = table.clone(stats)
				commonHead.rank = 1
				commonHead.handleRank = 1e12
				local rareHead = table.clone(commonHead)
				rareHead.rank = 1e12
				for _, material in Materials.list() do
					local nail = Materials.nail(material.id)
					expect(Run.windowMult(commonHead, nail)).toBe(nail.windowMult)
					expect((Run.windows(commonHead, nail))).toBe((Run.windows(rareHead, nail)))
				end
				-- but the head still sets the depth and the bend
				local rare = Materials.nail(materialOf(1e4, 1e5).id)
				expect(Run.handlePast(commonHead, rare)).toBe(0)
				expect(Run.past(commonHead, rare)).toBeGreaterThan(2)
			end
		)

		it("makes a rare nail a challenge for a common handle, however rare the head", function()
			-- the rarest power head; a nail of one in millions; a common handle
			-- and a control handle at least as rare as the nail
			local head, nailMaterial, rareHandle
			for _, material in Materials.list() do
				if not material.boss then
					if
						material.specialty == "power"
						and (not head or material.chance > head.chance)
					then
						head = material
					end
					if not nailMaterial and material.chance >= 1e6 and material.chance < 1e7 then
						nailMaterial = material
					end
				end
			end
			assert(head and nailMaterial, "no rare power head or one-in-millions material")
			for _, material in Materials.list() do
				if
					not material.boss
					and material.specialty == "control"
					and material.chance >= nailMaterial.chance
				then
					rareHandle = material
					break
				end
			end
			assert(rareHandle, "no control material as rare as the nail")
			local function perfect(handle: string): number
				local built = Stats.forTemplate(Build.template({
					head = head.id,
					handle = handle,
					socket = Config.STARTER_BUILD.socket,
				}))
				return (Run.windows(built, Materials.nail(nailMaterial.id)))
			end
			local common = perfect(Config.STARTER_BUILD.handle)
			local matched = perfect(rareHandle.id)
			expect(common < matched * 0.3).toBe(true)
			-- and even the matched handle is tighter than the starter on a common nail
			local starterBuild = Stats.forTemplate(Build.template(Config.STARTER_BUILD))
			local easy = (Run.windows(starterBuild, Materials.nail(materialOf(1, 11).id)))
			expect(matched).toBeLessThan(easy)
		end)

		it("never lets a handle as rare as its nail undo the nail's tightening", function()
			for _, material in Materials.list() do
				if
					material.specialty == "control"
					and material.chance >= 1000
					and not material.boss
				then
					local nail = Materials.nail(material.id)
					expect(Parts.control(material.id) * nail.windowMult).toBeLessThan(0.9)
				end
			end
		end)

		it("breaks a nail ONE_HIT_DECADES commoner than its power in one perfect hit", function()
			-- with the Anvil (Config.HALF_BLOW caps a blow without it)
			local anvil = table.clone(stats)
			anvil.oneBlow = true
			local s = fresh(anvil)
			local function left(material)
				s.material = material.id
				return Run.strikesLeft(s, anvil, s.swayStart)
			end
			-- without it the same nail takes two
			do
				local half = table.clone(stats)
				half.oneBlow = false
				local bare = fresh(half)
				bare.material = materialOf(1, 11).id
				expect(Run.strikesLeft(bare, half, bare.swayStart)).toBe(2)
			end
			local D = Config.ONE_HIT_DECADES
			local rank = stats.rank
			expect(left(materialOf(1, 11))).toBe(1)
			expect(left(materialOf(rank / 10 ^ (D + 0.5), rank / 10 ^ D))).toBe(1)
			-- a little commoner than the power still takes several
			expect(left(materialOf(rank / 10 ^ 0.3, rank)) >= 6).toBe(true)
			-- and the hits fall the commoner it gets
			local last = math.huge
			for _, commoner in { 0.25, 0.75, D } do
				local hits = left(materialOf(rank / 10 ^ (commoner + 0.25), rank / 10 ^ commoner))
				expect(hits <= last).toBe(true)
				last = hits
			end
			-- the starter hammer's power is too common for any of it
			local starterBuild = Stats.forTemplate(Build.template(Config.STARTER_BUILD))
			local t = fresh(starterBuild)
			local commonest = Materials.playable()[1]
			for _, material in Materials.playable() do
				if material.chance < commonest.chance then
					commonest = material
				end
			end
			t.material = commonest.id
			expect(Run.strikesLeft(t, starterBuild, t.swayStart) > 3).toBe(true)
		end)
	end)
end
