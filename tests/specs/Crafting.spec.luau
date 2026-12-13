-- Crafting: recipes from the catalogue, what a profile has toward them, and
-- spending the stash and lower hammers on a new one.
return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local Config = T.requireSrc("shared/Config")
	local Crafting = T.requireSrc("shared/Logic/Crafting")

	local function profile(hammers: { any }?, materials: { [string]: number }?): any
		local list = hammers or { { id = "h1", template = "rusty", level = 1, exp = 0 } }
		return {
			hammers = list,
			equipped = list[1].id,
			favorites = {},
			found = {},
			materials = materials or {},
		}
	end

	local function order(template: any): number
		return Config.RARITY_BY_ID[template.rarity].order
	end

	-- Everything a recipe takes, as a full stash and rack (no equipped copy
	-- of a needed hammer: the starter is equipped).
	local function stocked(templateId: string): any
		local recipe = Crafting.recipe(templateId)
		local p = profile()
		for _, need in recipe.needs do
			if need.kind == "material" then
				p.materials[need.id] = (p.materials[need.id] or 0) + need.count
			elseif need.kind == "tier" then
				local list = Crafting.tierMaterials(recipe, need)
				p.materials[list[1].id] = (p.materials[list[1].id] or 0) + need.count
			else
				for i = 1, need.count do
					table.insert(
						p.hammers,
						{ id = `x{need.id}{i}`, template = need.id, level = 1, exp = 0 }
					)
				end
			end
		end
		return p
	end

	describe("recipe", function()
		it("has none for the starter or an unknown id", function()
			expect(Crafting.recipe(Config.STARTER_HAMMER)).toBe(nil)
			expect(Crafting.recipe("nope")).toBe(nil)
		end)

		it("makes a Common from two of its own material and nothing else", function()
			local recipe = Crafting.recipe("balsa")
			expect(#recipe.needs).toBe(1)
			expect(recipe.needs[1].kind).toBe("material")
			expect(recipe.needs[1].id).toBe("balsa")
			expect(recipe.needs[1].count).toBe(2)
		end)

		it("starts with the hammer's own material for every hammer", function()
			for _, template in Config.HAMMERS do
				local recipe = Crafting.recipe(template.id)
				if recipe then
					expect(recipe.needs[1].id).toBe(template.material)
				end
			end
		end)

		it("needs only commoner materials and hammers besides its own", function()
			for _, template in Config.HAMMERS do
				local recipe = Crafting.recipe(template.id)
				if recipe then
					for i, need in recipe.needs do
						if i > 1 and need.kind == "material" then
							expect(Config.MATERIAL_BY_ID[need.id].chance < template.chance).toBe(
								true
							)
						elseif need.kind == "hammer" then
							expect(Config.HAMMER_BY_ID[need.id].chance < template.chance).toBe(true)
							expect(need.id ~= template.id).toBe(true)
						elseif need.kind == "tier" then
							expect(Config.RARITY_BY_ID[need.id].order).toBe(order(template) - 1)
						end
					end
				end
			end
		end)

		it("asks for more the rarer the hammer, and lower hammers from Rare up", function()
			local function total(recipe: any): number
				local n = 0
				for _, need in recipe.needs do
					n += need.count
				end
				return n
			end
			local byOrder: { [number]: number } = {}
			for _, template in Config.HAMMERS do
				local recipe = Crafting.recipe(template.id)
				if recipe and order(template) <= 6 then
					local o = order(template)
					byOrder[o] = math.min(byOrder[o] or math.huge, total(recipe))
					local hammers = 0
					for _, need in recipe.needs do
						if need.kind == "hammer" then
							hammers += 1
						end
					end
					expect(hammers).toBe(Config.CRAFT_HAMMERS[o])
				end
			end
			for o = 2, 6 do
				expect(byOrder[o] > byOrder[o - 1]).toBe(true)
			end
		end)

		it("never needs a boss's material or a hammer made from one", function()
			for _, template in Config.HAMMERS do
				local recipe = Crafting.recipe(template.id)
				if recipe then
					for i, need in recipe.needs do
						if i > 1 and need.kind == "material" then
							expect(Config.MATERIAL_BY_ID[need.id].boss).toBe(nil)
						elseif need.kind == "hammer" then
							local made = Config.HAMMER_BY_ID[need.id].material
							expect(Config.MATERIAL_BY_ID[made].boss).toBe(nil)
						end
					end
				end
			end
		end)
	end)

	describe("check and spend", function()
		it("can't craft with an empty stash", function()
			local ok, why = Crafting.check(profile(), "balsa")
			expect(ok).toBe(false)
			expect(why).toBe("short")
		end)

		it("crafts a Common from two of its material, leaving the rest", function()
			local p = profile(nil, { balsa = 3 })
			expect((Crafting.check(p, "balsa"))).toBe(true)
			expect(Crafting.spend(p, "balsa")).toBe(true)
			expect(p.materials.balsa).toBe(1)
			expect(Crafting.spend(p, "balsa")).toBe(false)
			expect(p.materials.balsa).toBe(1)
		end)

		it("uses up materials and lower hammers for a rarer one", function()
			local id: string? = nil
			for _, template in Config.HAMMERS do
				if template.rarity == "Legendary" then
					id = template.id
					break
				end
			end
			assert(id, "a hammer to test with")
			local p = stocked(id)
			local before = #p.hammers
			expect((Crafting.check(p, id))).toBe(true)
			expect(Crafting.spend(p, id)).toBe(true)
			expect(#p.hammers).toBe(before - Config.CRAFT_HAMMERS[5])
			expect(next(p.materials)).toBe(nil)
		end)

		it("never uses up the equipped hammer", function()
			local id: string? = nil
			for _, template in Config.HAMMERS do
				if template.rarity == "Rare" then
					id = template.id
					break
				end
			end
			assert(id, "a hammer to test with")
			local p = stocked(id)
			-- equip the one lower hammer it needs: now it is missing
			for _, h in p.hammers do
				if h.template ~= "rusty" then
					p.equipped = h.id
				end
			end
			local ok, why = Crafting.check(p, id)
			expect(ok).toBe(false)
			expect(why).toBe("short")
		end)

		it("uses a plain copy before a starred one", function()
			local id: string? = nil
			for _, template in Config.HAMMERS do
				if template.rarity == "Rare" then
					id = template.id
					break
				end
			end
			assert(id, "a hammer to test with")
			local p = stocked(id)
			local need: string? = nil
			for _, n in Crafting.recipe(id).needs do
				if n.kind == "hammer" then
					need = n.id
				end
			end
			assert(need, "a need to test with")
			table.insert(p.hammers, { id = "starred", template = need, level = 1, exp = 0 })
			p.favorites.starred = true
			expect(Crafting.spend(p, id)).toBe(true)
			local kept = false
			for _, h in p.hammers do
				if h.id == "starred" then
					kept = true
				end
			end
			expect(kept).toBe(true)
		end)

		it("won't craft onto a full rack", function()
			local p = profile(nil, { balsa = 2 })
			for i = 2, Config.MAX_HAMMERS do
				table.insert(p.hammers, { id = `h{i}`, template = "rusty", level = 1, exp = 0 })
			end
			local ok, why = Crafting.check(p, "balsa")
			expect(ok).toBe(false)
			expect(why).toBe("full")
		end)

		it(
			"counts any material of the rarity toward a tier need, but not the named ones",
			function()
				local id = "bamboo"
				local recipe = Crafting.recipe(id)
				local tier: any = nil
				local partner: string? = nil
				for i, need in recipe.needs do
					if need.kind == "tier" then
						tier = need
					elseif i > 1 and need.kind == "material" then
						partner = need.id
					end
				end
				assert(tier and partner, "a recipe with a tier and a partner")
				local p = profile(nil, { pine = 2, oak = 1, [partner] = 5 })
				local named = 0
				for _, material in Crafting.tierMaterials(recipe, tier) do
					if material.id == partner then
						named += 1
					end
				end
				expect(named).toBe(0)
				local expected = 3
				if partner == "pine" then
					expected = 1
				elseif partner == "oak" then
					expected = 2
				end
				expect(Crafting.have(p, recipe, tier)).toBe(expected)
			end
		)
	end)

	describe("the crafting window's order", function()
		it("holds nothing of any recipe with an empty stash", function()
			local p = profile()
			for _, template in Config.HAMMERS do
				local progress = Crafting.progress(p, template.id)
				if Crafting.recipe(template.id) then
					expect(progress).toBe(0)
				else
					expect(progress).toBe(nil)
				end
			end
		end)

		it("counts each need up to what it takes, by the copy", function()
			for _, template in Config.HAMMERS do
				local recipe = Crafting.recipe(template.id)
				if not recipe then
					continue
				end
				expect(Crafting.progress(stocked(template.id), template.id)).toBe(1)
				-- far more than it takes still counts as all of it
				local p = stocked(template.id)
				for id, count in p.materials do
					p.materials[id] = count * 10
				end
				expect(Crafting.progress(p, template.id)).toBe(1)
			end
			-- a Common takes only its own material: one of two is half
			for _, template in Config.HAMMERS do
				local recipe = Crafting.recipe(template.id)
				if recipe and template.rarity == "Common" and #recipe.needs == 1 then
					local need = recipe.needs[1]
					if need.count == 2 then
						local p = profile(nil, { [need.id] = 1 })
						expect(Crafting.progress(p, template.id)).toBe(0.5)
					end
				end
			end
		end)

		it("puts the recipes held most of first, and those held none of apart", function()
			-- a stash with a few of every common material
			local stash: { [string]: number } = {}
			for _, material in Config.MATERIALS do
				if material.chance < 10 then
					stash[material.id] = 1
				end
			end
			local p = profile(nil, stash)
			local some, none = Crafting.ordered(p, Config.HAMMERS)
			expect(#some + #none).toBe(#Config.HAMMERS)
			expect(#some > 0).toBe(true)
			expect(#none > 0).toBe(true)
			local last = math.huge
			for _, template in some do
				local progress = Crafting.progress(p, template.id) or -1
				expect(progress ~= 0).toBe(true)
				expect(progress <= last).toBe(true)
				last = progress
			end
			local chance = 0
			for _, template in none do
				expect(Crafting.progress(p, template.id)).toBe(0)
				expect(template.chance >= chance).toBe(true)
				chance = template.chance
			end
			-- the starter has no recipe: last of the first list
			expect(Crafting.recipe(some[#some].id)).toBe(nil)
		end)
	end)

	describe("gather", function()
		it("puts a broken material in the stash", function()
			local p = profile()
			Crafting.gather(p, "pine")
			Crafting.gather(p, "pine")
			Crafting.gather(p, "nope")
			expect(p.materials.pine).toBe(2)
			expect(p.materials.nope).toBe(nil)
		end)
	end)

	describe("the boost", function()
		it("covers the materials a recipe names, not its rarity need or hammers", function()
			for _, template in Config.HAMMERS do
				local recipe = Crafting.recipe(template.id)
				local boost = Crafting.boostMaterials(template.id)
				if not recipe then
					expect(#boost).toBe(0)
					continue
				end
				local named = 0
				for _, need in recipe.needs do
					if need.kind == "material" then
						named += 1
						expect(table.find(boost, need.id) ~= nil).toBe(true)
					end
				end
				expect(#boost).toBe(named)
				expect(#boost >= 1).toBe(true)
			end
		end)
	end)
end
