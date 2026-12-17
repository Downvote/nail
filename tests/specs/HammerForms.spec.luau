-- The shape each part of the basic hammer takes in a material: one of the
-- shapes tools/slabs/basichammer.py makes, chosen from the material's
-- family's list by a stable hash of its id.
return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local HammerForms = T.requireSrc("shared/Logic/HammerForms")
	local Materials = T.requireSrc("shared/Logic/Materials")

	local SLOTS = {
		head = HammerForms.HEAD,
		handle = HammerForms.HANDLE,
		socket = HammerForms.SOCKET,
	}

	local function has(list: { string }, x: string): boolean
		return table.find(list, x) ~= nil
	end

	describe("HammerForms", function()
		it("gives every family a list for every slot, of shapes that exist", function()
			for _, family in { "wood", "stone", "metal", "gem", "elemental", "organic", "cosmic" } do
				local lists = HammerForms.FAMILY[family]
				expect(lists ~= nil).toBe(true)
				for slot, all in SLOTS do
					expect(#lists[slot] > 0).toBe(true)
					for _, form in lists[slot] do
						expect(has(all, form)).toBe(true)
					end
				end
			end
		end)

		it("gives every material a shape from its family's list", function()
			for _, m in Materials.list() do
				for slot in SLOTS do
					local form = HammerForms.form(m, slot)
					expect(has(HammerForms.FAMILY[m.family][slot], form)).toBe(true)
				end
				expect(HammerForms.head(m)).toBe(HammerForms.form(m, "head"))
				expect(HammerForms.handle(m)).toBe(HammerForms.form(m, "handle"))
				expect(HammerForms.socket(m)).toBe(HammerForms.form(m, "socket"))
			end
		end)

		it("is stable: the same id gives the same shapes", function()
			local m = Materials.list()[1]
			local copy = table.clone(m)
			for slot in SLOTS do
				expect(HammerForms.form(copy, slot)).toBe(HammerForms.form(m, slot))
			end
			-- anything after a "+" is not part of the material's id
			copy.id = m.id .. "+gilded"
			for slot in SLOTS do
				expect(HammerForms.form(copy, slot)).toBe(HammerForms.form(m, slot))
			end
		end)

		it("uses every shape, and spreads each family over its list", function()
			local used: { [string]: { [string]: number } } = { head = {}, handle = {}, socket = {} }
			local familySize: { [string]: number } = {}
			for _, m in Materials.list() do
				familySize[m.family] = (familySize[m.family] or 0) + 1
				for slot in SLOTS do
					local form = HammerForms.form(m, slot)
					used[slot][form] = (used[slot][form] or 0) + 1
				end
			end
			for slot, all in SLOTS do
				for _, form in all do
					expect((used[slot][form] or 0) > 0).toBe(true)
				end
			end
			-- no family puts nearly all its materials on one shape
			for family, lists in HammerForms.FAMILY do
				local n = familySize[family] or 0
				if n >= 30 then
					for slot in SLOTS do
						local count: { [string]: number } = {}
						for _, m in Materials.list() do
							if m.family == family then
								local form = HammerForms.form(m, slot)
								count[form] = (count[form] or 0) + 1
							end
						end
						for _, form in lists[slot] do
							local share = (count[form] or 0) / n
							expect(share > 0.5 / #lists[slot]).toBe(true)
							expect(share < 2 / #lists[slot]).toBe(true)
						end
					end
				end
			end
		end)

		it("leaves a material of no known family on the basic parts", function()
			local m = table.clone(Materials.list()[1]) :: any
			m.family = "unknown"
			for slot in SLOTS do
				expect(HammerForms.form(m, slot)).toBe("")
			end
		end)
	end)
end
