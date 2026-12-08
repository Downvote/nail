return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local Config = T.requireSrc("shared/Config")
	local Run = T.requireSrc("shared/Logic/Run")
	local Hammers = T.requireSrc("shared/Logic/Hammers")
	local Materials = T.requireSrc("shared/Logic/Materials")

	local NOW = 1000
	local starter = Hammers.stats({ id = "h1", template = "rusty", mutations = {} })

	-- Time (>= tMin) at which the hammer is exactly over the nail head.
	local function nextAlignedTime(state, tMin: number): number
		local target = Run.headOffset(state.depth, state.bend)
		local P = state.swayPeriod
		local base = math.acos(-math.clamp(target, -1, 1)) / (2 * math.pi) -- phase fractions
		local candidates = { base, 1 - base }
		local k = math.max(0, math.floor((tMin - state.swayStart) / P) - 1)
		while true do
			local best = math.huge
			for _, frac in candidates do
				local t = state.swayStart + (k + frac) * P
				if t >= tMin and t < best then
					best = t
				end
			end
			if best < math.huge then
				return best
			end
			k += 1
		end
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
			expect(math.abs(Run.headOffset(0.8, 0.5))).toBeLessThan(math.abs(Run.headOffset(0.2, 0.5)))
		end)
	end)

	describe("canStrike", function()
		it("rejects strikes before the sway starts", function()
			local s = Run.new(NOW)
			local ok, reason = Run.canStrike(s, NOW + 0.1, starter)
			expect(ok).toBe(false)
			expect(reason).toBe("notStarted")
		end)

		it("enforces the hammer cooldown", function()
			local s = Run.new(NOW)
			local t = firstCenterTime(s)
			Run.strike(s, t, starter)
			expect((Run.canStrike(s, t + 0.1, starter))).toBe(false)
			expect((Run.canStrike(s, t + Hammers.cooldown(starter), starter))).toBe(true)
		end)

		it("rejects strikes once the run is over", function()
			local s = Run.new(NOW)
			s.active = false
			expect((Run.canStrike(s, firstCenterTime(s), starter))).toBe(false)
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
			local outcome = Run.strike(right, firstCenterTime(right) + right.swayPeriod * 0.035, starter)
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
				t = math.max(t + Hammers.cooldown(starter), s.lastStrike + Hammers.cooldown(starter))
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
			expect(s.comboFill).toBeNear(0.5 + Config.COMBO_GAIN.Miss)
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
			expect(Run.comboFillAt(s, 2000 + Config.COMBO_GRACE + 1)).toBeNear(0.6 - Config.COMBO_DRAIN)
			expect(Run.comboFillAt(s, 2000 + 100)).toBe(0)
			expect(Run.comboCountAt(s, 2000 + 100)).toBe(0)
			expect(Run.comboCountAt(s, 2000)).toBe(5)
		end)

		it("makes consecutive perfect strikes stronger", function()
			local s = Run.new(NOW)
			local t1 = firstCenterTime(s)
			local first = Run.strike(s, t1, starter)
			local t2 = nextAlignedTime(s, t1 + Hammers.cooldown(starter))
			local second = Run.strike(s, t2, starter)
			expect(second.quality).toBe("Perfect")
			expect(second.strength).toBeGreaterThan(first.strength)
			expect(second.depthGained).toBeGreaterThan(first.depthGained)
		end)

		it("the hammer combo stat scales the bonus", function()
			local boosted = table.clone(starter)
			boosted.combo = 2
			expect(Run.strength(1, boosted)).toBeNear(1 + Config.COMBO_BONUS * 2)
			expect(Run.strength(0, boosted)).toBe(1)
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
				t = nextAlignedTime(s, math.max(s.swayStart, s.lastStrike + Hammers.cooldown(strong)))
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
			expect(s.swayPeriod).toBe(Materials.get(2).swayPeriod)
			expect(s.comboTime).toBe(s.swayStart)
			expect(s.totalDepth).toBeNear(Config.NAIL_LENGTH_MM)
		end)

		it("one huge strike can pass several milestones", function()
			local s = Run.new(NOW)
			s.materialIndex = 2
			s.swayPeriod = Materials.get(2).swayPeriod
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
			expect(endless.hardness).toBeNear(Config.MATERIALS[last].hardness * Config.ENDLESS_HARDNESS ^ 2)
			expect(endless.name).toBe(`{Config.MATERIALS[last].name} +2`)
			expect(Materials.get(last + 2)).toBe(endless) -- cached
		end)
	end)

	describe("tuning sanity (perfect-play bot)", function()
		local function strikesToDrive(stats, materialIndex: number): number
			local s = Run.new(NOW)
			s.materialIndex = materialIndex
			s.swayPeriod = Materials.get(materialIndex).swayPeriod
			local strikes = 0
			while s.materialIndex == materialIndex and strikes < 2000 do
				local t = nextAlignedTime(s, math.max(s.swayStart, s.lastStrike + Hammers.cooldown(stats)))
				local outcome = Run.strike(s, t, stats)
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
			local void = Hammers.stats({ id = "x", template = "void", mutations = { "heavy", "charged" } })
			local n = strikesToDrive(void, #Config.MATERIALS)
			print(`    Void Breaker (heavy, charged) on {Config.MATERIALS[#Config.MATERIALS].name}: {n} perfect strikes`)
			expect(n).toBeLessThan(80)
		end)
	end)
end
