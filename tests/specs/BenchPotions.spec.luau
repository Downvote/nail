-- Potions and retries at the bench (Logic/Run): Fortune, Haste,
-- Overdrive, Sledge, Steady Hand, Instant Drive and a lost nail bought back.
return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local Config = T.requireSrc("shared/Config")
	local Run = T.requireSrc("shared/Logic/Run")
	local Materials = T.requireSrc("shared/Logic/Materials")
	local Stats = T.requireSrc("shared/Logic/Stats")
	local Build = T.requireSrc("shared/Logic/Build")
	local Potions = T.requireSrc("shared/Logic/Potions")

	local NOW = 1000
	local template = Build.template(Config.STARTER_BUILD)
	local plain = Stats.withPower(template, template.stats.power)
	local function boosted(set: { [string]: number }): any
		local b = Potions.none()
		for k, v in set do
			(b :: any)[k] = v
		end
		return Stats.withPower(template, template.stats.power, b)
	end
	local function fresh(stats: any, seed: number?): any
		return Run.new(NOW, stats, seed or 4242)
	end
	-- the first moment the hammer is over the nail's head after `from`
	local function centre(state, from: number): number
		return Run.nextCentre(state, from) :: number
	end

	describe("Fortune", function()
		it("rolls the next nails with its luck and leaves the rest alone", function()
			local socket = Config.MATERIAL_BY_ID[Config.STARTER_BUILD.socket]
			local luck = Potions.fortuneLuck(socket.chance, 0.95)
			local above, n = 0, 400
			for seed = 1, n do
				local s = fresh(plain, seed)
				local before = table.clone(s.upcoming)
				expect(Run.fortune(s, plain, NOW, luck, 1)).toBe(true)
				if Materials.get(s.upcoming[1]).chance > socket.chance then
					above += 1
				end
				for i = 2, #before do
					expect(s.upcoming[i]).toBe(before[i])
				end
			end
			expect(above / n > 0.9).toBe(true)
		end)

		it("keeps its nails through a change of hammer, and won't stack", function()
			local s = fresh(plain, 7)
			Run.fortune(s, plain, NOW, 1e6, 3)
			local lucky = table.clone(s.upcoming)
			Run.equip(s, plain, NOW)
			for i = 1, 3 do
				expect(s.upcoming[i]).toBe(lucky[i])
			end
			expect(Run.fortune(s, plain, NOW, 1e6, 1)).toBe(false)
		end)

		it("counts the nails it still owes, the one on the bench included", function()
			local s = fresh(plain, 9)
			expect(Run.fortuneLeft(s)).toBe(0)
			Run.fortune(s, plain, NOW, 1e6, 3)
			expect(Run.fortuneLeft(s)).toBe(3) -- the bench's nail isn't one
			s.level += 1 -- the first Fortune nail on the bench
			expect(Run.fortuneLeft(s)).toBe(3)
			s.level += 1
			expect(Run.fortuneLeft(s)).toBe(2)
			s.level += 2 -- past the last
			expect(Run.fortuneLeft(s)).toBe(0)
		end)
	end)

	describe("Haste", function()
		it("sways the hammer faster, carrying on from where it was", function()
			local s = fresh(plain)
			local fast = boosted({ haste = 1.5 })
			local t = s.swayStart + 0.7
			local x = Run.swayOffset(s, t)
			local period = s.swayPeriod
			Run.equip(s, fast, t)
			expect(s.swayPeriod).toBeNear(period / 1.5)
			expect(Run.swayOffset(s, t)).toBeNear(x, 1e-6)
			Run.equip(s, plain, t)
			expect(s.swayPeriod).toBeNear(period)
		end)
	end)

	describe("Overdrive", function()
		it("lets AUTO hammer materials up to its strength times as rare", function()
			local cap = Run.autoCap(plain)
			local over = boosted({ overdrive = 2 })
			local s = fresh(plain)
			local found = false
			for _, material in Materials.list() do
				if
					not material.boss
					and material.chance > cap.chance
					and material.chance <= cap.chance * 2
				then
					s.material = material.id
					expect(Run.canAuto(s, plain)).toBe(false)
					expect(Run.canAuto(s, over)).toBe(true)
					found = true
				end
			end
			expect(found).toBe(true)
		end)
	end)

	describe("Sledge", function()
		it("drives a nail home with one AUTO strike, but not a hand strike", function()
			local sledge = boosted({ sledge = 1 })
			local s = fresh(sledge)
			s.material = Run.autoCap(sledge).id
			local t = centre(s, s.swayStart)
			local outcome = Run.strike(s, t, sledge, true)
			expect(outcome.nailCompleted).toBe(true)
			local h = fresh(sledge)
			local hand = Run.strike(h, centre(h, h.swayStart), sledge, false)
			expect(hand.nailCompleted).toBe(false)
		end)
	end)

	describe("Steady Hand", function()
		it("snaps no nail however many glancing hits it takes", function()
			local steady = boosted({ steady = 1 })
			local s = fresh(steady)
			local nail = Run.nail(s)
			local _, good, contact = Run.windows(steady, nail)
			local off = (good + contact) / 2
			local t = s.swayStart
			for _ = 1, Config.OFF_SNAP + 3 do
				-- a moment when the hammer is `off` to one side of the head
				local target = Run.headOffset(s.depth, s.bend) + off
				local from = math.max(t, s.lastStrike + Config.MIN_STRIKE_GAP) + 0.001
				local at = from
				for k = 0, 4000 do
					local c = from + k * 0.001
					if math.abs(Run.swayOffset(s, c) - target) < 0.004 then
						at = c
						break
					end
				end
				local outcome = Run.strike(s, at, steady)
				expect(outcome.snapped).toBe(false)
				t = at
				if outcome.nailCompleted then
					break
				end
			end
			expect(math.abs(s.bend) <= Config.STEADY_MAX_BEND + 1e-9).toBe(true)
		end)
	end)

	describe("Instant Drive", function()
		it("drives the nail on the bench home and brings the next", function()
			local s = fresh(plain)
			local material = s.material
			local next1 = s.upcoming[1]
			local outcome = Run.driveNow(s, NOW + 1, plain)
			assert(outcome, "drove nothing")
			expect(outcome.found[1]).toBe(material)
			expect(outcome.nailsDriven).toBe(1)
			expect(s.material).toBe(next1)
			expect(s.depth).toBe(0)
			expect(#s.upcoming).toBe(Config.MATERIAL_QUEUE)
		end)

		it("does nothing while the bench is held", function()
			local s = fresh(plain)
			Run.pause(s, NOW + 1)
			expect(Run.driveNow(s, NOW + 2, plain)).toBe(nil)
		end)
	end)

	describe("a retry", function()
		it("brings the lost material back, the nail after it waiting", function()
			local s = fresh(plain)
			s.lostMaterial = "ruby"
			local current = s.material
			expect(Run.retry(s, NOW + 1, "ruby")).toBe(true)
			expect(s.material).toBe("ruby")
			expect(s.upcoming[1]).toBe(current)
			expect(s.depth).toBe(0)
			expect(s.nailOffs).toBe(0)
			expect(Run.retry(s, NOW + 1, "nope")).toBe(false)
		end)

		it("remembers the material of a snapped nail", function()
			local s = fresh(plain)
			local material = s.material
			local nail = Run.nail(s)
			local _, good, contact = Run.windows(plain, nail)
			local off = (good + contact) / 2
			local t = s.swayStart
			local snapped = false
			for _ = 1, 20 do
				local target = Run.headOffset(s.depth, s.bend) + off
				local from = math.max(t, s.lastStrike + Config.MIN_STRIKE_GAP) + 0.001
				local at = from
				for k = 0, 4000 do
					local c = from + k * 0.001
					if math.abs(Run.swayOffset(s, c) - target) < 0.004 then
						at = c
						break
					end
				end
				local outcome = Run.strike(s, at, plain)
				t = at
				if outcome.snapped then
					snapped = true
					break
				end
				if outcome.nailCompleted then
					break
				end
			end
			if snapped then
				expect(s.lostMaterial).toBe(material)
			end
		end)
	end)
end
