-- Config integrity: catches typos in content tables before they reach Studio.
return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local Build = T.requireSrc("shared/Logic/Build")
	-- A hammer of one material in every slot ("rusty": the starter build).
	local function one(id: string, template: string)
		local parts = Build.fromTemplate(template)
		return { id = id, head = parts.head, handle = parts.handle, socket = parts.socket }
	end
	local Config = T.requireSrc("shared/Config")
	local Hammers = T.requireSrc("shared/Logic/Hammers")
	local Format = T.requireSrc("shared/Logic/Format")
	local Effects = T.requireSrc("shared/Logic/Effects")
	local Materials = T.requireSrc("shared/Logic/Materials")

	local function isHex(s: string): boolean
		return s:match("^#%x%x%x%x%x%x$") ~= nil
	end

	describe("materials", function()
		it("have real colours, impacts and families", function()
			for _, material in Config.MATERIALS do
				expect(isHex(material.color)).toBe(true)
				if material.accent then
					expect(isHex(material.accent)).toBe(true)
				end
				expect(Config.RARITY_BY_ID ~= nil).toBe(true)
				expect(material.name ~= "").toBe(true)
			end
		end)

		it("only the six boss materials have bosses", function()
			local bosses = 0
			for _, material in Config.MATERIALS do
				if material.boss then
					bosses += 1
					expect(Config.BOSS_BY_ID[material.boss] ~= nil).toBe(true)
				end
			end
			expect(bosses).toBe(6)
		end)
	end)

	describe("nails", function()
		it(
			"a rarer material is harder, tighter and pays more; every nail sways and bends the same",
			function()
				local list = table.clone(Materials.list())
				table.sort(list, function(a, b)
					return a.chance < b.chance
				end)
				local prev = Materials.nail(list[1].id)
				for i = 2, #list do
					local cur = Materials.nail(list[i].id)
					expect(cur.hardness >= prev.hardness).toBe(true)
					expect(cur.coinsPerMm >= prev.coinsPerMm).toBe(true)
					expect(cur.swayPeriod).toBe(prev.swayPeriod)
					if not cur.material.boss and not prev.material.boss then
						expect(cur.windowMult <= prev.windowMult).toBe(true)
					end
					expect(cur.bendFactor).toBe(prev.bendFactor)
					prev = cur
				end
			end
		)
	end)

	describe("hammers", function()
		it("have valid rarities and colours", function()
			for _, hammer in Config.HAMMERS do
				expect(Config.RARITY_BY_ID[hammer.rarity] ~= nil).toBe(true)
				expect(isHex(hammer.headColor)).toBe(true)
				expect(isHex(hammer.handleColor)).toBe(true)
			end
		end)

		it("the starter hammer exists and is baseline", function()
			local starter = Config.HAMMER_BY_ID[Config.STARTER_HAMMER]
			expect(starter ~= nil).toBe(true)
			expect(starter.stats.power).toBe(0)
			expect(starter.stats.luck).toBe(1)
			expect(#starter.effects).toBe(0)
		end)

		it("a hammer of unknown parts is the starter build", function()
			local broken = { id = "x", head = "missing", handle = "oak", socket = "oak" }
			expect(Hammers.template(broken).id).toBe("b:" .. Build.key(Config.STARTER_BUILD))
		end)

		it("sorts rarer hammers first and sells them for more", function()
			local list = { one("a", "rusty"), one("b", "void"), one("c", "oak") }
			table.sort(list, Hammers.compare)
			expect(list[1].id).toBe("b")
			expect(list[2].id).toBe("c")
			expect(list[3].id).toBe("a")
			expect(Hammers.scrapValue(list[1])).toBeGreaterThan(Hammers.scrapValue(list[2]))
		end)

		it("draws rarer hammers a little bigger, never past 1.35", function()
			expect(Hammers.size(one("a", "rusty"))).toBe(1)
			expect(Hammers.size(one("b", "titanobsidian"))).toBeNear(1.35)
			expect(Hammers.size(one("c", "void"))).toBeGreaterThan(Hammers.size(one("d", "oak")))
		end)

		it("every effect reads as a sentence", function()
			for _, hammer in Config.HAMMERS do
				for _, effect in hammer.effects do
					expect(#Effects.describe(effect) > 10).toBe(true)
				end
			end
		end)
	end)

	describe("format", function()
		it("formats numbers", function()
			expect(Format.times(1)).toBe("x1.0")
			expect(Format.times(1.34)).toBe("x1.3")
			expect(Format.times(24.4)).toBe("x24")
			expect(Format.times(1250)).toBe("x1,250")
			expect(Format.number(0)).toBe("0")
			expect(Format.number(999)).toBe("999")
			expect(Format.number(1234)).toBe("1,234")
			expect(Format.number(99999)).toBe("99,999")
			expect(Format.number(123456)).toBe("123.46K")
			expect(Format.number(2000000)).toBe("2M")
			expect(Format.number(-1500)).toBe("-1,500")
		end)

		it("formats depth and percentages", function()
			expect(Format.depth(345)).toBe("345 mm")
			expect(Format.depth(1240)).toBe("1.24 m")
			expect(Format.percent(0.473)).toBe("47%")
			expect(Format.mult(1.3)).toBe("1.30x")
			expect(Format.chance(100000000)).toBe("1 in 100,000,000")
			expect(Format.chance(2)).toBe("1 in 2")
			expect(Format.times(2.24)).toBe("x2.2")
		end)
	end)
end
