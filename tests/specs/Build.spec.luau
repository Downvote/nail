-- Building hammers: a build's stats, name and rarity from its parts;
-- checking, spending and Auto Add.
return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local Config = T.requireSrc("shared/Config")
	local Parts = T.requireSrc("shared/Logic/Parts")
	local Build = T.requireSrc("shared/Logic/Build")
	local Stats = T.requireSrc("shared/Logic/Stats")
	local Hammers = T.requireSrc("shared/Logic/Hammers")

	local function profile(stash: { [string]: number }?): any
		return {
			hammers = { { id = "h1", head = "pine", handle = "balsa", socket = "birch" } },
			equipped = "h1",
			nextHammerId = 2,
			materials = stash or {},
			found = {},
			favorites = {},
		}
	end

	describe("a build", function()
		it(
			"takes power from its head, control from its handle, luck and ability from its socket",
			function()
				local parts = { head = "iron", handle = "bamboo", socket = "gold" }
				local t = Build.template(parts)
				expect(t.stats.power).toBe(Parts.power("iron"))
				expect(t.stats.control).toBe(Parts.control("bamboo"))
				expect(t.stats.luck).toBe(Parts.luck("gold"))
				expect(t.effects[1].kind).toBe(Config.MATERIAL_BY_ID.gold.effects[1].kind)
				local stats = Stats.forTemplate(t)
				expect(stats.strike).toBeNear(Stats.multiplier(Parts.power("iron")))
				expect(stats.window).toBe(Parts.control("bamboo"))
				expect(stats.luck).toBe(Parts.luck("gold"))
			end
		)

		it("strikes like the rarity its head's power matches", function()
			local t = Build.template({ head = "iron", handle = "oak", socket = "oak" })
			expect(t.rank).toBeNear(Config.MATERIAL_BY_ID.iron.chance, 1)
			local weak = Build.template({ head = "gold", handle = "oak", socket = "oak" }) -- gold is luck
			expect(weak.rank).toBeLessThan(Config.MATERIAL_BY_ID.gold.chance)
		end)

		it("three specialists of a rarity match that rarity's own hammer", function()
			-- diamond: power, aquamarine-ish handle, ruby socket are near enough in rarity
			local own = Stats.forTemplate(Config.HAMMER_BY_ID.ruby)
			local built = Stats.forTemplate(
				Build.template({ head = "ruby:tempered", handle = "ruby", socket = "ruby" })
			)
			expect(built.luck).toBe(own.luck) -- ruby is a luck specialist
		end)

		it("is as rare as its parts on a log scale", function()
			expect(Build.chance({ head = "fossil", handle = "fossil", socket = "fossil" })).toBe(
				100
			)
			expect(Build.template({ head = "fossil", handle = "fossil", socket = "fossil" }).rarity).toBe(
				"Rare"
			)
			expect(Build.chance({ head = "balsa", handle = "balsa", socket = "oak:gilded" })).toBeNear(
				(2 * 2 * 4 * 200) ^ (1 / 3),
				1e-6
			)
		end)

		it(
			"is named after its head, or after the material's own hammer when one material fills it",
			function()
				expect(Build.name({ head = "ruby", handle = "oak", socket = "jade" })).toBe(
					"Ruby Hammer"
				)
				expect(Build.name({ head = "ruby:gilded", handle = "oak", socket = "jade" })).toBe(
					"Gilded Ruby Hammer"
				)
				expect(
					Build.name({
						head = "titanobsidian",
						handle = "titanobsidian",
						socket = "titanobsidian",
					})
				).toBe(Config.HAMMER_BY_ID.titanobsidian.name)
				expect(Build.describe({ head = "ruby", handle = "oak:polished", socket = "jade" })).toBe(
					"Ruby head, Polished Oak handle, Jade socket."
				)
			end
		)

		it("has an id that names it again", function()
			local parts = { head = "ruby", handle = "oak:polished", socket = "jade" }
			local t = Build.template(parts)
			local back = Build.fromId(t.id)
			expect(back.head).toBe("ruby")
			expect(back.handle).toBe("oak:polished")
			expect(back.socket).toBe("jade")
			expect(Build.fromId("ruby")).toBe(nil)
			expect(Build.fromId("b:ruby|nope|jade")).toBe(nil)
			expect(Build.fromId("b:ruby|oak")).toBe(nil)
			expect(Build.template(parts)).toBe(t) -- kept
		end)

		it("falls back to the starter build for unknown parts", function()
			expect(Build.template({ head = "nope", handle = "oak", socket = "oak" }).id).toBe(
				Build.template(Config.STARTER_BUILD).id
			)
		end)

		it("comes from a material's own hammer as that material everywhere", function()
			local parts = Build.fromTemplate("ruby")
			expect(parts.head).toBe("ruby")
			expect(parts.handle).toBe("ruby")
			expect(parts.socket).toBe("ruby")
			local starter = Build.fromTemplate("rusty")
			expect(starter.head).toBe(Config.STARTER_BUILD.head)
		end)
	end)

	describe("the starter build", function()
		it("is the commonest power, control and ability materials", function()
			local first: { [string]: string } = {}
			for _, material in Config.MATERIALS do
				first[material.specialty] = first[material.specialty] or material.id
			end
			expect(Config.STARTER_BUILD.head).toBe(first.power)
			expect(Config.STARTER_BUILD.handle).toBe(first.control)
			expect(Config.STARTER_BUILD.socket).toBe(first.ability)
			expect(Build.template(Config.STARTER_BUILD).rarity).toBe("Common")
		end)
	end)

	describe("building", function()
		it("needs every part in the stash, twice for a part used twice", function()
			local p = profile({ oak = 1, iron = 1 })
			local ok, why = Build.check(p, { head = "iron", handle = "oak", socket = "oak" })
			expect(ok).toBe(false)
			expect(why).toBe("short")
			p.materials.oak = 2
			expect((Build.check(p, { head = "iron", handle = "oak", socket = "oak" }))).toBe(true)
			local _, bad = Build.check(p, { head = "iron", handle = "oak", socket = "oak:nope" })
			expect(bad).toBe("invalid")
		end)

		it("won't build onto a full rack", function()
			local p = profile({ oak = 3 })
			for i = 2, Config.MAX_HAMMERS do
				table.insert(
					p.hammers,
					{ id = `h{i}`, head = "oak", handle = "oak", socket = "oak" }
				)
			end
			local ok, why = Build.check(p, { head = "oak", handle = "oak", socket = "oak" })
			expect(ok).toBe(false)
			expect(why).toBe("full")
		end)

		it("spends the parts and racks the hammer", function()
			local p = profile({ oak = 2, iron = 1, ["gold:charmed"] = 2 })
			local hammer = Build.make(p, { head = "iron", handle = "oak", socket = "gold:charmed" })
			expect(hammer.id).toBe("h2")
			expect(hammer.head).toBe("iron")
			expect(hammer.socket).toBe("gold:charmed")
			expect(p.nextHammerId).toBe(3)
			expect(#p.hammers).toBe(2)
			expect(p.materials.iron).toBe(nil)
			expect(p.materials.oak).toBe(1)
			expect(p.materials["gold:charmed"]).toBe(1)
			expect(Hammers.template(hammer).stats.luck).toBe(Parts.luck("gold:charmed"))
			-- nothing spent when it can't be built
			expect(Build.make(p, { head = "iron", handle = "oak", socket = "oak" })).toBe(nil)
			expect(p.materials.oak).toBe(1)
		end)

		it("gathers broken materials into the stash", function()
			local p = profile()
			Build.gather(p, "oak")
			Build.gather(p, "oak")
			Build.gather(p, "oak:gilded")
			Build.gather(p, "nope")
			expect(p.materials.oak).toBe(2)
			expect(p.materials["oak:gilded"]).toBe(1)
			expect(p.materials.nope).toBe(nil)
			expect(p.found["oak:gilded"]).toBe(true)
		end)
	end)

	describe("Auto Add", function()
		it("puts the best part for each slot in it", function()
			local picks = Build.autoAdd({ oak = 3, iron = 1, bamboo = 1, gold = 1, birch = 1 })
			expect(picks.head).toBe("iron")
			expect(picks.handle).toBe("bamboo")
			expect(picks.socket).toBe("gold")
		end)

		it("gives a part best in two slots to the one it matters more for", function()
			-- one void: luck specialist, but its off-specialty power still beats iron.
			-- the socket loses far more without it than the head does
			local picks = Build.autoAdd({ void = 1, iron = 1, oak = 1 })
			expect(picks.socket).toBe("void")
			expect(picks.head).toBe("iron")
			expect(picks.handle).toBe("oak")
		end)

		it("uses a part twice when there are two of it", function()
			local picks = Build.autoAdd({ nebula = 3 })
			expect(picks.head).toBe("nebula")
			expect(picks.handle).toBe("nebula")
			expect(picks.socket).toBe("nebula")
		end)

		it("leaves slots empty when the stash runs out", function()
			local picks = Build.autoAdd({ oak = 1 })
			local filled = 0
			for _, slot in Parts.SLOTS do
				if (picks :: any)[slot] then
					filled += 1
				end
			end
			expect(filled).toBe(1)
			local none = Build.autoAdd({})
			expect(none.head).toBe(nil)
			expect(none.handle).toBe(nil)
			expect(none.socket).toBe(nil)
		end)

		it("prefers a mutated part when it is better", function()
			local picks = Build.autoAdd({ iron = 1, ["iron:tempered"] = 1, oak = 2 })
			expect(picks.head).toBe("iron:tempered")
		end)
	end)
end
