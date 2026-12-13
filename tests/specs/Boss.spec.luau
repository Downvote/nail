return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local Config = T.requireSrc("shared/Config")
	local Run = T.requireSrc("shared/Logic/Run")
	local Boss = T.requireSrc("shared/Logic/Boss")
	local Stats = T.requireSrc("shared/Logic/Stats")

	local NOW = 1000
	local GAP = Config.MIN_STRIKE_GAP
	local stats = Stats.withPower(Config.HAMMER_BY_ID.rusty, 400)

	local function fight(materialId: string, seed: number?)
		local s = Run.new(NOW, stats, seed or 7)
		Run.forceMaterial(s, NOW, materialId)
		return s
	end

	-- The first time after tMin the hammer is over nail i.
	local function alignOn(s, i: number, tMin: number): number
		local a = math.max(tMin, s.swayStart + 1e-6)
		local function f(t: number): number
			return Run.swayOffset(s, t) - Run.bossHead(s, i, t)
		end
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
		error("never over nail " .. i)
	end

	-- Strike the nail the fight wants, as soon as the hammer is over it.
	local function strikeWanted(s, t: number)
		local boss = s.boss
		local start = math.max(t, s.lastStrike + GAP, s.swayStart)
		if Boss.phaseKind(boss) == "pattern" then
			start = math.max(start, boss.showUntil)
		end
		if Boss.phaseKind(boss) == "rising" then
			local when = start + 0.001
			return when, Run.strike(s, when, stats)
		end
		local when = alignOn(s, Boss.wanted(boss), start)
		return when, Run.strike(s, when, stats)
	end

	describe("setting up", function()
		it("a boss material brings its boss, three nails tapped in, after its entrance", function()
			local s = fight("dragonscale")
			expect(s.boss ~= nil).toBe(true)
			expect(s.boss.id).toBe("dragon")
			expect(#s.boss.nails).toBe(3)
			expect(s.boss.nails[1].depth).toBe(Config.BOSS_START_DEPTH)
			expect(s.swayStart).toBeNear(NOW + Config.BOSS_INTRO)
		end)

		it("every boss has a material that names it, and phases", function()
			for _, def in Config.BOSSES do
				local material = Config.MATERIAL_BY_ID[def.material]
				expect(material ~= nil).toBe(true)
				expect(material.boss).toBe(def.id)
				expect(#def.phases > 0).toBe(true)
				expect(material.chance >= 1000000).toBe(true)
			end
		end)

		it("the same seed gives the same fight", function()
			local a, b = fight("dragonscale", 3), fight("dragonscale", 3)
			expect(a.boss.target).toBe(b.boss.target)
		end)
	end)

	describe("target (the dragon)", function()
		it("a hit on the glowing nail drives it and moves the glow", function()
			local s = fight("dragonscale")
			local target = s.boss.target
			local _, outcome = strikeWanted(s, NOW)
			expect(outcome.nail).toBe(target)
			expect(outcome.wrongNail).toBe(false)
			expect(s.boss.nails[target].depth).toBeGreaterThan(Config.BOSS_START_DEPTH)
			expect(s.boss.target ~= target).toBe(true)
		end)

		it("a hit on another nail bends it like an off-centre blow", function()
			local s = fight("dragonscale")
			local wrong = if s.boss.target == 1 then 3 else 1
			local t = alignOn(s, wrong, s.swayStart)
			local outcome = Run.strike(s, t, stats)
			expect(outcome.wrongNail).toBe(true)
			expect(outcome.quality).toBe("Off")
			expect(math.abs(s.boss.nails[wrong].bend)).toBeNear(Config.BOSS_WRONG_BEND)
			expect(s.boss.nails[wrong].depth).toBe(Config.BOSS_START_DEPTH)
		end)

		it(
			"is won when a nail goes home: the boss's material is found and the run goes on",
			function()
				local s = fight("dragonscale")
				local t, outcome = NOW, nil
				for _ = 1, 200 do
					t, outcome = strikeWanted(s, t)
					if outcome.bossWon then
						break
					end
				end
				expect(outcome.bossWon).toBe(true)
				expect(outcome.found[1]).toBe("dragonscale")
				expect(s.boss == nil or s.boss.id ~= "dragon" or s.level > 1).toBe(true)
				expect(s.active).toBe(true)
			end
		)

		it("is lost when a nail snaps from wrong hits", function()
			local s = fight("dragonscale")
			local t = s.swayStart
			local outcome
			for _ = 1, 10 do
				local wrong = if s.boss.target == 1 then 3 else 1
				t = alignOn(s, wrong, t + GAP)
				outcome = Run.strike(s, t, stats)
				if outcome.snapped then
					break
				end
			end
			expect(outcome.snapped).toBe(true)
			expect(#outcome.found).toBe(0)
			expect(s.lost).toBe(1)
			expect(s.level).toBe(2)
			expect(s.active).toBe(true)
		end)
	end)

	describe("rising (the golem)", function()
		it("pulls the nail up faster and faster; the hammer stays over it", function()
			local s = fight("golemstone")
			local boss = s.boss
			local start = s.swayStart
			local d1 = Boss.depthAt(boss, boss.target, start + 1)
			local d2 = Boss.depthAt(boss, boss.target, start + 2)
			local d3 = Boss.depthAt(boss, boss.target, start + 3)
			expect(d1).toBeLessThan(Config.BOSS_START_DEPTH)
			expect(d1 - d2).toBeLessThan(d2 - d3)
			expect(Run.swayOffset(s, start + 1)).toBeNear(Run.bossHead(s, boss.target, start + 1))
		end)

		it("taps drive it back in; fast tapping wins", function()
			local s = fight("golemstone")
			local t = s.swayStart
			local outcome
			for _ = 1, 400 do
				t += 0.12 -- about eight taps a second
				outcome = Run.expire(s, t, stats) or Run.strike(s, t, stats)
				if outcome.bossWon or outcome.snapped then
					break
				end
			end
			expect(outcome.bossWon).toBe(true)
		end)

		it("left alone, the nail comes out and is lost", function()
			local s = fight("golemstone")
			local out = Run.tearOutAt(s)
			expect(out).toBeGreaterThan(s.swayStart)
			expect(Run.expire(s, out - 0.05, stats)).toBe(nil)
			local outcome = Run.expire(s, out + 0.05, stats)
			expect(outcome.tornOut).toBe(true)
			expect(outcome.snapped).toBe(true)
			expect(s.lost).toBe(1)
			expect(s.active).toBe(true)
		end)

		it("a revive puts a torn-out nail back", function()
			local heartwood = Config.HAMMER_BY_ID.heartwood
			local lucky = Stats.withPower(heartwood, heartwood.stats.power + 400)
			local s = Run.new(NOW, lucky, 7)
			Run.forceMaterial(s, NOW, "golemstone")
			local outcome = Run.expire(s, Run.tearOutAt(s) + 0.05, lucky)
			expect(outcome.revived).toBe(true)
			expect(s.active).toBe(true)
		end)
	end)

	describe("pattern (the treant)", function()
		it("flashes a pattern first, taking no strikes while it shows", function()
			local s = fight("heartwood")
			local boss = s.boss
			expect(#boss.pattern).toBe(Config.BOSS_PATTERN_START)
			expect(Boss.flashAt(boss, boss.showFrom + 0.01)).toBe(boss.pattern[1])
			local ok, why = Run.canStrike(s, math.max(s.swayStart, boss.showUntil - 0.01))
			if s.swayStart < boss.showUntil then
				expect(ok).toBe(false)
				expect(why).toBe("watching")
			end
		end)

		it("hitting the pattern in order flashes a longer one", function()
			local s = fight("heartwood")
			local t = NOW
			local outcome
			for _ = 1, Config.BOSS_PATTERN_START do
				t, outcome = strikeWanted(s, t)
				expect(outcome.wrongNail).toBe(false)
			end
			expect(outcome.patternDone).toBe(true)
			expect(#s.boss.pattern).toBe(Config.BOSS_PATTERN_START + 1)
		end)

		it("a wrong nail bends and a new pattern flashes", function()
			local s = fight("heartwood")
			local boss = s.boss
			local wanted = Boss.wanted(boss)
			local wrong = if wanted == 1 then 3 else 1
			local t = alignOn(s, wrong, math.max(s.swayStart, boss.showUntil))
			local outcome = Run.strike(s, t, stats)
			expect(outcome.wrongNail).toBe(true)
			expect(boss.patternPos).toBe(0)
			expect(boss.showUntil).toBeGreaterThan(t)
		end)
	end)

	describe("phases (the titan)", function()
		it("moves on to its next phase when one is done", function()
			local s = fight("titanobsidian")
			expect(Boss.phaseKind(s.boss)).toBe("target")
			local t = NOW
			local changed = false
			for _ = 1, Config.BOSS_PHASE_GOAL.target do
				local outcome
				t, outcome = strikeWanted(s, t)
				if outcome.phaseChanged then
					changed = true
				end
				if outcome.bossWon then
					return
				end
			end
			expect(changed).toBe(true)
			expect(Boss.phaseKind(s.boss)).toBe("rising")
		end)
	end)
end
