-- Hammer parts: what each material gives in each slot, its specialty and
-- the mutations it breaks with.
return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local Config = T.requireSrc("shared/Config")
	local Parts = T.requireSrc("shared/Logic/Parts")

	describe("luck", function()
		-- nails a 1-in-X hammer takes, on average, to find anything as rare as itself
		local function nails(chance: number): number
			return chance / Config.hammerLuck(chance)
		end

		it("climbs as fast all the way to 1 in 100,000", function()
			for d = 1, 5, 0.25 do
				expect(nails(10 ^ d)).toBeNear(8, 0.01)
			end
		end)

		it("takes three times as long for each decade past 1 in 100,000", function()
			expect(nails(1e6)).toBeNear(24, 0.01)
			expect(nails(1e7)).toBeNear(72, 0.01)
			expect(nails(1e8)).toBeNear(216, 0.01)
			-- smoothly: no jump just past the knee
			expect(nails(1.01e5)).toBeLessThan(8.1)
			local prev = nails(1e5)
			for d = 5.1, 8, 0.1 do
				local n = nails(10 ^ d)
				expect(n).toBeGreaterThan(prev)
				prev = n
			end
		end)

		it("matches Config.hammerLuckNails", function()
			for _, chance in { 10, 3000, 1e5, 4e6, 1e8 } do
				expect(nails(chance)).toBeNear(Config.hammerLuckNails(chance), 1e-6)
			end
		end)

		it("is the material's hammer's luck, and a luck socket's", function()
			for _, material in Config.MATERIALS do
				local hammer = Config.HAMMER_BY_ID[material.hammer]
				-- (both rounded for display)
				local luck = math.max(1, Config.hammerLuck(material.chance))
				expect(hammer.stats.luck).toBeNear(luck, luck * 0.05 + 0.05)
				if material.specialty == "luck" then
					expect(Parts.luck(material.id)).toBeNear(luck, luck * 0.05 + 0.05)
				end
			end
		end)
	end)

	describe("stash keys", function()
		it("name a material", function()
			local oak = Parts.parse("oak")
			expect(oak and oak.id).toBe("oak")
			expect(Parts.name("oak")).toBe("Oak")
		end)

		it("reject anything else", function()
			for _, bad in
				{
					"nope",
					"oak:gilded",
					"oak:nope",
					"oak:",
					":gilded",
					"",
					5,
					nil,
					{},
					string.rep("a", 80),
				}
			do
				expect(Parts.valid(bad)).toBe(false)
			end
		end)

		it("are as rare as their material", function()
			expect(Parts.chance("oak")).toBe(Config.MATERIAL_BY_ID.oak.chance)
		end)
	end)

	describe("specialties", function()
		it("give every material one, most of them a single stat", function()
			local count: { [string]: number } = {}
			for _, material in Config.MATERIALS do
				local s = material.specialty
				expect(s == "power" or s == "control" or s == "luck" or s == "all").toBe(true)
				count[s] = (count[s] or 0) + 1
				if s == "all" then
					expect(material.boss ~= nil).toBe(true)
				end
			end
			for _, s in { "power", "control", "luck" } do
				expect(count[s]).toBeGreaterThan(#Config.MATERIALS / 4)
			end
			expect(count.all).toBeLessThan(10)
		end)

		it("spread each family over at least three stats", function()
			local seen: { [string]: { [string]: boolean } } = {}
			for _, material in Config.MATERIALS do
				seen[material.family] = seen[material.family] or {}
				seen[material.family][material.specialty] = true
			end
			for _, stats in seen do
				local n = 0
				for s in stats do
					if s ~= "all" then
						n += 1
					end
				end
				expect(n >= 3).toBe(true)
			end
		end)

		it("make a specialist as good in its slot as the material's own hammer was", function()
			for _, material in Config.MATERIALS do
				local own = Config.HAMMER_BY_ID[material.hammer]
				if material.specialty == "power" or material.specialty == "all" then
					expect(Parts.power(material.id)).toBe(own.stats.power)
				end
				if material.specialty == "luck" or material.specialty == "all" then
					expect(Parts.luck(material.id)).toBe(own.stats.luck)
				end
			end
		end)

		it("give PART_OFF of the rest", function()
			local iron = Config.MATERIAL_BY_ID.iron -- power
			expect(iron.specialty).toBe("power")
			local full = Parts.baseControl(iron.chance) - 1
			expect(Parts.control("iron") - 1).toBeNear(full * Config.PART_OFF, 0.006)
			local bamboo = Config.MATERIAL_BY_ID.bamboo -- control
			expect(bamboo.specialty).toBe("control")
			expect(Parts.power("bamboo")).toBeNear(
				Parts.basePower(bamboo.chance) * Config.PART_OFF,
				1
			)
			expect(Parts.control("bamboo")).toBeNear(Parts.baseControl(bamboo.chance), 0.006)
		end)

		it("give a handle a tenth wider windows per tenfold of power, up to CONTROL_MAX", function()
			for _, chance in { 1, 10, 1e3, 1e6, 1e8 } do
				local power = Parts.basePower(chance)
				expect(Parts.baseControl(chance)).toBeNear(
					math.min(
						Config.CONTROL_MAX,
						1 + Config.CONTROL_SCALE * math.log10(1 + power / 10)
					)
				)
			end
			-- far less than power once widened the windows by
			expect(Config.CONTROL_SCALE).toBeLessThan(Config.WINDOW_SCALE)
			expect(Config.CONTROL_MAX).toBeLessThan(Config.WINDOW_MAX)
			-- even the rarest control specialist, unmutated, stays under the cap
			local best = 1
			for _, material in Config.MATERIALS do
				if material.specialty == "control" then
					best = math.max(best, Parts.control(material.id))
				end
			end
			expect(best).toBeLessThan(Config.CONTROL_MAX)
			expect(best).toBeGreaterThan(1.4)
		end)

		it("keep every part's stats in range, rarer specialists better", function()
			local last: { [string]: number } = {}
			for _, material in Config.MATERIALS do
				local id = material.id
				expect(Parts.power(id)).toBeGreaterThan(0)
				expect(Parts.control(id) >= 1 and Parts.control(id) <= Config.CONTROL_MAX).toBe(
					true
				)
				expect(Parts.luck(id) >= 1).toBe(true)
				local s = material.specialty
				local value = if s == "power"
					then Parts.power(id)
					elseif s == "control" then Parts.control(id)
					elseif s == "luck" then Parts.luck(id)
					else nil
				if value then
					expect(value >= (last[s] or 0)).toBe(true)
					last[s] = value
				end
			end
		end)
	end)

	describe("the socket", function()
		it("is worth its luck alone", function()
			for _, key in { "birch", "oak", "nebula", "gold", "iron", "jade" } do
				expect(Parts.score(key, "socket")).toBe(Parts.luck(key))
			end
		end)

		it("is a luck specialist's best slot, as the starter's is", function()
			expect(Config.MATERIAL_BY_ID.birch.specialty).toBe("luck")
			expect(Config.STARTER_BUILD.socket).toBe("birch")
		end)
	end)

	describe("mutations", function()
		it("are gone: no mutated parts and nothing to roll them", function()
			expect((Config :: any).MUTATIONS).toBe(nil)
			expect((Config :: any).MUTATION_BY_ID).toBe(nil)
			expect((Parts :: any).rollMutation).toBe(nil)
			expect((Parts :: any).key).toBe(nil)
			expect(Parts.valid("iron:tempered")).toBe(false)
			-- nor a Mutagen potion to make them likelier
			expect(Config.POTION_KIND_BY_ID.mutagen).toBe(nil)
			for _, segment in Config.WHEEL.segments do
				expect(string.match(segment.potion, "^mutagen") == nil).toBe(true)
			end
		end)
	end)

	describe("sorting the stash", function()
		it("puts the best for a slot first, and skips empty and unknown keys", function()
			local stash = { oak = 2, iron = 1, ["iron:tempered"] = 1, gold = 3, nope = 4, ruby = 0 }
			local heads = Parts.sorted(stash, "head")
			expect(#heads).toBe(3)
			for i = 2, #heads do
				expect(Parts.power(heads[i - 1]) >= Parts.power(heads[i])).toBe(true)
			end
			local sockets = Parts.sorted(stash, "socket")
			expect(sockets[1]).toBe("gold")
			local rarest = Parts.sorted(stash)
			expect(rarest[1]).toBe("gold")
		end)
	end)
end
