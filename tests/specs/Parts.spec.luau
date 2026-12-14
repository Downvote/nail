-- Hammer parts: what each material gives in each slot, its specialty, its
-- ability and the mutations it breaks with.
return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local Config = T.requireSrc("shared/Config")
	local Parts = T.requireSrc("shared/Logic/Parts")
	local Effects = T.requireSrc("shared/Logic/Effects")

	describe("luck", function()
		-- nails a 1-in-X hammer takes, on average, to find anything as rare as itself
		local function nails(chance: number): number
			return chance / Config.hammerLuck(chance)
		end

		it("takes longer to climb the rarer the hammer", function()
			expect(nails(10)).toBeNear(8, 0.01)
			local prev, prevStep = nails(10), 0
			for d = 2, 8 do
				local n = nails(10 ^ d)
				expect(n).toBeGreaterThan(prev)
				-- and each decade adds more nails than the one before
				expect(n - prev).toBeGreaterThan(prevStep)
				prev, prevStep = n, n - prev
			end
			expect(nails(1e8)).toBeGreaterThan(1500)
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

		it("comes from nothing else: no luck abilities", function()
			for _, material in Config.MATERIALS do
				for _, effect in material.effects do
					expect(effect.kind ~= "luckyPerfect").toBe(true)
					expect((effect :: any).luck).toBe(nil)
				end
			end
		end)
	end)

	describe("stash keys", function()
		it("name a material, or a material and its mutation", function()
			local oak, none = Parts.parse("oak")
			expect(oak.id).toBe("oak")
			expect(none).toBe(nil)
			local gilded, mutation = Parts.parse("oak:gilded")
			expect(gilded.id).toBe("oak")
			expect(mutation.id).toBe("gilded")
			expect(Parts.key("oak", "gilded")).toBe("oak:gilded")
			expect(Parts.key("oak")).toBe("oak")
			expect(Parts.name("oak:gilded")).toBe("Gilded Oak")
		end)

		it("reject anything else", function()
			for _, bad in
				{
					"nope",
					"oak:nope",
					"oak:",
					":gilded",
					"oak:gilded:x",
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

		it("make a mutated part rarer by its mutation's chance", function()
			expect(Parts.chance("oak")).toBe(Config.MATERIAL_BY_ID.oak.chance)
			expect(Parts.chance("oak:gilded")).toBe(
				Config.MATERIAL_BY_ID.oak.chance * Config.MUTATION_BY_ID.gilded.chance
			)
		end)
	end)

	describe("specialties", function()
		it("give every material one, most of them a single stat", function()
			local count: { [string]: number } = {}
			for _, material in Config.MATERIALS do
				local s = material.specialty
				expect(
					s == "power" or s == "control" or s == "luck" or s == "ability" or s == "all"
				).toBe(true)
				count[s] = (count[s] or 0) + 1
				if s == "all" then
					expect(material.boss ~= nil).toBe(true)
				end
			end
			for _, s in { "power", "control", "luck", "ability" } do
				expect(count[s]).toBeGreaterThan(#Config.MATERIALS / 6)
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

	describe("abilities", function()
		it("are on every material", function()
			for _, material in Config.MATERIALS do
				expect(#material.effects >= 1).toBe(true)
				for _, effect in material.effects do
					expect(Effects.NAMES[effect.kind] ~= nil).toBe(true)
					expect(Effects.describe(effect) ~= "").toBe(true)
				end
			end
		end)

		it("work at full strength only in an ability specialist's socket", function()
			local birch = Config.MATERIAL_BY_ID.birch
			expect(birch.specialty).toBe("ability")
			expect(Parts.abilityStrength("birch")).toBe(1)
			expect(Parts.effects("birch")[1].value).toBe(birch.effects[1].value)
			expect(Parts.abilityStrength("oak")).toBe(Config.ABILITY_OFF)
			expect(Parts.effects("oak")[1].value).toBeNear(
				Config.MATERIAL_BY_ID.oak.effects[1].value * Config.ABILITY_OFF,
				0.001
			)
			expect(Parts.abilityStrength("birch:runed")).toBeNear(
				Config.MUTATION_BY_ID.runed.ability
			)
		end)

		it("scale sensibly", function()
			local tap = { kind = "doubleTap", value = 1, every = 10 }
			expect(Effects.scale(tap, 2).every).toBe(5)
			expect(Effects.scale(tap, 0.5).every).toBe(20)
			expect(Effects.scale(tap, 100).every).toBe(2)
			local frenzy = { kind = "frenzy", value = 2, every = 30, duration = 10 }
			local strong = Effects.scale(frenzy, 2)
			expect(strong.value).toBe(3)
			expect(strong.luck).toBe(nil)
			expect(strong.every).toBe(15)
			expect(strong.duration).toBe(10)
			local revive = { kind = "revive", value = 1, keep = 0.5 }
			expect(Effects.scale(revive, 0.6).value).toBe(1)
			expect(Effects.scale(revive, 3).value).toBe(2)
			expect(Effects.scale(revive, 3).keep).toBe(1)
			expect(Effects.scale({ kind = "ironWill", value = 0.5 }, 3).value).toBe(0.9)
			expect(Effects.scale({ kind = "doubleFind", value = 0.5 }, 1).value).toBe(0.5)
			expect(Effects.scale({ kind = "doubleFind", value = 0.4 }, 3).value).toBe(1)
		end)

		it("Gilded is a chance to double a break's materials, never past certain", function()
			expect(Effects.NAMES.doubleFind).toBe("Gilded")
			local flat = Effects.flatten({
				{ kind = "doubleFind", value = 0.6 },
				{ kind = "doubleFind", value = 0.7 },
			})
			expect(flat.doubleFind).toBe(1)
			expect(Effects.describe({ kind = "doubleFind", value = 0.1 })).toBe(
				"10% chance to double the materials earned from a break."
			)
		end)
	end)

	describe("mutations", function()
		it("multiply the part's stats", function()
			local base, tempered = Parts.power("iron"), Parts.power("iron:tempered")
			expect(tempered / base).toBeNear(Config.MUTATION_BY_ID.tempered.power, 0.05)
			-- no mutation touches luck
			for _, mutation in Config.MUTATIONS do
				expect(Parts.luck(`nebula:{mutation.id}`)).toBe(Parts.luck("nebula"))
			end
			expect(Parts.power("iron:charmed")).toBeGreaterThan(base)
			expect(Parts.control("bamboo:balanced")).toBeGreaterThan(Parts.control("bamboo"))
			expect(Parts.control("bamboo:tempered")).toBe(Parts.control("bamboo"))
			expect(Parts.control("nebula:celestial")).toBe(Config.CONTROL_MAX)
		end)

		it("each come up about 1 in its chance, the rest of the time none", function()
			local n = 1000000
			local hits: { [string]: number } = {}
			local none = 0
			for i = 1, n do
				local m = Parts.rollMutation((i - 0.5) / n)
				if m then
					hits[m.id] = (hits[m.id] or 0) + 1
				else
					none += 1
				end
			end
			local expectedNone = 1
			for _, mutation in Config.MUTATIONS do
				expect((hits[mutation.id] or 0) / n).toBeNear(1 / mutation.chance, 0.0002)
				expectedNone -= 1 / mutation.chance
			end
			expect(none / n).toBeNear(expectedNone, 0.0002)
			expect(expectedNone).toBeGreaterThan(0.8)
		end)

		it("have unique ids and readable colours", function()
			local seen = {}
			for _, mutation in Config.MUTATIONS do
				expect(seen[mutation.id]).toBe(nil)
				seen[mutation.id] = true
				expect(string.match(mutation.color, "^#%x%x%x%x%x%x$") ~= nil).toBe(true)
				expect(string.match(mutation.id, "^[%w_]+$") ~= nil).toBe(true)
			end
		end)
	end)

	describe("sorting the stash", function()
		it("puts the best for a slot first, and skips empty and unknown keys", function()
			local stash = { oak = 2, iron = 1, ["iron:tempered"] = 1, gold = 3, nope = 4, ruby = 0 }
			local heads = Parts.sorted(stash, "head")
			expect(heads[1]).toBe("iron:tempered")
			expect(heads[2]).toBe("gold")
			expect(#heads).toBe(4)
			local sockets = Parts.sorted(stash, "socket")
			expect(sockets[1]).toBe("gold")
			local rarest = Parts.sorted(stash)
			expect(rarest[1]).toBe("iron:tempered")
		end)
	end)
end
