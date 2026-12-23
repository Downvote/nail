-- The loops past 1 in a quadrillion (Config.LOOP_*): the base track again
-- as "Transcendent Balsa" ... "Zenith The Final Final Nail", then
-- "Transcendent (2) Balsa", each loop a quadrillion times rarer.
return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local Config = T.requireSrc("shared/Config")
	local Materials = T.requireSrc("shared/Logic/Materials")
	local Parts = T.requireSrc("shared/Logic/Parts")
	local Build = T.requireSrc("shared/Logic/Build")
	local Leaderboard = T.requireSrc("shared/Logic/Leaderboard")
	local Format = T.requireSrc("shared/Logic/Format")

	local track = Config.LOOP_TRACK
	local first, last = track[1], track[#track]

	describe("loop materials", function()
		it("are named by the loop's word, with its round from the second", function()
			expect(Config.loopWord(1)).toBe("Transcendent")
			expect(Config.loopWord(2)).toBe("Omnipotent")
			expect(Config.loopWord(12)).toBe("Zenith")
			expect(Config.loopWord(13)).toBe("Transcendent (2)")
			expect(Config.loopWord(14)).toBe("Omnipotent (2)")
			expect(#Config.LOOP_WORDS).toBe(12)
			local m = Config.MATERIAL_BY_ID[first.id .. "+1"]
			expect(m.name).toBe("Transcendent " .. first.name)
			expect(Config.MATERIAL_BY_ID[last.id .. "+13"].name).toBe(
				"Transcendent (2) " .. last.name
			)
		end)

		it("are a quadrillion times rarer each loop, from the base track's top", function()
			expect(Config.LOOP_SPAN).toBe(1e15)
			for loop = 1, Config.LOOP_MAX do
				local m = Config.MATERIAL_BY_ID[`{first.id}+{loop}`]
				expect(m.chance).toBe(first.chance * 1e15 ^ loop)
				expect(m.loop).toBe(loop)
				expect(m.base).toBe(first.id)
			end
			-- a loop starts rarer than the loop (or track) before it ends
			for loop = 1, Config.LOOP_MAX do
				local before = if loop == 1
					then last
					else Config.MATERIAL_BY_ID[`{last.id}+{loop - 1}`]
				local start = Config.MATERIAL_BY_ID[`{first.id}+{loop}`]
				expect(start.chance).toBeGreaterThan(before.chance)
			end
			expect(Config.LOOP_TOP).toBe(
				Config.MATERIAL_BY_ID[`{last.id}+{Config.LOOP_MAX}`].chance
			)
			expect(Config.LOOP_TOP < math.huge).toBeTruthy()
		end)

		it("have one spelling each, of a base-track material, up to the last loop", function()
			for _, id in
				{
					`{first.id}+0`,
					`{first.id}+01`,
					`{first.id}+{Config.LOOP_MAX + 1}`,
					`{first.id}+1+1`,
					`{first.id}+-1`,
					`{first.id}+`,
					"nope+1",
					"+1",
				}
			do
				expect(Config.MATERIAL_BY_ID[id]).toBe(nil)
				expect(Parts.parse(id)).toBe(nil)
			end
			for _, boss in Config.MATERIALS do
				if boss.boss then
					expect(Config.MATERIAL_BY_ID[boss.id .. "+1"]).toBe(nil)
				end
			end
			-- the same table each time, and a valid stash key
			local a = Config.MATERIAL_BY_ID[first.id .. "+3"]
			expect(Config.MATERIAL_BY_ID[first.id .. "+3"]).toBe(a)
			expect(Materials.exists(a.id)).toBeTruthy()
			expect(Parts.parse(a.id)).toBe(a)
		end)

		it("wear their base's looks and rarity colour, ordered after every base rarity", function()
			local m = Config.MATERIAL_BY_ID[first.id .. "+1"]
			local baseRarity = Materials.rarity(first)
			local rarity = Materials.rarity(m)
			expect(rarity.id).toBe("Transcendent " .. baseRarity.id)
			expect(rarity.base).toBe(baseRarity.id)
			expect(rarity.color).toBe(baseRarity.color)
			expect(rarity.order).toBeGreaterThan(#Config.RARITIES)
			expect(Materials.rarityLook(rarity).id).toBe(baseRarity.id)
			expect(Materials.rarityLookId(rarity.id)).toBe(baseRarity.id)
			expect(Config.RARITY_BY_ID[rarity.id]).toBe(rarity)
			-- the round is in the id too
			local top = Materials.rarity(Config.MATERIAL_BY_ID[`{last.id}+13`])
			expect(top.id).toBe("Transcendent (2) " .. Materials.rarity(last).id)
			expect(Config.RARITY_BY_ID[top.id]).toBe(top)
			expect(Config.RARITY_BY_ID["Transcendent Nope"]).toBe(nil)
		end)

		it("have the same rarity by chance as by material, in every loop", function()
			for loop = 1, Config.LOOP_MAX, 6 do
				for i = 1, #track, 97 do
					local m = Config.MATERIAL_BY_ID[`{track[i].id}+{loop}`]
					expect(Materials.rarityOf(m.chance).id).toBe(Materials.rarity(m).id)
				end
			end
		end)
	end)

	describe("rolling into the loops", function()
		it("reaches the first loop just past the base track's top", function()
			-- reach is luck/u: whatever is rarest within it
			expect(Materials.roll(last.chance * 1.5, 1).id).toBe(last.id)
			expect(Materials.roll(first.chance * 1e15, 1).id).toBe(first.id .. "+1")
			expect(Materials.roll(first.chance * 1e30, 1).id).toBe(first.id .. "+2")
			expect(Materials.roll(math.huge, 1).chance).toBe(Config.LOOP_TOP)
			expect(Materials.roll(0 / 0, 1).id).toBe(Materials.roll(1, 1).id)
		end)

		it("walks one material at a time through the loops (after)", function()
			expect(Materials.after(last).id).toBe(first.id .. "+1")
			expect(Materials.after(Config.MATERIAL_BY_ID[last.id .. "+1"]).id).toBe(
				first.id .. "+2"
			)
			expect(Materials.after(Config.MATERIAL_BY_ID[track[5].id .. "+4"]).id).toBe(
				track[6].id .. "+4"
			)
			expect(Materials.after(Config.MATERIAL_BY_ID[`{last.id}+{Config.LOOP_MAX}`])).toBe(nil)
			expect(Materials.nextRarer(last.chance).id).toBe(first.id .. "+1")
			expect(Materials.nextRarer(Config.LOOP_TOP)).toBe(nil)
		end)

		it("has odds that sum to one inside the loops", function()
			for _, luck in { 3e20, 1e100 } do
				local total = 0
				local m: any = Materials.roll(luck, 1)
				local n = 0
				while m and n < 100000 do
					total += Materials.odds(m, luck)
					m = Materials.after(m)
					n += 1
				end
				expect(total).toBeNear(1, 1e-9)
			end
		end)
	end)

	describe("stats in the loops", function()
		it("keep rising, with control held under its cap", function()
			local loop1 = Config.MATERIAL_BY_ID[last.id .. "+1"]
			local top = Config.MATERIAL_BY_ID[`{last.id}+{Config.LOOP_MAX}`]
			expect(Parts.baseControl(loop1.chance)).toBeGreaterThan(Parts.baseControl(last.chance))
			expect(Parts.baseControl(top.chance)).toBeGreaterThan(Parts.baseControl(loop1.chance))
			expect(Parts.baseControl(top.chance) <= Config.CONTROL_MAX).toBeTruthy()
			expect(Parts.luck(top.id)).toBeGreaterThan(Parts.luck(loop1.id))
			expect(Parts.luck(top.id) < math.huge).toBeTruthy()
		end)

		it("build a hammer named for its loop when all three parts match", function()
			local id = first.id .. "+2"
			local parts = { head = id, handle = id, socket = id }
			expect(Build.valid(parts)).toBeTruthy()
			local own = Config.HAMMER_BY_ID[first.hammer]
			local same = { head = first.id, handle = first.id, socket = first.id }
			expect(Build.name(same)).toBe(own.name)
			expect(Build.name(parts)).toBe(`Omnipotent {own.name}`)
		end)
	end)

	describe("leaderboard scores", function()
		it("name the same loop material again", function()
			for loop = 1, Config.LOOP_MAX, 3 do
				for i = 1, #track, 211 do
					local id = `{track[i].id}+{loop}`
					local value = Leaderboard.encodeMaterial(id)
					expect(value < 2 ^ 53).toBeTruthy()
					local back, chance = Leaderboard.decodeMaterial(value)
					expect(back).toBe(id)
					expect(chance).toBe(Config.MATERIAL_BY_ID[id].chance)
				end
			end
			-- a base material still reads as itself
			expect((Leaderboard.decodeMaterial(Leaderboard.encodeMaterial(last.id)))).toBe(last.id)
		end)

		it("name a hammer of the same rarity, its loops split evenly", function()
			local id = last.id .. "+4"
			local parts = { head = id, handle = id, socket = id }
			local value = Leaderboard.encodeHammer(parts)
			expect(value < 2 ^ 53).toBeTruthy()
			local back, chance = Leaderboard.decodeHammer(value)
			expect(back).toBeTruthy()
			expect((back :: any).head).toBe(id)
			expect((back :: any).handle).toBe(id)
			expect((back :: any).socket).toBe(id)
			expect(chance).toBe(Build.chance(parts))
		end)
	end)

	describe("numbers past the base track", function()
		it("are shown short, with names to Vg and a power of ten past it", function()
			expect(Format.chance(2500)).toBe("1 in 2,500")
			expect(Format.chance(1e15)).toBe("1 in 1,000,000,000,000,000")
			expect(Format.chance(2e30)).toBe("1 in 2No")
			expect(Format.short(1e63)).toBe("1Vg")
			expect(Format.short(4.2e75)).toBe("4.2e75")
			expect(Format.chance(Config.LOOP_TOP)).toBe("1 in " .. Format.short(Config.LOOP_TOP))
			expect(Format.number(3e70)).toBe("3e70")
			expect(Format.grouped(1e20)).toBe("100,000,000,000,000,000,000")
		end)
	end)
end
