-- Pity: after a dry spell as long as the limit, the next nail is rarer than
-- the hammer's socket; the limit is short for a common socket and grows
-- with the socket's rarity; the count carries on across benches, and a
-- lost nail counts as a broken one would; the owed nail lands not far past
-- the socket.
return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local Config = T.requireSrc("shared/Config")
	local Pity = T.requireSrc("shared/Logic/Pity")
	local Run = T.requireSrc("shared/Logic/Run")
	local Materials = T.requireSrc("shared/Logic/Materials")
	local Stats = T.requireSrc("shared/Logic/Stats")
	local Build = T.requireSrc("shared/Logic/Build")
	local Parts = T.requireSrc("shared/Logic/Parts")
	local Potions = T.requireSrc("shared/Logic/Potions")

	local NOW = 1000
	local DEFAULTS = Pity.settings
	local OFF = table.clone(DEFAULTS)
	OFF.enabled = false

	local function withSettings<R>(settings: any, fn: () -> R): R
		Pity.settings = settings
		local ok, result = pcall(fn)
		Pity.settings = DEFAULTS
		if not ok then
			error(result, 0)
		end
		return result
	end

	local function statsFor(parts: any)
		return Stats.forTemplate(Build.template(parts))
	end
	local starter = Config.STARTER_BUILD
	local socketChance = Parts.chance(starter.socket)

	-- Drives `count` nails home one after another (as an Instant Drive
	-- does), and gives the materials they came out as.
	local function drive(state: any, stats: any, count: number): { string }
		local found = {}
		local t = NOW
		for _ = 1, count do
			t = math.max(t, state.swayStart) + 0.01
			local out = Run.driveNow(state, t, stats)
			assert(out, "driveNow refused")
			for _, id in out.found do
				table.insert(found, id)
			end
		end
		return found
	end

	-- The longest run of materials in a row no rarer than the socket.
	local function longestDry(found: { string }, socket: number): number
		local run, longest = 0, 0
		for _, id in found do
			if Materials.get(id).chance > socket then
				run = 0
			else
				run += 1
				longest = math.max(longest, run)
			end
		end
		return longest
	end

	-- Glancing hits on the nail on the bench until it snaps (or is driven
	-- home): whether it snapped.
	local function snap(state: any, stats: any): boolean
		local nail = Run.nail(state)
		local _, good, contact = Run.windows(stats, nail)
		local off = (good + contact) / 2
		local t = state.swayStart + 1e-3
		local level = state.level
		for _ = 1, 20 do
			-- the next moment the hammer is `off` to the right of the head
			local function gap(at: number): number
				return Run.swayOffset(state, at) - (Run.headOffset(state.depth, state.bend) + off)
			end
			local a = math.max(t, state.lastStrike + Config.MIN_STRIKE_GAP)
			local fa = gap(a)
			local hit: number? = nil
			for _ = 1, 20000 do
				local b = a + 0.001
				local fb = gap(b)
				if (fa < 0) ~= (fb < 0) then
					hit = b
					break
				end
				a, fa = b, fb
			end
			assert(hit, "no glancing moment")
			local out = Run.strike(state, hit, stats)
			t = hit + Config.MIN_STRIKE_GAP
			if out.snapped then
				return true
			end
			if state.level ~= level then
				return false
			end
		end
		return false
	end

	describe("limit", function()
		it("is short for the starter's socket", function()
			local stats = statsFor(starter)
			expect(stats.socket).toBe(socketChance)
			expect(stats.pityLimit).toBe(14)
		end)

		it("stretches from early to late across the decades", function()
			expect(Pity.stretch(2)).toBe(DEFAULTS.early)
			expect(Pity.stretch(10 ^ DEFAULTS.fromDecade)).toBe(DEFAULTS.early)
			expect(Pity.stretch(10 ^ DEFAULTS.toDecade)).toBe(DEFAULTS.late)
			expect(Pity.stretch(1e12)).toBe(DEFAULTS.late)
			local last = 0
			for d = 0, 9, 0.5 do
				local s = Pity.stretch(10 ^ d)
				expect(s >= last).toBe(true)
				last = s
			end
		end)

		it("grows as the socket gets rarer", function()
			local last = 0
			for d = 1, 7 do
				local chance = 10 ^ d
				local limit = Pity.limit(chance, Config.hammerLuck(chance)) :: number
				expect(limit > last).toBe(true)
				last = limit
			end
		end)

		it("is about stretch times the average wait", function()
			for _, chance in { 9, 120, 5000, 2e6 } do
				local luck = Config.hammerLuck(chance)
				local wait = Pity.wait(chance, luck) :: number
				local limit = Pity.limit(chance, luck) :: number
				expect(limit >= Pity.stretch(chance) * wait - 1e-6).toBe(true)
				expect(limit < Pity.stretch(chance) * wait + 1).toBe(true)
			end
		end)

		it("is nil when pity is off or nothing rarer can come up", function()
			withSettings(OFF, function()
				expect(Pity.limit(9, 1)).toBe(nil)
				expect(statsFor(starter).pityLimit).toBe(nil)
			end)
			local list = Materials.playable()
			expect(Pity.limit(list[#list].chance, 1)).toBe(nil)
		end)

		it("is the same with potions working (they only make a dry spell less likely)", function()
			local template = Build.template(starter)
			local plain = Stats.withPower(template, template.stats.power)
			local boosts = Potions.none()
			boosts.luck = 3
			local boosted = Stats.withPower(template, template.stats.power, boosts)
			expect(boosted.luck > plain.luck).toBe(true)
			expect(boosted.pityLimit).toBe(plain.pityLimit)
		end)
	end)

	describe("the owed nail", function()
		it("always lands past the socket", function()
			for _, chance in { 9, 120, 5000, 2e6 } do
				for _, luck in { 1, Config.hammerLuck(chance), 40 } do
					for i = 1, 200 do
						local u = i / 200
						expect(Pity.owed(u, luck, chance).chance > chance).toBe(true)
					end
				end
			end
		end)

		it("lands not far past it, unless the draw itself was luckier", function()
			local reach = DEFAULTS.reach
			for _, chance in { 9, 120, 5000, 2e6 } do
				local above = (Materials.nextRarer(chance) :: any).chance
				local luck = Config.hammerLuck(chance)
				local far = 0
				for i = 1, 400 do
					local u = i / 400
					local owed = Pity.owed(u, luck, chance)
					local natural = Materials.roll(luck, u)
					if owed.chance > reach * above + 1e-6 then
						expect(owed.id).toBe(natural.id)
						far += 1
					end
				end
				-- the draws that go far on their own are a few in a hundred
				expect(far <= 400 * luck / (reach * above) + 1).toBe(true)
			end
		end)

		it("comes: no dry spell is longer than the limit", function()
			local stats = statsFor(starter)
			for seed = 1, 6 do
				local state = Run.new(NOW, stats, seed * 7919)
				local found = drive(state, stats, 600)
				expect(longestDry(found, socketChance) <= (stats.pityLimit :: number) - 1).toBe(
					true
				)
			end
		end)

		it("without pity, dry spells run past the limit", function()
			local longest = withSettings(OFF, function()
				local stats = statsFor(starter)
				local most = 0
				for seed = 1, 6 do
					local state = Run.new(NOW, stats, seed * 7919)
					most = math.max(most, longestDry(drive(state, stats, 600), socketChance))
				end
				return most
			end)
			expect(longest >= 14).toBe(true)
		end)

		it("only changes the nails pity owed, which come out rarer than the socket", function()
			local on = statsFor(starter)
			local offStats = withSettings(OFF, function()
				return statsFor(starter)
			end)
			local a = Run.new(NOW, on, 4242)
			local foundOn = drive(a, on, 400)
			local foundOff = withSettings(OFF, function()
				local b = Run.new(NOW, offStats, 4242)
				return drive(b, offStats, 400)
			end)
			local changed = 0
			for i, id in foundOn do
				if id ~= foundOff[i] then
					changed += 1
					expect(Materials.get(id).chance > socketChance).toBe(true)
				end
			end
			expect(changed > 0).toBe(true)
			expect(changed < #foundOn / 4).toBe(true)
		end)
	end)

	describe("the count", function()
		it("starts again on a find rarer than the socket and goes on otherwise", function()
			local stats = statsFor(starter)
			local state = Run.new(NOW, stats, 99)
			local found = drive(state, stats, 200)
			local dry = 0
			for _, id in found do
				dry = if Materials.get(id).chance > socketChance then 0 else dry + 1
			end
			expect(state.pity).toBe(dry)
		end)

		it("carries on into a new bench", function()
			local stats = statsFor(starter)
			local limit = stats.pityLimit :: number
			local state = Run.new(NOW, stats, 31337, limit - 1)
			expect(state.pity).toBe(limit - 1)
			-- the first nail of the new bench is owed
			expect(Materials.get(state.material).chance > socketChance).toBe(true)
			local at, shownLimit = Run.pityProgress(state, stats)
			expect(at).toBe(limit)
			expect(shownLimit).toBe(limit)
		end)

		it("shows the nail on the bench as the next of the spell", function()
			local stats = statsFor(starter)
			local state = Run.new(NOW, stats, 7, 3)
			local at = Run.pityProgress(state, stats)
			expect(at).toBe(4)
			withSettings(OFF, function()
				local plain = statsFor(starter)
				local shown = Run.pityProgress(state, plain)
				expect(shown).toBe(nil)
			end)
		end)

		it("starts again over a lost nail rarer than the socket", function()
			local stats = statsFor(starter)
			local limit = stats.pityLimit :: number
			local state = Run.new(NOW, stats, 2024, limit - 2)
			Run.forceMaterial(state, NOW, "steel")
			expect(Materials.get("steel").chance > socketChance).toBe(true)
			expect(snap(state, stats)).toBe(true)
			expect(state.pity).toBe(0)
		end)

		it("goes on over a lost commoner nail, and the nail it owes still comes", function()
			local stats = statsFor(starter)
			local limit = stats.pityLimit :: number
			local tried = 0
			for seed = 1, 200 do
				local state = Run.new(NOW, stats, seed, limit - 2)
				if Materials.get(state.material).chance <= socketChance then
					-- the socket's own material: no rarer than it, and slow to drive
					Run.forceMaterial(state, NOW, starter.socket)
					if snap(state, stats) then
						tried += 1
						expect(state.pity).toBe(limit - 1)
						expect(Materials.get(state.material).chance > socketChance).toBe(true)
					end
				end
			end
			expect(tried > 0).toBe(true)
		end)
	end)
end
