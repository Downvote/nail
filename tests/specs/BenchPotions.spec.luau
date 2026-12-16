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
	-- off-centre hits on the nail on the bench until it snaps (true) or is
	-- driven home (false)
	local function snap(s: any): boolean
		local _, good, contact = Run.windows(plain, Run.nail(s))
		local off = (good + contact) / 2
		local level = s.level
		local t = s.swayStart
		for _ = 1, 40 do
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
				return true
			end
			if s.level ~= level then
				return false
			end
		end
		return false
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
			Run.driveNow(s, NOW + 1, plain) -- the first Fortune nail on the bench
			expect(Run.fortuneLeft(s)).toBe(3)
			Run.driveNow(s, NOW + 2, plain)
			expect(Run.fortuneLeft(s)).toBe(2)
			Run.driveNow(s, NOW + 3, plain)
			Run.driveNow(s, NOW + 4, plain) -- past the last
			expect(Run.fortuneLeft(s)).toBe(0)
			expect(Run.fortune(s, plain, NOW + 5, 1e6, 1)).toBe(true)
		end)

		it("comes back as it was on a new bench, not rolled again", function()
			local s = fresh(plain, 7)
			Run.fortune(s, plain, NOW, 1e6, 3)
			Run.driveNow(s, NOW + 1, plain) -- one on the bench, two queued
			local drawn = Run.fortuneDrawn(s)
			expect(#drawn).toBe(3)
			expect(drawn[1]).toBe(s.material)
			expect(drawn[2]).toBe(s.upcoming[1])
			expect(drawn[3]).toBe(s.upcoming[2])
			for seed = 100, 140 do
				local again = fresh(plain, seed)
				local first = again.material
				expect(Run.fortune(again, plain, NOW, 1e6, Run.fortuneLeft(s), drawn)).toBe(true)
				expect(again.material).toBe(first)
				for i = 1, 3 do
					expect(again.upcoming[i]).toBe(drawn[i])
				end
				expect(Run.fortuneLeft(again)).toBe(3)
				-- nor by a change of hammer
				Run.equip(again, plain, NOW + 1)
				for i = 1, 3 do
					expect(again.upcoming[i]).toBe(drawn[i])
				end
				expect(#again.upcoming).toBe(Config.MATERIAL_QUEUE)
			end
		end)

		it("rolls the nails it owes that hadn't come up yet", function()
			local s = fresh(plain, 11)
			local socket = Config.MATERIAL_BY_ID[Config.STARTER_BUILD.socket]
			local commonest = Config.MATERIALS[1].id
			expect(Run.fortune(s, plain, NOW, 1e9, 3, { commonest })).toBe(true)
			expect(s.upcoming[1]).toBe(commonest)
			expect(Materials.get(s.upcoming[2]).chance > socket.chance).toBe(true)
			expect(Materials.get(s.upcoming[3]).chance > socket.chance).toBe(true)
			expect(Run.fortuneLeft(s)).toBe(3)
			expect(#Run.fortuneDrawn(s)).toBe(3)
		end)

		it("counts a Fortune nail lost and bought back", function()
			local tried = 0
			for seed = 1, 60 do
				local s = fresh(plain, seed)
				Run.fortune(s, plain, NOW, 1e6, 3)
				Run.driveNow(s, NOW + 1, plain)
				local lucky = s.material
				local queued = { s.upcoming[1], s.upcoming[2] }
				if snap(s) then
					tried += 1
					expect(s.lostMaterial).toBe(lucky)
					expect(Run.fortuneLeft(s)).toBe(2)
					expect(Run.retry(s, s.swayStart, lucky)).toBe(true)
					expect(Run.fortuneLeft(s)).toBe(3)
					local drawn = Run.fortuneDrawn(s)
					expect(drawn[1]).toBe(lucky)
					expect(drawn[2]).toBe(queued[1])
					expect(drawn[3]).toBe(queued[2])
					if tried >= 3 then
						break
					end
				end
			end
			expect(tried > 0).toBe(true)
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
