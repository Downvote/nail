-- The player's one hammer: a build's stats, name and rarity from its
-- parts; putting parts in and taking them out, Auto Add, and taking apart
-- an old rack of hammers.
return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local Config = T.requireSrc("shared/Config")
	local Parts = T.requireSrc("shared/Logic/Parts")
	local Build = T.requireSrc("shared/Logic/Build")
	local Stats = T.requireSrc("shared/Logic/Stats")
	local Hammers = T.requireSrc("shared/Logic/Hammers")

	local function profile(stash: { [string]: number }?, hammer: any?): any
		return {
			hammer = hammer or {},
			materials = stash or {},
			found = {},
		}
	end

	describe("a build", function()
		it("takes power from its head, control from its handle and luck from its socket", function()
			local parts = { head = "iron", handle = "bamboo", socket = "gold" }
			local t = Build.template(parts)
			expect(t.stats.power).toBe(Parts.power("iron"))
			expect(t.stats.control).toBe(Parts.control("bamboo"))
			expect(t.stats.luck).toBe(Parts.luck("gold"))
			expect((t :: any).effects).toBe(nil)
			local stats = Stats.forTemplate(t)
			expect(stats.strike).toBeNear(Stats.multiplier(Parts.power("iron")))
			expect(stats.window).toBe(Parts.control("bamboo"))
			expect(stats.luck).toBe(Parts.luck("gold"))
		end)

		it("strikes like the rarity its head's power matches", function()
			local t = Build.template({ head = "iron", handle = "oak", socket = "oak" })
			expect(t.rank).toBeNear(Config.MATERIAL_BY_ID.iron.chance, 1)
			local weak = Build.template({ head = "gold", handle = "oak", socket = "oak" }) -- gold is luck
			expect(weak.rank).toBeLessThan(Config.MATERIAL_BY_ID.gold.chance)
		end)

		it("times its nails by its handle's rarity", function()
			local t = Build.template({ head = "iron", handle = "bamboo", socket = "oak" })
			local bamboo = Config.MATERIAL_BY_ID.bamboo.chance
			expect(t.handleRank).toBe(bamboo)
			expect(Stats.forTemplate(t).handleRank).toBe(bamboo)
			-- whatever the head
			local other = Build.template({ head = "balsa", handle = "bamboo", socket = "oak" })
			expect(Stats.forTemplate(other).handleRank).toBe(bamboo)
			-- a material's own hammer (no parts): its own rarity
			local own = Stats.forTemplate(Config.HAMMER_BY_ID.ruby)
			expect(own.handleRank).toBe(own.rank)
		end)

		it("three specialists of a rarity match that rarity's own hammer", function()
			-- diamond: power, aquamarine-ish handle, ruby socket are near enough in rarity
			local own = Stats.forTemplate(Config.HAMMER_BY_ID.ruby)
			local built = Stats.forTemplate(
				Build.template({ head = "ruby", handle = "ruby", socket = "ruby" })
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
			expect(Build.chance({ head = "balsa", handle = "balsa", socket = "oak" })).toBeNear(
				(2 * 2 * 4) ^ (1 / 3),
				1e-6
			)
		end)

		it(
			"is named after its head, or after the material's own hammer when one material fills it",
			function()
				expect(Build.name({ head = "ruby", handle = "oak", socket = "jade" })).toBe(
					"Ruby Hammer"
				)
				expect(Build.name({
					head = "titanobsidian",
					handle = "titanobsidian",
					socket = "titanobsidian",
				})).toBe(Config.HAMMER_BY_ID.titanobsidian.name)
				expect(Build.describe({ head = "ruby", handle = "oak", socket = "jade" })).toBe(
					"Ruby head, Oak handle, Jade socket."
				)
			end
		)

		it("has an id that names it again", function()
			local parts = { head = "ruby", handle = "oak", socket = "jade" }
			local t = Build.template(parts)
			local back = Build.fromId(t.id)
			expect(back.head).toBe("ruby")
			expect(back.handle).toBe("oak")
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
		it("is the commonest power, control and luck materials", function()
			local first: { [string]: string } = {}
			for _, material in Config.MATERIALS do
				first[material.specialty] = first[material.specialty] or material.id
			end
			expect(Config.STARTER_BUILD.head).toBe(first.power)
			expect(Config.STARTER_BUILD.handle).toBe(first.control)
			expect(Config.STARTER_BUILD.socket).toBe(first.luck)
			expect(Build.template(Config.STARTER_BUILD).rarity).toBe("Common")
		end)
	end)

	describe("the hammer", function()
		it("works as the starter build where a slot is empty", function()
			local p = profile(nil, { head = "iron" })
			local main = Build.main(p)
			expect(main.id).toBe(Build.MAIN_ID)
			expect(main.head).toBe("iron")
			expect(main.handle).toBe(Config.STARTER_BUILD.handle)
			expect(main.socket).toBe(Config.STARTER_BUILD.socket)
			expect(Hammers.equipped(p).head).toBe("iron")
			-- something that is no part counts as empty
			expect(Build.parts({ head = "nope" }).head).toBe(Config.STARTER_BUILD.head)
		end)

		it("takes parts out of the stash into its slots", function()
			local p = profile({ iron = 2 })
			expect(Build.set(p, { head = "iron" })).toBe(true)
			expect(p.hammer.head).toBe("iron")
			expect(p.materials.iron).toBe(1)
			expect(Hammers.template(Build.main(p)).stats.power).toBe(Parts.power("iron"))
		end)

		it("puts the parts it had back when others go in", function()
			local p = profile({ oak = 1 }, { head = "iron", socket = "jade" })
			expect(Build.set(p, { head = "oak", socket = "jade" })).toBe(true)
			expect(p.hammer.head).toBe("oak")
			expect(p.hammer.socket).toBe("jade")
			expect(p.materials.oak).toBe(nil)
			expect(p.materials.iron).toBe(1)
			expect(p.materials.jade).toBe(nil)
		end)

		it("empties a slot without a pick, its part back in the stash", function()
			local p = profile({ gold = 1 }, { socket = "gold" })
			expect(Build.set(p, {})).toBe(true)
			expect(p.hammer.socket).toBe(nil)
			expect(p.materials.gold).toBe(2)
		end)

		it("can move a part from one slot to another", function()
			local p = profile({}, { head = "oak" })
			expect(Build.set(p, { handle = "oak" })).toBe(true)
			expect(p.hammer.head).toBe(nil)
			expect(p.hammer.handle).toBe("oak")
			expect(p.materials.oak).toBe(nil)
		end)

		it(
			"won't take more than the stash and the hammer hold, a non-part or the same parts",
			function()
				local p = profile({ oak = 1 }, { head = "oak" })
				local _, short = Build.canSet(p, { head = "oak", handle = "iron" })
				expect(short).toBe("short")
				local _, many = Build.canSet(p, { head = "oak", handle = "oak", socket = "oak" })
				expect(many).toBe("short")
				local _, bad = Build.canSet(p, { handle = "oak:nope" })
				expect(bad).toBe("invalid")
				local _, same = Build.canSet(p, { head = "oak" })
				expect(same).toBe("same")
				-- nothing changes when it can't
				expect(Build.set(p, { head = "oak", handle = "iron" })).toBe(false)
				expect(p.materials.oak).toBe(1)
				expect(p.hammer.head).toBe("oak")
				expect(p.hammer.handle).toBe(nil)
				-- two of what it has two of, between the stash and the hammer
				expect((Build.canSet(p, { head = "oak", handle = "oak" }))).toBe(true)
			end
		)

		it("can hold one material in two slots, each copy out of the stash", function()
			local p = profile({ nebula = 2 })
			Build.set(p, { head = "nebula", socket = "nebula" })
			expect(p.materials.nebula).toBe(nil)
			expect((Build.canSet(p, { head = "nebula", handle = "nebula", socket = "nebula" }))).toBe(
				false
			)
		end)

		it("counts the stash and the hammer's own parts as its pool", function()
			local p = profile({ oak = 2 }, { head = "oak", socket = "jade" })
			local pool = Build.pool(p)
			expect(pool.oak).toBe(3)
			expect(pool.jade).toBe(1)
			-- the profile is left alone
			expect(p.materials.oak).toBe(2)
		end)

		it("gathers broken materials into the stash", function()
			local p = profile()
			Build.gather(p, "oak")
			Build.gather(p, "oak")
			Build.gather(p, "oak:gilded") -- a mutated key: no longer a part
			Build.gather(p, "nope")
			expect(p.materials.oak).toBe(2)
			expect(p.materials["oak:gilded"]).toBe(nil)
			expect(p.materials.nope).toBe(nil)
			expect(p.found["oak:gilded"]).toBe(nil)
		end)
	end)

	describe("Auto Add", function()
		it("picks the best of the stash", function()
			local p = profile({ oak = 3, iron = 1, bamboo = 1, gold = 1 })
			local picks = Build.autoPicks(p)
			expect(picks.head).toBe("iron")
			expect(picks.handle).toBe("bamboo")
			expect(picks.socket).toBe("gold")
			-- and Combine makes the hammer those
			expect(Build.set(p, picks)).toBe(true)
			expect(p.hammer.head).toBe("iron")
			expect(p.materials.iron).toBe(nil)
			expect(p.materials.oak).toBe(3)
		end)

		it("swaps a better part in and the old one back to the stash", function()
			local p = profile({ ruby = 1 }, { head = "iron" })
			Build.set(p, Build.autoPicks(p))
			expect(p.hammer.head).toBe("ruby")
			expect(p.materials.iron).toBe(1)
			expect(p.materials.ruby).toBe(nil)
		end)

		it("keeps the parts in when nothing beats them", function()
			local p = profile(
				{ oak = 1 },
				{ head = "nebula", handle = "nebula", socket = "nebula" }
			)
			local ok, why = Build.canSet(p, Build.autoPicks(p))
			expect(ok).toBe(false)
			expect(why).toBe("same")
		end)

		it(
			"leaves a slot empty rather than fill it with nothing better than the starter's part",
			function()
				local p = profile({ [Config.STARTER_BUILD.head] = 1 })
				expect(Build.autoPicks(p).head).toBe(nil)
			end
		)

		it("says when it has a part to put in", function()
			-- a better head in the stash
			expect(Build.canImprove(profile({ ruby = 1 }, { head = "iron" }))).toBe(true)
			-- an empty slot it can fill
			expect(Build.canImprove(profile({ iron = 1 }))).toBe(true)
			-- nothing better than what's in
			expect(
				Build.canImprove(
					profile({ oak = 1 }, { head = "nebula", handle = "nebula", socket = "nebula" })
				)
			).toBe(false)
			-- only the starter's own part: nothing to put in
			expect(Build.canImprove(profile({ [Config.STARTER_BUILD.head] = 1 }))).toBe(false)
			-- after Auto Add and Combine, nothing more
			local p = profile({ oak = 3, iron = 1, bamboo = 1, gold = 1 })
			Build.set(p, Build.autoPicks(p))
			expect(Build.canImprove(p)).toBe(false)
		end)

		it("never loses or makes a part", function()
			local p = profile(
				{ oak = 2, iron = 1, void = 1, gold = 1 },
				{ head = "ruby", socket = "jade" }
			)
			local function total(): number
				local n = 0
				for _, count in p.materials do
					n += count
				end
				for _, slot in Parts.SLOTS do
					if p.hammer[slot] then
						n += 1
					end
				end
				return n
			end
			local before = total()
			Build.set(p, Build.autoPicks(p))
			expect(total()).toBe(before)
		end)
	end)

	describe("an old rack", function()
		it("keeps the equipped hammer and takes the others apart into the stash", function()
			local stash = { oak = 1 }
			local hammer = Build.unrack({
				{ id = "h1", head = "pine", handle = "balsa", socket = "birch" },
				{ id = "h2", head = "iron", handle = "oak", socket = "gold" },
				{ id = "h3", head = "nope", handle = "oak", socket = "oak" },
			}, "h2", stash)
			expect(hammer.head).toBe("iron")
			expect(hammer.handle).toBe("oak")
			expect(hammer.socket).toBe("gold")
			expect(stash.pine).toBe(1)
			expect(stash.balsa).toBe(1)
			expect(stash.birch).toBe(1)
			expect(stash.oak).toBe(3)
			expect(stash.nope).toBe(nil)
			expect(stash.iron).toBe(nil)
		end)

		it("keeps the first hammer when the equipped one is gone", function()
			local stash = {}
			local hammer = Build.unrack({
				{ id = "h4", head = "ruby", handle = "ruby", socket = "ruby" },
				{ id = "h5", head = "jade", handle = "jade", socket = "jade" },
			}, "h9", stash)
			expect(hammer.head).toBe("ruby")
			expect(stash.jade).toBe(3)
			expect(Build.unrack({}, nil, stash).head).toBe(nil)
		end)
	end)

	describe("cleanFound", function()
		it("keeps real parts and adds every part in the hammer", function()
			local found = Build.cleanFound(
				{ oak = true, ["iron:gilded"] = true, nope = true, ruby = false },
				{ head = "jade", socket = "gold" }
			)
			expect(found.oak).toBe(true)
			expect(found["iron:gilded"]).toBe(nil) -- mutated keys are no longer parts
			expect(found.nope).toBe(nil)
			expect(found.ruby).toBe(nil)
			expect(found.jade).toBe(true)
			expect(found.gold).toBe(true)
		end)

		it(
			'drops the materials removed from the game (request: "Drop those from the game")',
			function()
				-- a saved hammer still holding one loads with that slot empty
				-- (PlayerData keeps only Parts.valid keys)
				expect(Parts.valid("coral")).toBe(false)
				expect(Parts.valid("frostbirch")).toBe(false)
				local found = Build.cleanFound(
					{ oak = true, coral = true, labradorite = true },
					{ head = "oak" }
				)
				expect(found.oak).toBe(true)
				expect(found.coral).toBe(nil)
				expect(found.labradorite).toBe(nil)
			end
		)

		it("rebuilds from the hammer when the stored set is missing or malformed", function()
			for _, raw in { nil, 5, "x" } do
				local found = Build.cleanFound(raw, { head = "oak" })
				expect(found.oak).toBe(true)
			end
		end)
	end)

	describe("Auto Add's picks", function()
		it("puts the best part for each slot in it", function()
			local picks = Build.autoAdd({ oak = 3, iron = 1, bamboo = 1, gold = 1, birch = 1 })
			expect(picks.head).toBe("iron")
			expect(picks.handle).toBe("bamboo")
			expect(picks.socket).toBe("gold")
		end)

		it("gives a part best in two slots to the one it matters more for", function()
			-- one void, best as head and as socket: it goes where the other
			-- choice (iron) would fall furthest short of it
			local picks = Build.autoAdd({ void = 1, iron = 1, oak = 1 })
			local asHead = Parts.score("iron", "socket") / Parts.score("void", "socket")
			local asSocket = Parts.score("iron", "head") / Parts.score("void", "head")
			local voidSlot = if asSocket > asHead then "socket" else "head"
			expect((picks :: any)[voidSlot]).toBe("void")
			expect((picks :: any)[if voidSlot == "head" then "socket" else "head"]).toBe("iron")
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

		it("leaves out what is no longer a part (an old mutated key)", function()
			local picks = Build.autoAdd({ iron = 1, ["iron:tempered"] = 1, oak = 2 })
			for _, slot in { "head", "handle", "socket" } do
				expect((picks :: any)[slot] == "iron:tempered").toBe(false)
			end
		end)
	end)
end
