-- Selling: auto-sold duplicates, selling by rarity, and the found set that
-- keeps the collection whole when hammers are sold.
return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local Config = T.requireSrc("shared/Config")
	local Hammers = T.requireSrc("shared/Logic/Hammers")
	local Selling = T.requireSrc("shared/Logic/Selling")

	local function hammer(id: string, template: string, mutations: { string }?)
		return { id = id, template = template, mutations = mutations or {} }
	end

	-- A profile with just the fields selling reads.
	local function profile(hammers: { any }, equipped: string?, autoSell: boolean?): any
		return {
			hammers = hammers,
			equipped = equipped or (hammers[1] and hammers[1].id) or "",
			autoSell = if autoSell == nil then true else autoSell,
			found = {},
		}
	end

	local function contains(list: { string }, value: string): boolean
		return table.find(list, value) ~= nil
	end

	describe("isAutoSold", function()
		it("sells a plain copy of a kind you own", function()
			local p = profile({ hammer("h1", "rusty"), hammer("h2", "sledge") })
			expect(Selling.isAutoSold(p, "sledge", {})).toBe(true)
		end)

		it("counts a mutated copy you own as owning the kind", function()
			local p = profile({ hammer("h1", "rusty"), hammer("h2", "sledge", { "heavy" }) })
			expect(Selling.isAutoSold(p, "sledge", {})).toBe(true)
		end)

		it("keeps a kind you don't own", function()
			local p = profile({ hammer("h1", "rusty") })
			expect(Selling.isAutoSold(p, "sledge", {})).toBe(false)
		end)

		it("always keeps a mutated hammer", function()
			local p = profile({ hammer("h1", "rusty"), hammer("h2", "sledge") })
			expect(Selling.isAutoSold(p, "sledge", { "heavy" })).toBe(false)
			expect(Selling.isAutoSold(p, "rusty", { "golden", "swift" })).toBe(false)
		end)

		it("keeps everything with auto-sell off", function()
			local p = profile({ hammer("h1", "rusty"), hammer("h2", "sledge") }, nil, false)
			expect(Selling.isAutoSold(p, "sledge", {})).toBe(false)
			expect(Selling.isAutoSold(p, "rusty", {})).toBe(false)
		end)
	end)

	describe("planRarity", function()
		it("leaves out the equipped hammer and mutated ones", function()
			local p = profile({
				hammer("h1", "rusty"),
				hammer("h2", "claw"),
				hammer("h3", "rusty", { "heavy" }),
				hammer("h4", "claw"),
				hammer("h5", "sledge"),
			}, "h2")
			local plan = Selling.planRarity(p, "Common")
			expect(#plan.ids).toBe(2)
			expect(contains(plan.ids, "h1")).toBe(true)
			expect(contains(plan.ids, "h4")).toBe(true)
			expect(contains(plan.ids, "h2")).toBe(false) -- equipped
			expect(contains(plan.ids, "h3")).toBe(false) -- mutated
			expect(contains(plan.ids, "h5")).toBe(false) -- Rare
		end)

		it("totals what each hammer sells for", function()
			local hammers = {
				hammer("h1", "rusty"),
				hammer("h2", "sledge"),
				hammer("h3", "framer"),
				hammer("h4", "sledge", { "giant" }),
				hammer("h5", "sledge"),
			}
			local p = profile(hammers, "h1")
			local plan = Selling.planRarity(p, "Rare")
			local expected = 0
			for _, h in hammers do
				if contains(plan.ids, h.id) then
					expected += Hammers.scrapValue(h)
				end
			end
			expect(#plan.ids).toBe(3)
			expect(plan.total).toBe(expected)
			expect(plan.total).toBe(Config.RARITY_BY_ID.Rare.scrapValue * 3)
		end)

		it("never sells the hammer it falls back to as equipped", function()
			-- an equipped id that matches nothing: the first hammer counts as equipped
			local p = profile({ hammer("h1", "rusty"), hammer("h2", "claw") }, "gone")
			local plan = Selling.planRarity(p, "Common")
			expect(#plan.ids).toBe(1)
			expect(plan.ids[1]).toBe("h2")
		end)

		it("sells nothing for an unknown rarity", function()
			local p = profile({ hammer("h1", "rusty"), hammer("h2", "claw") }, "h1")
			local plan = Selling.planRarity(p, "Nope")
			expect(#plan.ids).toBe(0)
			expect(plan.total).toBe(0)
			expect(#Selling.planRarity(p, "common").ids).toBe(0) -- ids are case-sensitive
		end)

		it("sells nothing when there's nothing of that rarity", function()
			local p = profile({ hammer("h1", "rusty"), hammer("h2", "claw") }, "h1")
			local plan = Selling.planRarity(p, "Mythic")
			expect(#plan.ids).toBe(0)
			expect(plan.total).toBe(0)
		end)
	end)

	describe("removeHammers", function()
		it("takes exactly the planned hammers and keeps the rest in order", function()
			local p = profile({
				hammer("h1", "rusty"),
				hammer("h2", "claw"),
				hammer("h3", "rusty", { "heavy" }),
				hammer("h4", "claw"),
				hammer("h5", "sledge"),
			}, "h2")
			local plan = Selling.planRarity(p, "Common")
			expect(Selling.removeHammers(p, plan.ids)).toBe(2)
			expect(#p.hammers).toBe(3)
			expect(p.hammers[1].id).toBe("h2")
			expect(p.hammers[2].id).toBe("h3")
			expect(p.hammers[3].id).toBe("h5")
			expect(p.hammers[4]).toBe(nil)
		end)

		it("ignores ids that aren't on the rack", function()
			local p = profile({ hammer("h1", "rusty"), hammer("h2", "claw") })
			expect(Selling.removeHammers(p, { "h9" })).toBe(0)
			expect(#p.hammers).toBe(2)
		end)
	end)

	describe("cleanFound", function()
		it("keeps known kinds and adds every owned hammer's kind", function()
			local found = Selling.cleanFound(
				{ sledge = true, nope = true, void = false, [3] = true },
				{ hammer("h1", "rusty"), hammer("h2", "titan", { "heavy" }) }
			)
			expect(found.sledge).toBe(true)
			expect(found.rusty).toBe(true)
			expect(found.titan).toBe(true)
			expect(found.nope).toBe(nil) -- not a template
			expect(found.void).toBe(nil) -- not true
			local n = 0
			for _ in found do
				n += 1
			end
			expect(n).toBe(3)
		end)

		it("rebuilds from the rack when the stored set is missing or malformed", function()
			local hammers = { hammer("h1", "rusty"), hammer("h2", "claw"), hammer("h3", "ghost") }
			local function check(raw: any)
				local found = Selling.cleanFound(raw, hammers)
				expect(found.rusty).toBe(true)
				expect(found.claw).toBe(true)
				expect(found.ghost).toBe(nil) -- an unknown template isn't counted
			end
			check(nil)
			check("rusty")
			check(5)
			check({})
			check({ "rusty", "claw" }) -- a list, not a set
		end)

		it("remembers a kind after its last hammer is sold", function()
			local p = profile({ hammer("h1", "rusty"), hammer("h2", "claw") }, "h1")
			p.found = Selling.cleanFound(nil, p.hammers)
			Selling.removeHammers(p, Selling.planRarity(p, "Common").ids)
			local found = Selling.cleanFound(p.found, p.hammers)
			expect(#p.hammers).toBe(1)
			expect(found.claw).toBe(true)
		end)
	end)
end
