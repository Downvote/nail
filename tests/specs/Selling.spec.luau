-- Selling: auto-sold duplicates, selling by rarity, and the found set that
-- keeps the collection whole when hammers are sold.
return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local Config = T.requireSrc("shared/Config")
	local Hammers = T.requireSrc("shared/Logic/Hammers")
	local Selling = T.requireSrc("shared/Logic/Selling")

	local function hammer(id: string, template: string)
		return { id = id, template = template }
	end

	-- A profile with just the fields selling reads.
	local function profile(hammers: { any }, equipped: string?, autoSell: boolean?): any
		return {
			hammers = hammers,
			equipped = equipped or (hammers[1] and hammers[1].id) or "",
			autoSell = if autoSell == nil then true else autoSell,
			found = {},
			favorites = {},
		}
	end

	local function contains(list: { string }, value: string): boolean
		return table.find(list, value) ~= nil
	end

	describe("isAutoSold", function()
		it("sells a copy of a kind you own", function()
			local p = profile({ hammer("h1", "rusty"), hammer("h2", "fossil") })
			expect(Selling.isAutoSold(p, "fossil")).toBe(true)
		end)

		it("keeps a kind you don't own", function()
			local p = profile({ hammer("h1", "rusty") })
			expect(Selling.isAutoSold(p, "fossil")).toBe(false)
		end)

		it("keeps everything with auto-sell off", function()
			local p = profile({ hammer("h1", "rusty"), hammer("h2", "fossil") }, nil, false)
			expect(Selling.isAutoSold(p, "fossil")).toBe(false)
			expect(Selling.isAutoSold(p, "rusty")).toBe(false)
		end)
	end)

	describe("planRarity", function()
		it("leaves out a hammer trained past level 1", function()
			local p = profile({ hammer("h1", "rusty"), hammer("h2", "pine"), hammer("h3", "pine") })
			p.hammers[2].level = 4
			local plan = Selling.planRarity(p, "Common")
			expect(contains(plan.ids, "h2")).toBe(false)
			expect(contains(plan.ids, "h3")).toBe(true)
		end)

		it("leaves out the equipped hammer and starred ones", function()
			local p = profile({
				hammer("h1", "rusty"),
				hammer("h2", "pine"),
				hammer("h3", "rusty"),
				hammer("h4", "pine"),
				hammer("h5", "fossil"),
			}, "h2")
			p.favorites.h3 = true
			local plan = Selling.planRarity(p, "Common")
			expect(#plan.ids).toBe(2)
			expect(contains(plan.ids, "h1")).toBe(true)
			expect(contains(plan.ids, "h4")).toBe(true)
			expect(contains(plan.ids, "h2")).toBe(false) -- equipped
			expect(contains(plan.ids, "h3")).toBe(false) -- starred
			expect(contains(plan.ids, "h5")).toBe(false) -- Rare
		end)

		it("totals what each hammer sells for", function()
			local hammers = {
				hammer("h1", "rusty"),
				hammer("h2", "fossil"),
				hammer("h3", "emerald"),
				hammer("h4", "fossil"),
				hammer("h5", "silver"),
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
			expect(plan.total >= Config.RARITY_BY_ID.Rare.scrapValue * 3).toBe(true)
		end)

		it("never sells the hammer it falls back to as equipped", function()
			-- an equipped id that matches nothing: the first hammer counts as equipped
			local p = profile({ hammer("h1", "rusty"), hammer("h2", "pine") }, "gone")
			local plan = Selling.planRarity(p, "Common")
			expect(#plan.ids).toBe(1)
			expect(plan.ids[1]).toBe("h2")
		end)

		it("sells nothing for an unknown rarity", function()
			local p = profile({ hammer("h1", "rusty"), hammer("h2", "pine") }, "h1")
			local plan = Selling.planRarity(p, "Nope")
			expect(#plan.ids).toBe(0)
			expect(plan.total).toBe(0)
			expect(#Selling.planRarity(p, "common").ids).toBe(0) -- ids are case-sensitive
		end)

		it("sells nothing when there's nothing of that rarity", function()
			local p = profile({ hammer("h1", "rusty"), hammer("h2", "pine") }, "h1")
			local plan = Selling.planRarity(p, "Mythic")
			expect(#plan.ids).toBe(0)
			expect(plan.total).toBe(0)
		end)
	end)

	describe("removeHammers", function()
		it("takes exactly the planned hammers and keeps the rest in order", function()
			local p = profile({
				hammer("h1", "rusty"),
				hammer("h2", "pine"),
				hammer("h3", "rusty"),
				hammer("h4", "pine"),
				hammer("h5", "fossil"),
			}, "h2")
			p.favorites.h3 = true
			local plan = Selling.planRarity(p, "Common")
			expect(Selling.removeHammers(p, plan.ids)).toBe(2)
			expect(#p.hammers).toBe(3)
			expect(p.hammers[1].id).toBe("h2")
			expect(p.hammers[2].id).toBe("h3")
			expect(p.hammers[3].id).toBe("h5")
			expect(p.hammers[4]).toBe(nil)
		end)

		it("ignores ids that aren't on the rack", function()
			local p = profile({ hammer("h1", "rusty"), hammer("h2", "pine") })
			expect(Selling.removeHammers(p, { "h9" })).toBe(0)
			expect(#p.hammers).toBe(2)
		end)
	end)

	describe("cleanFound", function()
		it("keeps known kinds and adds every owned hammer's kind", function()
			local found = Selling.cleanFound(
				{ fossil = true, nope = true, void = false, [3] = true },
				{ hammer("h1", "rusty"), hammer("h2", "dragonscale") }
			)
			expect(found.fossil).toBe(true)
			expect(found.rusty).toBe(true)
			expect(found.dragonscale).toBe(true)
			expect(found.nope).toBe(nil) -- not a template
			expect(found.void).toBe(nil) -- not true
			local n = 0
			for _ in found do
				n += 1
			end
			expect(n).toBe(3)
		end)

		it("rebuilds from the rack when the stored set is missing or malformed", function()
			local hammers = { hammer("h1", "rusty"), hammer("h2", "pine"), hammer("h3", "ghost") }
			local function check(raw: any)
				local found = Selling.cleanFound(raw, hammers)
				expect(found.rusty).toBe(true)
				expect(found.pine).toBe(true)
				expect(found.ghost).toBe(nil) -- an unknown template isn't counted
			end
			check(nil)
			check("rusty")
			check(5)
			check({})
			check({ "rusty", "pine" }) -- a list, not a set
		end)

		it("remembers a kind after its last hammer is sold", function()
			local p = profile({ hammer("h1", "rusty"), hammer("h2", "pine") }, "h1")
			p.found = Selling.cleanFound(nil, p.hammers)
			Selling.removeHammers(p, Selling.planRarity(p, "Common").ids)
			local found = Selling.cleanFound(p.found, p.hammers)
			expect(#p.hammers).toBe(1)
			expect(found.pine).toBe(true)
		end)
	end)
end
