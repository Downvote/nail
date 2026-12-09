return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local Config = T.requireSrc("shared/Config")
	local Run = T.requireSrc("shared/Logic/Run")
	local Hammers = T.requireSrc("shared/Logic/Hammers")
	local Materials = T.requireSrc("shared/Logic/Materials")

	local NOW = 1000
	local starter = Hammers.stats({ id = "h1", template = "rusty", mutations = {} })
	-- Bots wait at least this long between strikes (there's no cooldown).
	local GAP = Config.MIN_STRIKE_GAP

	-- Time (>= tMin) at which the hammer is exactly over the nail head. Found
	-- numerically, since the sway changes speed with the combo.
	local function nextAlignedTime(state, tMin: number): number
		local target = Run.headOffset(state.depth, state.bend)
		local function f(t: number): number
			return Run.swayOffset(state, t) - target
		end
		local a = math.max(tMin, state.swayStart + 1e-6)
		local fa = f(a)
		for _ = 1, 20000 do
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
		error("hammer never lines up with the nail")
	end

	-- When a perfect-play bot strikes next: as soon as the hammer lines up.
	local function botStrikeTime(state): number
		return nextAlignedTime(state, math.max(state.swayStart, state.lastStrike + GAP))
	end

	local function firstCenterTime(state): number
		return state.swayStart + state.swayPeriod / 4
	end

	describe("sway", function()
		it("holds at the far left until the sway starts", function()
			local s = Run.new(NOW)
			expect(Run.swayOffset(s, NOW)).toBe(-1)
			expect(Run.swayOffset(s, s.swayStart)).toBe(-1)
		end)

		it("crosses the centre a quarter period in and peaks right at half", function()
			local s = Run.new(NOW)
			expect(Run.swayOffset(s, s.swayStart + s.swayPeriod / 4)).toBeNear(0)
			expect(Run.swayOffset(s, s.swayStart + s.swayPeriod / 2)).toBeNear(1)
			expect(Run.swayOffset(s, s.swayStart + s.swayPeriod * 3 / 4)).toBeNear(0)
		end)
	end)

	describe("headOffset", function()
		it("is centred when straight", function()
			expect(Run.headOffset(0, 0)).toBe(0)
		end)
		it("follows the bend direction", function()
			expect(Run.headOffset(0, 0.5)).toBeGreaterThan(0)
			expect(Run.headOffset(0, -0.5)).toBeLessThan(0)
		end)
		it("shrinks as the nail goes in", function()
			expect(math.abs(Run.headOffset(0.8, 0.5))).toBeLessThan(
				math.abs(Run.headOffset(0.2, 0.5))
			)
		end)
	end)

	describe("canStrike", function()
		it("rejects strikes before the sway starts", function()
			local s = Run.new(NOW)
			local ok, reason = Run.canStrike(s, NOW + 0.1)
			expect(ok).toBe(false)
			expect(reason).toBe("notStarted")
		end)

		it("has no cooldown: the next strike can follow almost at once", function()
			local s = Run.new(NOW)
			local t = firstCenterTime(s)
			Run.strike(s, t, starter)
			expect((Run.canStrike(s, t + Config.MIN_STRIKE_GAP))).toBe(true)
			expect((Run.canStrike(s, t + 0.1))).toBe(true)
		end)

		it("won't take the same moment twice (replayed strikes)", function()
			local s = Run.new(NOW)
			local t = firstCenterTime(s)
			Run.strike(s, t, starter)
			local ok, reason = Run.canStrike(s, t)
			expect(ok).toBe(false)
			expect(reason).toBe("tooSoon")
			expect((Run.canStrike(s, t - 1))).toBe(false)
		end)

		it("rejects strikes once the run is over", function()
			local s = Run.new(NOW)
			s.active = false
			expect((Run.canStrike(s, firstCenterTime(s)))).toBe(false)
		end)
	end)

	describe("strike", function()
		it("scores a centred hit as Perfect with base depth and no bend", function()
			local s = Run.new(NOW)
			local outcome = Run.strike(s, firstCenterTime(s), starter)
			expect(outcome.quality).toBe("Perfect")
			expect(outcome.depthGained).toBeNear(Config.BASE_DEPTH / Materials.get(1).hardness)
			expect(s.bend).toBe(0)
			expect(s.comboFill).toBeNear(Config.COMBO_GAIN.Perfect)
			expect(s.comboCount).toBe(1)
			expect(outcome.coins).toBeGreaterThan(0)
		end)

		it("bends the head toward the side that was struck", function()
			local right = Run.new(NOW)
			-- 0.06 of a period after centre: hammer is right of the head
			local outcome =
				Run.strike(right, firstCenterTime(right) + right.swayPeriod * 0.035, starter)
			expect(outcome.offset).toBeGreaterThan(0)
			expect(outcome.quality == "Good" or outcome.quality == "Off").toBe(true)
			expect(right.bend).toBeGreaterThan(0)

			local left = Run.new(NOW)
			Run.strike(left, firstCenterTime(left) - left.swayPeriod * 0.035, starter)
			expect(left.bend).toBeLessThan(0)
		end)

		it("straightens when struck on the opposite side", function()
			local s = Run.new(NOW)
			s.bend = 0.5
			-- swing just left of the bent head
			local head = Run.headOffset(s.depth, s.bend)
			local perfect, good = Run.windows(starter, Materials.get(1))
			local target = head - (perfect + good) / 2
			local P = s.swayPeriod
			local t = s.swayStart + P * math.acos(-target) / (2 * math.pi)
			local outcome = Run.strike(s, t, starter)
			expect(outcome.quality).toBe("Good")
			expect(s.bend).toBeLessThan(0.5)
		end)

		it("perfect hits pull bend back toward zero", function()
			local s = Run.new(NOW)
			s.bend = -0.3
			local t = nextAlignedTime(s, s.swayStart)
			local outcome = Run.strike(s, t, starter)
			expect(outcome.quality).toBe("Perfect")
			expect(s.bend).toBeNear(-0.3 + Config.PERFECT_STRAIGHTEN)
		end)

		it("snaps the nail on repeated glancing blows and drives nothing", function()
			local s = Run.new(NOW)
			local t = s.swayStart
			local snapped = false
			for _ = 1, 20 do
				t = math.max(t + GAP, s.lastStrike + GAP)
				-- find a moment where the hammer sits just inside contact range, right side
				local head = Run.headOffset(s.depth, s.bend)
				local _, good, contact = Run.windows(starter, Materials.get(s.materialIndex))
				local target = math.clamp(head + (good + contact) / 2, -1, 1)
				local P = s.swayPeriod
				local frac = math.acos(-target) / (2 * math.pi)
				local k = math.ceil((t - s.swayStart) / P - frac)
				t = s.swayStart + (k + frac) * P
				local depthBefore = s.depth
				local outcome = Run.strike(s, t, starter)
				if outcome.snapped then
					snapped = true
					expect(outcome.depthGained).toBe(0)
					expect(s.depth).toBe(depthBefore)
					break
				end
			end
			expect(snapped).toBe(true)
			expect(s.active).toBe(false)
			expect(math.abs(s.bend)).toBe(1)
		end)

		it("a clean miss drives nothing, bends nothing and breaks the combo", function()
			local s = Run.new(NOW)
			-- far right extreme of the sway: well outside contact
			local t = s.swayStart + s.swayPeriod / 2
			s.comboFill, s.comboCount, s.comboTime = 0.5, 4, t
			local outcome = Run.strike(s, t, starter)
			expect(outcome.quality).toBe("Miss")
			expect(outcome.depthGained).toBe(0)
			expect(s.bend).toBe(0)
			expect(s.comboCount).toBe(0)
			expect(s.comboFill).toBe(0)
		end)

		it("a bigger hammer turns a Good into a Perfect", function()
			local material = Materials.get(1)
			local small = Run.windows(starter, material)
			local bigStats = table.clone(starter)
			bigStats.size = 1.6
			local big = Run.windows(bigStats, material)
			local distance = (small + big) / 2
			expect(Run.classify(distance, Run.windows(starter, material))).toBe("Good")
			expect(Run.classify(distance, Run.windows(bigStats, material))).toBe("Perfect")
		end)
	end)

	describe("combo", function()
		it("holds during the grace period, then drains to zero", function()
			local s = Run.new(NOW)
			s.comboFill, s.comboTime, s.comboCount = 0.6, 2000, 5
			expect(Run.comboFillAt(s, 2000 + Config.COMBO_GRACE)).toBe(0.6)
			expect(Run.comboFillAt(s, 2000 + Config.COMBO_GRACE + 1)).toBeNear(
				0.6 - Config.COMBO_DRAIN
			)
			expect(Run.comboFillAt(s, 2000 + 100)).toBe(0)
			expect(Run.comboCountAt(s, 2000 + 100)).toBe(0)
			expect(Run.comboCountAt(s, 2000)).toBe(5)
		end)

		it("makes consecutive perfect strikes stronger", function()
			local s = Run.new(NOW)
			local t1 = firstCenterTime(s)
			local first = Run.strike(s, t1, starter)
			local t2 = nextAlignedTime(s, t1 + GAP)
			local second = Run.strike(s, t2, starter)
			expect(second.quality).toBe("Perfect")
			expect(second.strength).toBeGreaterThan(first.strength)
			expect(second.depthGained).toBeGreaterThan(first.depthGained)
		end)

		it("a glancing hit still adds to the combo", function()
			local s = Run.new(NOW)
			local _, _, contact = Run.windows(starter, Materials.get(1))
			-- touches the head, outside every good window
			local t = s.swayStart + s.swayPeriod * math.acos(-contact * 0.9) / (2 * math.pi)
			s.comboFill, s.comboCount, s.comboTime = 0.5, 4, t
			local outcome = Run.strike(s, t, starter)
			expect(outcome.quality).toBe("Off")
			expect(outcome.snapped).toBe(false)
			expect(s.comboCount).toBe(5)
			expect(s.comboFill).toBeNear(0.5 + Config.COMBO_GAIN.Off)
			expect(s.swayPeriod).toBeNear(Materials.get(1).swayPeriod / Run.swaySpeed(5))
		end)

		it("any hit that isn't a miss keeps the combo; only a miss breaks it", function()
			for quality, gain in Config.COMBO_GAIN do
				if quality == "Miss" then
					expect(gain).toBeLessThan(-0.99)
				else
					expect(gain).toBeGreaterThan(0)
				end
			end
		end)

		it("a drained bar doesn't carry its streak into the next hit", function()
			local s = Run.new(NOW)
			local t = firstCenterTime(s)
			s.comboFill, s.comboCount, s.comboTime = 0.3, 7, t - 100
			Run.strike(s, t, starter)
			expect(s.comboCount).toBe(1)
		end)

		it("a faster-swinging hammer holds the bar longer", function()
			local swift = Hammers.stats({ id = "x", template = "rusty", mutations = { "swift" } })
			local s = Run.new(NOW, swift)
			s.comboFill, s.comboTime = 0.6, 2000
			expect(Run.comboFillAt(s, 2000 + Config.COMBO_GRACE + 0.2)).toBe(0.6)
			local plain = Run.new(NOW, starter)
			plain.comboFill, plain.comboTime = 0.6, 2000
			expect(Run.comboFillAt(plain, 2000 + Config.COMBO_GRACE + 0.2)).toBeLessThan(0.6)
		end)

		it("the hammer combo stat scales the bonus", function()
			local boosted = table.clone(starter)
			boosted.combo = 2
			expect(Run.strength(1, boosted)).toBeNear(1 + Config.COMBO_BONUS * 2)
			expect(Run.strength(0, boosted)).toBe(1)
		end)
	end)

	describe("combo sway speed", function()
		it("speeds up with each clean hit in a row, up to the cap", function()
			expect(Run.swaySpeed(0)).toBe(1)
			expect(Run.swaySpeed(1)).toBeNear(1 + Config.COMBO_SWAY_STEP)
			expect(Run.swaySpeed(4)).toBeGreaterThan(Run.swaySpeed(3))
			expect(Run.swaySpeed(10000)).toBe(Config.COMBO_SWAY_MAX)
		end)

		it("a perfect hit speeds the sway up without moving the hammer", function()
			local s = Run.new(NOW)
			local t = firstCenterTime(s)
			local before = Run.clone(s)
			local outcome = Run.strike(s, t, starter)
			expect(s.swayPeriod).toBeNear(Materials.get(1).swayPeriod / Run.swaySpeed(1))
			expect(Run.swayOffset(s, t)).toBeNear(outcome.hammerX)
			-- still moving the same way, just faster
			local dt = 0.01
			local oldStep = Run.swayOffset(before, t + dt) - Run.swayOffset(before, t)
			local newStep = Run.swayOffset(s, t + dt) - Run.swayOffset(s, t)
			expect(oldStep * newStep).toBeGreaterThan(0)
			expect(math.abs(newStep)).toBeGreaterThan(math.abs(oldStep))
		end)

		it("goes back to base speed when the combo breaks", function()
			local s = Run.new(NOW)
			local t = firstCenterTime(s)
			s.comboFill, s.comboCount, s.comboTime = 0.5, 6, t
			s.swayPeriod = Materials.get(1).swayPeriod / Run.swaySpeed(6)
			local outcome = Run.strike(s, s.swayStart + s.swayPeriod / 2, starter) -- far right: a miss
			expect(outcome.quality).toBe("Miss")
			expect(s.swayPeriod).toBeNear(Materials.get(1).swayPeriod)
			expect(s.swaySlowAt).toBe(0)
		end)

		it("slows back down, smoothly, when the bar runs dry", function()
			local s = Run.new(NOW)
			local t = firstCenterTime(s)
			Run.strike(s, t, starter)
			local slowAt = s.swaySlowAt
			expect(slowAt).toBeNear(t + Config.COMBO_GRACE + s.comboFill / Config.COMBO_DRAIN)
			-- no jump at the switch (the hammer moves < 1e-5 units in 2 microseconds)
			expect(Run.swayOffset(s, slowAt + 1e-6)).toBeNear(
				Run.swayOffset(s, slowAt - 1e-6),
				1e-4
			)
			-- cycle rate before and after
			local base = Materials.get(1).swayPeriod
			local fastRate = (Run.swayPhase(s, slowAt - 0.1) - Run.swayPhase(s, slowAt - 0.2)) / 0.1
			local slowRate = (Run.swayPhase(s, slowAt + 0.2) - Run.swayPhase(s, slowAt + 0.1)) / 0.1
			expect(fastRate).toBeNear(Run.swaySpeed(1) / base)
			expect(slowRate).toBeNear(1 / base)
		end)

		it("is capped however long the streak gets", function()
			expect(Run.swaySpeed(1000)).toBe(Config.COMBO_SWAY_MAX)
			local s = Run.new(NOW)
			-- a long streak that hasn't filled the bar (Good hits fill it slowly)
			s.comboFill, s.comboCount, s.comboTime = 0.1, 40, firstCenterTime(s)
			expect(Run.strike(s, firstCenterTime(s), starter).quality).toBe("Perfect")
			expect(s.comboCount).toBe(41)
			expect(s.swayPeriod).toBeNear(
				Materials.get(s.materialIndex).swayPeriod / Config.COMBO_SWAY_MAX
			)
		end)
	end)

	describe("full combo bar", function()
		it("stays full and keeps hitting at full power", function()
			-- a hard material, so the nail doesn't finish while the bar fills
			local s = Run.new(NOW)
			s.materialIndex = 7
			s.swayPeriod = Materials.get(7).swayPeriod
			for _ = 1, 25 do
				expect(Run.strike(s, botStrikeTime(s), starter).quality).toBe("Perfect")
			end
			expect(s.comboFill).toBe(1)
			for _ = 1, 5 do
				local t = botStrikeTime(s)
				expect(Run.comboFillAt(s, t)).toBe(1)
				local outcome = Run.strike(s, t, starter)
				expect(outcome.strength).toBeNear(Run.strength(1, starter))
				expect(s.comboFill).toBe(1)
			end
			expect(s.materialIndex).toBe(7)
			expect(s.swayPeriod).toBeNear(Materials.get(7).swayPeriod / Config.COMBO_SWAY_MAX)
		end)
	end)

	describe("material difficulty", function()
		-- Strike with the hammer `distance` sway units right of a straight nail.
		local function glancingBend(materialIndex: number, distance: number)
			local s = Run.new(NOW)
			s.materialIndex = materialIndex
			s.swayPeriod = Materials.get(materialIndex).swayPeriod
			local t = s.swayStart + s.swayPeriod * math.acos(-distance) / (2 * math.pi)
			local outcome = Run.strike(s, t, starter)
			return outcome.quality, outcome.bendDelta
		end

		it("harder materials have tighter timing windows", function()
			local previous = math.huge
			for i = 1, #Config.MATERIALS + 3 do
				local perfect = Run.windows(starter, Materials.get(i))
				expect(perfect).toBeLessThan(previous)
				previous = perfect
			end
		end)

		it("the same glancing blow bends a harder material's nail more", function()
			local _, _, contact = Run.windows(starter, Materials.get(1))
			local distance = contact * 0.9 -- touches the head, outside every good window
			local previous = 0
			for i = 1, #Config.MATERIALS + 3 do
				local quality, bendDelta = glancingBend(i, distance)
				expect(quality).toBe("Off")
				expect(bendDelta).toBeGreaterThan(previous)
				previous = bendDelta
			end
		end)
	end)

	describe("depth does not change how forgiving a nail is", function()
		-- Strike a straight balsa nail at `depth` with the hammer `distance`
		-- sway units right of its head.
		local function glancingAt(depth: number, distance: number)
			local s = Run.new(NOW)
			s.depth = depth
			local t = s.swayStart + s.swayPeriod * math.acos(-distance) / (2 * math.pi)
			return Run.strike(s, t, starter), s
		end

		it("the same off-center hit bends a nearly driven nail as much as a fresh one", function()
			local _, _, contact = Run.windows(starter, Materials.get(1))
			local distance = contact * 0.9
			local fresh = glancingAt(0, distance)
			expect(fresh.quality).toBe("Off")
			for _, depth in { 0.3, 0.6, 0.9, 0.97 } do
				local outcome = glancingAt(depth, distance)
				expect(outcome.quality).toBe(fresh.quality)
				expect(outcome.bendDelta).toBeNear(fresh.bendDelta)
				expect(outcome.snapped).toBe(fresh.snapped)
			end
		end)

		it("perfect hits still only straighten, at any depth", function()
			local s = Run.new(NOW)
			s.depth, s.bend = 0.9, 0.3
			local outcome = Run.strike(s, nextAlignedTime(s, s.swayStart), starter)
			expect(outcome.quality).toBe("Perfect")
			expect(s.bend).toBeNear(0.3 - Config.PERFECT_STRAIGHTEN)
		end)
	end)

	describe("milestones and nail progression", function()
		it("awards each milestone chest once and advances to the next material", function()
			local s = Run.new(NOW)
			local strong = table.clone(starter)
			strong.power = 4.5 -- 0.315 per perfect strike on balsa
			local chests = {}
			local t = s.swayStart
			local completed = false
			for _ = 1, 10 do
				t = botStrikeTime(s)
				local outcome = Run.strike(s, t, strong)
				for _, c in outcome.chests do
					table.insert(chests, c)
				end
				if outcome.nailCompleted then
					completed = true
					break
				end
			end
			expect(completed).toBe(true)
			expect(#chests).toBe(#Config.MATERIALS[1].milestones)
			expect(s.materialIndex).toBe(2)
			expect(s.depth).toBe(0)
			expect(s.bend).toBe(0)
			expect(s.milestonesHit).toBe(0)
			expect(s.nailsDriven).toBe(1)
			expect(s.swayStart).toBeNear(t + Config.NAIL_TRANSITION)
			-- the new nail keeps the streak's sway speed
			expect(s.swayPeriod).toBeNear(Materials.get(2).swayPeriod / Run.swaySpeed(s.comboCount))
			expect(s.comboTime).toBeNear(s.swayStart)
			expect(s.totalDepth).toBeNear(Config.NAIL_LENGTH_MM)
		end)

		it("one huge strike part-way through a nail can pass several milestones", function()
			local s = Run.new(NOW)
			s.materialIndex = 2
			s.swayPeriod = Materials.get(2).swayPeriod
			s.nailStrikes = 1 -- not the nail's first strike, so no break-through
			local huge = table.clone(starter)
			huge.power = 1000
			local outcome = Run.strike(s, firstCenterTime(s), huge)
			expect(#outcome.chests).toBe(#Config.MATERIALS[2].milestones)
			expect(outcome.nailCompleted).toBe(true)
			expect(outcome.depthGained).toBeNear(1)
		end)

		it("goes endless past the last material", function()
			local last = #Config.MATERIALS
			local endless = Materials.get(last + 2)
			expect(endless.hardness).toBeNear(
				Config.MATERIALS[last].hardness * Config.ENDLESS_HARDNESS ^ 2
			)
			expect(endless.name).toBe(`{Config.MATERIALS[last].name} +2`)
			expect(Materials.get(last + 2)).toBe(endless) -- cached
		end)
	end)

	describe("break-through", function()
		-- 0.7 of a nail per perfect hit on Balsa: three hits drive Balsa (hardness
		-- 1) and Pine (1.6), but not Oak (2.5).
		local breaker = table.clone(starter)
		breaker.power = 10

		-- First time from tMin at which the strike would land with `quality`.
		local function timeFor(state, stats, quality: string, tMin: number): number
			local material = Materials.get(state.materialIndex)
			local perfect, good, contact = Run.windows(stats, material)
			local head = Run.headOffset(state.depth, state.bend)
			local t = tMin
			for _ = 1, 100000 do
				local distance = math.abs(Run.swayOffset(state, t) - head)
				if Run.classify(distance, perfect, good, contact) == quality then
					return t
				end
				t += 0.0005
			end
			error(`never lands a {quality} hit`)
		end

		local function chestsOf(...: number): number
			local n = 0
			for _, i in { ... } do
				n += #Materials.get(i).milestones
			end
			return n
		end

		it("needs a hammer that drives the nail in three perfect hits", function()
			expect(Run.breaksThrough(Materials.get(1), breaker, 1)).toBe(true)
			expect(Run.breaksThrough(Materials.get(2), breaker, 1)).toBe(true)
			expect(Run.breaksThrough(Materials.get(3), breaker, 1)).toBe(false)
			expect(Run.breaksThrough(Materials.get(1), starter, 1)).toBe(false)
		end)

		it("a weaker hammer's first strike drives only part of the nail", function()
			local s = Run.new(NOW)
			local outcome = Run.strike(s, firstCenterTime(s), starter)
			expect(outcome.brokeThrough).toBe(false)
			expect(outcome.nailCompleted).toBe(false)
			expect(outcome.nailsDriven).toBe(0)
			expect(s.materialIndex).toBe(1)
		end)

		it("goes through every material it can, then stops at the first that holds", function()
			local s = Run.new(NOW)
			local t = firstCenterTime(s)
			local outcome = Run.strike(s, t, breaker)
			expect(outcome.quality).toBe("Perfect")
			expect(outcome.brokeThrough).toBe(true)
			expect(outcome.nailCompleted).toBe(true)
			expect(outcome.nailsDriven).toBe(2)
			expect(outcome.snapped).toBe(false)
			-- Oak is next, untouched, after the usual breather
			expect(s.materialIndex).toBe(3)
			expect(s.depth).toBe(0)
			expect(s.bend).toBe(0)
			expect(s.nailStrikes).toBe(0)
			expect(s.milestonesHit).toBe(0)
			expect(s.nailsDriven).toBe(2)
			expect(s.swayStart).toBeNear(t + Config.NAIL_TRANSITION)
			expect(s.swayPeriod).toBeNear(Materials.get(3).swayPeriod / Run.swaySpeed(s.comboCount))
		end)

		it("pays for every nail it goes through in full", function()
			local s = Run.new(NOW)
			local outcome = Run.strike(s, firstCenterTime(s), breaker)
			local coins = Config.NAIL_LENGTH_MM
				* (Materials.get(1).coinsPerMm + Materials.get(2).coinsPerMm)
				* breaker.coins
			expect(outcome.coins).toBeNear(coins)
			expect(s.coinsEarned).toBeNear(coins)
			expect(s.totalDepth).toBeNear(2 * Config.NAIL_LENGTH_MM)
			expect(#outcome.chests).toBe(chestsOf(1, 2))
			expect(#s.chestsEarned).toBe(chestsOf(1, 2))
		end)

		it("works with any hit that touches the nail, even a glancing one", function()
			for _, quality in { "Good", "Off" } do
				local s = Run.new(NOW)
				local outcome = Run.strike(s, timeFor(s, breaker, quality, s.swayStart), breaker)
				expect(outcome.quality).toBe(quality)
				expect(outcome.brokeThrough).toBe(true)
				expect(outcome.bendDelta).toBe(0)
				expect(outcome.nailsDriven).toBe(2)
			end
		end)

		it("doesn't happen on a miss", function()
			local s = Run.new(NOW)
			local outcome = Run.strike(s, timeFor(s, breaker, "Miss", s.swayStart), breaker)
			expect(outcome.brokeThrough).toBe(false)
			expect(outcome.depthGained).toBe(0)
			expect(s.materialIndex).toBe(1)
		end)

		it("only the nail's first strike can break through", function()
			local s = Run.new(NOW)
			local t = timeFor(s, breaker, "Miss", s.swayStart)
			Run.strike(s, t, breaker) -- a miss spends the first strike
			local outcome = Run.strike(s, nextAlignedTime(s, t + GAP), breaker)
			expect(outcome.quality).toBe("Perfect")
			expect(outcome.brokeThrough).toBe(false)
			expect(outcome.depthGained).toBeNear(0.7)
			expect(s.materialIndex).toBe(1)
		end)

		it("the combo bar's strength counts", function()
			local s = Run.new(NOW)
			local t = firstCenterTime(s)
			local steady = table.clone(starter)
			steady.power, steady.combo = 4, 1
			-- 0.84 of Balsa in three hits on an empty bar: no break-through...
			expect(Run.breaksThrough(Materials.get(1), steady, 1)).toBe(false)
			-- ...but a full bar triples the blow: Balsa, Pine and Oak, not Brick
			s.comboFill, s.comboTime = 1, t
			local outcome = Run.strike(s, t, steady)
			expect(outcome.brokeThrough).toBe(true)
			expect(outcome.nailsDriven).toBe(3)
			expect(s.materialIndex).toBe(4)
		end)

		it("carries on into the endless levels, but never without end", function()
			local s = Run.new(NOW)
			local huge = table.clone(starter)
			huge.power = 1e12
			local outcome = Run.strike(s, firstCenterTime(s), huge)
			expect(outcome.nailsDriven).toBe(Config.BREAK_THROUGH_MAX)
			expect(s.materialIndex).toBe(1 + Config.BREAK_THROUGH_MAX)
		end)
	end)

	describe("pause", function()
		it("stops the hammer and the combo bar where they were", function()
			local s = Run.new(NOW)
			local t = firstCenterTime(s)
			Run.strike(s, t, starter)
			local at = t + Config.COMBO_GRACE + 0.3
			local x, fill = Run.swayOffset(s, at), Run.comboFillAt(s, at)
			expect(Run.pause(s, at)).toBe(true)
			expect(Run.swayOffset(s, at + 30)).toBeNear(x)
			expect(Run.comboFillAt(s, at + 30)).toBeNear(fill)
			expect(Run.comboCountAt(s, at + 30)).toBe(1)
		end)

		it("takes no strikes while paused, and can't pause twice", function()
			local s = Run.new(NOW)
			local at = firstCenterTime(s)
			Run.pause(s, at)
			local ok, reason = Run.canStrike(s, at + 1)
			expect(ok).toBe(false)
			expect(reason).toBe("paused")
			expect(Run.pause(s, at + 1)).toBe(false)
		end)

		it("resumes from the far left after a moment, bar as it was", function()
			local s = Run.new(NOW)
			local t = firstCenterTime(s)
			Run.strike(s, t, starter)
			local at = t + Config.COMBO_GRACE + 0.3
			local fill = Run.comboFillAt(s, at)
			Run.pause(s, at)
			local back = at + 60
			expect(Run.resume(s, back)).toBe(true)
			expect(Run.resume(s, back)).toBe(false)
			expect(Run.swayOffset(s, back)).toBe(-1)
			expect((Run.canStrike(s, back + 0.5))).toBe(false)
			expect(Run.comboFillAt(s, back + Config.RESUME_DELAY)).toBeNear(fill)
			expect(Run.comboFillAt(s, back + Config.RESUME_DELAY + 0.5)).toBeLessThan(fill)
			expect((Run.canStrike(s, back + Config.RESUME_DELAY + 0.1))).toBe(true)
		end)

		it("keeps what was left of the hold after a strike", function()
			local s = Run.new(NOW)
			local t = firstCenterTime(s)
			Run.strike(s, t, starter)
			local fill = s.comboFill
			Run.pause(s, t + 0.1)
			local back = t + 50
			Run.resume(s, back)
			local holdEnds = back + Config.RESUME_DELAY + s.comboGrace - 0.1
			expect(Run.comboFillAt(s, holdEnds - 0.01)).toBe(fill)
			expect(Run.comboFillAt(s, holdEnds + 0.5)).toBeLessThan(fill)
		end)

		it("won't pause a finished run", function()
			local s = Run.new(NOW)
			s.active = false
			expect(Run.pause(s, NOW + 5)).toBe(false)
		end)
	end)

	describe("strikes on this nail", function()
		it("counts every strike and starts again on the next nail", function()
			local s = Run.new(NOW)
			local t = firstCenterTime(s)
			Run.strike(s, t, starter)
			Run.strike(s, t + 0.2, starter)
			expect(s.nailStrikes).toBe(2)
			s.depth = 0.9999
			Run.strike(s, nextAlignedTime(s, t + 0.3), starter)
			expect(s.nailsDriven).toBe(1)
			expect(s.nailStrikes).toBe(0)
		end)
	end)

	describe("tuning sanity (perfect-play bot)", function()
		local function strikesToDrive(stats, materialIndex: number): number
			local s = Run.new(NOW)
			s.materialIndex = materialIndex
			s.swayPeriod = Materials.get(materialIndex).swayPeriod
			local strikes = 0
			while s.materialIndex == materialIndex and strikes < 2000 do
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

		it("harder materials always take at least as many strikes", function()
			local previous = 0
			local report = {}
			for i = 1, #Config.MATERIALS do
				local n = strikesToDrive(starter, i)
				table.insert(report, `{Config.MATERIALS[i].name}={n}`)
				expect(n >= previous).toBe(true)
				previous = n
			end
			print("    starter hammer, perfect strikes per nail: " .. table.concat(report, " "))
		end)

		it("a mythic hammer makes the last material reachable", function()
			local void =
				Hammers.stats({ id = "x", template = "void", mutations = { "heavy", "charged" } })
			local n = strikesToDrive(void, #Config.MATERIALS)
			print(
				`    Void Breaker (heavy, charged) on {Config.MATERIALS[#Config.MATERIALS].name}: {n} perfect strikes`
			)
			expect(n).toBeLessThan(80)
		end)
	end)
end
