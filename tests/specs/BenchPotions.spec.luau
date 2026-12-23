-- Potions and retries at the bench (Logic/Run): Haste, Auto Reach,
-- Sledge, driving a nail home at once and a lost nail bought back.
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

	describe("Auto Reach", function()
		it("lets AUTO hammer materials up to twice as rare as its cap", function()
			local cap = Run.autoCap(plain)
			local reach = boosted({ reach = Config.POTION_BY_ID.reach1.strength })
			expect(Run.autoReach(reach)).toBeNear(2 * Run.autoReach(plain))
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
					expect(Run.canAuto(s, reach)).toBe(true)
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

	describe("driving the nail home at once (Run.driveNow)", function()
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

		it(
			"keeps the waiting slab and the ones after it when the hammer or a potion changes",
			function()
				for seed = 1, 40 do
					local s = fresh(plain, seed)
					local due = table.clone(s.upcoming) -- what comes after the waiting one
					local waiting = s.material
					for round = 1, 2 do
						expect(Run.retry(s, s.swayStart, "ruby")).toBe(true)
						Run.equip(s, plain, s.swayStart)
						expect(s.upcoming[1]).toBe(waiting)
						for i = 1, Config.MATERIAL_QUEUE - round do
							expect(s.upcoming[i + 1]).toBe(due[i])
						end
						-- better luck rolls the unseen ones again, never the one seen
						local lucky = table.clone(plain)
						lucky.luck = plain.luck * 1000
						Run.equip(s, lucky, s.swayStart)
						expect(s.upcoming[1]).toBe(waiting)
						Run.equip(s, plain, s.swayStart)
						-- the nail bought back, then the one that waited
						Run.driveNow(s, s.swayStart, plain)
						expect(s.material).toBe(waiting)
						Run.equip(s, plain, s.swayStart)
						expect(s.upcoming[1]).toBe(due[1])
						Run.driveNow(s, s.swayStart, plain)
						waiting = s.material
						expect(waiting).toBe(table.remove(due, 1))
					end
				end
			end
		)

		it("skips no slab's roll, however long the queue got", function()
			for seed = 1, 20 do
				local a, b = fresh(plain, seed), fresh(plain, seed)
				Run.retry(b, b.swayStart, a.material)
				Run.driveNow(b, b.swayStart, plain)
				for _ = 1, 12 do
					expect(b.material).toBe(a.material)
					Run.driveNow(a, a.swayStart, plain)
					Run.driveNow(b, b.swayStart, plain)
				end
			end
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
